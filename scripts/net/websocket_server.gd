class_name WebSocketServer
extends Node
## Minimal RFC 6455 WebSocket server (ADR-0014): text/binary frames over
## TCPServer. Godot ships WebSocketPeer (client) but no server, and
## browsers cannot listen — so the dedicated Spectrum server hosts this
## and web/native clients connect with WebSocketPeer.
##
## Implements only what the protocol needs: handshake, masked client
## frames, unmasked server frames, opcodes 1/2/8/9/10, fragmentation,
## close. Poll with _poll() every frame (or call it manually in tests).

signal client_connected(id: int)
signal client_message(id: int, payload: PackedByteArray)
signal client_disconnected(id: int)

const WS_GUID := "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
const OP_TEXT := 1
const OP_BINARY := 2
const OP_CLOSE := 8
const OP_PING := 9
const OP_PONG := 10

var _tcp := TCPServer.new()
var _clients := {}  # id -> Dictionary
var _next_id := 1
var port := 0

func listen(p: int) -> bool:
	port = p
	# TCPServer.listen returns an Error (OK == 0), not a bool.
	return _tcp.listen(p) == OK

func client_count() -> int:
	return _clients.size()

func has_client(id: int) -> bool:
	return _clients.has(id)

## Send a text frame to one client (server->client frames are unmasked).
func send_text(id: int, payload: String) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or c.get("state", "") != "open":
		return
	var data := payload.to_utf8_buffer()
	var header := PackedByteArray()
	header.append(0x81)  # FIN + text opcode, no mask bit
	var n := data.size()
	if n < 126:
		header.append(n)
	elif n <= 0xFFFF:
		header.append(126)
		header.append((n >> 8) & 0xFF)
		header.append(n & 0xFF)
	else:
		header.append(127)
		for i in range(7, -1, -1):
			header.append((n >> (8 * i)) & 0xFF)
	var wr: int = c.peer.put_data(header + data)
	if wr != OK:
		# Write failed (typically: the client disconnected mid-write).
		# Queue and retry on the next poll; the status check in _poll
		# drops peers that are really gone.
		var q: Array = c.get("out_q", [])
		q.append(header + data)
		c.out_q = q
		return
	# Flush anything queued by earlier failed writes.
	var q2: Array = c.get("out_q", [])
	while not q2.is_empty():
		var item: PackedByteArray = q2.pop_front()
		if c.peer.put_data(item) != OK:
			q2.push_front(item)
			break
		c.out_q = q2

func broadcast(payload: String, except_id := -1) -> void:
	for id in _clients.keys():
		if id != except_id:
			send_text(int(id), payload)

## Close a client gracefully: queue the close frame, then tear down a
## few polls later so anything written just before (e.g. a SHUT_DOWN
## bounce explaining WHY the room refused you) actually reaches the wire.
## Dropping instantly discarded those bytes with the socket.
var _pending_close := {}

func close_client(id: int, grace_polls := 6) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	if c.state == "open":
		c.peer.put_data(PackedByteArray([0x88, 0x00]))  # close frame
	if grace_polls > 0:
		_pending_close[id] = grace_polls
	else:
		_drop(id)

## Drive accept + read for every connection. Call every frame.
func _poll() -> void:
	while _tcp.is_connection_available():
		var peer := _tcp.take_connection()
		var id := _next_id
		_next_id += 1
		_clients[id] = {
			"peer": peer,
			"buffer": PackedByteArray(),
			"state": "handshake",
			"frag": PackedByteArray(),
			"frag_op": 0,
		}
	for id in _clients.keys().duplicate():
		var c: Dictionary = _clients[id]
		var peer: StreamPeerTCP = c.peer
		if _pending_close.has(int(id)):
			_pending_close[int(id)] = int(_pending_close[int(id)]) - 1
			if int(_pending_close[int(id)]) <= 0:
				_pending_close.erase(int(id))
				_drop(int(id))
			elif peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
				# Let queued writes flush while the client reads the
				# farewell frame; still service any incoming close.
				var qf: Array = c.get("out_q", [])
				while not qf.is_empty():
					var item: PackedByteArray = qf.pop_front()
					if peer.put_data(item) != OK:
						qf.push_front(item)
						break
					c.out_q = qf
			continue
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_drop(int(id))
			continue
		var q3: Array = c.get("out_q", [])
		if not q3.is_empty() and peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			while not q3.is_empty():
				var item: PackedByteArray = q3.pop_front()
				if peer.put_data(item) != OK:
					q3.push_front(item)
					break
				c.out_q = q3
		var avail := peer.get_available_bytes()
		if avail <= 0:
			continue
		var chunk := peer.get_data(avail)
		if chunk[0] != OK:
			_drop(int(id))
			continue
		c.buffer.append_array(chunk[1])
		_process_buffer(int(id), c)

