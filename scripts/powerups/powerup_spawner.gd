class_name PowerUpSpawner
extends Node3D
## Spawns a powerup pickup at its position and respawns it after
## config.powerup_respawn_delay once collected (ADR-0007).
## Type and tier are chosen uniformly at random on each spawn.

var config: GameConfig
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
	pickup.powerup_type = PowerUpEffect.ALL_TYPES[_rng.randi_range(0, PowerUpEffect.ALL_TYPES.size() - 1)]
	pickup.tier = _rng.randi_range(0, 2)
	add_child(pickup)
	pickup.collected.connect(_on_collected)
	active_pickup = pickup

func _on_collected(_pickup: PowerUpPickup) -> void:
	active_pickup = null
	respawn_timer = config.powerup_respawn_delay