extends Node
## Bots on the structured maps: nav graph paths exist and walking bots make
## sustained progress through rooms/aisles/ramps instead of sticking.

const MAPS := ["habitat", "cargo", "decks", "spire"]
const FRAMES := 720

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	await _run()
	_finish()

func _run() -> void:
	for id in MAPS:
		GameFlow.map_id = id
		var game: Node3D = load("res://scenes/game.tscn").instantiate()
		game.spawn_bots = false
		game.spawn_powerups = false
		add_child(game)
		await get_tree().physics_frame
		# Navigation test: chase without the normal hold-at-range stop.
		game.config.bot_min_follow_range = 0.0
		var info: Dictionary = game.map_info
		var nodes: Array = info.nav_nodes
		var edges: Array = info.nav_edges
		# Path finding sanity on the graph.
		var probe := Bot.new()
		probe.set_nav_graph(nodes, edges)
		var from: Vector3 = nodes[0]
		var to: Vector3 = nodes[nodes.size() - 1]
		if id == "decks":
			from = Vector3(32.2, 0.2, -7.0)
			to = Vector3(0, 6.6, 0.0)
		elif id == "spire":
			from = Vector3(0, 0.2, 18.0)
			to = Vector3(-15, 13.0, 16.0)
		elif id == "habitat":
			from = Vector3(-23.6, 0.2, -11.8)
			to = Vector3(23.6, 0.2, 11.8)
		elif id == "cargo":
			from = Vector3(-20.0, 0.2, -12.0)
			to = Vector3(20.0, 0.2, 12.0)
		var path := probe._find_nav_path(from, to)
		probe.free()
		_check(path.size() >= 2,
			"%s: nav graph finds a multi-step path (%d nodes)" % [id, path.size()])
		if id == "decks" or id == "spire":
			var top_y := 0.0
			for p in path:
				top_y = maxf(top_y, (p as Vector3).y)
			_check(top_y > (6.0 if id == "decks" else 12.5),
				"%s: path climbs to the top platform (y=%.1f)" % [id, top_y])
		# Spawn four bots at map spawn points and watch them move.
		# Skip spawn[0] (the local player's spawn) so bots start clear.
		var bot_spawns: Array = info.spawns.slice(1, 5)
		var bots := BotLoader.spawn_bots(game, game.rules, game.config, 4,
			bot_spawns, nodes, edges)
		var starts: Array = []
		var max_moved: Array = []
		for b in bots:
			starts.append(b.global_position)
			max_moved.append(0.0)
		for f in FRAMES:
			await get_tree().physics_frame
			for i in bots.size():
				var b: Bot = bots[i]
				if is_instance_valid(b):
					max_moved[i] = maxf(max_moved[i],
						b.global_position.distance_to(starts[i]))
		var stuck := 0
		for i in max_moved.size():
			if max_moved[i] < 2.0:
				stuck += 1
		_check(stuck == 0,
			"%s: all bots navigate the layout (%s)" % [id, str(max_moved)])
		game.queue_free()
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
		print("BOT NAV MAPS: PASS (%d checks)" % _passed)
	else:
		printerr("BOT NAV MAPS: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
