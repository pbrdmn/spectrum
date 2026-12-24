extends Node
## Client-hosted LAN integration: spawns a headless server child process,
## discovers it over UDP, hosts/joins with host token, edits host settings,
## switches maps between rounds, spectates mid-round and promotes at the
## next lobby, ends by timeout, and shuts down with SHUT_DOWN on HOST_STOP.

const TCP_PORT := 8231
const UDP_PORT := 8232
const LanDiscoveryClass := preload("res://scripts/net/lan_discovery.gd")

class SimClient:
	extends RefCounted
	var peer := WebSocketPeer.new()
	var log: Array = []
	func start(url: String) -> void:
		peer.connect_to_url(url)
	func poll() -> void:
		peer.poll()
		while peer.get_available_packet_count() > 0:
			var m := Protocol.unpack(peer.get_packet())
			if not m.is_empty():
				log.append(m)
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

var _pid := -1
var _host := SimClient.new()
var _guest := SimClient.new()
var _spec := SimClient.new()
var _all: Array = [_host, _guest, _spec]
var _disc: Node
var _passed := 0
var _failed := 0

func _ready() -> void:
	var args := PackedStringArray(["--headless"])
	if OS.has_feature("editor") or not OS.has_feature("template"):
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://").trim_suffix("/"))
	args.append_array(["--", "--port=%d" % TCP_PORT,
		"--discovery-port=%d" % UDP_PORT, "--server-name=HostTest",
		"--host-token=secret", "--round-seconds=4", "--map=discovery",
		"--countdown-seconds=1", "--parent-pid=%d" % OS.get_process_id()])
	_pid = OS.create_process(OS.get_executable_path(), args)
	if _pid <= 0:
		_check(false, "spawned headless server process")
		_finish()
		return
	_disc = LanDiscoveryClass.new()
	add_child(_disc)
	_disc.start(UDP_PORT)
	await _run()
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_finish()

func _pump() -> void:
	for c in _all:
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

func _wait_ms(ms: int) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < deadline:
		_pump()
		await get_tree().process_frame

func _connect(c: SimClient, who: String, token := "") -> bool:
	var url := "ws://127.0.0.1:%d" % TCP_PORT
	var deadline := Time.get_ticks_msec() + 4000
	var sent := false
	var retry_at := 0
	while Time.get_ticks_msec() < deadline:
		_pump()
		if not sent and c.is_open():
			c.send({"t": Protocol.HELLO, "name": who, "host_token": token})
			sent = true
		if sent and not c.last_of(Protocol.WELCOME).is_empty():
			return true
		if not sent and not c.is_open() and Time.get_ticks_msec() >= retry_at:
			retry_at = Time.get_ticks_msec() + 250
			c.peer = WebSocketPeer.new()
			c.start(url)
		await get_tree().process_frame
	return false

