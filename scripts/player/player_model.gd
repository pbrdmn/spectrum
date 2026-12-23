class_name PlayerModel
extends Node3D
## The player's visual body (ADR-0010): a "pill" capsule with an eye stalk
## and a paintball-gun stalk, built entirely from primitives.
##
## One material instance is shared by all tinted parts, so set_color()
## re-tints the whole model in one call when the player is painted.
## Attachment sockets for cosmetic layers are created up front.
##
## NOTE: eye-stalk aiming at a target is deferred to the visuals phase
## (needs visual verification; the stalk currently points up).

var _tint_material: StandardMaterial3D
var _eye_material: StandardMaterial3D
var _eye_mount: Node3D
var _gun_stalk: Node3D
var _aim_pitch := 0.0
var _recoil := 0.0
var _hit_pulse := 0.0
var _move_speed := 0.0
var _on_floor := true
var _lean := 0.0
var _bob_time := 0.0

## Marker the projectile spawner uses (world-space muzzle position).
var muzzle: Marker3D

const EYE_BLACK := Color(0.04, 0.04, 0.05)
const EYE_TARGETING := Color(0.85, 0.06, 0.06)

## Cosmetic attachment sockets (ADR-0010): items snap onto these later.
var socket_back: Marker3D
var socket_head: Marker3D
var socket_hand: Marker3D
var socket_aura: Marker3D

func _ready() -> void:
	_build()

func _build() -> void:
	# --- materials ---------------------------------------------------------
	_tint_material = StandardMaterial3D.new()
	_tint_material.albedo_color = Color.WHITE
	_tint_material.roughness = 0.55

	# Eye: black by default, red (and glowing) while a bot targets someone.
	_eye_material = StandardMaterial3D.new()
	_eye_material.albedo_color = EYE_BLACK
	_eye_material.roughness = 0.25
	_eye_material.emission_enabled = true
	_eye_material.emission = EYE_BLACK

	var gun_material := StandardMaterial3D.new()
	gun_material.albedo_color = Color(0.2, 0.2, 0.22)
	gun_material.roughness = 0.8

	# --- body: the pill ------------------------------------------------------
	var body := _mesh(CapsuleMesh.new(), "Body", _tint_material)
	body.mesh.radius = 0.4
	body.mesh.height = 1.3
	body.position = Vector3(0, 0.95, 0)

	# --- eye mount (front-facing, dalek-style) --------------------------------
	# The mount pivots at the body's front-upper surface; the protrusion and
	# eye ball point along its local -Z (forward). Bots aim it at targets.
	_eye_mount = Node3D.new()
	_eye_mount.name = "EyeMount"
	_eye_mount.position = Vector3(0, 1.35, -0.28)
	add_child(_eye_mount)

	var eye_arm := _mesh_child(CylinderMesh.new(), "Arm", _eye_material, _eye_mount)
	eye_arm.mesh.height = 0.3
	eye_arm.mesh.top_radius = 0.09
	eye_arm.mesh.bottom_radius = 0.11
	eye_arm.rotation.x = PI / 2.0  # cylinder axis Y -> Z (points forward)
	eye_arm.position = Vector3(0, 0, -0.12)

	var eye := _mesh_child(SphereMesh.new(), "Eye", _eye_material, _eye_mount)
	eye.mesh.radius = 0.17
	eye.position = Vector3(0, 0, -0.3)

	# --- gun stalk (points forward, -Z — the player's facing direction) ------
	# Pitched with the local player's aim (set_aim_pitch): the body inherits
	# yaw only, so without this the gun stays level while aiming up/down.
	# Held high and close to the eye axis (author: bring gun and eye
	# closer together). The old shoulder-low mount put the muzzle ~0.58 m
	# below eye level: shots aimed through window openings clipped the
	# sill because the ball left the muzzle parallel to (not through) the
	# crosshair point. Pitch also pivots near the head now.
	var gun_stalk := Node3D.new()
	gun_stalk.name = "GunStalk"
	gun_stalk.position = Vector3(0.10, 1.47, 0.0)
	add_child(gun_stalk)
	_gun_stalk = gun_stalk

	var gun_arm := _mesh_child(CylinderMesh.new(), "Arm", _tint_material, gun_stalk)
	gun_arm.mesh.height = 0.45
	gun_arm.mesh.top_radius = 0.06
	gun_arm.mesh.bottom_radius = 0.06
	gun_arm.rotation = Vector3(-1.1, 0, 0.35)  # angled forward (-Z) and outward
	gun_arm.position = Vector3(0.0, 0.02, -0.12)

	var gun := _mesh_child(BoxMesh.new(), "Gun", gun_material, gun_stalk)
	gun.mesh.size = Vector3(0.14, 0.18, 0.55)
	gun.position = Vector3(0.02, -0.02, -0.42)

	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.02, -0.02, -0.72)
	gun_stalk.add_child(muzzle)

	# --- cosmetic sockets (ADR-0010) ----------------------------------------
	socket_back = _socket("SocketBack", Vector3(0, 1.1, -0.42))
	socket_head = _socket("SocketHead", Vector3(0, 1.75, 0))
	socket_hand = _socket("SocketHand", Vector3(-0.42, 1.0, 0.1))
	socket_aura = _socket("SocketAura", Vector3(0, 0.9, 0))

