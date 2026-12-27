extends Node
## Online Ascent Spire integration:
##  - server rolls only the four vertical powerups on the spire pads
##  - server rotation state round-trips to remote visual orientation
##  - Kamikaze blocks server firing and resolves proximity bumps server-side

const PORT := 7896

var _server: Node3D
var _game: Node3D
var _passed := 0
var _failed := 0
var _finished := false
var _dummy := WebSocketPeer.new()
var _dummy_hello := false
var _dummy_ready := false
var _dummy_ready_at := -1
var _frame := 0

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("countdown_seconds", 0)
	_server.set("_selected_map_id", "spire")
	add_child(_server)
	_server.set("_pickup_rng", RandomNumberGenerator.new())
	var rng: RandomNumberGenerator = _server.get("_pickup_rng")
	rng.seed = 20261225
	_dummy.connect_to_url("ws://127.0.0.1:%d" % PORT)
	GameFlow.online = false
	Net.local_name = "SpireClient"
	Net.connect_to_url("ws://127.0.0.1:%d" % PORT)
	await _run()
	_finish()

func _physics_process(_delta: float) -> void:
	_frame += 1
	_poll_dummy()

func _poll_dummy() -> void:
	_dummy.poll()
	if _dummy.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	while _dummy.get_available_packet_count() > 0:
		_dummy.get_packet()
	if not _dummy_hello:
		_dummy_hello = true
		_dummy.send(Protocol.pack({"t": Protocol.HELLO, "name": "Dummy"}))
	elif not _dummy_ready and _frame >= 12:
		_dummy_ready = true
		_dummy_ready_at = _frame
		_dummy.send(Protocol.pack({"t": Protocol.READY, "ready": true}))

func _wait_frames(n: int) -> void:
	for i in n:
		_poll_dummy()
		await get_tree().physics_frame

func _wait_until(pred: Callable, max_frames := 360) -> bool:
	for i in max_frames:
		if pred.call():
			return true
		_poll_dummy()
		await get_tree().physics_frame
	return bool(pred.call())

func _count_server_balls(owner_state: PlayerState) -> int:
	var count := 0
	for n in get_tree().get_nodes_in_group("paintballs"):
		if n is Paintball and (n as Paintball).authoritative_only \
				and (n as Paintball).owner_state == owner_state:
			count += 1
	return count

func _clear_server_balls() -> void:
	for n in get_tree().get_nodes_in_group("paintballs"):
		if n is Paintball and (n as Paintball).authoritative_only:
			n.queue_free()

