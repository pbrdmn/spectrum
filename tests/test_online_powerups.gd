extends Node
## Online powerup integration (ADR-0007/0014/0016): server-authoritative
## fixed-pad pickups, random types, 5 s respawn, effect mirroring, speed
## boost, cluster/rapid firing and shield flags over the real protocol.

const PORT := 7895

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
	_server.set("_selected_map_id", "discovery")
	_server.set("countdown_seconds", 0)
	add_child(_server)
	_server.set("_pickup_rng", RandomNumberGenerator.new())
	var rng: RandomNumberGenerator = _server.get("_pickup_rng")
	rng.seed = 20261224
	_dummy.connect_to_url("ws://127.0.0.1:%d" % PORT)
	GameFlow.online = false
	Net.local_name = "PowerClient"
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

func _run() -> void:
	var connected := await _wait_until(func() -> bool: return Net.is_open(), 360)
	_check(connected, "client connects to server")
	Net.send_hello()
	await _wait_frames(5)
	Net.is_ready = true
	Net.send_ready()
	var two_ready := await _wait_until(func() -> bool:
		return _server.get("_clients").size() >= 2 and _server.call("_all_ready"), 360)
	_check(two_ready, "two ready players in lobby")
	var started := await _wait_until(func() -> bool: return not _server.get("_lobby"), 400)
	_check(started, "all ready automatically starts the match")
	await _wait_frames(4)

	GameFlow.online = true
	GameFlow.spectator = false
	_game = load("res://scenes/game.tscn").instantiate()
	add_child(_game)
	# Shared-tree test artifact: keep the client body out of the server's
	# authoritative ball probes (production runs the server separately).
	_game.player.collision_layer = 0
	for child in _server.get_children():
		if child is RemotePlayer:
			child.collision_layer = 0
	Net.disconnect("disconnected", _game._on_net_disconnected)

	var points: Array = _game.map_info.get("powerup_points", [])
	_check(points.size() >= 3, "map exposes fixed powerup pads (%d)" % points.size())
	var mirror_ok := await _wait_until(func() -> bool:
		return _game.get("_online_pickups").size() == points.size(), 240)
	_check(mirror_ok, "client mirrors all fixed-pad pickups (%d)" %
		_game.get("_online_pickups").size())
	var server_pickups: Array = _server.get("_pickups")
	_check(server_pickups.size() == points.size(),
		"server uses the same fixed map pads")
	var all_active := true
	for p in server_pickups:
		if not bool(p.active) or not (String(p.type) in PowerUpEffect.ALL_TYPES):
			all_active = false
	_check(all_active, "all pads spawn a valid random powerup at match start")
	var distinct := {}
	for p in server_pickups:
		distinct[String(p.type)] = true
	_check(distinct.size() >= 2, "initial pickup types are randomised (%d kinds)" %
		distinct.size())

	# Deterministic pad 0 type for collection: speed boost.
	server_pickups[0].type = PowerUpEffect.TYPE_SPEED
	var pad_pos: Vector3 = points[0]
	_game.player.global_position = pad_pos + Vector3(0, 0.05, 0)
	var collected := await _wait_until(func() -> bool:
		return not bool(_server.get("_pickups")[0].active) \
			and _game.player.thrower.active_effect != null, 240)
	_check(collected, "touching a fixed pad collects it and applies the effect")
	var c: Dictionary = _server.get("_clients").get(Net.my_ws_id, {})
	var server_eff: PowerUpEffect = c.get("effect")
	_check(server_eff != null and server_eff.type == PowerUpEffect.TYPE_SPEED
			and absf(server_eff.duration_remaining - 10.0) < 1.0,
		"server grants a uniform 10 s speed effect")
	var client_eff: PowerUpEffect = _game.player.thrower.active_effect
	_check(client_eff != null and client_eff.type == PowerUpEffect.TYPE_SPEED,
		"client mirrors the collected effect")
	_check(absf(_game.player._move_speed_multiplier() - 1.35) < 0.001,
		"online speed boost changes local movement speed")
	await _wait_frames(2)
	_check(not _game.get("_online_pickups").has(0),
		"collected pickup disappears from the client mirror")
	var respawn_timer: float = float(_server.get("_pickups")[0].respawn_timer)
	_check(absf(respawn_timer - 5.0) < 1.0,
		"server starts a 5 s respawn timer (%.1fs)" % respawn_timer)
	_check(absf(_server.get("_clients")[Net.my_ws_id].get("proxy").global_position.distance_to(
			pad_pos + Vector3(0, 0.05, 0))) < 0.8,
		"server proxy follows streamed position for pickup detection")

	# Speed effect expires on server and clears the client mirror.
	server_eff.duration_remaining = 0.05
	var expired := await _wait_until(func() -> bool:
		return c.get("effect") == null and _game.player.thrower.active_effect == null, 180)
	_check(expired, "server expiry clears the client effect mirror")

	# Respawn after timer: pad returns with a valid random type.
	_server.get("_pickups")[0].respawn_timer = 0.05
	var respawned := await _wait_until(func() -> bool:
		return bool(_server.get("_pickups")[0].active), 180)
	_check(respawned, "pad respawns after its timer")
	_check(String(_server.get("_pickups")[0].type) in PowerUpEffect.ALL_TYPES,
		"respawned pickup type is valid")
	var mirror_back := await _wait_until(func() -> bool:
		return _game.get("_online_pickups").has(0), 180)
	_check(mirror_back, "client mirror restores the respawned pickup")
	if mirror_back:
		var node = _game.get("_online_pickups")[0]
		_check(node.powerup_type == String(_server.get("_pickups")[0].type),
			"client mirror matches the server respawn type")

	# Server authoritative cluster fire: one input fire -> 3 balls.
	_game.player.global_position = Vector3(0.0, 0.2, 12.5)
	_game.player.velocity = Vector3.ZERO
	await _wait_frames(3)
	_server.call("_apply_picked_powerup", {"client": c, "ws": Net.my_ws_id},
		PowerUpEffect.TYPE_CLUSTER)
	_server.call("_broadcast_powerups")
	await _wait_until(func() -> bool:
		return _game.player.thrower.active_effect != null \
			and _game.player.thrower.active_effect.type == PowerUpEffect.TYPE_CLUSTER, 180)
	c.cooldown = 0.0
	_clear_server_balls()
	Net.send_input(_game.player.global_position, PI, 0.0, true, Vector3.ZERO)
	await _wait_frames(3)
	var cluster_balls := _count_server_balls(c.state)
	_check(cluster_balls == 3, "authoritative cluster fire spawns 3 balls (%d)" % cluster_balls)
	_clear_server_balls()

	# Rapid fire: fixed 20-shot burst, 0.5 s cooldown.
	_server.call("_apply_picked_powerup", {"client": c, "ws": Net.my_ws_id},
		PowerUpEffect.TYPE_RAPID)
	_server.call("_broadcast_powerups")
	await _wait_until(func() -> bool:
		return c.get("effect") != null and c.effect.type == PowerUpEffect.TYPE_RAPID, 180)
	c.cooldown = 0.0
	Net.send_input(_game.player.global_position, PI, 0.0, true, Vector3.ZERO)
	await _wait_frames(3)
	var rapid_ok: bool = c.get("effect") != null \
		and c.effect.shots_remaining == 19 and absf(float(c.cooldown) - 0.5) < 0.2
	_check(rapid_ok, "authoritative rapid fire decrements 20-ball count at 0.5 s cooldown")
	_check(_count_server_balls(c.state) == 1, "rapid fire spawns one ball per shot")

	# Shield flag on the server-side proxy for another player.
	var dummy_id := -1
	for id in _server.get("_clients").keys():
		var cc: Dictionary = _server.get("_clients")[id]
		if not bool(cc.get("spectator", false)) and int(id) != Net.my_ws_id:
			dummy_id = int(id)
			break
	_check(dummy_id >= 0, "second client connection is present")
	if dummy_id >= 0:
		var dc: Dictionary = _server.get("_clients")[dummy_id]
		_server.call("_apply_picked_powerup", {"client": dc, "ws": dummy_id},
			PowerUpEffect.TYPE_SHIELD)
		var dproxy: RemotePlayer = dc.get("proxy")
		_check(dproxy != null and dproxy.is_shielded(),
			"server proxy reports shielded for authoritative ricochets")
		if dproxy != null:
			# Authoritative ball aimed at the shielded proxy ricochets and
			# does not paint them.
			dproxy.collision_layer = 2  # shared-tree test: re-enable probe layer
			dproxy.global_position = Vector3(3.0, 0.2, 12.5)
			var before_color: int = dc.state.color_index
			var shield_ball := Paintball.new()
			shield_ball.authoritative_only = true
			_server.add_child(shield_ball)
			shield_ball.global_position = Vector3(5.0, 0.9, 12.5)
			shield_ball.owner_state = c.state
			shield_ball.ignore_state = c.state
			shield_ball.rules = _server.rules
			shield_ball.launch(Vector3(-1, 0, 0), 22.0, 0.0)
			await _wait_frames(12)
			var bounced := is_instance_valid(shield_ball) \
				and not shield_ball.is_queued_for_deletion() \
				and shield_ball.linear_velocity.x > 0.0
			_check(bounced and dc.state.color_index == before_color,
				"authoritative shot ricochets off a shielded server proxy")

	# Cleanup / match end clears pickups and effects.
	_server.call("_clear_all_powerup_state")
	_server.call("_broadcast_powerups")
	await _wait_frames(3)
	_check(_game.get("_online_pickups").is_empty() \
			and _game.player.thrower.active_effect == null,
		"clearing server powerups clears client mirrors and effects")
	Net.close()
	await _wait_frames(3)

func _clear_server_balls() -> void:
	for n in get_tree().get_nodes_in_group("paintballs"):
		if n is Paintball and (n as Paintball).authoritative_only:
			n.queue_free()

func _count_server_balls(owner_state) -> int:
	var n := 0
	for node in get_tree().get_nodes_in_group("paintballs"):
		if node is Paintball and (node as Paintball).authoritative_only \
				and (node as Paintball).owner_state == owner_state \
				and not node.is_queued_for_deletion():
			n += 1
	return n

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
		print("ONLINE POWERUPS: PASS (%d checks)" % _passed)
	else:
		printerr("ONLINE POWERUPS: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
