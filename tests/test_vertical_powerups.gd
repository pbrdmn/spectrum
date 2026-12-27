extends Node
## Jump / vertical powerups after the regular roster update:
##  - Super Jump: 3x normal jump apex
##  - Rocket Jump: 2.25x apex + forward launch + rocket blast
##  - no extra air jump (Double Jump removed)
##  - Spire ramp traversal
##  - Kamikaze firing block, melee bump, paint trail, body coating
##  - all maps roll the complete regular powerup roster

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	GameFlow.settings_open = false
	GameFlow.online = false
	await _run()
	_finish()

func _wait_physics(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame

func _make_world() -> Node3D:
	var world := Node3D.new()
	add_child(world)
	_add_box(world, Vector3(100, 1, 100), Vector3(0, -0.5, 0))
	return world

func _add_box(parent: Node, size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = at
	parent.add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	return body

func _spawn_player(parent: Node, at: Vector3, label := "P") -> Player:
	var cfg := GameConfig.new()
	var rules := MatchRules.new(cfg)
	var state: PlayerState = rules.add_player(label)
	var p := Player.new()
	p.name = label
	p.config = cfg
	p.position = at
	parent.add_child(p)
	p.setup(state, rules, cfg)
	return p

func _run() -> void:
	await _test_super_and_rocket_jump()
	await _test_no_extra_air_jump()
	await _test_spire_ramp_physics()
	await _test_kamikaze()
	await _test_models_and_pools()

# ------------------------------------------------------------ jump tests ---

func _measure_jump(p: Player) -> Dictionary:
	await _wait_physics(8)
	var base_y := p.global_position.y
	var base_z := p.global_position.z
	var max_y := base_y
	var min_z := base_z
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	for i in 150:
		await get_tree().physics_frame
		max_y = maxf(max_y, p.global_position.y)
		min_z = minf(min_z, p.global_position.z)
		if i > 3 and p.is_on_floor():
			break
	return {"apex": max_y - base_y, "drift": absf(min_z - base_z)}

func _test_super_and_rocket_jump() -> void:
	var world := _make_world()
	# Normal jump baseline.
	var p := _spawn_player(world, Vector3(0, 0.1, 0), "Jumper")
	await _wait_physics(12)
	var normal := await _measure_jump(p)
	var normal_apex: float = float(normal.apex)
	_check(normal_apex > 1.0 and normal_apex < 1.6,
		"normal jump apex is about 1.3 m (%.2f)" % normal_apex)
	await _wait_physics(20)
	# Super Jump: 3x height, no horizontal launch.
	var super_player := _spawn_player(world, Vector3(0, 0.1, 8), "Super")
	p.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_SUPER_JUMP, p.config))
	var super_measure := await _measure_jump(p)
	var super_apex: float = float(super_measure.apex)
	_check(absf(super_apex / maxf(normal_apex, 0.01) - 3.0) < 0.35,
		"super jump reaches triple jump height (%.2f vs %.2f m)" %
		[super_apex, normal_apex * 3.0])
	_check(p._rocket_fx != null and p._rocket_fx.amount == 16,
		"super jump plays the larger ground-launch rocket blast")
	_check(float(super_measure.drift) < 0.7,
		"super jump stays a vertical leap (drift %.2f m)" % super_measure.drift)
	await _wait_physics(15)
	# Rocket Jump: 2.25x height + forward launch.
	super_player.apply_powerup(PowerUpEffect.create(
		PowerUpEffect.TYPE_ROCKET_JUMP, super_player.config))
	await _wait_physics(5)
	var rocket_measure := await _measure_jump(super_player)
	var rocket_apex: float = float(rocket_measure.apex)
	_check(absf(rocket_apex / maxf(normal_apex, 0.01) - 2.25) < 0.3,
		"rocket jump reaches 2.25x jump height (%.2f vs %.2f m)" %
		[rocket_apex, normal_apex * 2.25])
	_check(float(rocket_measure.drift) > 0.8,
		"rocket jump adds a forward launch (drift %.2f m)" % rocket_measure.drift)
	_check(super_player._rocket_fx != null
			and super_player._rocket_fx.amount == 10,
		"rocket jump plays the rocket-blast particles")
	world.queue_free()
	await get_tree().process_frame

func _test_no_extra_air_jump() -> void:
	var world := _make_world()
	var p := _spawn_player(world, Vector3(0, 0.1, 0), "NoDouble")
	await _wait_physics(12)
	var base_y := p.global_position.y
	var max_y := base_y
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	await _wait_physics(8)
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	for i in 120:
		await get_tree().physics_frame
		max_y = maxf(max_y, p.global_position.y)
		if i > 3 and p.is_on_floor():
			break
	_check(max_y - base_y < 1.7,
		"a second jump press in mid-air does nothing (no Double Jump)")
	world.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------ spire ramps ---

