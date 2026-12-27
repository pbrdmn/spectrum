extends Node
## Lobby voting (ADR-0019): server-authoritative suggestions from non-host
## players, 50% thresholds, vote changes, one-vote-at-a-time, timeout,
## late-join snapshots, host voting toggle, cancellation and target apply.

const PORT := 7889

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
var _b := SimClient.new()  # guest / initiator
var _c := SimClient.new()  # guest / voter
var _d := SimClient.new()  # late joiner
var _clients: Array = [_a, _b, _c]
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

func _connect(c: SimClient, who: String) -> bool:
	c.start("ws://127.0.0.1:%d" % PORT)
	if not await _wait_until(func() -> bool: return c.is_open(), 3.0):
		return false
	c.send({"t": Protocol.HELLO, "name": who})
	return await _wait_until(func() -> bool:
		return not c.last_of(Protocol.WELCOME).is_empty(), 3.0)

func _vote_state(c: SimClient) -> Dictionary:
	return c.last_of(Protocol.VOTE_STATE)

func _start_vote(c: SimClient, kind: String, map_id: String, value: int) -> void:
	c.send({"t": Protocol.VOTE_START, "kind": kind, "map_id": map_id,
		"value": value})

func _cast(c: SimClient, vote_id: int, yes: bool) -> void:
	c.send({"t": Protocol.VOTE_CAST, "vote_id": vote_id, "yes": yes})

func _bots_in_roster(c: SimClient) -> int:
	var n := 0
	for row in c.last_of(Protocol.ROSTER).get("players", []):
		if bool(row.get("bot", false)):
			n += 1
	return n