func _run() -> void:
	var connected := await _wait_until(func() -> bool: return Net.is_open(), 360)
	_check(connected, "client connects to the spire server")
	Net.send_hello()
	await _wait_frames(5)
	Net.is_ready = true
	Net.send_ready()
	var two_ready := await _wait_until(func() -> bool:
		return _server.get("_clients").size() >= 2 and _server.call("_all_ready"), 360)
	_check(two_ready, "lobby has two ready players")
	var started := await _wait_until(func() -> bool:
		return not _server.get("_lobby"), 400)
	_check(started, "match starts on Ascent Spire")
	await _wait_frames(4)
	_check(String(_server.get("map_id")) == "spire",
		"server loaded the spire map")

	# Server pads use the vertical-only map pool.
	var server_pickups: Array = _server.get("_pickups")
	_check(server_pickups.size() == 6,
		"spire exposes all six powerup pads (%d)" % server_pickups.size())
	var server_pool_ok := server_pickups.size() == 6
	for p in server_pickups:
		if not (String(p.type) in PowerUpEffect.ALL_TYPES):
			server_pool_ok = false
	_check(server_pool_ok, "spire pads roll from the complete regular roster")

	GameFlow.online = true
	GameFlow.spectator = false
	GameFlow.map_id = "spire"
	_game = load("res://scenes/game.tscn").instantiate()
	add_child(_game)
	_game.player.collision_layer = 0
	for child in _server.get_children():
		if child is RemotePlayer:
			child.collision_layer = 0
	Net.disconnect("disconnected", _game._on_net_disconnected)
	var points: Array = _game.map_info.get("powerup_points", [])
	_check(String(_game.map_info.get("map_id", "")) == "spire",
		"client mirrors the spire map")
	var mirror_ok := await _wait_until(func() -> bool:
		return _game.get("_online_pickups").size() == points.size(), 240)
	_check(mirror_ok, "client mirrors all spire pads")
	var client_pool_ok := mirror_ok
	for i in _game.get("_online_pickups").keys():
		var pickup = _game.get("_online_pickups")[i]
		if not (pickup.powerup_type in PowerUpEffect.ALL_TYPES):
			client_pool_ok = false
	_check(client_pool_ok, "client mirror pickups use the regular roster")

	# Server rotation state reaches remote visual orientation.
	var dummy_id := -1
	for id in _server.get("_clients").keys():
		if int(id) != Net.my_ws_id \
				and not bool(_server.get("_clients")[id].get("spectator", false)):
			dummy_id = int(id)
	if dummy_id >= 0:
		var dc: Dictionary = _server.get("_clients")[dummy_id]
		var q := Quaternion(Vector3.RIGHT, PI * 0.5)
		dc.quat = q
		_server.call("_broadcast_state")
		await _wait_frames(10)
		var found_remote := false
		var remote_quat_ok := false
		for rid in _game.get("_remote_nodes").keys():
			var entry: Dictionary = _game.get("_remote_nodes")[rid]
			if int(rid) == int(dc.state.id):
				found_remote = true
				var proxy = entry.proxy
				if proxy != null:
					var got: Quaternion = proxy.global_transform.basis.get_rotation_quaternion()
					remote_quat_ok = absf(got.dot(q)) > 0.985
		_check(found_remote and remote_quat_ok,
			"server rotation is applied to the remote proxy orientation")
	else:
		_check(false, "second client exists for orientation check")

	# Kamikaze effect sync, firing block and server-authoritative bump.
	var c: Dictionary = _server.get("_clients").get(Net.my_ws_id, {})
	var my_state: PlayerState = c.get("state")
	_server.call("_apply_picked_powerup", {"client": c, "ws": Net.my_ws_id},
		PowerUpEffect.TYPE_KAMIKAZE)
	_server.call("_broadcast_powerups")
	var local_effect_ok := await _wait_until(func() -> bool:
		return _game.player.thrower.active_effect != null \
			and _game.player.thrower.active_effect.type == PowerUpEffect.TYPE_KAMIKAZE, 180)
	_check(local_effect_ok, "client mirrors the server's kamikaze effect")
	_check(not _game.player.thrower.try_fire(),
		"client-side kamikaze blocks cosmetic firing")
	_game.set_physics_process(false)
	# Server firing guard.
	c.cooldown = 0.0
	_clear_server_balls()
	_server.call("_fire_client", c, Net.my_ws_id)
	await _wait_frames(2)
	_check(_count_server_balls(my_state) == 0,
		"server ignores fire while the client is kamikaze")
	# Server bump resolution against the dummy client's proxy.
	if dummy_id >= 0:
		var dc: Dictionary = _server.get("_clients")[dummy_id]
		var cproxy := c.get("proxy") as RemotePlayer
		var dproxy := dc.get("proxy") as RemotePlayer
		var spot := Vector3(0.0, 0.2, 12.0)
		cproxy.global_position = spot
		dproxy.global_position = spot + Vector3(0.5, 0.0, 0.0)
		_server.call("_tick_melee")
		_check(dc.state.color_index == c.state.color_index,
			"server resolves a kamikaze bump and paints the target")
		_check(c.state.score > 0, "server awards the kamikaze paint score")
	# Server-known bot target is published in STATE, and the client turns the
	# remote bot's eye red while that target is live.
	var bots: Array = BotLoader.spawn_bots(_server, _server.rules,
		_server.config, 1, [Vector3(0, 0.2, 20)])
	_check(not bots.is_empty(), "server can spawn a bot for target-state checks")
	if not bots.is_empty():
		var bot: Bot = bots[0]
		bot.set_physics_process(false)
		var bot_state: PlayerState = bot.player_state
		bot._target_node = c.get("proxy")
		_server.call("_broadcast_state")
		await _wait_frames(3)
		var targets: Dictionary = _server.get("_bot_targets")
		_check(int(targets.get(bot_state.id, -1)) == my_state.id,
			"server records the bot's target player-state id")
		var bot_id := int(bot_state.id)
		var eye_seen := await _wait_until(func() -> bool:
			return _game.get("_remote_nodes").has(bot_id), 120)
		_check(eye_seen, "client mirrors the bot's state row")
		if eye_seen:
			var entry: Dictionary = _game.get("_remote_nodes")[bot_id]
			var model = entry.get("model")
			_check(model != null and model.is_eye_red(),
				"remote bot eye turns red while targeting a player")
			bot._target_node = null
			_server.call("_broadcast_state")
			await _wait_frames(3)
			_check(model != null and not model.is_eye_red(),
				"remote bot eye clears when its target is gone")
		bot.queue_free()
		_server.rules.remove_player(bot_state)
	Net.close()
	await _wait_frames(3)

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("ONLINE SPIRE: PASS (%d checks)" % _passed)
	else:
		printerr("ONLINE SPIRE: FAIL (%d passed, %d failed)" %
			[_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