func _process(delta: float) -> void:
	# Procedural movement/weapon animation (works for bots and third-person).
	_recoil = move_toward(_recoil, 0.0, delta * 5.5)
	_hit_pulse = move_toward(_hit_pulse, 0.0, delta * 6.0)
	var moving := _on_floor and _move_speed > 0.25
	if moving:
		_bob_time += delta * (4.0 + _move_speed * 1.25)
	var bob_amt := clampf(_move_speed / 6.0, 0.0, 1.0) if _on_floor else 0.0
	var bob_y := sin(_bob_time * 2.0) * 0.022 * bob_amt
	position.y = bob_y
	rotation.z = lerpf(rotation.z, -_lean * 0.09, clampf(delta * 10.0, 0.0, 1.0))
	var pulse := _hit_pulse * _hit_pulse
	scale = Vector3(1.0 + pulse * 0.07, 1.0 - pulse * 0.10, 1.0 + pulse * 0.07)
	if _gun_stalk != null:
		_gun_stalk.position.z = _recoil * 0.085
		_gun_stalk.rotation.x = _aim_pitch - _recoil * 0.14

func play_recoil(amount := 1.0) -> void:
	_recoil = minf(1.6, _recoil + amount)

func play_hit_pulse() -> void:
	_hit_pulse = 1.0

func set_motion(velocity: Vector3, on_floor: bool) -> void:
	_move_speed = Vector2(velocity.x, velocity.z).length()
	_on_floor = on_floor
	if get_parent() is Node3D:
		var local := (get_parent() as Node3D).global_transform.basis.inverse() * velocity
		_lean = clampf(local.x / 6.0, -1.2, 1.2)

func _mesh(mesh: PrimitiveMesh, part_name: String, material: Material) -> MeshInstance3D:
	return _mesh_child(mesh, part_name, material, self)

func _mesh_child(mesh: PrimitiveMesh, part_name: String, material: Material, parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = material
	parent.add_child(mi)
	return mi

func _socket(socket_name: String, at: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = socket_name
	m.position = at
	add_child(m)
	return m

## Re-tint the whole model (call when the player is painted — ADR-0006).
## A slight self-illumination keeps the color readable in bright interiors.
func set_color(color: Color) -> void:
	if _tint_material != null:
		_tint_material.albedo_color = color
		_tint_material.emission_enabled = true
		_tint_material.emission = color * 0.22

## Eye state: black at rest, red while a bot targets (the original game's
## lock-on tell). The glow makes it readable at distance.
func set_eye_targeting(targeting: bool) -> void:
	if _eye_material == null:
		return
	var color := EYE_TARGETING if targeting else EYE_BLACK
	_eye_material.albedo_color = color
	_eye_material.emission = color * 0.5

func is_eye_red() -> bool:
	return _eye_material != null and _eye_material.albedo_color.r > 0.5

## Point the eye at a world-space position (bots: their current target).
func aim_eye(world_position: Vector3) -> void:
	if _eye_mount != null:
		_eye_mount.look_at(world_position, Vector3.UP)

## Reset the eye to face forward.
func reset_eye() -> void:
	if _eye_mount != null:
		_eye_mount.rotation = Vector3.ZERO

## Tilt the gun stalk with the aim pitch (radians, + = up). The body
## inherits yaw from the player; pitch lives on the camera pivot, so the
## controller pushes it here every frame.
func set_aim_pitch(pitch: float) -> void:
	_aim_pitch = pitch
	if _gun_stalk != null:
		_gun_stalk.rotation.x = pitch

## Show/hide the eye assembly. The local player hides it in first person —
## the camera sits right behind the mount and the eye would block the view.
func set_eye_visible(visible: bool) -> void:
	if _eye_mount != null:
		_eye_mount.visible = visible