func _run() -> void:
	_check(await _connect(_host, "Host", "secret"), "host client connected")
	var hw := _host.last_of(Protocol.WELCOME)
	_check(bool(hw.get("host", false)), "host token grants host flag")
	await _wait_until(func() -> bool:
		return not _host.last_of(Protocol.LOBBY_STATE).is_empty())
	var ls := _host.last_of(Protocol.LOBBY_STATE)
	_check(String(ls.get("server_name", "")) == "HostTest"
			and int(ls.get("round_seconds", 0)) == 4,
		"lobby state carries server name and round timer")
	_check(await _connect(_guest, "Guest"), "guest client connected")
	var gw := _guest.last_of(Protocol.WELCOME)
	_check(not bool(gw.get("host", false)), "guest is not host")
	var host_row := false
	for row in gw.get("roster", []):
		if String(row.get("name", "")) == "Host":
			host_row = bool(row.get("host", false))
	_check(host_row, "roster marks the host")

	# LAN discovery
	_disc.scan()
	var found := {}
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		_pump()
		for s in _disc.servers():
			if String(s.get("name", "")) == "HostTest":
				found = s
		if not found.is_empty():
			break
		await get_tree().process_frame
	_check(not found.is_empty() and int(found.get("ws_port", 0)) == TCP_PORT,
		"UDP LAN discovery found the hosted server (%s)" % str(found.get("address", "none")))
	_check(String(found.get("map_id", "")) == "discovery",
		"discovery advertises current map")

	# Host settings + non-host rejection
	_host.send({"t": Protocol.HOST_SETTINGS, "map_id": "podbay",
		"mode": "color_war", "round_seconds": 6, "bot_count": 2})
	await _wait_until(func() -> bool: return String(_host.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "podbay" and String(_guest.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "podbay")
	_check(String(_guest.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "podbay",
		"host settings broadcast to lobby")
	_guest.send({"t": Protocol.HOST_SETTINGS, "map_id": "discovery",
		"mode": "color_war", "round_seconds": 2, "bot_count": 0})
	await _wait_ms(200)
	_check(String(_host.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "podbay",
		"non-host settings change ignored")

	# Both ready -> automatic countdown -> match starts; host's map is used.
	_host.send({"t": Protocol.READY, "ready": true})
	_guest.send({"t": Protocol.READY, "ready": true})
	var cd_ok := await _wait_until(func() -> bool:
		return int(_host.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0, 3.0)
	_check(cd_ok, "all ready automatically arms the countdown")
	var started := await _wait_until(func() -> bool:
		return not _host.last_of(Protocol.START).is_empty(), 5.0)
	_check(started and String(_host.last_of(Protocol.START).get("map_id", "")) == "podbay",
		"match starts on host-selected map (podbay)")
	await _wait_until(func() -> bool:
		var bots := 0
		for row in _host.last_of(Protocol.ROSTER).get("players", []):
			if bool(row.get("bot", false)):
				bots += 1
		return bots == 2)
	var bot_rows := 0
	for row in _host.last_of(Protocol.ROSTER).get("players", []):
		if bool(row.get("bot", false)):
			bot_rows += 1
	_check(bot_rows == 2, "host bot fill spawns bots in the online match (%d)" % bot_rows)
	await _wait_until(func() -> bool:
		return int(_host.last_of(Protocol.STATE).get("remaining", -1)) > 0)
	var st := _host.last_of(Protocol.STATE)
	_check(int(st.get("remaining", -1)) > 0 and int(st.get("remaining", -1)) <= 6,
		"state carries round timer remaining (%s)" % str(st.get("remaining", "?")))

	# Late joiner becomes a spectator.
	_check(await _connect(_spec, "Spec"), "mid-match client connected")
	var sw := _spec.last_of(Protocol.WELCOME)
	_check(bool(sw.get("spectator", false)) and bool(sw.get("in_match", false)),
		"mid-match joiner enters as spectator")

	# Timer expires -> match over.
	var over := await _wait_until(func() -> bool:
		return not _host.last_of(Protocol.MATCH_OVER).is_empty(), 8.0)
	_check(over, "timer expiry ends the round")
	_host.send({"t": Protocol.RETURN})
	_guest.send({"t": Protocol.RETURN})
	await _wait_until(func() -> bool:
		return not _spec.last_of(Protocol.LOBBY).is_empty(), 2.0)
	_check(not _spec.last_of(Protocol.LOBBY).is_empty(),
		"spectator is promoted and returned to lobby for next round")
	await _wait_until(func() -> bool:
		var rows: Array = _host.last_of(Protocol.ROSTER).get("players", [])
		var spec_active := false
		for row in rows:
			if String(row.get("name", "")) == "Spec" \
					and not bool(row.get("spectator", true)):
				spec_active = true
		return spec_active)
	var active_ok := false
	for row in _host.last_of(Protocol.ROSTER).get("players", []):
		if String(row.get("name", "")) == "Spec" \
				and not bool(row.get("spectator", true)):
			active_ok = true
	_check(active_ok, "promoted spectator is now an active player")

	# Lobby bot count changes are reconciled immediately in the roster.
	_host.send({"t": Protocol.HOST_SETTINGS, "map_id": "podbay",
		"mode": "color_war", "round_seconds": 4, "bot_count": 1})
	await _wait_until(func() -> bool: return int(_host.last_of(Protocol.LOBBY_STATE).get("bot_count", -1)) == 1 and _count_bots(_host.last_of(Protocol.ROSTER)) == 1)
	_check(_count_bots(_host.last_of(Protocol.ROSTER)) == 1,
		"lowering bot count updates roster immediately")
	_host.send({"t": Protocol.HOST_SETTINGS, "map_id": "podbay",
		"mode": "color_war", "round_seconds": 4, "bot_count": 3})
	await _wait_until(func() -> bool: return int(_host.last_of(Protocol.LOBBY_STATE).get("bot_count", -1)) == 3 and _count_bots(_host.last_of(Protocol.ROSTER)) == 3)
	_check(_count_bots(_host.last_of(Protocol.ROSTER)) == 3,
		"raising bot count adds bots to the lobby")
	_check(_count_bots(_guest.last_of(Protocol.ROSTER)) == 3,
		"bot roster change reaches other clients")

	# Host ends the hosted session: clients receive SHUT_DOWN.
	_host.send({"t": Protocol.HOST_STOP})
	var shut := await _wait_until(func() -> bool:
		return not _guest.last_of(Protocol.SHUT_DOWN).is_empty(), 2.0)
	_check(shut and "host" in String(_guest.last_of(Protocol.SHUT_DOWN).get("reason", "")).to_lower(),
		"guest receives SHUT_DOWN when host ends session")
	var exited := false
	var exit_deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < exit_deadline:
		if not OS.is_process_running(_pid):
			exited = true
			break
		await get_tree().process_frame
	_check(exited, "hosted server child process exits on HOST_STOP")

func _count_bots(roster_msg: Dictionary) -> int:
	var n := 0
	for row in roster_msg.get("players", []):
		if bool(row.get("bot", false)):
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
	if _failed == 0 and _passed > 0:
		print("HOST LAN: PASS (%d checks)" % _passed)
	else:
		printerr("HOST LAN: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
