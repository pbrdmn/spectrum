extends Node
## Net-layer tests (ADR-0014): WebSocketServer loopback over real TCP with
## WebSocketPeer clients, binary protocol round-trips, fragmentation,
## bounded frame parsing, close/disconnect, and dead-port failure reporting.

const PORT := 7896
const FINISH_FRAME := 150

var _server: WebSocketServer
var _client: WebSocketPeer
var _client2: WebSocketPeer
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _received: Array = []
var _received2: Array = []
var _bin: Array = []
var _connected_ids: Array = []
var _disconnected_ids: Array = []
var _got_big64 := false
var _got_frag := false
var _unexpected := 0
var _net_failed := false

func _ready() -> void:
	_test_protocol()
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

func _test_protocol() -> void:
	var msgs := [
		{"t": Protocol.HELLO, "name": "Álice", "head": "mohawk",
			"body": "camo"},
		{"t": Protocol.WELCOME, "id": 7, "map_id": "podbay", "roster": [
			{"id": 3, "ws": 7, "name": "Alice", "color": 2,
				"head": "cube", "body": "checkerboard", "total_score": 1234,
				"ready": true,
				"bot": false, "spawn": [1.5, 0.2, -3.25]}]},
		{"t": Protocol.START, "map_id": "discovery", "props": [
			{"id": 4, "color": 9}]},
		{"t": Protocol.COUNTDOWN, "seconds": 12, "results": true},
		{"t": Protocol.MATCH_OVER, "winner": 3, "auto_ready_seconds": 30,
			"standings": [
			{"id": 3, "name": "Alice", "color": 2, "score": 512,
				"total_score": 1500}]},
		{"t": Protocol.STATE, "players": [
			{"id": 3, "ws": 7, "color": 2, "pos": [1.0, 2.0, 3.0],
				"yaw": 0.5, "pitch": -0.25, "target_id": 9}], "remaining": 321},
		{"t": Protocol.LOBBY_STATE, "map_id": "podbay",
			"mode": "color_war", "round_seconds": 600, "bot_count": 3,
			"server_name": "Party Host", "voting_enabled": false},
		{"t": Protocol.HOST_SETTINGS, "map_id": "discovery",
			"mode": "color_war", "round_seconds": 300, "bot_count": 1,
			"voting_enabled": true},
		{"t": Protocol.VOTE_START, "kind": "map", "map_id": "cargo",
			"value": 0},
		{"t": Protocol.VOTE_CAST, "vote_id": 42, "yes": true},
		{"t": Protocol.VOTE_STATE, "active": true, "vote_id": 42,
			"kind": "map", "map_id": "cargo", "value": 0, "remaining": 27,
			"yes": 2, "no": 1, "eligible": 4, "result": ""},
		{"t": Protocol.VOTE_STATE, "active": false, "vote_id": 42,
			"kind": "round", "map_id": "", "value": 120, "remaining": 0,
			"yes": 3, "no": 1, "eligible": 4, "result": "passed"},
		{"t": Protocol.STYLE, "head": "crown", "body": "splatter"},
		{"t": Protocol.RESET_SCORES},
		{"t": Protocol.INPUT, "pos": [4.0, 0.2, -9.0], "yaw": 1.25,
			"pitch": -0.5, "fire": true},
		{"t": Protocol.PAINT, "shooter": 7, "shooter_id": 3, "victim": 8,
			"victim_id": 4, "old_color": 1, "new_color": 2, "points": 10,
			"bonus": 50, "victim_lost": 0, "shooter_score": 70,
			"victim_score": 0, "shooter_streak": 3, "victim_streak": 0,
			"shooter_paints": 3},
		{"t": Protocol.BALL, "pos": [0, 1, 2], "dir": [1, 0, 0],
			"color": 5, "owner": 3, "shooter_ws": 7},
		{"t": Protocol.RETURN, "ready": false},
		{"t": Protocol.PROP_HIT, "id": 123},
		{"t": Protocol.PROP_PAINT, "id": 123, "color": 5},
		{"t": Protocol.POWERUPS,
			"pickups": [{"index": 0, "type": 2, "active": true},
				{"index": 1, "type": 0, "active": false}],
			"effects": [{"id": 3, "ws": 7, "type": 1, "duration": 8.5,
				"shots": 12, "exhausted": false}]},
	]
	for msg in msgs:
		var bytes := Protocol.pack(msg)
		var got := Protocol.unpack(bytes)
		_check(not got.is_empty() and String(got.get("t", "")) == String(msg.t),
			"binary round-trip %s (%d bytes)" % [msg.t, bytes.size()])
		if String(msg.t) == Protocol.PAINT:
			_check(int(got.shooter_score) == 70 and int(got.bonus) == 50
					and int(got.shooter_streak) == 3,
				"PAINT carries authoritative score/streak fields")
		if String(msg.t) == Protocol.HELLO:
			_check(String(got.name) == "Álice", "UTF-8 names survive binary encoding")
			_check(String(got.get("head", "")) == "mohawk"
					and String(got.get("body", "")) == "camo",
				"HELLO carries head and body style ids")
		if String(msg.t) == Protocol.WELCOME:
			var rrows: Array = got.get("roster", [])
			_check(rrows.size() == 1 and String(rrows[0].get("head", "")) == "cube"
					and String(rrows[0].get("body", "")) == "checkerboard"
					and int(rrows[0].get("total_score", -1)) == 1234,
				"roster rows round-trip styles and cumulative total score")
		if String(msg.t) == Protocol.STYLE:
			_check(String(got.get("head", "")) == "crown"
					and String(got.get("body", "")) == "splatter",
				"STYLE carries head and body style ids")
		if String(msg.t) == Protocol.STATE:
			_check(int(got.get("remaining", 0)) == 321,
				"STATE carries round remaining seconds")
			var rows: Array = got.get("players", [])
			_check(rows.size() == 1 and int(rows[0].get("target_id", -9)) == 9,
				"STATE carries each bot's live target id")
		if String(msg.t) == Protocol.COUNTDOWN:
			_check(bool(got.get("results", false)) and int(got.get("seconds", 0)) == 12,
				"COUNTDOWN carries the results-screen flag")
		if String(msg.t) == Protocol.MATCH_OVER:
			_check(int(got.get("auto_ready_seconds", 0)) == 30,
				"MATCH_OVER carries the 30 s auto-ready window")
			var mrows: Array = got.get("standings", [])
			_check(mrows.size() == 1 and int(mrows[0].get("score", 0)) == 512
					and int(mrows[0].get("total_score", -1)) == 1500,
				"MATCH_OVER carries match + cumulative total scores")
		if String(msg.t) == Protocol.LOBBY_STATE:
			_check(String(got.get("server_name", "")) == "Party Host"
					and int(got.get("round_seconds", 0)) == 600
					and bool(got.get("voting_enabled", true)) == false,
				"LOBBY_STATE round-trips host settings + voting flag")
		if String(msg.t) == Protocol.VOTE_START:
			_check(String(got.get("kind", "")) == "map"
					and String(got.get("map_id", "")) == "cargo"
					and int(got.get("value", -1)) == 0,
				"VOTE_START carries kind/map/value")
		if String(msg.t) == Protocol.VOTE_CAST:
			_check(int(got.get("vote_id", 0)) == 42
					and bool(got.get("yes", false)),
				"VOTE_CAST carries vote id + choice")
		if String(msg.t) == Protocol.VOTE_STATE:
			if bool(got.get("active", false)):
				_check(int(got.get("vote_id", 0)) == 42
						and String(got.get("kind", "")) == "map"
						and int(got.get("remaining", 0)) == 27
						and int(got.get("yes", 0)) == 2
						and int(got.get("no", 0)) == 1
						and int(got.get("eligible", 0)) == 4,
					"VOTE_STATE active snapshot carries target + tally")
			else:
				_check(String(got.get("result", "")) == "passed"
						and String(got.get("kind", "")) == "round"
						and int(got.get("value", 0)) == 120,
					"VOTE_STATE result carries passed target")
		if String(msg.t) == Protocol.RETURN:
			_check(bool(got.get("ready", true)) == false,
				"RETURN carries the host LOBBY ready flag")
		if String(msg.t) == Protocol.POWERUPS:
			var gp: Array = got.get("pickups", [])
			var ge: Array = got.get("effects", [])
			_check(gp.size() == 2 and int(gp[0].type) == 2
					and bool(gp[0].active) and not bool(gp[1].active)
					and ge.size() == 1 and int(ge[0].shots) == 12
					and absf(float(ge[0].duration) - 8.5) < 0.01,
				"POWERUPS snapshot round-trips pads and effects")
	# Malformed / truncated / wrong version are rejected.
	_check(Protocol.unpack(PackedByteArray()).is_empty(), "empty payload rejected")
	var good := Protocol.pack({"t": Protocol.READY, "ready": true})
	_check(Protocol.unpack(good.slice(0, good.size() - 1)).is_empty(),
		"truncated payload rejected")
	good[0] = 99
	_check(Protocol.unpack(good).is_empty(), "wrong protocol version rejected")
	_check(Protocol.pack({"t": "nope"}).is_empty(), "unknown message type rejected")

