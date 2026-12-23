class_name PowerUpPickup
extends Area3D
## A collectible powerup (ADR-0007): a rotating tinted cube floating over
## its spawner. Detects players via Area3D; the first player to touch it
## collects it (effect replaces any active one — ADR-0007).
##
## Visual encoding: cube color = type, brightness/size = tier.

signal collected(pickup: PowerUpPickup)

const HOVER_HEIGHT := 1.0
const CUBE_SIZE := 0.6

const TYPE_COLORS := {
	PowerUpEffect.TYPE_BURST: Color(1.0, 0.55, 0.1),   # orange
	PowerUpEffect.TYPE_RAPID: Color(1.0, 0.9, 0.2),    # yellow
	PowerUpEffect.TYPE_SCATTER: Color(0.7, 0.35, 1.0), # purple
	PowerUpEffect.TYPE_SHIELD: Color(0.2, 0.85, 1.0),  # cyan
}
const TIER_BRIGHTNESS := [0.75, 1.0, 1.3]  # bronze / silver / gold

var powerup_type: String = PowerUpEffect.TYPE_BURST
var tier: int = PowerUpEffect.TIER_BRONZE

var _spin := 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 2  # players
	monitoring = true
	body_entered.connect(_on_body_entered)
	_build_visuals()

func _process(delta: float) -> void:
	_spin += delta
	var cube := get_node_or_null("Cube") as Node3D
	if cube != null:
		cube.rotation = Vector3(_spin * 0.8, _spin * 1.2, 0.0)
		cube.position = Vector3(0, HOVER_HEIGHT + sin(_spin * 2.0) * 0.12, 0)

func _build_visuals() -> void:
	var cube := MeshInstance3D.new()
	cube.name = "Cube"
	var box := BoxMesh.new()
	var scale := 0.85 + 0.15 * float(tier)
	box.size = Vector3.ONE * CUBE_SIZE * scale
	cube.mesh = box
	var mat := StandardMaterial3D.new()
	var base: Color = TYPE_COLORS.get(powerup_type, Color.WHITE)
	mat.albedo_color = base * TIER_BRIGHTNESS[clampi(tier, 0, 2)]
	mat.emission_enabled = true
	mat.emission = mat.albedo_color * 0.35
	mat.roughness = 0.35
	cube.material_override = mat
	cube.position = Vector3(0, HOVER_HEIGHT, 0)
	add_child(cube)

	# Detection shape for the Area3D (the cube alone detects nothing).
	var col := CollisionShape3D.new()
	col.name = "PickupShape"
	var shape := SphereShape3D.new()
	shape.radius = 0.55
	col.shape = shape
	col.position = Vector3(0, HOVER_HEIGHT, 0)
	add_child(col)

func _on_body_entered(body: Node) -> void:
	if body is not CharacterBody3D:
		return
	if body.get("player_state") == null:
		return  # not a match player
	# Apply the effect to the collecting player (replace-on-pickup, ADR-0007).
	var player_config = body.get("config")
	if player_config != null and body.has_method("apply_powerup"):
		body.apply_powerup(PowerUpEffect.create(powerup_type, tier, player_config))
		Sound.play_at("pickup", global_position, -4.0, 1.0, 7.0)
		Splat.spawn_burst(get_tree().current_scene,
			global_position + Vector3(0, HOVER_HEIGHT, 0), Vector3.UP,
			TYPE_COLORS.get(powerup_type, Color.WHITE))
	collected.emit(self)
	queue_free()