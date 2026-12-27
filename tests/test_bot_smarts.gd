extends Node
## Smarter Ascent Spire bots:
##  - layer-aware nav node selection and a real ramp climb to the crown deck
##  - 170-degree forward FOV
##  - visible targets are ranked by highest score; humans win score ties
##  - server-side RemotePlayer proxies are valid bot targets
##  - clear-LOS attacks are returned; blocked attackers make the bot flee
##  - active search (movement + 360 scan) when no target is visible
##  - orbiting hold at follow range instead of standing still

class TargetNode:
	extends Node3D
	var player_state: PlayerState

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

func _make_bot(parent: Node, at: Vector3, name: String, rules: MatchRules,
		cfg: GameConfig, bot_label := "Bot") -> Bot:
	var state: PlayerState = rules.add_player(bot_label, true)
	var bot := Bot.new()
	bot.name = name
	bot.config = cfg
	bot.position = at
	parent.add_child(bot)
	bot.setup(state, rules, cfg)
	bot.set_physics_process(false)
	return bot

func _make_target(parent: Node, at: Vector3, label: String, is_bot: bool,
		color: int, use_group := true) -> TargetNode:
	var node := TargetNode.new()
	node.name = label
	node.player_state = PlayerState.new(77, label, is_bot)
	node.player_state.color_index = color
	node.position = at
	parent.add_child(node)
	if use_group:
		node.add_to_group("player_targets")
	return node

func _make_box(parent: Node, size: Vector3, at: Vector3) -> StaticBody3D:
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

func _run() -> void:
	await _test_spire_nav_nodes()
	await _test_spire_actual_climb()
	await _test_human_preference_and_remote_target()
	await _test_attack_back_and_flee()
	await _test_separation()
	await _test_search_and_hold()

func _test_spire_nav_nodes() -> void:
	var host := Node3D.new()
	add_child(host)
	var info := ArenaMap.build(host, "spire")
	var probe := Bot.new()
	probe.set_nav_graph(info.nav_nodes, info.nav_edges)
	var ok := true
	for spawn in info.spawns:
		var s: Vector3 = spawn
		if s.y > 0.7:
			continue
		var idx := probe._nearest_nav_node(s)
		if idx < 0 or absf((info.nav_nodes[idx] as Vector3).y - 0.2) > 0.3:
			ok = false
			printerr("  FAIL spire ground spawn %s -> wrong nav node %s" %
				[str(s), str(info.nav_nodes[idx]) if idx >= 0 else "none"])
	probe.free()
	_check(ok, "spire ground spawns resolve to ground-level nav nodes")
	host.queue_free()
	await get_tree().process_frame

func _test_spire_actual_climb() -> void:
	var host := Node3D.new()
	add_child(host)
	var info := ArenaMap.build(host, "spire")
	var cfg := GameConfig.new()
	var rules := MatchRules.new(cfg)
	var bot := _make_bot(host, Vector3(0, 0.2, -22), "Climber", rules, cfg)
	bot.set_nav_graph(info.nav_nodes, info.nav_edges)
	var target := _make_target(host, Vector3(-15, 13.0, 16.0), "TopTarget",
		false, 1, false)
	# Pin the target so this test measures ramp traversal, not acquisition.
	bot._target_node = target
	bot._retarget_timer = 9999.0
	bot._reacquire_timer = 9999.0
	bot.set_physics_process(true)
	var max_y := bot.global_position.y
	var reached := false
	for i in 1800:
		await get_tree().physics_frame
		max_y = maxf(max_y, bot.global_position.y)
		if max_y > 12.6:
			reached = true
			break
	_check(reached, "ground bot climbs Spire ramps to the crown deck (max y %.2f)" % max_y)
	bot.queue_free()
	target.queue_free()
	host.queue_free()
	await get_tree().process_frame

func _test_human_preference_and_remote_target() -> void:
	var host := Node3D.new()
	add_child(host)
	var cfg := GameConfig.new()
	var rules := MatchRules.new(cfg)
	var bot := _make_bot(host, Vector3.ZERO, "Chooser", rules, cfg)
	_check(absf(cfg.bot_field_of_view_degrees - 170.0) < 0.01,
		"bot forward field of view is 170 degrees")
	var at_84 := Basis(Vector3.UP, deg_to_rad(84.0)) * Vector3(0, 0, -1)
	var at_86 := Basis(Vector3.UP, deg_to_rad(86.0)) * Vector3(0, 0, -1)
	_check(bot._in_fov(at_84) and not bot._in_fov(at_86),
		"forward vision cone accepts 84 degrees and rejects 86 degrees")
	var human := _make_target(host, Vector3(0, 0, -10), "Human", false, 1)
	var other_bot := _make_target(host, Vector3(0, 0, -9), "OtherBot", true, 2)
	bot._try_acquire_target()
	_check(bot.get_target_node() == human,
		"human target wins the score tie over a slightly closer bot target")
	# Highest score wins, regardless of distance or bot/human status.
	other_bot.player_state.score = 25
	human.player_state.score = 0
	bot._target_node = null
	bot._try_acquire_target()
	_check(bot.get_target_node() == other_bot,
		"higher-score bot target beats a lower-score human target")
	human.player_state.score = 40
	bot._target_node = null
	bot._try_acquire_target()
	_check(bot.get_target_node() == human,
		"highest-score visible target is chosen (human 40 vs bot 25)")
	# A RemotePlayer (server proxy for a human) must also be targetable.
	var remote_state := PlayerState.new(88, "RemoteHuman", false)
	remote_state.color_index = 3
	var remote := RemotePlayer.new()
	remote.name = "RemoteHuman"
	remote.position = Vector3(0, 0, -8)
	host.add_child(remote)
	remote.player_state = remote_state
	human.remove_from_group("player_targets")
	other_bot.remove_from_group("player_targets")
	bot._retarget_timer = 0.0
	bot._target_node = null
	bot._try_acquire_target()
	_check(bot.get_target_node() == remote,
		"server-side RemotePlayer proxy is a valid bot target")
	_check(bot.get_target_id() == 88, "bot target exposes the target player-state id")
	host.queue_free()
	await get_tree().process_frame