func _on_message(id: int, payload: PackedByteArray) -> void:
	if id == 999:
		_got_big64 = payload.size() == 70000
		return
	if id == 998:
		_got_frag = payload.get_string_from_utf8() == "fragmented"
		return
	if id == 997:
		_unexpected += 1
		return
	if payload.size() >= 2 and payload[0] == Protocol.PROTOCOL_VERSION:
		var msg := Protocol.unpack(payload)
		if String(msg.get("t", "")) == Protocol.HELLO:
			_server.send_binary(id, Protocol.pack({
				"t": Protocol.WELCOME, "id": id, "map_id": "discovery",
				"roster": []}))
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
			var fake := _fake_client(_masked_frame(70000))
			_server._process_buffer(999, fake)
			_check(_got_big64, "64-bit length path (70000 bytes parsed)")
			# Fragmentation/continuation reassembly.
			var frag := _fake_client(_masked_op(0x01, false, "frag".to_utf8_buffer()))
			frag.buffer = _masked_op(0x01, false, "frag".to_utf8_buffer())
			_server._process_buffer(998, frag)
			frag.buffer = _masked_op(0x00, true, "mented".to_utf8_buffer())
			_server._process_buffer(998, frag)
			_check(_got_frag, "fragmented text frame reassembled (continuation)")
			# Invalid continuation (no fragmented message open) must be dropped,
			# not dispatched.
			var bad := _fake_client(_masked_op(0x00, true, "orphan".to_utf8_buffer()))
			_server._process_buffer(997, bad)
			# Oversized declared frame is rejected before allocation/dispatch.
			var over := _fake_client(_oversized_frame())
			_server._process_buffer(997, over)
			_check(_unexpected == 0, "orphan continuation / oversized frame rejected")
			# Binary protocol round-trip over the live socket.
			_client.send(Protocol.pack({"t": Protocol.HELLO, "name": "Bin"}))
			_client2.close()
		90:
			var got_bin := false
			for b in _bin:
				var m := Protocol.unpack(b)
				if String(m.get("t", "")) == Protocol.WELCOME \
						and String(m.get("map_id", "")) == "discovery":
					got_bin = true
			_check(got_bin, "binary protocol frame round-trips over WebSocket")
		95:
			_check(_server.client_count() == 1, "closed client leaves the server")
			_check(_connected_ids.size() > 1 and _disconnected_ids.has(_connected_ids[1]),
				"disconnect event for the closed client")
			_received.clear()
			_client.send_text("hello")
			Net.connection_failed.connect(func() -> void: _net_failed = true)
			Net.connect_to_url("ws://127.0.0.1:7901")
		110:
			_check(_received.has("welcome"), "surviving client still works")
			_check(_net_failed, "dead-port connect reports connection_failed")
		_:
			if _frame >= FINISH_FRAME:
				_finish()