func _test_spire_ramp_physics() -> void:
	GameFlow.map_id = "spire"
	var host := Node3D.new()
	add_child(host)
	ArenaMap.build(host, "spire")
	var hops := [
		[Vector3(-15.0, 0.25, 8.5), 0.0, 3.15, "Dock -> Lower Gantry"],
		[Vector3(-5.0, 3.45, -16.0), -PI * 0.5, 6.35, "Lower -> Upper Gantry"],
		[Vector3(20.0, 6.65, -1.5), PI, 9.55, "Upper -> High Walk"],
		[Vector3(4.5, 9.85, 16.0), PI * 0.5, 12.75, "High Walk -> Crown"],
	]
	for hop in hops:
		var ctrl := PlayerController.new()
		ctrl.config = GameConfig.new()
		add_child(ctrl)
		ctrl.global_position = hop[0]
		ctrl.rotation.y = float(hop[1])
		await _wait_physics(8)
		Input.action_press("move_forward")
		await _wait_physics(125)
		Input.action_release("move_forward")
		await _wait_physics(4)
		_check(ctrl.global_position.y >= float(hop[2]),
			"spire ramp climbs %s (y %.2f)" % [String(hop[3]),
				ctrl.global_position.y])
		ctrl.queue_free()
		await _wait_physics(3)
	host.queue_free()
	await get_tree().process_frame

# -------------------------------------------------------------- kamikaze ---

func _test_kamikaze() -> void:
	GameFlow.map_id = "discovery"
	var game: Node3D = load("res://scenes/game.tscn").instantiate()
	game.spawn_bots = false
	game.spawn_powerups = false
	add_child(game)
	await _wait_physics(8)
	var p: Player = game.player
	var victim_state: PlayerState = game.rules.add_player("Target")
	var victim := Player.new()
	victim.name = "Target"
	victim.config = game.config
	victim.position = p.global_position + Vector3(0.7, 0.0, 0.0)
	game.add_child(victim)
	victim.setup(victim_state, game.rules, game.config)
	var before_color: int = victim.player_state.color_index
	p.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_KAMIKAZE, game.config))
	await _wait_physics(3)
	_check(not p.thrower.try_fire(), "kamikaze blocks firing")
	_check(get_tree().get_nodes_in_group("paintballs").is_empty(),
		"kamikaze produces no paintballs")
	_check(p.model._paint_body_root != null
			and p.model._paint_head_root != null
			and p.model._paint_body_root.visible
			and p.model._paint_head_root.visible,
		"kamikaze model gets full-body paint-coat visuals")
	await _wait_physics(3)
	_check(victim.player_state.color_index == p.player_state.color_index
			and victim.player_state.color_index != before_color,
		"bumping into another player paints them")
	Input.action_press("move_forward")
	await _wait_physics(45)
	Input.action_release("move_forward")
	var field = Splat.manager_for(game)
	_check(field != null and field.cluster_count() > 0,
		"kamikaze leaves a persistent paint trail")
	p.thrower.clear_effect()
	await _wait_physics(3)
	_check(p.thrower.try_fire(), "firing returns after kamikaze ends")
	_check(not p.model._paint_body_root.visible,
		"paint-coat visuals clear with the effect")
	game.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------- models and pools ---

func _test_models_and_pools() -> void:
	_check(PowerUpEffect.ALL_TYPES.size() == 7,
		"regular roster has seven powerups")
	_check(not ("double_jump" in PowerUpEffect.ALL_TYPES)
			and not ("magnetic" in PowerUpEffect.ALL_TYPES),
		"Double Jump and Magnetic are removed from the roster")
	_check("rocket_jump" in PowerUpEffect.ALL_TYPES
			and "kamikaze" in PowerUpEffect.ALL_TYPES,
		"Rocket Jump and Kamikaze are regular powerups")
	var host := Node3D.new()
	add_child(host)
	var made := {}
	for t in PowerUpEffect.ALL_TYPES:
		var pickup := PowerUpPickup.new()
		pickup.mirror_only = true
		pickup.powerup_type = t
		host.add_child(pickup)
		made[t] = pickup
		var model: Node3D = pickup._model
		_check(model.get_child_count() >= 1,
			"%s pickup has a model" % t)
	var rocket_model: Node3D = (made[PowerUpEffect.TYPE_ROCKET_JUMP] as PowerUpPickup)._model
	_check(rocket_model.get_child_count() >= 4,
		"rocket jump pickup has a multi-part rocket model (%d parts)" %
		rocket_model.get_child_count())
	# Every map rolls the full regular roster.
	var all_maps_ok := true
	for mid in MapRegistry.ids():
		var pool: Array = MapRegistry.powerup_pool(String(mid))
		if pool.size() != PowerUpEffect.ALL_TYPES.size():
			all_maps_ok = false
			continue
		for t in PowerUpEffect.ALL_TYPES:
			if not (t in pool):
				all_maps_ok = false
	_check(all_maps_ok, "all maps roll every regular powerup")
	var map := Node3D.new()
	add_child(map)
	var info := ArenaMap.build(map, "spire")
	_check((info.powerup_pool as Array).size() == PowerUpEffect.ALL_TYPES.size(),
		"spire map info exposes the complete regular pool")
	host.queue_free()
	map.queue_free()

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
	Input.action_release("jump")
	Input.action_release("move_forward")
	if _failed == 0 and _passed > 0:
		print("VERTICAL POWERUPS: PASS (%d checks)" % _passed)
	else:
		printerr("VERTICAL POWERUPS: FAIL (%d passed, %d failed)" %
			[_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