func _test_attack_back_and_flee() -> void:
	# Visible attacker: the target bot turns and targets the attacker.
	var host := Node3D.new()
	add_child(host)
	var cfg := GameConfig.new()
	var rules := MatchRules.new(cfg)
	var target := _make_bot(host, Vector3.ZERO, "TargetBot", rules, cfg)
	var attacker := _make_bot(host, Vector3(0, 0, -5), "AttackerBot", rules, cfg)
	attacker._target_node = target
	target._target_node = null
	target._flee_timer = 0.0
	target._ai_think(0.016)
	_check(target.get_target_node() == attacker,
		"bot attacks back when its bot attacker is visible")
	# Blocked line of sight: the targeted bot flees instead.
	var blocker := _make_box(host, Vector3(8, 6, 0.5), Vector3(0, 2, -2.5))
	await get_tree().physics_frame
	attacker._target_node = target
	target._target_node = null
	target._flee_timer = 0.0
	target._ai_think(0.016)
	_check(target._flee_timer > 0.0 and target.get_target_node() == null,
		"bot flees when it is targeted by an unseen bot")
	_check(target._flee_goal != Vector3.ZERO,
		"fleeing bot picks an escape destination")
	blocker.queue_free()
	host.queue_free()
	await get_tree().process_frame

func _test_separation() -> void:
	var host := Node3D.new()
	add_child(host)
	var cfg := GameConfig.new()
	var rules := MatchRules.new(cfg)
	var a := _make_bot(host, Vector3.ZERO, "SpacerA", rules, cfg)
	var b := _make_bot(host, Vector3(1.0, 0, 0), "SpacerB", rules, cfg)
	a._ai_wish_direction = Vector3.ZERO
	a._apply_separation()
	_check(a._ai_wish_direction.x < -0.05,
		"nearby bots steer apart (%s)" % str(a._ai_wish_direction))
	b.queue_free()
	a.queue_free()
	host.queue_free()
	await get_tree().process_frame

func _test_search_and_hold() -> void:
	var host := Node3D.new()
	add_child(host)
	_make_box(host, Vector3(60, 1, 60), Vector3(0, -0.5, 0))
	await get_tree().physics_frame
	var cfg := GameConfig.new()
	var rules := MatchRules.new(cfg)
	# No enemies: the bot must move and rotate its facing to search.
	var searcher := _make_bot(host, Vector3(0, 0.2, 0), "Searcher", rules, cfg)
	var start_pos := searcher.global_position
	var start_yaw := searcher.rotation.y
	searcher.set_physics_process(true)
	await _wait_physics(120)
	searcher.set_physics_process(false)
	_check(searcher.global_position.distance_to(start_pos) > 0.2,
		"bot actively moves while searching with no visible target")
	_check(absf(wrapf(searcher.rotation.y - start_yaw, -PI, PI)) > 0.15,
		"bot sweeps its facing to search its 170-degree FOV")
	# Same-tier target inside follow range: orbit instead of standing idle.
	var holder := _make_bot(host, Vector3(0, 0.2, 0), "Holder", rules, cfg)
	var target := _make_target(host, Vector3(0, 0, -8), "HoldTarget", false, 1)
	holder._target_node = target
	holder._retarget_timer = 9999.0
	holder._reacquire_timer = 9999.0
	var hold_start := holder.global_position
	holder.set_physics_process(true)
	await _wait_physics(70)
	holder.set_physics_process(false)
	_check(holder.global_position.distance_to(hold_start) > 0.2,
		"bot orbits while holding at follow range instead of idling")
	searcher.queue_free()
	holder.queue_free()
	target.queue_free()
	host.queue_free()
	await get_tree().process_frame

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
		print("BOT SMARTS: PASS (%d checks)" % _passed)
	else:
		printerr("BOT SMARTS: FAIL (%d passed, %d failed)" %
			[_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
