class_name BotLoader
## Spawns bots around a ring — the reference build's BotLoader concept
## (numberOfBots / height / radius), now config-driven (ADR-0009).
## Maps can later provide their own spawn markers instead of the ring.

## Spawns `count` bots. When `spawn_points` is provided (map markers), bots
## spawn there (cycling with a small jitter when there are more bots than
## points); otherwise they spawn on the config ring.
static func spawn_bots(parent: Node, rules: MatchRules, config: GameConfig,
		count: int, spawn_points: Array = [], nav_nodes: Array = [],
		nav_edges: Array = []) -> Array:
	var spawned: Array = []
	# Spread a squad over the full spawn set instead of walking the first N
	# list entries (which on Ascent Spire are all ground-tier points and made
	# the bots appear clumped from the opening frame).
	var picks: Array = []
	if spawn_points.size() >= count and count > 0:
		picks = SpawnPicker.assign(count, spawn_points)
	for i in count:
		var state: PlayerState = rules.add_player("Bot %d" % (i + 1), true)
		if state == null:
			break  # room full or palette exhausted
		var bot := Bot.new()
		bot.name = "Bot%d" % (i + 1)
		# Position BEFORE add_child: the collision shape is created in _ready
		# and synced to the physics server at the current transform — spawning
		# stacked at the origin causes phantom overlaps/teleports.
		# (Parent scenes sit at the origin, so local == world.)
		if not spawn_points.is_empty():
			var jitter := Vector3(randf_range(-0.75, 0.75), 0.0, randf_range(-0.75, 0.75))
			var base: Vector3 = picks[i] if not picks.is_empty() \
				else spawn_points[i % spawn_points.size()]
			bot.position = base + jitter
		else:
			bot.position = _ring_position(i, count, config)
		parent.add_child(bot)
		bot.setup(state, rules, config)
		if not nav_nodes.is_empty():
			bot.set_nav_graph(nav_nodes, nav_edges)
		spawned.append(bot)
	return spawned

static func _ring_position(index: int, count: int, config: GameConfig) -> Vector3:
	if count <= 1:
		return Vector3(0, config.bot_spawn_height, 0)
	var angle := float(index) / float(count) * TAU
	var radius := config.bot_spawn_radius
	return Vector3(cos(angle) * radius, config.bot_spawn_height, sin(angle) * radius)