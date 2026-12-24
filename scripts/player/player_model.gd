class_name PlayerModel
extends Node3D
## BB-8-style droid avatar: a rolling 1 m sphere body with a 0.3 m domed
## head that slides over the sphere around the body centre as the player
## aims. Eye (0.1 m below head top) and paintball gun (0.2 m below top)
## are fixed into the head, vertically aligned on the front.
##
## Used by the local player (third person), bots and remote proxies.

const BODY_RADIUS := 0.5
const HEAD_RADIUS := 0.3
const HEAD_TOP_Y := BODY_RADIUS * 2.0 + HEAD_RADIUS  # 1.3
const EYE_HEIGHT := HEAD_TOP_Y - 0.1                # 1.2
const GUN_HEIGHT := HEAD_TOP_Y - 0.2                # 1.1
const PITCH_LIMIT := 1.3962634  # 80 degrees
## Local to HeadPivot (which sits at the body centre).
const MUZZLE_LOCAL := Vector3(0.0, 0.6, -0.47)
const HEAD_SINK := 0.09  # skirt overlap into body sphere to hide seam too
## Exponential smoothing rate for third-person head convergence. Keeps the
## head from snapping when the crosshair target jumps from near to far.
const AIM_SMOOTH_RATE := 14.0
## Landing squash spring: underdamped so the droid squashes, rebounds slightly
## and settles back to full size.
const LAND_SQUASH_STIFFNESS := 140.0
const LAND_SQUASH_DAMPING := 11.0

const EYE_BLACK := Color(0.03, 0.03, 0.04)
const EYE_TARGETING := Color(0.9, 0.05, 0.04)
const BASE_GREY := Color(0.79, 0.81, 0.84)

static var _pattern_shader: Shader = null

var muzzle: Marker3D
var socket_back: Marker3D
var socket_head: Marker3D
var socket_hand: Marker3D
var socket_aura: Marker3D

var _body_mesh: MeshInstance3D
var _head_pivot: Node3D
var _head_dome: MeshInstance3D
var _head_skirt: MeshInstance3D
var _eye_mount: Node3D
var _gun_root: Node3D
var _gun_base_pos := Vector3.ZERO

var _body_mat: ShaderMaterial
var _head_mat: ShaderMaterial
var _trim_mat: StandardMaterial3D
var _accent_mat: StandardMaterial3D
var _eye_mat: StandardMaterial3D

var _aim_pitch := 0.0
var _aim_yaw_local := 0.0
var _aim_pitch_target := 0.0
var _aim_yaw_target := 0.0
var _aim_smoothing := false
var _land_squash := 0.0
var _land_squash_vel := 0.0
var _recoil := 0.0
var _hit_pulse := 0.0
var _move_speed := 0.0
var _on_floor := true
var _roll_basis := Basis.IDENTITY
var _last_anchor := Vector3.ZERO
var _anchor_valid := false
var _body_roll_enabled := true

func _ready() -> void:
	_build()
	_last_anchor = _anchor_world()
	_anchor_valid = true

static func _shader() -> Shader:
	if _pattern_shader != null:
		return _pattern_shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;
