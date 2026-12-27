extends Node
## Host+bot start flow:
##  - 1 ready host + 1 bot auto-arms countdown and starts a match;
##  - host force-start works with a bot even when another human isn't ready
##    (the unready human becomes a spectator).

const PORT_AUTO := 7886
const PORT_FORCE := 7887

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

var _passed := 0
var _failed := 0
var _active_clients: Array = []

func _ready() -> void:
	await _phase_auto()
	await _phase_force()
	_finish()

func _pump() -> void:
	for c in _active_clients:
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

func _connect(c: SimClient, port: int, who: String) -> bool:
	c.start("ws://127.0.0.1:%d" % port)
	if not await _wait_until(func() -> bool: return c.is_open(), 3.0):
		return false
	c.send({"t": Protocol.HELLO, "name": who})
	return await _wait_until(func() -> bool: return not c.last_of(Protocol.WELCOME).is_empty(), 3.0)

func _make_server(port: int) -> Node3D:
	var srv: Node3D = load("res://scenes/server.tscn").instantiate()
	srv.set("port", port)
	srv.set("_selected_map_id", "discovery")
	srv.set("countdown_seconds", 1)
	srv.set("bot_count", 1)
	add_child(srv)
	return srv

func _phase_auto() -> void:
	var srv := _make_server(PORT_AUTO)
	await get_tree().process_frame
	var a := SimClient.new()
	_active_clients = [a]
	_check(await _connect(a, PORT_AUTO, "Alice"), "auto phase: host connected with a bot in lobby")
	a.send({"t": Protocol.READY, "ready": true})
	var cd := await _wait_until(func() -> bool: return int(a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0, 3.0)
	_check(cd, "host ready + bot automatically arms the countdown")
	var started := await _wait_until(func() -> bool: return not a.last_of(Protocol.START).is_empty(), 4.0)
	_check(started, "host + bot countdown starts the match")
	await _wait_ms(120)
	var state := a.last_of(Protocol.STATE)
	_check(state.has("players") and (state.players as Array).size() >= 2,
		"match state includes the host and bot (%d)" % (state.players as Array).size())
	var bot_rows := 0
	for row in a.last_of(Protocol.ROSTER).get("players", []):
		if bool(row.get("bot", false)):
			bot_rows += 1
	_check(bot_rows == 1, "bot is in the match roster")
	a.peer.close()
	srv.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	GameFlow.server_booted = false

func _phase_force() -> void:
	var srv := _make_server(PORT_FORCE)
	await get_tree().process_frame
	var a := SimClient.new()
	var b := SimClient.new()
	_active_clients = [a, b]
	_check(await _connect(a, PORT_FORCE, "Host"), "force phase: host connected")
	_check(await _connect(b, PORT_FORCE, "Guest"), "force phase: guest connected")
	a.send({"t": Protocol.READY, "ready": true})
	await _wait_ms(200)
	_check(a.count_of(Protocol.COUNTDOWN) == 0,
		"guest not ready blocks the automatic countdown")
	a.send({"t": Protocol.START_REQUEST})
	var cd := await _wait_until(func() -> bool: return int(a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0, 2.0)
	_check(cd, "host force-start with a bot arms the countdown")
	_pump()
	var guest_row := {}
	for row in a.last_of(Protocol.ROSTER).get("players", []):
		if String(row.get("name", "")) == "Guest":
			guest_row = row
	_check(bool(guest_row.get("spectator", false)),
		"unready guest becomes a spectator")
	var started := await _wait_until(func() -> bool: return not a.last_of(Protocol.START).is_empty(), 4.0)
	_check(started, "host force-start with a bot starts the match")
	await _wait_ms(100)
	var active_humans := 0
	var bot_rows := 0
	for row in a.last_of(Protocol.ROSTER).get("players", []):
		if bool(row.get("bot", false)):
			bot_rows += 1
		elif not bool(row.get("spectator", false)):
			active_humans += 1
	_check(active_humans == 1 and bot_rows == 1,
		"match runs with ready host + bot (%d human, %d bot)" % [active_humans, bot_rows])
	var state := a.last_of(Protocol.STATE)
	_check(state.has("players") and (state.players as Array).size() >= 2,
		"state contains host and bot (%d)" % (state.players as Array).size())
	a.peer.close()
	b.peer.close()
	srv.queue_free()
	await get_tree().process_frame

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("HOST BOT START: PASS (%d checks)" % _passed)
	else:
		printerr("HOST BOT START: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
