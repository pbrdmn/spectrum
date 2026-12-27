class_name PowerUpPickup
extends Area3D
## A collectible powerup (ADR-0007, ADR-0016): a floating, rotating model
## over its fixed map pad. Detects players via Area3D offline; online mirrors
## set `mirror_only = true` and are display-only (the server owns collection).
##
## Every type has a unique silhouette and colour, pulses white on a 3 s
## cycle, and has no tiers.

signal collected(pickup: PowerUpPickup)

const HOVER_HEIGHT := 1.0
const PULSE_PERIOD := 3.0
const TOUCH_RADIUS := 0.55

const TYPE_COLORS := {
	PowerUpEffect.TYPE_CLUSTER: Color(0.72, 0.36, 1.0), # purple
	PowerUpEffect.TYPE_RAPID: Color(1.0, 0.88, 0.22),   # yellow
	PowerUpEffect.TYPE_SHIELD: Color(0.22, 0.84, 1.0),  # cyan
	PowerUpEffect.TYPE_SPEED: Color(0.42, 0.95, 0.45),  # green
	PowerUpEffect.TYPE_SUPER_JUMP: Color(1.0, 0.32, 0.72),   # magenta
	PowerUpEffect.TYPE_ROCKET_JUMP: Color(0.98, 0.54, 0.14), # orange
	PowerUpEffect.TYPE_KAMIKAZE: Color(1.0, 0.16, 0.18),    # red
}

var powerup_type: String = PowerUpEffect.TYPE_CLUSTER
## Display-only pickup (online client mirror): no local touch collection.
var mirror_only := false

var _time := 0.0
var _model: Node3D
var _material: StandardMaterial3D
var _base_color := Color.WHITE
var _spin_speed := 1.1
var _model_tilt := 0.0
var _model_offset := 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 0 if mirror_only else 2  # players
	monitoring = not mirror_only
	if not mirror_only:
		body_entered.connect(_on_body_entered)
	_build_visuals()

func _process(delta: float) -> void:
	_time += delta
	if _model != null:
		_model.position = Vector3(0.0, HOVER_HEIGHT + _model_offset
			+ sin(_time * 2.0) * 0.12, 0.0)
		_model.rotation = Vector3(_model_tilt, _time * _spin_speed, 0.0)
	_update_pulse()

func _update_pulse() -> void:
	if _material == null:
		return
	# Smooth white pulse: 0 at t=0, peak white at 1.5 s, back to base at 3 s.
	var pulse := 0.5 - 0.5 * cos(TAU * _time / PULSE_PERIOD)
	var c := _base_color.lerp(Color.WHITE, pulse * 0.95)
	if _base_color.a < 0.999:
		c.a = lerpf(_base_color.a, 1.0, pulse * 0.7)
	else:
		c.a = 1.0
	_material.albedo_color = c
	_material.emission = c
	_material.emission_energy_multiplier = 0.45 + 0.85 * pulse

func _build_visuals() -> void:
	_base_color = TYPE_COLORS.get(powerup_type, Color.WHITE)
	_material = StandardMaterial3D.new()
	_material.albedo_color = _base_color
	_material.roughness = 0.28
	_material.metallic = 0.12
	_material.emission_enabled = true
	_material.emission = _base_color
	_material.emission_energy_multiplier = 0.45
	if powerup_type == PowerUpEffect.TYPE_SHIELD:
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_base_color.a = 0.62
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_model = Node3D.new()
	_model.name = "Model"
	_model.position = Vector3(0, HOVER_HEIGHT, 0)
	add_child(_model)
	match powerup_type:
		PowerUpEffect.TYPE_RAPID:
			_build_rapid()
		PowerUpEffect.TYPE_SHIELD:
			_build_shield()
		PowerUpEffect.TYPE_SPEED:
			_build_speed()
		PowerUpEffect.TYPE_SUPER_JUMP:
			_build_super_jump()
		PowerUpEffect.TYPE_ROCKET_JUMP:
			_build_rocket_jump()
		PowerUpEffect.TYPE_KAMIKAZE:
			_build_kamikaze()
		_:
			_build_cluster()
	_update_pulse()

	# Detection shape for the Area3D (radius matches the pickup footprint).
	var col := CollisionShape3D.new()
	col.name = "PickupShape"
	var shape := SphereShape3D.new()
	shape.radius = TOUCH_RADIUS
	col.shape = shape
	col.position = Vector3(0, HOVER_HEIGHT, 0)
	add_child(col)