func _fake_client(buffer: PackedByteArray) -> Dictionary:
	return {
		"peer": null,
		"buffer": buffer,
		"state": "open",
		"frag": PackedByteArray(),
		"frag_op": 0,
		"out_q": [],
		"out_bytes": 0,
	}

func _masked_frame(n: int) -> PackedByteArray:
	var frame := PackedByteArray()
	frame.append(0x81)
	frame.append(0xFF)
	for i in range(7, -1, -1):
		frame.append((n >> (8 * i)) & 0xFF)
	var key := PackedByteArray([0x12, 0x34, 0x56, 0x78])
	frame.append_array(key)
	var payload := "y".repeat(n).to_utf8_buffer()
	for i in n:
		frame.append(payload[i] ^ key[i % 4])
	return frame

func _masked_op(op: int, fin: bool, payload: PackedByteArray) -> PackedByteArray:
	var frame := PackedByteArray()
	frame.append((0x80 if fin else 0x00) | (op & 0x0F))
	var n := payload.size()
	var key := PackedByteArray([0x12, 0x34, 0x56, 0x78])
	if n < 126:
		frame.append(0x80 | n)
	else:
		frame.append(0x80 | 126)
		frame.append((n >> 8) & 0xFF)
		frame.append(n & 0xFF)
	frame.append_array(key)
	for i in n:
		frame.append(payload[i] ^ key[i % 4])
	return frame

func _oversized_frame() -> PackedByteArray:
	var frame := PackedByteArray()
	frame.append(0x81)
	frame.append(0xFF)  # mask + 64-bit length
	var n := WebSocketServer.MAX_FRAME_BYTES + 1
	for i in range(7, -1, -1):
		frame.append((n >> (8 * i)) & 0xFF)
	frame.append_array(PackedByteArray([1, 2, 3, 4]))
	return frame

func _drain(peer: WebSocketPeer, into: Array) -> void:
	if peer == null:
		return
	while peer.get_available_packet_count() > 0:
		var pkt := peer.get_packet()
		if peer.was_string_packet():
			into.append(pkt.get_string_from_utf8())
		else:
			_bin.append(pkt)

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
