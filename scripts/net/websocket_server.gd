class_name WebSocketServer
extends Node
## Minimal RFC 6455 WebSocket server (ADR-0014) over TCPServer.
## Implements handshake validation, masked client frames, unmasked server
## frames (text + binary), fragmentation/continuation, ping/pong and close,
## with bounded handshake/frame/fragment buffers and write backpressure.

signal client_connected(id: int)
signal client_message(id: int, payload: PackedByteArray)
signal client_disconnected(id: int)

const WS_GUID := "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
const OP_CONT := 0
const OP_TEXT := 1
const OP_BINARY := 2
const OP_CLOSE := 8
const OP_PING := 9
const OP_PONG := 10

## Hard caps so a malformed or hostile client cannot grow server memory
## without bound. Gameplay messages are a few hundred bytes; 256 KiB is
## generous headroom for future map/prop messages.
const MAX_HANDSHAKE_BYTES := 8192
const MAX_FRAME_BYTES := 262144
const MAX_FRAGMENT_BYTES := 524288
const MAX_QUEUE_BYTES := 1048576

var _tcp := TCPServer.new()
var _clients := {}  # id -> Dictionary
var _next_id := 1
var port := 0
var _pending_close := {}

func listen(p: int) -> bool:
	port = p
	return _tcp.listen(p) == OK

func client_count() -> int:
	return _clients.size()

func has_client(id: int) -> bool:
	return _clients.has(id)

# --------------------------------------------------------------- sending ----

static func _frame(opcode: int, data: PackedByteArray) -> PackedByteArray:
	var frame := PackedByteArray()
	frame.append(0x80 | opcode)
	var n := data.size()
	if n < 126:
		frame.append(n)
	elif n <= 0xFFFF:
		frame.append(126)
		frame.append((n >> 8) & 0xFF)
		frame.append(n & 0xFF)
	else:
		frame.append(127)
		for i in range(7, -1, -1):
			frame.append((n >> (8 * i)) & 0xFF)
	frame.append_array(data)
	return frame

func _enqueue_frame(c: Dictionary, frame: PackedByteArray) -> void:
	if c.is_empty() or c.get("state", "") != "open" \
			or c.get("peer") == null:
		return
	var q: Array = c.get("out_q", [])
	var q_bytes: int = int(c.get("out_bytes", 0))
	if q_bytes + frame.size() > MAX_QUEUE_BYTES:
		# The peer is not draining fast enough; drop it rather than OOM.
		var peer: StreamPeerTCP = c.get("peer")
		if peer != null:
			peer.disconnect_from_host()
		return
	if not q.is_empty():
		q.append(frame)
		c.out_q = q
		c.out_bytes = q_bytes + frame.size()
		return
	var wr: Error = (c.peer as StreamPeerTCP).put_data(frame)
	if wr != OK:
		q.append(frame)
		c.out_q = q
		c.out_bytes = q_bytes + frame.size()
		return
	# Flush anything queued by earlier failed writes.
	while not q.is_empty():
		var item: PackedByteArray = q[0]
		if (c.peer as StreamPeerTCP).put_data(item) != OK:
			break
		q.pop_front()
		q_bytes -= item.size()
	c.out_q = q
	c.out_bytes = maxi(0, q_bytes)

func _flush_queue(c: Dictionary) -> void:
	var q: Array = c.get("out_q", [])
	if q.is_empty():
		return
	var peer: StreamPeerTCP = c.peer
	var removed_bytes := 0
	while not q.is_empty():
		var item: PackedByteArray = q[0]
		if peer.put_data(item) != OK:
			break
		q.pop_front()
		removed_bytes += item.size()
	c.out_q = q
	c.out_bytes = maxi(0, int(c.get("out_bytes", 0)) - removed_bytes)

func send_text(id: int, payload: String) -> void:
	var c: Dictionary = _clients.get(id, {})
	_enqueue_frame(c, _frame(OP_TEXT, payload.to_utf8_buffer()))

func send_binary(id: int, payload: PackedByteArray) -> void:
	var c: Dictionary = _clients.get(id, {})
	_enqueue_frame(c, _frame(OP_BINARY, payload))

func broadcast(payload: String, except_id := -1) -> void:
	var frame := _frame(OP_TEXT, payload.to_utf8_buffer())
	for id in _clients.keys():
		if int(id) != except_id:
			_enqueue_frame(_clients[id], frame)

func broadcast_binary(payload: PackedByteArray, except_id := -1) -> void:
	var frame := _frame(OP_BINARY, payload)
	for id in _clients.keys():
		if int(id) != except_id:
			_enqueue_frame(_clients[id], frame)

## Close a client gracefully: queue the close frame, then tear down a
## few polls later so anything written just before (e.g. a SHUT_DOWN
## bounce) actually reaches the wire.
func close_client(id: int, grace_polls := 6) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	if c.state == "open":
		_enqueue_frame(c, _frame(OP_CLOSE, PackedByteArray()))
	if grace_polls > 0:
		_pending_close[id] = grace_polls
	else:
		_drop(id)