func _add_sphere(parent: Node3D, pos: Vector3, radius: float, mesh_name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	mi.mesh = sphere
	mi.material_override = _material
	mi.position = pos
	parent.add_child(mi)

func _add_box(parent: Node3D, pos: Vector3, size: Vector3, rot: Vector3,
		mesh_name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.material_override = _material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)

## Cluster fire: three spheres arranged as a triangle.
func _build_cluster() -> void:
	_model_offset = 0.0
	_spin_speed = 0.9
	_add_sphere(_model, Vector3(0.0, 0.16, 0.0), 0.165, "SphereTop")
	_add_sphere(_model, Vector3(-0.145, -0.09, 0.0), 0.165, "SphereLeft")
	_add_sphere(_model, Vector3(0.145, -0.09, 0.0), 0.165, "SphereRight")

## Rapid fire: three spheres in a straight line.
func _build_rapid() -> void:
	_model_offset = 0.0
	_spin_speed = 1.8
	_add_sphere(_model, Vector3(0.0, 0.21, 0.0), 0.13, "SphereTop")
	_add_sphere(_model, Vector3(0.0, 0.0, 0.0), 0.13, "SphereMid")
	_add_sphere(_model, Vector3(0.0, -0.21, 0.0), 0.13, "SphereBottom")

## Shield: a translucent donut / torus.
func _build_shield() -> void:
	_model_offset = 0.0
	_spin_speed = 0.8
	_model_tilt = deg_to_rad(38.0)
	var mi := MeshInstance3D.new()
	mi.name = "Torus"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.17
	torus.outer_radius = 0.37
	torus.rings = 28
	torus.ring_segments = 14
	mi.mesh = torus
	mi.material_override = _material
	_model.add_child(mi)

## Speed boost: stacked glow chevrons (">>>").
func _build_speed() -> void:
	_model_offset = 0.0
	_spin_speed = 1.2
	for i in 3:
		var y := float(i - 1) * 0.19
		var name_suffix := str(i)
		_add_box(_model, Vector3(0.105, y, -0.10),
			Vector3(0.31, 0.085, 0.10), Vector3(0, -PI / 4.0, 0),
			"ChevronR%d" % i)
		_add_box(_model, Vector3(-0.105, y, -0.10),
			Vector3(0.31, 0.085, 0.10), Vector3(0, PI / 4.0, 0),
			"ChevronL%s" % name_suffix)

func _add_cone(parent: Node3D, pos: Vector3, radius: float, height: float,
		rot: Vector3, mesh_name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius
	cone.height = height
	cone.radial_segments = 12
	cone.rings = 1
	mi.mesh = cone
	mi.material_override = _material
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)

## Rocket jump: a small rocket with nose cone, fins and thruster.
func _build_rocket_jump() -> void:
	_model_offset = 0.0
	_spin_speed = 1.4
	_add_cone(_model, Vector3(0, 0.28, 0), 0.14, 0.24,
		Vector3.ZERO, "Nose")
	_add_box(_model, Vector3(0, 0.02, 0), Vector3(0.22, 0.30, 0.22),
		Vector3.ZERO, "Fuselage")
	_add_box(_model, Vector3(0.19, -0.15, 0), Vector3(0.16, 0.21, 0.05),
		Vector3(0, 0, 0.42), "FinRight")
	_add_box(_model, Vector3(-0.19, -0.15, 0), Vector3(0.16, 0.21, 0.05),
		Vector3(0, 0, -0.42), "FinLeft")
	_add_sphere(_model, Vector3(0, -0.27, 0), 0.09, "Thruster")

## Super jump: one tall, strong launch arrow above a base ring.
func _build_super_jump() -> void:
	_model_offset = 0.0
	_spin_speed = 1.25
	_add_cone(_model, Vector3(0, 0.12, 0), 0.20, 0.48,
		Vector3.ZERO, "LaunchArrow")
	_add_sphere(_model, Vector3(0, -0.19, 0), 0.14, "LaunchBase")
	_add_sphere(_model, Vector3(0.25, -0.04, 0), 0.055, "SparkRight")
	_add_sphere(_model, Vector3(-0.25, 0.05, 0), 0.045, "SparkLeft")

## Kamikaze: a spiky paint charge.
func _build_kamikaze() -> void:
	_model_offset = 0.0
	_spin_speed = 1.65
	_add_sphere(_model, Vector3.ZERO, 0.20, "ChargeCore")
	for i in 6:
		var a := TAU * float(i) / 6.0
		var dir := Vector3(cos(a), 0.35 * sin(a * 2.0), sin(a)).normalized()
		var tip := dir * 0.31
		_add_cone(_model, tip, 0.075, 0.23,
			Vector3(0.0, 0.0, 0.0), "Spike%d" % i)
		# Orient each cone's local Y along the spike direction.
		var mi := _model.get_child(_model.get_child_count() - 1) as MeshInstance3D
		if mi != null:
			mi.basis = Basis(Quaternion(Vector3.UP, dir)) \
				* Basis(Vector3(1, 0, 0), 0.0)

func _on_body_entered(body: Node) -> void:
	if mirror_only or body is not CharacterBody3D:
		return
	if body.get("player_state") == null:
		return  # not a match player
	# Apply the effect to the collecting player (replace-on-pickup, ADR-0007).
	var player_config = body.get("config")
	if player_config != null and body.has_method("apply_powerup"):
		body.apply_powerup(PowerUpEffect.create(powerup_type, player_config))
		Sound.play_at("pickup", global_position, -4.0, 1.0, 7.0)
		Splat.spawn_burst(get_tree().current_scene,
			global_position + Vector3(0, HOVER_HEIGHT, 0), Vector3.UP,
			TYPE_COLORS.get(powerup_type, Color.WHITE))
	collected.emit(self)
	queue_free()
