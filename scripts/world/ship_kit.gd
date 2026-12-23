class_name ShipKit
## Shared low-level geometry helpers for the 2001-inspired ship maps and
## props. Geometry is generated into SurfaceTools (visuals) and returned as
## triangle soups for merged concave colliders.

static func begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

static func _quad(st: SurfaceTool, tf: Transform3D, pts: Array,
		normal_local: Vector3) -> PackedVector3Array:
	var n := (tf.basis * normal_local).normalized()
	var world := []
	for p in pts:
		world.append(tf * p)
	# Godot's front-face winding is clockwise seen from the front; our
	# point lists are authored CCW from outside, so reverse the triangles.
	for idx in [0, 2, 1, 0, 3, 2]:
		var v: Vector3 = world[idx]
		st.set_normal(n)
		st.add_vertex(v)
	return PackedVector3Array([
		world[0], world[2], world[1], world[0], world[3], world[2]])

static func add_box(st: SurfaceTool, tf: Transform3D,
		size: Vector3) -> PackedVector3Array:
	var h := size * 0.5
	var p000 := Vector3(-h.x, -h.y, -h.z)
	var p100 := Vector3(h.x, -h.y, -h.z)
	var p010 := Vector3(-h.x, h.y, -h.z)
	var p110 := Vector3(h.x, h.y, -h.z)
	var p001 := Vector3(-h.x, -h.y, h.z)
	var p101 := Vector3(h.x, -h.y, h.z)
	var p011 := Vector3(-h.x, h.y, h.z)
	var p111 := Vector3(h.x, h.y, h.z)
	var faces := []
	faces.append_array(_quad(st, tf, [p100, p110, p111, p101], Vector3.RIGHT))
	faces.append_array(_quad(st, tf, [p001, p011, p010, p000], Vector3.LEFT))
	faces.append_array(_quad(st, tf, [p010, p011, p111, p110], Vector3.UP))
	faces.append_array(_quad(st, tf, [p000, p100, p101, p001], Vector3.DOWN))
	faces.append_array(_quad(st, tf, [p001, p101, p111, p011], Vector3.BACK))
	faces.append_array(_quad(st, tf, [p000, p010, p110, p100], Vector3.FORWARD))
	return faces

static func box_faces(tf: Transform3D, size: Vector3) -> PackedVector3Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return add_box(st, tf, size)

static func add_prism(st: SurfaceTool, tf: Transform3D, radius: float,
		height: float, sides := 8, y_offset := 0.0) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var hh := height * 0.5
	var top := []
	var bot := []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		var x := cos(a) * radius
		var z := sin(a) * radius
		top.append(tf * Vector3(x, hh + y_offset, z))
		bot.append(tf * Vector3(x, -hh + y_offset, z))
	var center_top: Vector3 = tf * Vector3(0, hh + y_offset, 0)
	var center_bot: Vector3 = tf * Vector3(0, -hh + y_offset, 0)
	var up_n := (tf.basis * Vector3.UP).normalized()
	var down_n := -up_n
	# Top fan (CCW seen from above -> +Y normal).
	for i in sides:
		var j := (i + 1) % sides
		var a: Vector3 = top[i]
		var b: Vector3 = top[j]
		for v in [center_top, a, b]:
			st.set_normal(up_n)
			st.add_vertex(v)
		faces.append_array([center_top, a, b])
	# Bottom fan (reverse winding -> -Y normal).
	for i in sides:
		var j := (i + 1) % sides
		var a: Vector3 = bot[i]
		var b: Vector3 = bot[j]
		for v in [center_bot, b, a]:
			st.set_normal(down_n)
			st.add_vertex(v)
		faces.append_array([center_bot, b, a])
	# Side quads.
	for i in sides:
		var j := (i + 1) % sides
		var b0: Vector3 = bot[i]
		var t0: Vector3 = top[i]
		var t1: Vector3 = top[j]
		var b1: Vector3 = bot[j]
		var mid_a := TAU * (float(i) + 0.5) / float(sides)
		var n := (tf.basis * Vector3(cos(mid_a), 0, sin(mid_a))).normalized()
		for v in [b0, t1, t0, b0, b1, t1]:
			st.set_normal(n)
			st.add_vertex(v)
		faces.append_array([b0, t1, t0, b0, b1, t1])
	return faces

static func plane_faces(tf: Transform3D, size: Vector2) -> PackedVector3Array:
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var a := tf * Vector3(-hx, 0, -hz)
	var b := tf * Vector3(hx, 0, -hz)
	var c := tf * Vector3(hx, 0, hz)
	var d := tf * Vector3(-hx, 0, hz)
	return PackedVector3Array([a, c, b, a, d, c])
