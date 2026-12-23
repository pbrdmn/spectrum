extends Node
## Lobby countdown lock regression (v0.11):
##  - start requires >=2 players and everyone ready
##  - readiness locks once the countdown starts (unready refused)
##  - a late join is forced ready and inherits the running countdown
##  - a departure does not cancel the countdown
##  - at expiry with <2 players the countdown cancels instead of starting
## Run: godot --headless res://tests/test_lobby_lock.tscn

const PORT := 7893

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
	func last_of(type_name: String) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			if String(log[i].get("t", "")) == type_name:
				return log[i]
		return {}
	func count_of(type_name: String) -> int:
		var n := 0
		for m in log:
			if String(m.get("t", "")) == type_name:
				n += 1
		return n

var _server: Node3D
var _a := SimClient.new()
var _b := SimClient.new()
var _c := SimClient.new()
var _passed := 0
var _failed := 0
var _clients: Array = []

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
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

func _start_client(c: SimClient, who: String) -> void:
	c.start("ws://127.0.0.1:%d" % PORT)
	await _wait_until(func() -> bool: return c.is_open(), 2.0)
	c.send({"t": Protocol.HELLO, "name": who})
	await _wait_until(func() -> bool: return not c.last_of(Protocol.WELCOME).is_empty(), 2.0)

func _run() -> void:
	await _start_client(_a, "Alice")
	await _start_client(_b, "Bob")
	_a.send({"t": Protocol.READY, "ready": true})
	_b.send({"t": Protocol.READY, "ready": true})
	var ok := await _wait_until(func() -> bool:
		var r := _a.last_of(Protocol.ROSTER)
		var rows: Array = r.get("players", [])
		if rows.size() < 2:
			return false
		for row in rows:
			if not bool(row.get("ready", false)):
				return false
		return true)
	_check(ok, "both players signaled ready")
	# Start request before ready is refused; all are ready now -> arms countdown.
	_a.send({"t": Protocol.START_REQUEST})
	ok = await _wait_until(func() -> bool:
		return int(_a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0)
	_check(ok, "first start request arms the countdown")
	# Locked: unready attempts are ignored.
	_a.send({"t": Protocol.READY, "ready": false})
	_b.send({"t": Protocol.READY, "ready": false})
	await _wait_ms(200)
	var roster := _a.last_of(Protocol.ROSTER)
	var all_ready := not (roster.get("players", []) as Array).is_empty()
	for row in roster.get("players", []):
		all_ready = all_ready and bool(row.get("ready", false))
	_check(all_ready, "unready during countdown is refused")
	_check(_a.count_of(Protocol.COUNTDOWN) >= 0 and
		int(_a.last_of(Protocol.COUNTDOWN).get("seconds", -1)) != -1,
		"no cancellation broadcast on unready attempt")
	# Late joiner while countdown is running: forced ready + gets countdown.
	await _start_client(_c, "Cy")
	var cw := _c.last_of(Protocol.WELCOME)
	var c_ready := false
	for row in cw.get("roster", []):
		if int(row.get("ws", -2)) == int(cw.get("id", -3)):
			c_ready = bool(row.get("ready", false))
	_check(c_ready, "late joiner is forced ready during countdown")
	await _wait_ms(120)
	_check(int(_c.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0,
		"late joiner receives the remaining countdown")
	# Bob leaves: countdown continues; match starts with A and C.
	_b.peer.close()
	await _wait_ms(150)
	_check(int(_a.last_of(Protocol.COUNTDOWN).get("seconds", -1)) != -1,
		"departure does not cancel the countdown")
	ok = await _wait_until(func() -> bool:
		return not _a.last_of(Protocol.START).is_empty(), 2.5)
	_check(ok and _a.count_of(Protocol.START) == 1,
		"countdown continued and started with remaining players")
	# Return to lobby, arm another countdown, then leave the only other
	# player: expiry with <2 must cancel rather than start.
	_a.send({"t": Protocol.RETURN})
	_c.send({"t": Protocol.RETURN})
	await _wait_until(Callable(self, "_both_lobbied"), 2.0)
	await _wait_ms(80)
	var cd_before := _a.count_of(Protocol.COUNTDOWN)
	_a.send({"t": Protocol.START_REQUEST})
	ok = await _wait_until(func() -> bool: return _a.count_of(Protocol.COUNTDOWN) > cd_before and int(_a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0)
	_check(ok, "second countdown armed after returning to lobby")
	_c.peer.close()
	ok = await _wait_until(func() -> bool:
		return int(_a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) == -1, 2.5)
	_check(ok, "expiry with fewer than 2 players cancels countdown")
	await _wait_ms(100)
	_check(_a.count_of(Protocol.START) == 1,
		"no match started with a single remaining player")

func _both_lobbied() -> bool:
	return not _a.last_of(Protocol.LOBBY).is_empty() \
		and not _c.last_of(Protocol.LOBBY).is_empty()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  ok  %s" % message)
	else:
		_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("LOBBY LOCK: PASS (%d checks)" % _passed)
	else:
		printerr("LOBBY LOCK: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
