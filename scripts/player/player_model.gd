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

## Marker the projectile spawner uses (world-space muzzle position).
var muzzle: Marker3D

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

	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(0.95, 0.95, 0.95)
	eye_material.roughness = 0.3

	var gun_material := StandardMaterial3D.new()
	gun_material.albedo_color = Color(0.2, 0.2, 0.22)
	gun_material.roughness = 0.8

	var pupil_material := StandardMaterial3D.new()
	pupil_material.albedo_color = Color(0.05, 0.05, 0.08)

	# --- body: the pill ------------------------------------------------------
	var body := _mesh(CapsuleMesh.new(), "Body", _tint_material)
	body.mesh.radius = 0.4
	body.mesh.height = 1.3
	body.position = Vector3(0, 0.95, 0)

	# --- eye stalk -----------------------------------------------------------
	var eye_stalk := Node3D.new()
	eye_stalk.name = "EyeStalk"
	eye_stalk.position = Vector3(0, 1.6, 0)
	add_child(eye_stalk)

	var eye_arm := _mesh_child(CylinderMesh.new(), "Arm", eye_material, eye_stalk)
	eye_arm.mesh.height = 0.45
	eye_arm.mesh.top_radius = 0.05
	eye_arm.mesh.bottom_radius = 0.05
	eye_arm.position = Vector3(0, 0.225, 0)

	var eye := _mesh_child(SphereMesh.new(), "Eye", eye_material, eye_stalk)
	eye.mesh.radius = 0.16
	eye.position = Vector3(0, 0.5, 0.05)

	var pupil := _mesh_child(SphereMesh.new(), "Pupil", pupil_material, eye_stalk)
	pupil.mesh.radius = 0.07
	pupil.position = Vector3(0, 0.5, 0.17)

	# --- gun stalk (points forward, -Z — the player's facing direction) ------
	var gun_stalk := Node3D.new()
	gun_stalk.name = "GunStalk"
	gun_stalk.position = Vector3(0.25, 1.1, 0.0)
	add_child(gun_stalk)

	var gun_arm := _mesh_child(CylinderMesh.new(), "Arm", _tint_material, gun_stalk)
	gun_arm.mesh.height = 0.45
	gun_arm.mesh.top_radius = 0.06
	gun_arm.mesh.bottom_radius = 0.06
	gun_arm.rotation = Vector3(-1.1, 0, 0.35)  # angled forward (-Z) and outward
	gun_arm.position = Vector3(0.05, 0.05, -0.12)

	var gun := _mesh_child(BoxMesh.new(), "Gun", gun_material, gun_stalk)
	gun.mesh.size = Vector3(0.14, 0.18, 0.55)
	gun.position = Vector3(0.12, -0.08, -0.42)

	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.12, -0.08, -0.72)
	gun_stalk.add_child(muzzle)

	# --- cosmetic sockets (ADR-0010) ----------------------------------------
	socket_back = _socket("SocketBack", Vector3(0, 1.1, -0.42))
	socket_head = _socket("SocketHead", Vector3(0, 1.75, 0))
	socket_hand = _socket("SocketHand", Vector3(-0.42, 1.0, 0.1))
	socket_aura = _socket("SocketAura", Vector3(0, 0.9, 0))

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
func set_color(color: Color) -> void:
	if _tint_material != null:
		_tint_material.albedo_color = color