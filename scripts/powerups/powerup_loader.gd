class_name PowerUpLoader
## Places powerup spawners — the reference build's PowerUpLoader concept.
## When `points` is provided (map markers), one spawner goes on each point
## (maps decide the layout); otherwise spawners form the config ring.

static func build(parent: Node, config: GameConfig, count: int, radius: float,
		points: Array = [], powerup_types: Array = []) -> Array:
	var spawners: Array = []
	if not points.is_empty():
		for p in points:
			var spawner := _make_spawner(parent, p, config, powerup_types)
			spawners.append(spawner)
		return spawners
	for i in count:
		var angle := float(i) / float(maxi(count, 1)) * TAU
		var pos := Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		spawners.append(_make_spawner(parent, pos, config, powerup_types))
	return spawners

static func _make_spawner(parent: Node, pos: Vector3, config: GameConfig,
		powerup_types: Array = []) -> PowerUpSpawner:
	var spawner := PowerUpSpawner.new()
	spawner.name = "PowerUpSpawner"
	spawner.config = config
	if not powerup_types.is_empty():
		spawner.powerup_types = powerup_types.duplicate()
	# Position BEFORE add_child (transform sync — see game.gd).
	spawner.position = pos
	parent.add_child(spawner)
	return spawner