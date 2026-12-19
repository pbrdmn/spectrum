class_name Paintball
extends RigidBody3D
## A paintball projectile (ADR-0003: hits are resolved authoritatively —
## offline/listen mode runs the authority locally).
##
## Physics design: the ball physically collides with the WORLD only (it
## bounces/splats on geometry). Player detection happens through a child
## Area3D — a RigidBody hitting a CharacterBody would otherwise impart its
## momentum and launch players across the arena.
##
## On player overlap: if the hit is valid (different color), the match
## rules resolve it (paint + score + streak); otherwise the ball splats.

const LIFETIME_SECONDS := 6.0
const RADIUS := 0.12
const HIT_AREA_RADIUS := 0.16

## Physics layer conventions: 1 = world, 2 = players, 3 = paintballs.
const LAYER_PAINTBALL := 4   # bit value of layer 3
const MASK_WORLD := 1        # physical collisions: world only
const MASK_PLAYERS := 2      # area detection: players only

var paint_color: Color = Color.WHITE
var owner_state: PlayerState = null
var rules: MatchRules = null

var _lifetime := LIFETIME_SECONDS
var _dead := false

func _ready() -> void:
	collision_layer = LAYER_PAINTBALL
	collision_mask = MASK_WORLD
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_world_contact)
	continuous_cd = true  # fast small sphere: avoid tunneling
	add_to_group("paintballs")

	_build_visuals()
	_build_hit_area()

func _build_visuals() -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var sphere := SphereMesh.new()
	sphere.radius = RADIUS
	sphere.height = RADIUS * 2.0
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = paint_color
	mat.roughness = 0.4
	mesh.material_override = mat
	add_child(mesh)

	var col := CollisionShape3D.new()
	col.name = "Collision"
	var shape := SphereShape3D.new()
	shape.radius = RADIUS
	col.shape = shape
	add_child(col)

func _build_hit_area() -> void:
	var area := Area3D.new()
	area.name = "HitArea"
	area.collision_layer = 0
	area.collision_mask = MASK_PLAYERS
	area.monitoring = true
	var col := CollisionShape3D.new()
	col.name = "Shape"
	var shape := SphereShape3D.new()
	shape.radius = HIT_AREA_RADIUS
	col.shape = shape
	area.add_child(col)
	area.body_entered.connect(_on_player_overlapped)
	add_child(area)

func launch(direction: Vector3, force: float, up_force: float) -> void:
	linear_velocity = direction.normalized() * force + Vector3.UP * up_force
	angular_velocity = Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0))

func _physics_process(delta: float) -> void:
	if _dead:
		return
	_lifetime -= delta
	if _lifetime <= 0.0:
		_die()

## World contact (walls/floor): splat and die.
func _on_world_contact(_body: Node) -> void:
	if _dead:
		return
	_dead = true
	_die()

## Player overlap: resolve the hit through the rules, then splat.
func _on_player_overlapped(body: Node) -> void:
	if _dead:
		return
	_dead = true

	var victim: PlayerState = null
	if body is CharacterBody3D:
		victim = body.get("player_state")

	if victim != null and owner_state != null and rules != null and victim != owner_state:
		var result: Dictionary = rules.resolve_hit(owner_state, victim)
		if result.valid and body.has_method("on_painted"):
			body.on_painted(result)

	_die()

func _die() -> void:
	if not is_queued_for_deletion():
		queue_free()