# ---------------------------------------------------------------- polling ----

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
			"out_q": [],
			"out_bytes": 0,
		}
	for id in _clients.keys().duplicate():
		var c: Dictionary = _clients[id]
		var peer: StreamPeerTCP = c.peer
		if _pending_close.has(int(id)):
			_pending_close[int(id)] = int(_pending_close[int(id)]) - 1
			if int(_pending_close[int(id)]) <= 0:
				_pending_close.erase(int(id))
				_drop(int(id))
				continue
			if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
				_flush_queue(c)
			continue
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_drop(int(id))
			continue
		_flush_queue(c)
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

func _reject(id: int, c: Dictionary) -> void:
	if c.get("state", "") == "open":
		_enqueue_frame(c, _frame(OP_CLOSE, PackedByteArray([0x03, 0xE8])))
	_drop(id)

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
				if buffer.size() > MAX_FRAME_BYTES + 14:
					_reject(id, c)
				return
			length = (buffer[offset] << 8) | buffer[offset + 1]
			offset += 2
		elif length == 127:
			if buffer.size() < offset + 8:
				if buffer.size() > MAX_FRAME_BYTES + 14:
					_reject(id, c)
				return
			length = 0
			for i in 8:
				length = (length << 8) | buffer[offset + i]
			offset += 8
		if length < 0 or length > MAX_FRAME_BYTES:
			_reject(id, c)
			return
		if not masked:
			# RFC 6455: every client-to-server frame must be masked.
			_reject(id, c)
			return
		if buffer.size() < offset + 4:
			return
		var key := buffer.slice(offset, offset + 4)
		offset += 4
		if buffer.size() < offset + length:
			# Incomplete payload: wait for more bytes, but don't let the
			# buffer grow past what a legal frame could require.
			if buffer.size() > MAX_FRAME_BYTES + 14:
				_reject(id, c)
			return
		var payload := buffer.slice(offset, offset + length)
		for i in length:
			payload[i] = payload[i] ^ key[i % 4]
		c.buffer = buffer.slice(offset + length)
		if not _dispatch(id, c, fin, op, payload):
			return

## Returns false when the connection was dropped/rejected and iteration
## must stop touching this client.
func _dispatch(id: int, c: Dictionary, fin: bool, op: int, payload: PackedByteArray) -> bool:
	if op >= 8:
		# Control frames: never fragmented, max 125 bytes.
		if not fin or payload.size() > 125:
			_reject(id, c)
			return false
		match op:
			OP_CLOSE:
				_enqueue_frame(c, _frame(OP_CLOSE, PackedByteArray([0x03, 0xE8])))
				_drop(id)
				return false
			OP_PING:
				_enqueue_frame(c, _frame(OP_PONG, payload))
			OP_PONG:
				pass
		return true
	match op:
		OP_TEXT, OP_BINARY:
			if int(c.frag_op) != 0:
				_reject(id, c)
				return false
			if not fin:
				c.frag = payload
				c.frag_op = op
				return true
			var full := payload
			if not (c.frag as PackedByteArray).is_empty():
				c.frag = PackedByteArray()
				c.frag_op = 0
			client_message.emit(id, full)
			return _clients.has(id)
		OP_CONT:
			if int(c.frag_op) == 0:
				_reject(id, c)
				return false
			var frag: PackedByteArray = c.frag
			if frag.size() + payload.size() > MAX_FRAGMENT_BYTES:
				_reject(id, c)
				return false
			frag.append_array(payload)
			c.frag = frag
			if fin:
				c.frag = PackedByteArray()
				c.frag_op = 0
				var full: PackedByteArray = frag
				client_message.emit(id, full)
				return _clients.has(id)
			return true
		_:
			# Unknown data opcode: protocol error.
			_reject(id, c)
			return false

func _complete_handshake(id: int, c: Dictionary) -> bool:
	var buffer: PackedByteArray = c.buffer
	var separator := buffer.get_string_from_utf8().find("\r\n\r\n")
	if separator < 0:
		if buffer.size() > MAX_HANDSHAKE_BYTES:
			_reject(id, c)
		return false
	if separator > MAX_HANDSHAKE_BYTES:
		_reject(id, c)
		return false
	var head := buffer.slice(0, separator).get_string_from_utf8()
	c.buffer = buffer.slice(separator + 4)
	var lines := head.split("\r\n")
	if lines.is_empty() or not String(lines[0]).begins_with("GET "):
		_reject(id, c)
		return false
	var key := ""
	var has_upgrade := false
	var has_connection := false
	var has_version := false
	for line in lines:
		var low := String(line).to_lower()
		if low.begins_with("upgrade:") and "websocket" in low:
			has_upgrade = true
		elif low.begins_with("connection:") and "upgrade" in low:
			has_connection = true
		elif low.begins_with("sec-websocket-key:"):
			key = String(line).substr(18).strip_edges()
		elif low.begins_with("sec-websocket-version:") and "13" in low:
			has_version = true
	if key.is_empty() or not has_upgrade or not has_connection or not has_version:
		_reject(id, c)
		return false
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