uniform vec4 accent : source_color = vec4(0.5, 0.6, 0.9, 1.0);
uniform vec4 base_color : source_color = vec4(0.79, 0.81, 0.84, 1.0);
uniform float head_mode = 0.0;
varying vec3 obj_pos;
void vertex() {
	obj_pos = VERTEX;
}
void fragment() {
	vec3 p = normalize(obj_pos + vec3(0.0, 0.00001, 0.0));
	vec3 col = base_color.rgb;
	if (head_mode < 0.5) {
		// Body: broad equatorial belt, 4 big circular discs, bold segments.
		float lon = atan(p.x, p.z);
		float seg = step(0.5, fract((lon + PI) / (PI * 0.5)));
		col = mix(col, base_color.rgb * 0.92, seg * 0.55);
		float belt = 1.0 - smoothstep(0.085, 0.11, abs(p.y));
		col = mix(col, accent.rgb, belt);
		for (int i = 0; i < 4; i++) {
			float a = float(i) * 1.5707963 + 0.785398;
			vec3 cdir = normalize(vec3(cos(a), 0.45, sin(a)));
			float disc = smoothstep(0.86, 0.885, dot(p, cdir));
			col = mix(col, accent.rgb, disc);
		}
		// A thin dark seam around the belt edge keeps the silhouette crisp.
		float seam = smoothstep(0.13, 0.115, abs(p.y)) * smoothstep(0.09, 0.105, abs(p.y));
		col = mix(col, vec3(0.16, 0.17, 0.2), seam * 0.55);
	} else {
		// Head: four bold dome segments alternating grey/accent, grey cap.
		float ang = atan(p.x, p.z);
		float wedge = step(0.5, fract((ang + PI) / (PI * 0.5)));
		col = mix(col, accent.rgb, wedge);
		float cap = smoothstep(0.78, 0.83, p.y);
		col = mix(col, base_color.rgb, cap);
		float band = (1.0 - smoothstep(0.10, 0.16, p.y)) * smoothstep(0.01, 0.05, p.y);
		col = mix(col, accent.rgb * 0.88, band * 0.75);
	}
	ALBEDO = col;
	ROUGHNESS = 0.38;
	SPECULAR = 0.5;
	EMISSION = accent.rgb * 0.05;
}
"""
	_pattern_shader = sh
	return _pattern_shader

static func _make_pattern_material(head_mode: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader()
	m.set_shader_parameter("head_mode", head_mode)
	m.set_shader_parameter("base_color", BASE_GREY)
	m.set_shader_parameter("accent", Color(0.4, 0.6, 0.9))
	return m

func _build() -> void:
	_body_mat = _make_pattern_material(0.0)
	_head_mat = _make_pattern_material(1.0)
	_trim_mat = StandardMaterial3D.new()
	_trim_mat.albedo_color = Color(0.19, 0.21, 0.25)
	_trim_mat.roughness = 0.65
	_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = Color(0.4, 0.6, 0.9)
	_accent_mat.roughness = 0.45
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = EYE_BLACK
	_eye_mat.roughness = 0.18
	_eye_mat.emission_enabled = true
	_eye_mat.emission = EYE_BLACK

	# --- body sphere (1 m diameter), rolling independently of player yaw -----
	_body_mesh = MeshInstance3D.new()
	_body_mesh.name = "BodySphere"
	var body_mesh := SphereMesh.new()
	body_mesh.radius = BODY_RADIUS
	body_mesh.height = BODY_RADIUS * 2.0
	body_mesh.radial_segments = 32
	body_mesh.rings = 16
	_body_mesh.mesh = body_mesh
	_body_mesh.material_override = _body_mat
	_body_mesh.position = Vector3(0, BODY_RADIUS, 0)
	add_child(_body_mesh)

	# --- head pivot at body centre ------------------------------------------
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0, BODY_RADIUS, 0)
	add_child(_head_pivot)

	# Dome hemisphere: radius/height 0.3, base tangent to the body top.
	_head_dome = MeshInstance3D.new()
	_head_dome.name = "HeadDome"
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = HEAD_RADIUS
	dome_mesh.height = HEAD_RADIUS
	dome_mesh.is_hemisphere = true
	dome_mesh.radial_segments = 24
	dome_mesh.rings = 10
	_head_dome.mesh = dome_mesh
	_head_dome.material_override = _head_mat
	_head_dome.position = Vector3(0, BODY_RADIUS, 0)
	_head_pivot.add_child(_head_dome)

	# Skirt/collar conceals the tangent seam as the head slides.
	_head_skirt = MeshInstance3D.new()
	_head_skirt.name = "HeadSkirt"
	var skirt_mesh := CylinderMesh.new()
	skirt_mesh.top_radius = 0.285
	skirt_mesh.bottom_radius = 0.22
	skirt_mesh.height = 0.16
	skirt_mesh.radial_segments = 20
	_head_skirt.mesh = skirt_mesh
	_head_skirt.material_override = _trim_mat
	_head_skirt.position = Vector3(0, BODY_RADIUS - 0.06, 0)
	_head_pivot.add_child(_head_skirt)

	# --- eye (0.1 m below head top) -----------------------------------------
	_eye_mount = Node3D.new()
	_eye_mount.name = "EyeMount"
	_eye_mount.position = Vector3(0, 0.7, -0.235)
	_head_pivot.add_child(_eye_mount)
	var bezel := MeshInstance3D.new()
	bezel.name = "EyeBezel"
	var bezel_mesh := CylinderMesh.new()
	bezel_mesh.top_radius = 0.075
	bezel_mesh.bottom_radius = 0.075
	bezel_mesh.height = 0.035
	bezel_mesh.radial_segments = 16
	bezel.mesh = bezel_mesh
	bezel.material_override = _trim_mat
	bezel.rotation.x = PI / 2.0
	bezel.position = Vector3(0, 0, 0.005)
	_eye_mount.add_child(bezel)
	var lens := MeshInstance3D.new()
	lens.name = "EyeLens"
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.055
	lens_mesh.height = 0.11
	lens_mesh.radial_segments = 16
	lens_mesh.rings = 8
	lens.mesh = lens_mesh
	lens.material_override = _eye_mat
	lens.position = Vector3(0, 0, -0.035)
	_eye_mount.add_child(lens)

	# --- gun (0.2 m below head top), fixed vertically under the eye ---------
	_gun_root = Node3D.new()
	_gun_root.name = "Gun"
	_gun_root.position = Vector3(0, 0.6, -0.27)
	_gun_base_pos = _gun_root.position
	_head_pivot.add_child(_gun_root)
	var housing := MeshInstance3D.new()
	housing.name = "GunHousing"
	var hbox := BoxMesh.new()
	hbox.size = Vector3(0.115, 0.125, 0.18)
	housing.mesh = hbox
	housing.material_override = _trim_mat
	housing.position = Vector3(0, 0, -0.04)
	_gun_root.add_child(housing)
	var band := MeshInstance3D.new()
	band.name = "GunBand"
	var bbox := BoxMesh.new()
	bbox.size = Vector3(0.122, 0.05, 0.06)
	band.mesh = bbox
	band.material_override = _accent_mat
	band.position = Vector3(0, 0, -0.08)
	_gun_root.add_child(band)
	var barrel := MeshInstance3D.new()
	barrel.name = "Barrel"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.043
	cyl.bottom_radius = 0.048
	cyl.height = 0.15
	cyl.radial_segments = 14
	barrel.mesh = cyl
	barrel.material_override = _trim_mat
	barrel.rotation.x = PI / 2.0
	barrel.position = Vector3(0, 0, -0.13)
	_gun_root.add_child(barrel)
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 0, -0.20)
	_gun_root.add_child(muzzle)

	# --- cosmetic sockets ----------------------------------------------------
	socket_back = _socket("SocketBack", Vector3(0, 0.5, 0.48))
	socket_head = _socket("SocketHead", Vector3(0, HEAD_TOP_Y, 0))
	socket_hand = _socket("SocketHand", Vector3(0, GUN_HEIGHT, -0.38))
	socket_aura = _socket("SocketAura", Vector3(0, 0.5, 0))

func _socket(socket_name: String, at: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = socket_name
	m.position = at
	add_child(m)
	return m

## World-space helper shared with the server: where the muzzle sits for a
## player at `pos` with `yaw` and `pitch` (radians, + = up).
static func muzzle_world(pos: Vector3, yaw: float, pitch: float) -> Vector3:
	var p := clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	var local := Basis(Vector3.RIGHT, p) * MUZZLE_LOCAL \
		+ Vector3(0, BODY_RADIUS, 0)
	return pos + Basis(Vector3.UP, yaw) * local

static func aim_direction(yaw: float, pitch: float) -> Vector3:
	var p := clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, p) * Vector3(0, 0, -1)

func _anchor_world() -> Vector3:
	var parent := get_parent()
	if parent is Node3D:
		return (parent as Node3D).global_position + Vector3(0, BODY_RADIUS, 0)
	return global_position + Vector3(0, BODY_RADIUS, 0)

func _process(delta: float) -> void:
	# Rolling without slipping: displacement / radius around the axis
	# perpendicular to travel. Runs at render rate so interpolated remote
	# proxies roll smoothly instead of at network tick cadence.
	_recoil = move_toward(_recoil, 0.0, delta * 5.5)
	_hit_pulse = move_toward(_hit_pulse, 0.0, delta * 6.0)
	var land_step := minf(delta, 0.033)
	_land_squash_vel += (-LAND_SQUASH_STIFFNESS * _land_squash \
		- LAND_SQUASH_DAMPING * _land_squash_vel) * land_step
	_land_squash += _land_squash_vel * land_step
	if absf(_land_squash) < 0.0005 and absf(_land_squash_vel) < 0.005:
		_land_squash = 0.0
		_land_squash_vel = 0.0
	var squash := clampf(_land_squash, -0.14, 0.06)
	scale = Vector3(1.0 - squash * 0.55, 1.0 + squash, 1.0 - squash * 0.55)
	var anchor := _anchor_world()
	if _anchor_valid and _body_roll_enabled:
		var d := anchor - _last_anchor
		d.y = 0.0
		var dist := d.length()
		var on_floor := _on_floor
		var parent := get_parent()
		if parent is CharacterBody3D and not (parent is RemotePlayer):
			on_floor = (parent as CharacterBody3D).is_on_floor()
		if on_floor and dist > 0.0001 and dist < 2.0:
			var axis := Vector3.UP.cross(d / dist)
			if axis.length_squared() > 0.0001:
				axis = axis.normalized()
				_roll_basis = Basis(axis, dist / BODY_RADIUS) * _roll_basis
	_last_anchor = anchor
	_anchor_valid = true
	# Keep the body local transform compensated for player-root yaw so the
	# sphere's world-space roll never inherits head/camera turning.
	if _body_mesh != null:
		var parent_basis := Basis.IDENTITY
		var parent := get_parent()
		if parent is Node3D:
			parent_basis = (parent as Node3D).global_transform.basis.orthonormalized()
		_body_mesh.transform = Transform3D(parent_basis.inverse() * _roll_basis,
			Vector3(0, BODY_RADIUS, 0))
	if _aim_smoothing:
		var k := 1.0 - exp(-AIM_SMOOTH_RATE * delta)
		_aim_pitch = lerpf(_aim_pitch, _aim_pitch_target, k)
		_aim_yaw_local = lerp_angle(_aim_yaw_local, _aim_yaw_target, k)
	if _head_pivot != null:
		_apply_head_basis()
		var pulse := _hit_pulse * _hit_pulse
		_head_pivot.scale = Vector3(1.0 + pulse * 0.07, 1.0 - pulse * 0.10,
			1.0 + pulse * 0.07)
	if _gun_root != null:
		_gun_root.position = _gun_base_pos + Vector3(0, 0, _recoil * 0.055)

func play_recoil(amount := 1.0) -> void:
	_recoil = minf(1.6, _recoil + amount)

func play_hit_pulse() -> void:
	_hit_pulse = 1.0

## Squash-and-rebound on landing, scaled by fall speed.
func play_land(fall_speed: float) -> void:
	_land_squash_vel -= clampf(fall_speed * 0.20, 0.4, 1.7)

func set_motion(velocity: Vector3, on_floor: bool) -> void:
	_move_speed = Vector2(velocity.x, velocity.z).length()
	_on_floor = on_floor

## Aim pitch (radians, + = up). Head rotates around the body centre; the
## eye/gun are rigidly attached to it.
func _apply_head_basis() -> void:
	if _head_pivot == null:
		return
	var p := clampf(_aim_pitch, -PITCH_LIMIT, PITCH_LIMIT)
	_head_pivot.basis = Basis(Vector3.UP, _aim_yaw_local) \
		* Basis(Vector3.RIGHT, p)

func set_aim_pitch(pitch: float) -> void:
	_aim_pitch = clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	_aim_yaw_local = 0.0
	_aim_pitch_target = _aim_pitch
	_aim_yaw_target = 0.0
	_aim_smoothing = false
	_apply_head_basis()

## Point the head (eye + gun) at a world-space target from the body centre.
## Uses a local yaw offset relative to the player root (movement/camera yaw).
## With `smooth` the head eases toward the target (third person) so near/far
## ray hits don't snap the head; without it, aim updates immediately.
func set_aim_target_world(world_target: Vector3, smooth := false) -> void:
	var centre := _anchor_world()
	var d := world_target - centre
	if d.length_squared() < 0.0001:
		return
	var yaw_world := atan2(-d.x, -d.z)
	var flat := sqrt(d.x * d.x + d.z * d.z)
	_aim_pitch_target = clampf(atan2(d.y, flat), -PITCH_LIMIT, PITCH_LIMIT)
	var parent_yaw := 0.0
	var parent := get_parent()
	if parent is Node3D:
		parent_yaw = (parent as Node3D).global_rotation.y
	_aim_yaw_target = wrapf(yaw_world - parent_yaw, -PI, PI)
	if smooth:
		_aim_smoothing = true
	else:
		_aim_pitch = _aim_pitch_target
		_aim_yaw_local = _aim_yaw_target
		_aim_smoothing = false
		_apply_head_basis()

func set_color(color: Color) -> void:
	if _body_mat != null:
		_body_mat.set_shader_parameter("accent", color)
	if _head_mat != null:
		_head_mat.set_shader_parameter("accent", color)
	if _accent_mat != null:
		_accent_mat.albedo_color = color
		_accent_mat.emission_enabled = true
		_accent_mat.emission = color * 0.18

func set_eye_targeting(targeting: bool) -> void:
	if _eye_mat == null:
		return
	var color := EYE_TARGETING if targeting else EYE_BLACK
	_eye_mat.albedo_color = color
	_eye_mat.emission = color * 0.5

func is_eye_red() -> bool:
	return _eye_mat != null and _eye_mat.albedo_color.r > 0.5

## Kept for bot API compatibility: the head already aims at the target via
## yaw/pitch; the eye is fixed to the head.
func aim_eye(_world_position: Vector3) -> void:
	pass

func reset_eye() -> void:
	pass

func set_eye_visible(visible: bool) -> void:
	if _eye_mount != null:
		_eye_mount.visible = visible

func get_roll_basis() -> Basis:
	return _roll_basis

func get_head_pivot() -> Node3D:
	return _head_pivot

func get_aim_pitch() -> float:
	return _aim_pitch

func get_aim_yaw_local() -> float:
	return _aim_yaw_local

func get_aim_pitch_goal() -> float:
	return _aim_pitch_target

func get_body_radius() -> float:
	return BODY_RADIUS

func get_head_radius() -> float:
	return HEAD_RADIUS
