class_name Splat
## Paint splats on level geometry and objects (author request).
##
## A splat is an oriented, alpha-scissored quad placed on the hit surface,
## tinted with the paintball's color. Quads (not Decal nodes) keep this
## working on the Compatibility renderer used for web builds. The splat
## texture is generated procedurally once; materials are cached per color;
## the pool is capped (oldest removed first) so matches stay bounded.

const MAX_SPLATS := 150
const SURFACE_OFFSET := 0.02

static var _splat_texture: ImageTexture = null
static var _materials: Dictionary = {}

## `travel_dir` is the ball's velocity direction at impact (zero = no
## elongation). The splat lies flush on the surface (quad front along the
## surface normal) and is shaped by the impact angle: round when the ball
## hits head-on, stretched oval along the travel direction when it grazes.
static func spawn(parent: Node, pos: Vector3, normal: Vector3, color: Color,
		size := 0.7, travel_dir := Vector3.ZERO) -> void:
	if parent == null:
		return
	var container := parent.get_node_or_null("Splats") as Node3D
	if container == null:
		container = Node3D.new()
		container.name = "Splats"
		parent.add_child(container)

	# Cap the pool: remove the oldest splats first.
	var excess := container.get_child_count() - (MAX_SPLATS - 1)
	for i in excess:
		container.get_child(i).queue_free()

	var mi := MeshInstance3D.new()
	mi.name = "Splat"
	var quad := QuadMesh.new()
	mi.mesh = quad
	mi.material_override = _get_material(color)
	container.add_child(mi)

	var n := normal.normalized()
	if n.length_squared() < 0.001:
		n = Vector3.UP
	mi.global_position = pos + n * SURFACE_OFFSET
	# Orient the quad's front (+Z) along the surface normal: flush on it.
	var up := Vector3.UP
	if absf(n.dot(Vector3.UP)) > 0.99:
		up = Vector3.FORWARD
	mi.look_at_from_position(mi.global_position, mi.global_position - n, up)

	# Shape by impact angle: align the quad's local +Y with the travel
	# direction projected onto the surface, then stretch along it.
	var stretch := 1.0
	if travel_dir.length_squared() > 0.001:
		var travel := travel_dir.normalized()
		var projected := travel - n * travel.dot(n)
		if projected.length_squared() > 0.001:
			var a := mi.global_basis.y.normalized()
			var b := projected.normalized()
			var ang := acos(clampf(a.dot(b), -1.0, 1.0))
			if a.cross(b).dot(n) < 0.0:
				ang = -ang
			ang += randf_range(-0.2, 0.2)  # slight organic jitter
			mi.rotate_object_local(Vector3(0, 0, 1), ang)
		# Head-on impact (travel along -normal): round. Grazing: oval.
		var cos_impact := absf(travel.dot(-n))
		stretch = clampf(1.0 / maxf(cos_impact, 0.4), 1.0, 2.6)

	var s := size * randf_range(0.8, 1.25)
	quad.size = Vector2(s, s * stretch)

## Procedural splat texture: an irregular blob with droplets and specks.
## Generated once, white RGB (tinted by the per-color material).
static func _get_texture() -> ImageTexture:
	if _splat_texture != null:
		return _splat_texture
	var size := 64
	var center := float(size) / 2.0
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var seed_a := randf() * TAU
	var seed_b := randf() * TAU
	var seed_c := randf() * TAU
	for y in size:
		for x in size:
			var dx := float(x) - center + 0.5
			var dy := float(y) - center + 0.5
			var r := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var edge := 19.0 * (1.0 + 0.30 * sin(angle * 3.0 + seed_a)
				+ 0.18 * sin(angle * 7.0 + seed_b)
				+ 0.12 * sin(angle * 11.0 + seed_c))
			var alpha := 0.0
			if r < edge:
				alpha = 1.0
			elif r < edge + 2.0:
				alpha = 1.0 - (r - edge) / 2.0
			img.set_pixel(x, y, Color(1, 1, 1, alpha))
	# Droplets around the main blob.
	for i in 5:
		var da := randf() * TAU
		var dist := randf_range(22.0, 29.0)
		var cx := center + cos(da) * dist
		var cy := center + sin(da) * dist
		var radius := randf_range(1.5, 3.5)
		for y in size:
			for x in size:
				var dx := float(x) - cx
				var dy := float(y) - cy
				if dx * dx + dy * dy <= radius * radius:
					img.set_pixel(x, y, Color(1, 1, 1, 1))
	# A few specks.
	for i in 8:
		var sx := int(randf() * size)
		var sy := int(randf() * size)
		img.set_pixel(sx, sy, Color(1, 1, 1, 1))
	_splat_texture = ImageTexture.create_from_image(img)
	return _splat_texture

static func _get_material(color: Color) -> StandardMaterial3D:
	if _materials.has(color):
		return _materials[color]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = _get_texture()
	mat.roughness = 0.8
	mat.alpha_scissor_threshold = 0.4
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_materials[color] = mat
	return mat