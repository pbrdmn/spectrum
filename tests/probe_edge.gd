extends Node3D
## Visual probe for edge cases: balls contacting object edges, passing
## edges, and hitting ramps. Screenshots expose mid-air / tilted splats.
## Not part of the test suite.

var _cam: Camera3D

func _ready() -> void:
	var ambient := Environment.new()
	ambient.background_mode = 1
	ambient.background_color = Color(0.1, 0.1, 0.12)
	ambient.ambient_light_source = 2
	ambient.ambient_light_color = Color(0.6, 0.6, 0.65)
	ambient.ambient_light_energy = 1.0
	var env := WorldEnvironment.new()
	env.environment = ambient
	add_child(env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -30, 0)
	add_child(light)

	# Floor + back wall.
	_static_box(Vector3(0, -0.5, 0), Vector3(30, 1, 30), Color(0.42, 0.43, 0.45))
	_static_box(Vector3(0, 3, -8), Vector3(30, 7, 1), Color(0.88, 0.88, 0.85))

	# Crate: 2 x 1.5 x 2 at origin (top y=1.5, front z=1, back z=-1).
	_static_box(Vector3(0, 0.75, 0), Vector3(2, 1.5, 2), Color(0.55, 0.57, 0.62))

	# Ramp: 4 x 0.4 x 3 slab rotated 20 deg about X, to the right.
	_static_box_rot(Vector3(5, 1.0, 0), Vector3(4, 0.4, 3), deg_to_rad(20),
		Color(0.5, 0.55, 0.6))

	var _c := Camera3D.new()
	_cam = _c
	_cam.name = "ProbeCam"
	_cam.current = true
	add_child(_cam)
	# View from behind/above the crate: the back edge + mid-air splats in
	# frame against floor and wall.
	_cam.position = Vector3(3.5, 3.0, -4.5)
	_cam.look_at(Vector3(0, 1.2, -0.5), Vector3.UP)

	# 1. Head-on at crate front face (control).
	_launch(Vector3(0, 1.0, 3.0), Vector3(0, 0, -1), Color(1, 0.2, 0.2))
	# 2. Head-on at the crate's TOP-FRONT edge (45-ish deg dive).
	_launch(Vector3(0, 2.5, 2.5), Vector3(0, -1, -1.5), Color(1, 0.8, 0.2))
	# 3. Rolls off the crate TOP toward the BACK edge, leaving the surface:
	#    contact at the edge, travel pointing away -> raycast miss case.
	_launch(Vector3(0, 1.62, 0.5), Vector3(0, -0.3, -1), Color(0.2, 0.8, 1))
	# 4. Head-on at the wall (control).
	_launch(Vector3(-6, 1.5, -2.0), Vector3(0, 0, -1), Color(0.4, 1, 0.3))
	# 5. Perpendicular onto the ramp face.
	_launch(Vector3(5, 3.2, 1.6), Vector3(0, -0.94, -0.34), Color(0.8, 0.4, 1))
	# 6. Tangential graze: horizontal ball at top-edge height skims the
	#    crate's top edge — the straight ray used to miss and the splat
	#    hung in mid-air. The fan should find the top surface instead.
	_launch(Vector3(0, 1.62, 2.2), Vector3(0, 0, -1), Color(1, 1, 1))

	await get_tree().create_timer(2.5).timeout
	var splats := get_node_or_null("Splats")
	if splats != null:
		for s in splats.get_children():
			var mi := s as MeshInstance3D
			if mi == null:
				continue
			print("SPLAT pos=", mi.global_position,
				" normal=", mi.global_basis.z,
				" size=", (mi.mesh as QuadMesh).size if mi.mesh is QuadMesh else "?")
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/edge-shot.png")
	_cam.position = Vector3(-3.0, 2.6, -4.0)
	_cam.look_at(Vector3(0, 1.2, -0.5), Vector3.UP)
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/edge-shot2.png")
	get_tree().quit()

func _launch(pos: Vector3, dir: Vector3, color: Color) -> void:
	var ball := Paintball.new()
	ball.paint_color = color
	ball.position = pos
	add_child(ball)
	ball.linear_velocity = dir.normalized() * 10.0

func _static_box(pos: Vector3, size: Vector3, color: Color) -> void:
	_static_box_rot(pos, size, 0.0, color)

func _static_box_rot(pos: Vector3, size: Vector3, rot_x: float, color: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	body.rotation.x = rot_x
	add_child(body)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material_override = mat
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)