extends Node
## Results auto-ready + Random map (ADR-0020): a 30 s countdown on game over
## auto-readies every active player into the lobby, arms the next countdown,
## and a "random" map setting chooses a different concrete map each round.

const PORT := 7887

class SimClient:
	extends RefCounted
	var peer := WebSocketPeer.new()
	var log: Array = []
	func start(url: String) -> void:
		peer.connect_to_url(url)
	func poll() -> void:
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
	func last_of(t: String) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			if String(log[i].get("t", "")) == t:
				return log[i]
		return {}
	func count_of(t: String) -> int:
		var n := 0
		for m in log:
			if String(m.get("t", "")) == t:
				n += 1
		return n
	func countdown_where(results: bool) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			var m: Dictionary = log[i]
			if String(m.get("t", "")) == Protocol.COUNTDOWN \
					and bool(m.get("results", false)) == results:
				return m
		return {}

var _server: Node3D
var _a := SimClient.new()
var _b := SimClient.new()
var _clients: Array = [_a, _b]
var _passed := 0
var _failed := 0

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_check(String(_server.get("_selected_map_id")) == "random"
			and int(_server.get("bot_count")) == 0,
		"dedicated server defaults to Random map and 0 bots")
	_server.set("port", PORT)
	_server.set("_selected_map_id", "discovery")
	_server.set("countdown_seconds", 1)
	_server.set("bot_count", 0)
	add_child(_server)
	await _run()
	_finish()

func _pump() -> void:
	for c in _clients:
		(c as SimClient).poll()

