class_name PowerUpSpawner
extends Node3D
## Spawns a powerup pickup at its position and respawns it after
## config.powerup_respawn_delay once collected (ADR-0007/0016).
## The type is chosen uniformly at random on each spawn (no tiers).

var config: GameConfig
## Types this pad may roll. Empty = every type (standalone/test spawners);
## maps with a restricted pool set this explicitly.
var powerup_types: Array = []
var active_pickup: PowerUpPickup = null
var respawn_timer := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	respawn_timer = randf_range(0.5, 2.0)  # stagger initial spawns

func _physics_process(delta: float) -> void:
	# Physics-tick driven (NOT render _process): spawns must be
	# deterministic under any load — headless tests gate on physics
	# frames, and a heavily furnished world can lag render ticks far
	# behind, which used to let pickups pop in "late".
	if active_pickup != null:
		return
	respawn_timer -= delta
	if respawn_timer <= 0.0:
		_spawn_pickup()

func _spawn_pickup() -> void:
	var pickup := PowerUpPickup.new()
	pickup.name = "Pickup"
	var pool := powerup_types if not powerup_types.is_empty() \
		else PowerUpEffect.ALL_TYPES
	pickup.powerup_type = pool[_rng.randi_range(0, pool.size() - 1)]
	add_child(pickup)
	pickup.collected.connect(_on_collected)
	active_pickup = pickup

func _on_collected(_pickup: PowerUpPickup) -> void:
	active_pickup = null
	respawn_timer = config.powerup_respawn_delay