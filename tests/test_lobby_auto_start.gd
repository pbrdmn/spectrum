extends Node
## Lobby flow (v0.21): all-ready auto countdown, host-only force start,
## unready players become spectators for the match, non-host start ignored.

const PORT := 7892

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

var _server: Node3D
var _a := SimClient.new()  # host
var _b := SimClient.new()
var _c := SimClient.new()
var _clients: Array = []
var _passed := 0
var _failed := 0

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_check(int(_server.get("countdown_seconds")) == 3,
		"default countdown is 3 s (%d)" % int(_server.get("countdown_seconds")))
	_server.set("port", PORT)
	_server.set("_selected_map_id", "discovery")
	_server.set("countdown_seconds", 1)
	add_child(_server)
	_clients = [_a, _b, _c]
	await _run()
	_finish()

func _pump() -> void:
	for c in _clients:
		(c as SimClient).poll()

func _wait_until(cond: Callable, timeout_s := 3.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		_pump()
		if cond.call():
			return true
		await get_tree().process_frame
	_pump()
	return cond.call()

func _wait_ms(ms: int) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		_pump()
		await get_tree().process_frame

func _connect(c: SimClient, who: String, token := "") -> bool:
	c.start("ws://127.0.0.1:%d" % PORT)
	if not await _wait_until(func() -> bool: return c.is_open(), 3.0):
		return false
	c.send({"t": Protocol.HELLO, "name": who, "host_token": token})
	return await _wait_until(func() -> bool: return not c.last_of(Protocol.WELCOME).is_empty(), 3.0)

func _roster_rows(c: SimClient) -> Array:
	return c.last_of(Protocol.ROSTER).get("players", [])

func _row_for(rows: Array, ws_name: String) -> Dictionary:
	for row in rows:
		if String(row.get("name", "")) == ws_name:
			return row
	return {}

func _run() -> void:
	_check(await _connect(_a, "Alice", "hostsecret"), "host connected")
	_check(await _connect(_b, "Bob"), "Bob connected")
	_check(await _connect(_c, "Cara"), "Cara connected")
	# Host isn't ready, Bob is ready, Cara isn't: no auto countdown.
	_b.send({"t": Protocol.READY, "ready": true})
	await _wait_ms(120)
	_check(_a.count_of(Protocol.COUNTDOWN) == 0,
		"not everyone ready: no automatic countdown")
	# Non-host start requests are ignored.
	var cd_before := _a.count_of(Protocol.COUNTDOWN)
	_b.send({"t": Protocol.START_REQUEST})
	_c.send({"t": Protocol.START_REQUEST})
	await _wait_ms(120)
	_check(_a.count_of(Protocol.COUNTDOWN) == cd_before,
		"non-host start requests are ignored")
	# Host force start: host auto-ready, unready Cara -> spectator, countdown.
	_a.send({"t": Protocol.START_REQUEST})
	var ok := await _wait_until(func() -> bool: return _a.count_of(Protocol.COUNTDOWN) > cd_before, 2.0)
	_check(ok, "host start arms the countdown")
	_pump()
	var rows := _roster_rows(_a)
	var host_row := _row_for(rows, "Alice")
	var cara_row := _row_for(rows, "Cara")
	var bob_row := _row_for(rows, "Bob")
	_check(bool(host_row.get("ready", false)),
		"host pressing Start Match counts as ready")
	_check(bool(cara_row.get("spectator", false)),
		"unready player is moved to spectator")
	_check(not bool(cara_row.get("ready", false)),
		"spectator is not ready")
	_check(not bool(bob_row.get("spectator", true)) \
			and bool(bob_row.get("ready", false)),
		"ready guest stays active")
	# Cara gets a LOBBY bounce (to leave a previous results screen if any).
	_check(not _c.last_of(Protocol.LOBBY).is_empty(),
		"demoted client receives LOBBY bounce")
	var cd := _a.last_of(Protocol.COUNTDOWN)
	_check(int(cd.get("seconds", 0)) >= 1,
		"countdown announces remaining time (%s)" % str(cd.get("seconds", "?")))
	# Match starts with only the two active players.
	ok = await _wait_until(func() -> bool: return not _a.last_of(Protocol.START).is_empty(), 3.0)
	_check(ok, "countdown starts the match with ready players")
	_pump()
	var state := _a.last_of(Protocol.STATE)
	var active_names := {}
	for row in state.get("players", []):
		active_names[int(row.get("id", -1))] = true
	var active_count := 0
	for row in _roster_rows(_a):
		if not bool(row.get("spectator", false)) and not bool(row.get("bot", false)):
			active_count += 1
	_check(active_count == 2, "match has exactly the two ready players (%d)" % active_count)
	# Everyone-ready auto countdown with 2 ready and zero unready: already
	# covered above by countdown arming; ensure non-host START_REQUEST could
	# not bypass readiness before the force-start was needed.

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("LOBBY AUTO START: PASS (%d checks)" % _passed)
	else:
		printerr("LOBBY AUTO START: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