func _wait_until(cond: Callable, timeout_s := 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		_pump()
		if cond.call():
			return true
		await get_tree().process_frame
	_pump()
	return cond.call()

func _connect(c: SimClient, who: String) -> bool:
	c.start("ws://127.0.0.1:%d" % PORT)
	if not await _wait_until(func() -> bool: return c.is_open(), 3.0):
		return false
	c.send({"t": Protocol.HELLO, "name": who})
	return await _wait_until(func() -> bool:
		return not c.last_of(Protocol.WELCOME).is_empty(), 3.0)

func _all_ready(roster_msg: Dictionary) -> bool:
	var rows: Array = roster_msg.get("players", [])
	if rows.size() < 2:
		return false
	for row in rows:
		if bool(row.get("spectator", false)) or bool(row.get("bot", false)):
			continue
		if not bool(row.get("ready", false)):
			return false
	return true

func _run() -> void:
	await get_tree().process_frame
	# MapRegistry Random choice helpers.
	var choices: Array = MapRegistry.choices()
	_check(choices.size() == MapRegistry.list().size() + 1
			and String(choices[0].get("id", "")) == "random"
			and String(choices[0].get("name", "")) == "Random",
		"MapRegistry choices include the Random option")
	_check(MapRegistry.is_choice("random")
			and MapRegistry.display_name("random") == "Random"
			and MapRegistry.is_choice("podbay") and not MapRegistry.is_choice("nope"),
		"Random map id is recognised as a selectable choice")
	_check(int(_server.get("results_auto_ready_seconds")) == 30,
		"results auto-ready window defaults to 30 s")

	_check(await _connect(_a, "Alice"), "host connected")
	_check(await _connect(_b, "Bob"), "guest connected")

	# Non-host votes to change the map to Random (2 players -> 1/2 YES passes).
	_b.send({"t": Protocol.VOTE_START, "kind": "map", "map_id": "random",
		"value": 0})
	_check(await _wait_until(func() -> bool:
		var vs := _b.last_of(Protocol.VOTE_STATE)
		return (String(vs.get("result", "")) == "passed"
			and String(vs.get("kind", "")) == "map"
			and String(vs.get("map_id", "")) == "random"), 3.0),
		"guests can vote to select the Random map")
	_check(await _wait_until(func() -> bool:
		return String(_a.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "random", 3.0),
		"passed Random map vote updates the lobby setting")
	_check(String(_server.get("_selected_map_id")) == "random",
		"server keeps the Random selection for future rounds")

	# Start the first match; random must resolve to a concrete valid map.
	_a.send({"t": Protocol.READY, "ready": true})
	_b.send({"t": Protocol.READY, "ready": true})
	_check(await _wait_until(func() -> bool:
		return not _a.last_of(Protocol.START).is_empty(), 5.0),
		"first match starts on the Random setting")
	var first_map := String(_a.last_of(Protocol.START).get("map_id", ""))
	_check(first_map in MapRegistry.ids() and first_map != "random",
		"Random resolves to a concrete map (%s)" % first_map)

	# Game over: 30 s auto-ready countdown broadcast + HUD data field.
	_server.call("_end_match", "test")
	_check(await _wait_until(func() -> bool:
		return not _a.last_of(Protocol.MATCH_OVER).is_empty(), 3.0),
		"match over broadcast")
	_check(int(_a.last_of(Protocol.MATCH_OVER).get("auto_ready_seconds", 0)) == 30,
		"MATCH_OVER carries the 30 s auto-ready countdown")
	_check(await _wait_until(func() -> bool:
		var cd := _a.countdown_where(true)
		return (not cd.is_empty() and int(cd.get("seconds", 0)) > 0
			and int(cd.get("seconds", 0)) <= 30), 3.0),
		"results countdown is broadcast to clients")

	# Expire the server deadline: everyone is auto-readied and returned to lobby.
	var lobby_before_a := _a.count_of(Protocol.LOBBY)
	var lobby_before_b := _b.count_of(Protocol.LOBBY)
	_server.set("_results_auto_ready_end_ms", Time.get_ticks_msec() - 1)
	_check(await _wait_until(func() -> bool:
		return (_a.count_of(Protocol.LOBBY) > lobby_before_a
			and _b.count_of(Protocol.LOBBY) > lobby_before_b), 3.0),
		"auto-ready returns every active player to the lobby")
	_check(bool(_server.get("_lobby")) and not bool(_server.get("_match_over_logged")),
		"server reopens the lobby after auto-ready")
	_check(_all_ready(_a.last_of(Protocol.ROSTER)),
		"auto-ready marks every active player ready")
	_check(await _wait_until(func() -> bool:
		var cd := _a.countdown_where(false)
		return not cd.is_empty() and int(cd.get("seconds", 0)) > 0, 3.0),
		"all-ready lobby automatically arms the next match countdown")

	# Next match starts on a different random map, setting still Random.
	_check(await _wait_until(func() -> bool:
		return _a.count_of(Protocol.START) >= 2, 5.0),
		"auto-ready chain starts the next match")
	var second_map := String(_a.last_of(Protocol.START).get("map_id", ""))
	_check(second_map in MapRegistry.ids() and second_map != "random"
			and second_map != first_map,
		"next random round loads a different concrete map (%s -> %s)" % [
			first_map, second_map])
	_check(String(_server.get("_selected_map_id")) == "random",
		"Random setting remains selected after a round")

	# Manual host LOBBY before the countdown expires cancels the auto-ready.
	_server.call("_end_match", "test")
	await _wait_until(func() -> bool:
		return _a.count_of(Protocol.MATCH_OVER) >= 2, 3.0)
	var lobby_a2 := _a.count_of(Protocol.LOBBY)
	_a.send({"t": Protocol.RETURN, "ready": false})
	_check(await _wait_until(func() -> bool:
		return _a.count_of(Protocol.LOBBY) > lobby_a2, 3.0),
		"host can still return to the lobby manually")
	_check(int(_server.get("_results_auto_ready_end_ms")) == 0,
		"manual return cancels the pending results auto-ready countdown")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("RESULTS AUTO READY: PASS (%d checks)" % _passed)
	else:
		printerr("RESULTS AUTO READY: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
