extends Node
## End-to-end online test (ADR-0014): the dedicated server scene plus two
## WebSocketPeer clients. Verifies: hello/welcome, ready -> roster -> start,
## streamed input, authoritative paint resolution over the wire (B is
## painted by A's shot), state broadcast, and disconnect cleanup.
##
## Run:  godot --headless res://tests/test_online.tscn

const PORT := 7898
const FINISH_FRAME := 440

class SimClient:
	extends RefCounted
	var peer := WebSocketPeer.new()
	var log: Array = []  # parsed message Dictionaries
	func start(url: String) -> void:
		peer.connect_to_url(url)
	func poll() -> void:
		# peer.poll() must run unconditionally — it drives the connection
		# state machine; gating it on OPEN would never connect.
		peer.poll()
		if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return
		while peer.get_available_packet_count() > 0:
			var msg := Protocol.unpack(peer.get_packet())
			if not msg.is_empty():
				log.append(msg)
	func send(msg: Dictionary) -> void:
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send(Protocol.pack(msg))
	func is_open() -> bool:
		return peer.get_ready_state() == WebSocketPeer.STATE_OPEN
	func last_of(type_name: String) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			if String(log[i].get("t", "")) == type_name:
				return log[i]
		return {}

var _server: Node3D
var _a := SimClient.new()
var _b := SimClient.new()
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _a_welcome := {}
var _b_welcome := {}
var _start_a := false
var _state_a := false
var _paint_by_a_in_b := {}
var _b_ws := -1
var _b_state_id := -1
var _bot_node: Node = null
var _bot_painted_seen := false

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("_selected_map_id", "discovery")
	# Short countdown for the test (production default is 10 s).
	_server.set("countdown_seconds", 1)
	add_child(_server)
	_a.start("ws://127.0.0.1:%d" % PORT)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	_a.poll()
	_b.poll()
	if not _start_a:
		_start_a = not _a.last_of(Protocol.START).is_empty()
	var state_a := _a.last_of(Protocol.STATE)
	if state_a.has("players") and (state_a.players as Array).size() >= 2:
		_state_a = true
	match _frame:
		20:
			_a.send({"t": Protocol.HELLO, "name": "Alice"})
		35:
			_a_welcome = _a.last_of(Protocol.WELCOME)
			_a.send({"t": Protocol.READY, "ready": true})
		40:
			_b.start("ws://127.0.0.1:%d" % PORT)
		55:
			_b.send({"t": Protocol.HELLO, "name": "Bob"})
		70:
			_b_welcome = _b.last_of(Protocol.WELCOME)
			# welcome.id is the ws id; the paint event carries the state
			# id — find B's state id in its own welcome roster.
			_b_ws = int(_b_welcome.get("id", -1))
			for row in _b_welcome.get("roster", []):
				if int(row.get("ws", -2)) == _b_ws:
					_b_state_id = int(row.get("id", -1))
			_b.send({"t": Protocol.READY, "ready": true})
		75:
			_check(not _start_a, "no match before the countdown expires")
		95:
			var cd := _a.last_of(Protocol.COUNTDOWN)
			_check(not cd.is_empty() and int(cd.get("seconds", 0)) >= 1,
				"countdown broadcast (%s)" % str(cd.get("seconds", "?")))
		210:
			_check(_start_a, "countdown expiry starts the match")
			_check(not _a_welcome.is_empty() and not _b_welcome.is_empty(),
				"both clients got a welcome")
			# Online matches have no bot fill (author); spawn one by hand
			# to pin the bot-paint broadcast.
			BotLoader.spawn_bots(_server, _server.rules, _server.config, 1,
				_server.get("_map_info").get("spawns", []))
			_server.call("register_bot_paints")
			for n in _server.get_tree().get_nodes_in_group("players"):
				if n is Bot:
					_bot_node = n
					break
		215:
			# Stream input: clear chord south of the central monolith.
			var pa := Vector3(-3.0, 0.2, 12.5)
			var pb := Vector3(3.0, 0.2, 12.5)
			_a.send({"t": Protocol.INPUT, "pos": [pa.x, pa.y, pa.z],
				"yaw": atan2(pa.x - pb.x, pa.z - pb.z)})
			_b.send({"t": Protocol.INPUT, "pos": [pb.x, pb.y, pb.z],
				"yaw": atan2(pb.x - pa.x, pb.z - pa.z)})
		230:
			var pf := Vector3(-3.0, 0.2, 12.5)
			var pt := Vector3(3.0, 0.2, 12.5)
			_a.send({"t": Protocol.INPUT, "pos": [pf.x, pf.y, pf.z],
				"yaw": atan2(pf.x - pt.x, pf.z - pt.z), "fire": true})
		255:
			# Find A's shot landing on B in B's log.
			for msg in _b.log:
				if String(msg.get("t", "")) == Protocol.PAINT \
						and int(msg.get("shooter", -2)) == int(_a_welcome.get("id", -2)):
					_paint_by_a_in_b = msg
					break
			_check(not _paint_by_a_in_b.is_empty(),
				"A's shot paints B (authoritative over the wire)")
			_check(_state_a, "state broadcast carries both players")
		278:
			# Drop the scratch bot: its colour would keep the two clients
			# from ever converging on one colour, so the match could never
			# end (and the ready-reset below could never fire).
			for n in _server.get_tree().get_nodes_in_group("players"):
				if n is Bot:
					_server.rules.remove_player(n.player_state)
					n.queue_free()
		282:
			# Match over: everyone un-ready again (each presses READY on
			# their own results screen to return).
			var end_roster := _a.last_of(Protocol.ROSTER)
			var ready_flags := {}
			for row in end_roster.get("players", []):
				ready_flags[int(row.get("ws", -2))] = bool(row.get("ready", false))
			_check(ready_flags.get(int(_a_welcome.get("id", -2)), true) == false
					and ready_flags.get(int(_b_welcome.get("id", -2)), true) == false,
				"match over resets every ready flag")
			var mo := _a.last_of(Protocol.MATCH_OVER)
			var final_ok := not (mo.get("standings", []) as Array).is_empty()
			var win_color := -1
			for row in mo.get("standings", []):
				if int(row.get("id", -2)) == int(mo.get("winner", -1)):
					win_color = int(row.get("color", -1))
			for row in mo.get("standings", []):
				if int(row.get("color", -2)) != win_color:
					final_ok = false
			_check(final_ok and win_color == 0,
				"MATCH_OVER standings carry final winner colour for everyone")
			# Results must not receive post-match STATE frames that restore
			# next round's starting colours and repaint bots on clients.
			var mo_idx := -1
			for i in _a.log.size():
				if String(_a.log[i].get("t", "")) == Protocol.MATCH_OVER:
					mo_idx = i
			var post_match_states := 0
			for i in range(mo_idx + 1, _a.log.size()):
				if String(_a.log[i].get("t", "")) == Protocol.STATE:
					post_match_states += 1
			_check(mo_idx >= 0 and post_match_states == 0,
				"state broadcasts stop during results (no reset-colour repaint)")
		268:
			# Bot hits resolve server-side: their paint must reach clients
			# (the old bug mutated bot state but never broadcast it).
			if _bot_node != null:
				var a_state = _server.get("_clients").get(
					int(_a_welcome.get("id", -2)), {}).get("state")
				var res: Dictionary = _server.rules.resolve_hit(
					a_state, _bot_node.player_state)
				_bot_node.on_painted(res)
		275:
			if _bot_node != null:
				for msg in _b.log:
					if String(msg.get("t", "")) == Protocol.PAINT \
							and int(msg.get("victim_id", -2)) \
							== _bot_node.player_state.id:
						_bot_painted_seen = true
			_check(_bot_painted_seen, "bot paints are broadcast to clients")
		285:
			_check(_paint_by_a_in_b.get("victim_id", -2) == _b_state_id,
				"paint event names the victim (%s vs %s)" % [
					str(_paint_by_a_in_b.get("victim_id", -2)), _b_state_id])
			# Match over (both players share one color) -> A presses READY
			# on the results screen: server unicasts them back to the lobby.
			_a.send({"t": Protocol.RETURN})
		295:
			_check(_start_count() == 1, "one match so far (%d)" % _start_count())
			_check(not _a.last_of(Protocol.LOBBY).is_empty(),
				"A's RETURN unicasts LOBBY to A")
			_check(_b.last_of(Protocol.LOBBY).is_empty(),
				"B stays on the results screen until they press READY")
			var back_roster := _a.last_of(Protocol.ROSTER)
			var b_color := -1
			var a_ready := true
			var b_ready := true
			for row in back_roster.get("players", []):
				if int(row.get("ws", -2)) == int(_b_welcome.get("id", -2)):
					b_color = int(row.get("color", -2))
					b_ready = bool(row.get("ready", false))
				if int(row.get("ws", -2)) == int(_a_welcome.get("id", -2)):
					a_ready = bool(row.get("ready", false))
			_check(b_color == 1,
				"match over restores starting colours (B=%d)" % b_color)
			_check(a_ready and not b_ready,
				"only the presser is ready after returning")
			_b.send({"t": Protocol.RETURN})
		305:
			_check(not _b.last_of(Protocol.LOBBY).is_empty(),
				"B's RETURN unicasts LOBBY to B")
			var full_roster := _a.last_of(Protocol.ROSTER)
			var both_ready: bool = not full_roster.get("players", []).is_empty()
			for row in full_roster.get("players", []):
				both_ready = both_ready and bool(row.get("ready", false))
			_check(both_ready, "all returned players are ready in the lobby")
			# Everyone ready -> automatic countdown (no Start button needed).
			var cd2 := _a.last_of(Protocol.COUNTDOWN)
			_check(not cd2.is_empty() and int(cd2.get("seconds", 0)) >= 1,
				"all ready automatically arms the next countdown")
			# Start requests cannot skip the auto countdown.
			_a.send({"t": Protocol.START_REQUEST})
			_b.send({"t": Protocol.START_REQUEST})
		310:
			_check(_start_count() == 1,
				"start requests do not skip the automatic countdown")
		375:
			_check(_start_count() == 2,
				"countdown expiry starts the next match (%d)" % _start_count())
		380:
			_b.peer.close()
		410:
			var roster := _a.last_of(Protocol.ROSTER)
			var still_there := false
			for row in roster.get("players", []):
				if int(row.get("ws", -2)) == int(_b_welcome.get("id", -2)):
					still_there = true
			_check(not still_there, "disconnect removes B from the roster")
		_:
			if _frame >= FINISH_FRAME:
				_finish()

func _start_count() -> int:
	var n := 0
	for msg in _a.log:
		if String(msg.get("t", "")) == Protocol.START:
			n += 1
	return n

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
		print("ONLINE: PASS (%d checks)" % _passed)
	else:
		printerr("ONLINE: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)