extends Node
## Net-layer tests (ADR-0014): WebSocketServer loopback over real TCP with
## WebSocketPeer clients. Verifies handshake, text round-trips (masked
## client frames), broadcasts, the 16- and 64-bit length paths, a second
## client, and close/disconnect events.
##
## Run:  godot --headless res://tests/test_net.tscn

const PORT := 7899
const FINISH_FRAME := 140

var _server: WebSocketServer
var _client: WebSocketPeer
var _client2: WebSocketPeer
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _received: Array = []
var _received2: Array = []
var _connected_ids: Array = []
var _disconnected_ids: Array = []
var _got_big64 := false
var _net_failed := false

func _ready() -> void:
	_server = WebSocketServer.new()
	add_child(_server)
	_server.client_connected.connect(func(id: int) -> void:
		_connected_ids.append(id))
	_server.client_disconnected.connect(func(id: int) -> void:
		_disconnected_ids.append(id))
	_server.client_message.connect(_on_message)
	if not _server.listen(PORT):
		_check(false, "server listens on %d" % PORT)
		_finish()
		return
	_client = WebSocketPeer.new()
	_client.connect_to_url("ws://127.0.0.1:%d" % PORT)

func _on_message(id: int, payload: PackedByteArray) -> void:
	if id == 999:
		_got_big64 = payload.size() == 70000
		return
	var text := payload.get_string_from_utf8()
	match text:
		"hello":
			_server.send_text(id, "welcome")
		"ping-all":
			_server.broadcast("pong")
		"big16":
			_server.send_text(id, "x".repeat(300))
		_:
			pass

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	_server._poll()
	_client.poll()
	if _client2 != null:
		_client2.poll()
	_drain(_client, _received)
	_drain(_client2, _received2)
	match _frame:
		15:
			_check(_client.get_ready_state() == WebSocketPeer.STATE_OPEN,
				"handshake completes (state %d)" % _client.get_ready_state())
			_client.send_text("hello")
		30:
			_check(_received.has("welcome"), "text round-trip (welcome)")
			_client.send_text("ping-all")
		45:
			_check(_received.has("pong"), "broadcast reaches the client")
			_client2 = WebSocketPeer.new()
			_client2.connect_to_url("ws://127.0.0.1:%d" % PORT)
		60:
			_check(_connected_ids.size() == 2, "second client connects")
			_client.send_text("big16")
		75:
			if _received.size() > 0:
				var last16: String = _received[_received.size() - 1]
				_check(last16.length() == 300,
					"16-bit length path (%d bytes)" % last16.length())
			else:
				_check(false, "16-bit length path (no reply)")
			# 64-bit length path: WebSocketPeer clients drop ~70 KB inbound
			# messages, so feed the server's frame parser a synthetic masked
			# frame instead (no socket involved).
			var fake := {
				"peer": null,
				"buffer": _masked_frame(70000),
				"state": "open",
				"frag": PackedByteArray(),
				"frag_op": 0,
			}
			_server._process_buffer(999, fake)
			_check(_got_big64, "64-bit length path (70000 bytes parsed)")
			_client2.close()
		95:
			_check(_server.client_count() == 1, "closed client leaves the server")
			_check(_connected_ids.size() > 1 and _disconnected_ids.has(_connected_ids[1]),
				"disconnect event for the closed client")
			_received.clear()
			_client.send_text("hello")
			# Connection-failure detection (autoload Net): a dead port
			# must report failure instead of hanging on "connecting...".
			Net.connection_failed.connect(func() -> void: _net_failed = true)
			Net.connect_to_url("ws://127.0.0.1:7901")
		110:
			_check(_received.has("welcome"), "surviving client still works")
			_check(_net_failed, "dead-port connect reports connection_failed")
		_:
			if _frame >= FINISH_FRAME:
				_finish()

## A masked client frame carrying `n` bytes of text (exercises the server's
## 64-bit length parsing).
func _masked_frame(n: int) -> PackedByteArray:
	var frame := PackedByteArray()
	frame.append(0x81)  # FIN + text
	frame.append(0xFF)  # mask bit + 127 (8-byte length)
	for i in range(7, -1, -1):
		frame.append((n >> (8 * i)) & 0xFF)
	var key := PackedByteArray([0x12, 0x34, 0x56, 0x78])
	frame.append_array(key)
	var payload := "y".repeat(n).to_utf8_buffer()
	for i in n:
		frame.append(payload[i] ^ key[i % 4])
	return frame

func _drain(peer: WebSocketPeer, into: Array) -> void:
	if peer == null:
		return
	while peer.get_available_packet_count() > 0:
		into.append(peer.get_packet().get_string_from_utf8())

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  ok  %s" % message)
	else:
		_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("NET: PASS (%d checks)" % _passed)
	else:
		printerr("NET: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)