func _run() -> void:
	await get_tree().process_frame
	_check(int(_server.get("vote_seconds")) == 30,
		"default vote window is 30 s")
	_check(bool(_server.get("voting_enabled")),
		"voting is enabled by default")
	_check(await _connect(_a, "Alice"), "host connected")
	_check(await _connect(_b, "Bob"), "guest B connected")
	_check(await _connect(_c, "Cara"), "guest C connected")
	await _wait_until(func() -> bool:
		return _server.get("_clients").size() == 3)

	# Hosts cannot initiate suggestions; guests must pick a different, valid value.
	_start_vote(_a, "map", "podbay", 0)
	_start_vote(_b, "map", "discovery", 0)
	_start_vote(_b, "round", "", 9999)
	_start_vote(_b, "bots", "", 99)
	await _wait_ms(150)
	_check(not bool(_vote_state(_a).get("active", false)),
		"host and invalid suggestions do not create a vote")

	# One vote at a time: B opens map -> podbay, initiator counts as YES.
	_start_vote(_b, "map", "podbay", 0)
	_check(await _wait_until(func() -> bool:
		return bool(_vote_state(_a).get("active", false)), 2.0),
		"guest suggestion opens a vote broadcast to the lobby")
	var v1 := _vote_state(_a)
	var vid1 := int(v1.get("vote_id", 0))
	_check(String(v1.get("kind", "")) == "map"
			and String(v1.get("map_id", "")) == "podbay"
			and int(v1.get("yes", 0)) == 1 and int(v1.get("no", 0)) == 0
			and int(v1.get("eligible", 0)) == 3,
		"initiator is recorded as YES; bots are not eligible voters")
	_check(int(v1.get("remaining", 0)) >= 29
			and int(v1.get("remaining", 0)) <= 30,
		"active vote carries the 30 s countdown (%s)" %
			str(v1.get("remaining", "?")))
	_start_vote(_c, "map", "cargo", 0)
	await _wait_ms(150)
	_check(String(_vote_state(_a).get("kind", "")) == "map"
			and String(_vote_state(_a).get("map_id", "")) == "podbay"
			and int(_vote_state(_a).get("vote_id", 0)) == vid1
			and bool(_vote_state(_a).get("active", false)),
		"a second suggestion is rejected while a vote is active")
	# Host votes too: 2/3 YES -> immediate pass.
	_cast(_a, vid1, true)
	_check(await _wait_until(func() -> bool:
		return String(_vote_state(_a).get("result", "")) == "passed", 2.0),
		"reaching 50% YES resolves the vote immediately")
	var r1 := _vote_state(_a)
	_check(not bool(r1.get("active", true))
			and int(r1.get("yes", 0)) == 2 and int(r1.get("no", 0)) == 0
			and String(r1.get("kind", "")) == "map"
			and String(r1.get("map_id", "")) == "podbay",
		"passed result carries the target and final tally")
	_check(await _wait_until(func() -> bool:
		return String(_c.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "podbay", 2.0),
		"passed map vote applies and broadcasts the new map")

	# Players can change votes: initiator B can change YES -> NO and fail it.
	_start_vote(_b, "map", "cargo", 0)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("map_id", "")) == "cargo"), 2.0)
	var vid2 := int(_vote_state(_a).get("vote_id", 0))
	_cast(_c, vid2, false)
	await _wait_until(func() -> bool:
		return int(_vote_state(_a).get("no", 0)) == 1, 2.0)
	_check(int(_vote_state(_a).get("yes", 0)) == 1
			and int(_vote_state(_a).get("no", 0)) == 1,
		"NO ballot updates the tally without resolving at 1/3")
	_cast(_b, vid2, false)
	_check(await _wait_until(func() -> bool:
		return String(_vote_state(_a).get("result", "")) == "failed", 2.0),
		"initiator can change YES -> NO and 50% NO fails immediately")
	_check(String(_vote_state(_a).get("map_id", "")) == "cargo"
			and String(_vote_state(_a).get("result", "")) == "failed",
		"failed result names the target")
	await _wait_ms(100)
	_check(String(_server.get("_selected_map_id")) == "podbay",
		"failed vote leaves the map unchanged")

	# NO -> YES change can pass; round timer applies.
	_start_vote(_b, "round", "", 300)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("kind", "")) == "round"), 2.0)
	var vid3 := int(_vote_state(_a).get("vote_id", 0))
	_cast(_c, vid3, false)
	await _wait_until(func() -> bool:
		return int(_vote_state(_a).get("no", 0)) == 1, 2.0)
	_cast(_c, vid3, true)
	_check(await _wait_until(func() -> bool:
		return (String(_vote_state(_a).get("result", "")) == "passed"
			and String(_vote_state(_a).get("kind", "")) == "round"), 2.0),
		"changing NO -> YES can pass the vote")
	_check(await _wait_until(func() -> bool:
		return (int(_b.last_of(Protocol.LOBBY_STATE).get("round_seconds", 0)) == 300
			and int(_server.get("round_seconds")) == 300), 2.0),
		"passed round vote applies the new round timer")

	# Bots vote applies and reconciles the lobby roster.
	_start_vote(_b, "bots", "", 3)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("kind", "")) == "bots"), 2.0)
	var vid4 := int(_vote_state(_a).get("vote_id", 0))
	_cast(_c, vid4, true)
	_check(await _wait_until(func() -> bool:
		return (String(_vote_state(_a).get("result", "")) == "passed"
			and String(_vote_state(_a).get("kind", "")) == "bots"), 2.0),
		"bots vote passes at 50% YES")
	await _wait_until(func() -> bool:
		return (int(_b.last_of(Protocol.LOBBY_STATE).get("bot_count", -1)) == 3
			and _bots_in_roster(_b) == 3), 2.0)
	_check(int(_b.last_of(Protocol.LOBBY_STATE).get("bot_count", -1)) == 3
			and _bots_in_roster(_b) == 3,
		"passed bots vote updates lobby state and spawns bots")

	# Timeout with no threshold -> fail, setting unchanged.
	_start_vote(_b, "map", "habitat", 0)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("map_id", "")) == "habitat"), 2.0)
	var active_vote: Dictionary = _server.get("_vote")
	active_vote["end_ms"] = Time.get_ticks_msec() - 1
	_check(await _wait_until(func() -> bool:
		return (String(_vote_state(_a).get("result", "")) == "failed"
			and String(_vote_state(_a).get("map_id", "")) == "habitat"), 2.0),
		"vote fails at the deadline when 50% is not reached")
	_check(String(_server.get("_selected_map_id")) == "podbay",
		"timed-out map vote leaves the map unchanged")

	# Late joiner receives the active vote and raises the eligible count.
	_start_vote(_b, "map", "cargo", 0)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("map_id", "")) == "cargo"), 2.0)
	var vid5 := int(_vote_state(_a).get("vote_id", 0))
	_clients.append(_d)
	_check(await _connect(_d, "Dana"), "late joiner connected")
	_check(await _wait_until(func() -> bool:
		return (bool(_d.last_of(Protocol.VOTE_STATE).get("active", false))
			and int(_d.last_of(Protocol.VOTE_STATE).get("vote_id", 0)) == vid5), 2.0),
		"late joiner receives the active vote snapshot")
	await _wait_until(func() -> bool:
		return int(_vote_state(_a).get("eligible", 0)) == 4, 2.0)
	_check(int(_vote_state(_a).get("eligible", 0)) == 4,
		"late joiner raises the eligible-voter count")
	_cast(_a, vid5, true)
	_check(await _wait_until(func() -> bool:
		return (String(_vote_state(_a).get("result", "")) == "passed"
			and String(_vote_state(_a).get("map_id", "")) == "cargo"), 2.0),
		"2/4 YES (50%) passes after the late join")
	await _wait_until(func() -> bool:
		return String(_d.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "cargo", 2.0)

	# Host voting toggle off: rejects suggestions, then cancels active vote.
	var vote_count_before := _a.count_of(Protocol.VOTE_STATE)
	_a.send({"t": Protocol.HOST_SETTINGS, "map_id": "cargo", "mode": "color_war",
		"round_seconds": 300, "bot_count": 3, "voting_enabled": false})
	_check(await _wait_until(func() -> bool:
		return not bool(_b.last_of(Protocol.LOBBY_STATE).get("voting_enabled", true)), 2.0),
		"host can disable voting in the lobby")
	_start_vote(_b, "map", "habitat", 0)
	await _wait_ms(150)
	_check(not bool(_vote_state(_b).get("active", false))
			and _b.count_of(Protocol.VOTE_STATE) == vote_count_before,
		"disabled voting rejects new suggestions")
	_a.send({"t": Protocol.HOST_SETTINGS, "map_id": "cargo", "mode": "color_war",
		"round_seconds": 300, "bot_count": 3, "voting_enabled": true})
	await _wait_until(func() -> bool:
		return bool(_b.last_of(Protocol.LOBBY_STATE).get("voting_enabled", false)), 2.0)
	_start_vote(_b, "map", "habitat", 0)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("map_id", "")) == "habitat"), 2.0)
	_a.send({"t": Protocol.HOST_SETTINGS, "map_id": "cargo", "mode": "color_war",
		"round_seconds": 300, "bot_count": 3, "voting_enabled": false})
	_check(await _wait_until(func() -> bool:
		return String(_vote_state(_a).get("result", "")) == "cancelled", 2.0),
		"turning voting off cancels an active vote")
	_a.send({"t": Protocol.HOST_SETTINGS, "map_id": "cargo", "mode": "color_war",
		"round_seconds": 300, "bot_count": 3, "voting_enabled": true})
	await _wait_until(func() -> bool:
		return bool(_b.last_of(Protocol.LOBBY_STATE).get("voting_enabled", false)), 2.0)

	# Direct host setting change cancels an active vote.
	_start_vote(_b, "map", "decks", 0)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("map_id", "")) == "decks"), 2.0)
	_a.send({"t": Protocol.HOST_SETTINGS, "map_id": "discovery",
		"mode": "color_war", "round_seconds": 300, "bot_count": 3,
		"voting_enabled": true})
	_check(await _wait_until(func() -> bool:
		return (String(_vote_state(_a).get("result", "")) == "cancelled"
			and String(_a.last_of(Protocol.LOBBY_STATE).get("map_id", "")) == "discovery"), 2.0),
		"host direct setting change cancels the active vote")

	# Countdown start cancels an active vote.
	_start_vote(_b, "map", "habitat", 0)
	await _wait_until(func() -> bool:
		return (bool(_vote_state(_a).get("active", false))
			and String(_vote_state(_a).get("map_id", "")) == "habitat"), 2.0)
	_a.send({"t": Protocol.START_REQUEST})
	_check(await _wait_until(func() -> bool:
		return (String(_vote_state(_a).get("result", "")) == "cancelled"
			and int(_a.last_of(Protocol.COUNTDOWN).get("seconds", 0)) > 0), 2.0),
		"arming the countdown cancels the active vote")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("LOBBY VOTE: PASS (%d checks)" % _passed)
	else:
		printerr("LOBBY VOTE: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