func _drop(id: int) -> void:
	if not _clients.has(id):
		return
	var c: Dictionary = _clients[id]
	_clients.erase(id)
	_pending_close.erase(id)
	(c.peer as StreamPeerTCP).disconnect_from_host()
	client_disconnected.emit(id)

func _process_buffer(id: int, c: Dictionary) -> void:
	while true:
		if c.state == "handshake":
			if not _complete_handshake(id, c):
				return
		var buffer: PackedByteArray = c.buffer
		if buffer.size() < 2:
			return
		var b0: int = buffer[0]
		var b1: int = buffer[1]
		var fin := (b0 & 0x80) != 0
		var op := b0 & 0x0F
		var masked := (b1 & 0x80) != 0
		var length := b1 & 0x7F
		var offset := 2
		if length == 126:
			if buffer.size() < offset + 2:
				return
			length = (buffer[offset] << 8) | buffer[offset + 1]
			offset += 2
		elif length == 127:
			if buffer.size() < offset + 8:
				return
			length = 0
			for i in 8:
				length = (length << 8) | buffer[offset + i]
			offset += 8
		var key := PackedByteArray()
		if masked:
			if buffer.size() < offset + 4:
				return
			key = buffer.slice(offset, offset + 4)
			offset += 4
		if buffer.size() < offset + length:
			return  # payload incomplete: wait for more bytes
		var payload := buffer.slice(offset, offset + length)
		if masked:
			for i in length:
				payload[i] = payload[i] ^ key[i % 4]
		c.buffer = buffer.slice(offset + length)
		_dispatch(id, c, fin, op, payload)

func _dispatch(id: int, c: Dictionary, fin: bool, op: int, payload: PackedByteArray) -> void:
	match op:
		OP_TEXT, OP_BINARY:
			if not fin:
				c.frag.append_array(payload)
				c.frag_op = op
				return
			var full := payload
			if not (c.frag as PackedByteArray).is_empty():
				c.frag.append_array(payload)
				full = c.frag
			c.frag = PackedByteArray()
			client_message.emit(id, full)
		OP_CLOSE:
			c.peer.put_data(PackedByteArray([0x88, 0x00]))
			_drop(id)
		OP_PING:
			c.peer.put_data(PackedByteArray([0x8A]) + payload)
		OP_PONG:
			pass
		_:
			pass  # unknown opcodes: ignore

func _complete_handshake(id: int, c: Dictionary) -> bool:
	var buffer: PackedByteArray = c.buffer
	# The handshake header is pure ASCII (HTTP), so a string search is safe
	# here (PackedByteArray.find only searches for single bytes).
	var separator := buffer.get_string_from_utf8().find("\r\n\r\n")
	if separator < 0:
		return false
	var head := buffer.slice(0, separator).get_string_from_utf8()
	c.buffer = buffer.slice(separator + 4)
	var key := ""
	for line in head.split("\r\n"):
		if line.begins_with("Sec-WebSocket-Key:"):
			key = line.substr(19).strip_edges()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update((key + WS_GUID).to_utf8_buffer())
	var digest := ctx.finish()
	var response := "HTTP/1.1 101 Switching Protocols\r\n" \
		+ "Upgrade: websocket\r\n" \
		+ "Connection: Upgrade\r\n" \
		+ "Sec-WebSocket-Accept: " + Marshalls.raw_to_base64(digest) \
		+ "\r\n\r\n"
	if (c.peer as StreamPeerTCP).put_data(response.to_utf8_buffer()) != OK:
		_drop(id)
		return false
	c.state = "open"
	client_connected.emit(id)
	return true