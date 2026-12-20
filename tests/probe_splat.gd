extends Node3D
## Visual probe: fires paintballs at a wall and floor from several angles so
## the splat orientation/flushness can be inspected in a screenshot.
## Not part of the test suite.

var _cam: Camera3D

func _ready() -> void:
	var ambient := Environment.new()
	ambient.background_mode = 1  # custom color (see ship_deck_map for enum notes)
	ambient.background_color = Color(0.1, 0.1, 0.12)
	ambient.ambient_light_source = 2  # color
	ambient.ambient_light_color = Color(0.6, 0.6, 0.65)
	ambient.ambient_light_energy = 1.0
	var env := WorldEnvironment.new()
	env.environment = ambient
	add_child(env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -30, 0)
	add_child(light)

	# Floor + wall (wall faces +Z, toward the camera).
	_static_box(Vector3(0, -0.5, 0), Vector3(24, 1, 24), Color(0.42, 0.43, 0.45))
	_static_box(Vector3(0, 3, -6), Vector3(24, 7, 1), Color(0.88, 0.88, 0.85))

	_cam = Camera3D.new()
	_cam.name = "ProbeCam"
	_cam.current = true
	add_child(_cam)
	# Grazing view along the wall so any protrusion/parallax is obvious.
	_cam.position = Vector3(9, 2.2, 2)
	_cam.look_at(Vector3(-2, 1.6, -6), Vector3.UP)

	# Balls: head-on at the wall, grazing at the wall, head-on at the floor.
	_launch(Vector3(0, 2.0, 0), Vector3(0, 0, -1), Color(1, 0.2, 0.2))
	_launch(Vector3(-6, 2.2, -2), Vector3(0.2, 0, -1).normalized(), Color(0.2, 0.8, 1))
	_launch(Vector3(3, 3.5, 2), Vector3(0, -1, 0), Color(0.4, 1, 0.3))

	# Let the balls land, then save viewport screenshots and quit.
	await get_tree().create_timer(2.0).timeout
	var splats := get_node_or_null("Splats")
	if splats != null:
		for s in splats.get_children():
			var mi := s as MeshInstance3D
			if mi == null:
				continue
			print("SPLAT pos=", mi.global_position,
				" basis_z=", mi.global_basis.z,
				" basis_y=", mi.global_basis.y,
				" size=", (mi.mesh as QuadMesh).size if mi.mesh is QuadMesh else "?")
	# View 1: grazing along the wall (protrusion/parallax check).
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/splat-shot.png")
	# View 2: straight-on at the wall (splat shape check).
	_cam.position = Vector3(0, 2.0, 2.0)
	_cam.look_at(Vector3(0, 2.0, -6), Vector3.UP)
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/splat-shot2.png")
	# View 3: close-up on the head-on wall splat — should read as a round
	# irregular blob, not a solid rectangle.
	_cam.position = Vector3(0, 1.1, -3.6)
	_cam.look_at(Vector3(0, 0.88, -6), Vector3.UP)
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/splat-shot3.png")
	get_tree().quit()

func _launch(pos: Vector3, dir: Vector3, color: Color) -> void:
	var ball := Paintball.new()
	ball.paint_color = color
	ball.position = pos
	add_child(ball)
	ball.linear_velocity = dir * 12.0

func _static_box(pos: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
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