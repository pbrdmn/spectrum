class_name PowerUpLoader
## Builds the powerup spawner ring for an arena (the reference build's
## PowerUpLoader concept, now config-driven). Maps may place spawners
## manually instead.

static func build(parent: Node, config: GameConfig, count: int, radius: float) -> Array:
	var spawners: Array = []
	for i in count:
		var spawner := PowerUpSpawner.new()
		spawner.name = "PowerUpSpawner%d" % i
		spawner.config = config
		var angle := float(i) / float(maxi(count, 1)) * TAU
		# Position BEFORE add_child (shape/transform sync — see game.gd).
		spawner.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		parent.add_child(spawner)
		spawners.append(spawner)
	return spawners