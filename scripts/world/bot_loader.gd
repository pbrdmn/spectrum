class_name BotLoader
## Spawns bots around a ring — the reference build's BotLoader concept
## (numberOfBots / height / radius), now config-driven (ADR-0009).
## Maps can later provide their own spawn markers instead of the ring.

static func spawn_bots(parent: Node, rules: MatchRules, config: GameConfig, count: int) -> Array:
	var spawned: Array = []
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
		bot.position = _ring_position(i, count, config)
		parent.add_child(bot)
		bot.setup(state, rules, config)
		spawned.append(bot)
	return spawned

static func _ring_position(index: int, count: int, config: GameConfig) -> Vector3:
	if count <= 1:
		return Vector3(0, config.bot_spawn_height, 0)
	var angle := float(index) / float(count) * TAU
	var radius := config.bot_spawn_radius
	return Vector3(cos(angle) * radius, config.bot_spawn_height, sin(angle) * radius)