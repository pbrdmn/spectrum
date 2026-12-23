class_name Splat
## Paint splats on level geometry and objects (author request).
##
## A splat is an oriented, alpha-blended quad placed on the hit surface,
## tinted with the paintball's color. Quads (not Decal nodes) keep this
## working on the Compatibility renderer used for web builds. The splat
## texture is generated procedurally once; materials are cached per color;
## the pool is capped (oldest removed first) so matches stay bounded.
##
## Splats never hang past an object's edge: when the hit body has a box
## collision shape, the quad is shrunk and slid to stay inside it.

const MAX_SPLATS := 220
const SURFACE_OFFSET := 0.02
const EDGE_MARGIN := 0.02
const MIN_HALF := 0.05

static var _splat_texture: ImageTexture = null
static var _materials: Dictionary = {}

## `travel_dir` is the ball's velocity direction at impact (zero = no
## elongation). The splat lies flush on the surface (quad front along the
## surface normal) and is shaped by the impact angle: round when the ball
## hits head-on, stretched oval along the travel direction when it grazes.
static func spawn(parent: Node, pos: Vector3, normal: Vector3, color: Color,
		size := 0.7, travel_dir := Vector3.ZERO, body: Node = null) -> void:
	if parent == null:
		return

	var n := normal.normalized()
	if n.length_squared() < 0.001:
		n = Vector3.UP

	# Explicit orthonormal basis (no look_at — its axis conventions proved
	# unpredictable): local Z = surface normal (quad lies flush), local X =
	# travel direction projected onto the surface (the stretch axis),
	# local Y = Z x X.
	var x := Vector3.ZERO
	if travel_dir.length_squared() > 0.001:
		var t := travel_dir.normalized()
		x = t - n * t.dot(n)
	if x.length_squared() < 0.0001:
		x = n.cross(Vector3.UP)
		if x.length_squared() < 0.0001:
			x = n.cross(Vector3.RIGHT)
	x = x.normalized()
	var y := n.cross(x)

	# Shape by impact angle: head-on (travel along -normal) -> round;
	# grazing -> stretched along the travel direction.
	var stretch := 1.0
	if travel_dir.length_squared() > 0.001:
		var cos_impact := absf(travel_dir.normalized().dot(-n))
		stretch = clampf(1.0 / maxf(cos_impact, 0.4), 1.0, 2.6)
	var s := size * randf_range(0.8, 1.25)
	var half := Vector2(s * stretch, s) * 0.5

	# Keep the quad on the object: shrink and slide it inside the hit
	# body's box so it never hangs past an edge (an overhanging splat
	# reads as paint floating in mid-air). Bodies without a box shape
	# (e.g. players) are left unclamped.
	var shift := Vector3.ZERO
	if body != null:
		var box := _get_box(body)
		if box != null:
			var tf := box.global_transform
			var inv := tf.basis.inverse()
			var p := inv * (pos - tf.origin)
			var bh: Vector3 = (box.shape as BoxShape3D).size * 0.5
			for axis in 2:
				var d := x if axis == 0 else y
				var dl := inv * d
				var t_plus := 1e9
				var t_minus := 1e9
				for a in 3:
					# Distances from the contact point to the box boundary
					# along +d / -d (exit through whichever face first).
					if dl[a] > 0.0001:
						t_plus = minf(t_plus, (bh[a] - p[a]) / dl[a])
						t_minus = minf(t_minus, (bh[a] + p[a]) / dl[a])
					elif dl[a] < -0.0001:
						t_plus = minf(t_plus, (bh[a] + p[a]) / -dl[a])
						t_minus = minf(t_minus, (bh[a] - p[a]) / -dl[a])
				var h := half[axis]
				if h > minf(t_plus, t_minus) - EDGE_MARGIN:
					h = minf(half[axis], (t_plus + t_minus) * 0.5 - EDGE_MARGIN)
				if h < MIN_HALF:
					return  # contact right at an edge: too small to read
				# Slide the center along the quad axis while staying inside.
				shift += d * clampf(0.0, -t_minus + h, t_plus - h)
				half[axis] = h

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
	# Paint is flush with the surface — it must not cast a shadow blob.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	container.add_child(mi)

	mi.global_transform = Transform3D(Basis(x, y, n),
		pos + n * SURFACE_OFFSET + shift)
	quad.size = half * 2.0

## The body's box collision shape (the map is all boxes), or null.
static func _get_box(body: Node) -> CollisionShape3D:
	for child in body.get_children():
		if child is CollisionShape3D and (child.shape as BoxShape3D) != null:
			return child
	return null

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
	# Faint self-illumination (v0.10.2): paint stays readable on darker
	# surfaces and in unlit corners without blowing out the mood — under
	# Forward+ bloom thresholds this barely registers, it is a legibility
	# floor, not a light source.
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.22
	# Alpha BLEND, not alpha scissor: scissor thresholds are ignored by the
	# gl_compatibility renderer this project runs (splats rendered as solid
	# squares). Blend also keeps the texture's 2px edge falloff as soft,
	# organic splat edges.
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_materials[color] = mat
	return mat