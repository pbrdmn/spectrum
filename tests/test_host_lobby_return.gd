extends Node
## Host LOBBY button flow: after a match the host can return to the lobby
## without becoming ready, change map/bots, then ready up to start.

const PORT := 7885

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
var _a := SimClient.new()
var _passed := 0
var _failed := 0

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("_selected_map_id", "discovery")
	_server.set("countdown_seconds", 1)
	_server.set("bot_count", 1)
	add_child(_server)
	await _run()
	_finish()

func _wait_until(cond: Callable, timeout_s := 3.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		_a.poll()
		if cond.call():
			return true
		await get_tree().process_frame
	_a.poll()
	return cond.call()

func _wait_ms(ms: int) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		_a.poll()
		await get_tree().process_frame

func _run() -> void:
	await get_tree().process_frame
	_a.start("ws://127.0.0.1:%d" % PORT)
	_check(await _wait_until(func() -> bool: return _a.is_open(), 3.0),
		"host client connected")
	_a.send({"t": Protocol.HELLO, "name": "Host"})
	_check(await _wait_until(func() -> bool: return not _a.last_of(Protocol.WELCOME).is_empty(), 3.0),
		"host welcomed")
	_a.send({"t": Protocol.READY, "ready": true})
	_check(await _wait_until(func() -> bool: return not _a.last_of(Protocol.START).is_empty(), 4.0),
		"host+bot match starts")
	await _wait_ms(80)
	_server.call("_end_match", "test")
	_check(await _wait_until(func() -> bool: return not _a.last_of(Protocol.MATCH_OVER).is_empty(), 2.0),
		"match over reached")
	# Host opens lobby without ready flag.
	_a.send({"t": Protocol.RETURN, "ready": false})
	_check(await _wait_until(func() -> bool: return not _a.last_of(Protocol.LOBBY).is_empty(), 2.0),
		"host RETURN(ready=false) returns to lobby")
	_a.poll()
	var host_ready := true
	for row in _a.last_of(Protocol.ROSTER).get("players", []):
		if String(row.get("name", "")) == "Host":
			host_ready = bool(row.get("ready", true))
	_check(not host_ready, "host remains unready in the lobby")
	var cd_before := _a.count_of(Protocol.COUNTDOWN)
	await _wait_ms(250)
	_check(_a.count_of(Protocol.COUNTDOWN) == cd_before,
		"host+bot lobby does not auto-countdown while host unready")
	# Host can still change lobby settings while unready.
	_a.send({"t": Protocol.HOST_SETTINGS, "map_id": "podbay",
		"mode": "color_war", "round_seconds": 120, "bot_count": 2})
	_check(await _wait_until(func() -> bool:
		return String(_a.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "podbay" \
			and int(_a.last_of(Protocol.LOBBY_STATE).get("bot_count", -1)) == 2, 2.0),
		"host changes map and bot count from results LOBBY")
	# Host readies up -> bots count as ready -> auto countdown -> next match.
	_a.send({"t": Protocol.READY, "ready": true})
	_check(await _wait_until(func() -> bool:
		return int(_a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0, 2.0),
		"host READY with bots arms next countdown")
	_check(await _wait_until(func() -> bool:
		return _a.count_of(Protocol.START) >= 2, 4.0),
		"next match starts on the new map/bots")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("HOST LOBBY RETURN: PASS (%d checks)" % _passed)
	else:
		printerr("HOST LOBBY RETURN: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
