class_name ArenaMap

const Maps := preload("res://scripts/world/map_registry.gd")
const Kit := preload("res://scripts/world/ship_kit.gd")
## 2001-inspired octagonal ship arenas. Two maps share one construction kit:
##   • discovery — white-paneled centrifuge atrium, central monolith, four
##     raised galleries, HAL-red sensor eyes
##   • podbay — darker EVA hangar, four pods, north/south gantry catwalks,
##     Jupiter vista
##
## Rendering is batched: all static geometry is merged into one mesh per
## material (a handful of draw calls) and one concave trimesh collider.
## Paintable props are individual bodies with merged visuals/collision.

const MAP_NAME := "the ship"
const RADIUS := 44.0
const SIDES := 8
const WALL_H := 5.2

# --------------------------------------------------------------- helpers ----

class MeshAssembler:
	extends RefCounted
	var tools := {}
	var order: Array = []
	func tool(key: String) -> SurfaceTool:
		if not tools.has(key):
			tools[key] = Kit.begin()
			order.append(key)
		return tools[key]
	func box(key: String, center: Vector3, size: Vector3,
			rot := Vector3.ZERO) -> PackedVector3Array:
		return box_tf(key, Transform3D(Basis.from_euler(rot), center), size)
	func box_tf(key: String, tf: Transform3D, size: Vector3) -> PackedVector3Array:
		return Kit.add_box(tool(key), tf, size)
	func prism(key: String, center: Vector3, radius: float, height: float,
			sides := 8, yaw := 0.0) -> PackedVector3Array:
		var tf := Transform3D(Basis(Vector3.UP, yaw), center)
		return Kit.add_prism(tool(key), tf, radius, height, sides)
	func commit(materials: Dictionary) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for key in order:
			var st: SurfaceTool = tools[key]
			st.commit(mesh)
			var idx := mesh.get_surface_count() - 1
			var mat: Material = materials.get(key)
			if mat != null and idx >= 0:
				mesh.surface_set_material(idx, mat)
		return mesh

class Ctx:
	extends RefCounted
	var map: Node3D
	var def: Dictionary
	var mats: Dictionary
	var asm := MeshAssembler.new()
	var col_faces := PackedVector3Array()
	var footprints: Array = []
	var props: Array = []
	var ramps: Array = []

	func add_box(key: String, center: Vector3, size: Vector3, yaw := 0.0,
			collide := true, record := false, wall := false) -> void:
		var tf := Transform3D(Basis(Vector3.UP, yaw), center)
		var faces := asm.box_tf(key, tf, size)
		if collide:
			col_faces.append_array(faces)
		if record:
			footprints.append({"center": center, "size": size, "yaw": yaw,
				"wall": wall})

	func add_prism(key: String, center: Vector3, radius: float,
			height: float, yaw := 0.0, collide := true,
			record := false, sides := 8) -> void:
		var faces := asm.prism(key, center, radius, height, sides, yaw)
		if collide:
			col_faces.append_array(faces)
		if record:
			footprints.append({"center": center,
				"size": Vector3(radius * 1.7, height, radius * 1.7),
				"yaw": yaw, "wall": false})

	func add_ramp(base: Vector3, yaw: float, width: float, run: float,
			rise: float) -> void:
		var slope := atan2(rise, run)
		ramps.append(rad_to_deg(slope))
		var length := sqrt(run * run + rise * rise)
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		# Basis: local Z runs up the slope (base -> deck), local Y is the
		# ramp's upward normal, local X is the horizontal side tangent.
		var z_axis := Vector3(cos(yaw) * cos(slope), sin(slope),
			sin(yaw) * cos(slope)).normalized()
		var x_axis := Vector3(sin(yaw), 0.0, -cos(yaw)).normalized()
		var y_axis := z_axis.cross(x_axis).normalized()
		var b := Basis(x_axis, y_axis, z_axis)
		var thick := 0.3
		var mid := base + dir * (run / 2.0) + Vector3.UP * (rise / 2.0)
		var center := mid - y_axis * (thick * 0.5)
		var tf := Transform3D(b, center)
		var size := Vector3(width, thick, length)
		col_faces.append_array(asm.box_tf("trim", tf, size))
		# Side rails: sit on the deck surface, follow the slope.
		for side in [-1.0, 1.0]:
			var off: Vector3 = x_axis * (float(side) * (width / 2.0)) \
				+ y_axis * (thick * 0.5 + 0.45)
			var rail_tf := Transform3D(b, center + off)
			var rail_size := Vector3(0.14, 0.9, length)
			col_faces.append_array(asm.box_tf("trim", rail_tf, rail_size))
		# Footprint covers the horizontal run only (flush at the deck edge);
		# the sloped top box's physical length is longer than its run.
		footprints.append({"center": base + dir * (run / 2.0)
			+ Vector3(0, rise * 0.5, 0),
			"size": Vector3(width + 0.2, rise + 0.4, run + 0.05),
			"yaw": PI / 2.0 - yaw, "wall": false})

	func add_deck(center: Vector3, sx: float, sz: float, rise: float,
			ramp_yaw: float, ramp_width := 5.0, run := 5.5) -> void:
		var dc := Vector3(center.x, rise / 2.0, center.z)
		add_box("panel", dc, Vector3(sx, rise, sz), 0.0, true, true)
		asm.box("trim", Vector3(center.x, rise + 0.015, center.z),
			Vector3(sx + 0.12, 0.05, sz + 0.12))
		var dir := Vector3(cos(ramp_yaw), 0.0, sin(ramp_yaw))
		var half_along := absf(dir.x) * sx * 0.5 + absf(dir.z) * sz * 0.5
		var attach := Vector3(center.x, 0.0, center.z) - dir * half_along
		var base := attach - dir * run
		add_ramp(base, ramp_yaw, ramp_width, run, rise)
		# Railings around the deck perimeter, split around the ramp mouth.
		var y := rise + 0.5
		var th := 0.14
		var attach_side := ""
		if dir.x > 0.5:
			attach_side = "west"
		elif dir.x < -0.5:
			attach_side = "east"
		elif dir.z > 0.5:
			attach_side = "north"
		else:
			attach_side = "south"
		var half_w := ramp_width * 0.5
		# West / east rails.
		for side in ["west", "east"]:
			var x := center.x + (-sx * 0.5 + th * 0.5 if side == "west" \
				else sx * 0.5 - th * 0.5)
			if side == attach_side:
				var seg := (sz - ramp_width) * 0.5
				for sgn in [-1.0, 1.0]:
					var zc: float = center.z + sgn * (half_w + seg * 0.5)
					add_box("trim", Vector3(x, y, zc), Vector3(th, 1.0, seg),
						0.0, true, false)
			else:
				add_box("trim", Vector3(x, y, center.z),
					Vector3(th, 1.0, sz), 0.0, true, false)
		# North / south rails.
		for side in ["north", "south"]:
			var z := center.z + (-sz * 0.5 + th * 0.5 if side == "north" \
				else sz * 0.5 - th * 0.5)
			if side == attach_side:
				var seg := (sx - ramp_width) * 0.5
				for sgn in [-1.0, 1.0]:
					var xc: float = center.x + sgn * (half_w + seg * 0.5)
					add_box("trim", Vector3(xc, y, z), Vector3(seg, 1.0, th),
						0.0, true, false)
			else:
				add_box("trim", Vector3(center.x, y, z),
					Vector3(sx, 1.0, th), 0.0, true, false)

	func add_prop(kind: String, pos: Vector3, yaw: float,
			opts := {}) -> Prop:
		if not bool(opts.get("force", false)) \
				and not bool(opts.get("mounted", false)):
			var fp := ArenaMap._prop_footprint(kind, pos, yaw, opts)
			if fp.is_empty() or not ArenaMap._fits_clear(fp, footprints):
				return null
		var prop := Prop.new()
		prop.prop_id = props.size()
		prop.kind_name = kind
		map.add_child(prop)
		prop.position = pos
		prop.rotation.y = yaw
		var pm := prop.make_materials(opts.get("primary", Prop.BASE_PRIMARY),
			opts.get("secondary", Prop.BASE_SECONDARY))
		ArenaMap._build_prop(prop, pm, kind, yaw, opts)
		props.append(prop)
		var fp2 := ArenaMap._prop_footprint(kind, pos, yaw, opts)
		if not fp2.is_empty() and not bool(opts.get("mounted", false)):
			footprints.append(fp2)
		return prop

# --------------------------------------------------------------- material ---

static func _mat(color: Color, roughness := 0.85, emission := Color.BLACK,
		emission_energy := 0.0, cull_disabled := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	if cull_disabled:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _make_materials(def: Dictionary) -> Dictionary:
	var dark := String(def.get("id", "discovery")) == "podbay"
	var floor_c := Color(0.16, 0.17, 0.2) if dark else Color(0.56, 0.58, 0.62)
	var wall_c := Color(0.47, 0.49, 0.53) if dark else Color(0.86, 0.87, 0.89)
	var panel_c := Color(0.38, 0.40, 0.45) if dark else Color(0.75, 0.77, 0.8)
	var trim_c := Color(0.07, 0.075, 0.09) if dark else Color(0.20, 0.22, 0.26)
	var accent_c := Color(0.84, 0.83, 0.78) if dark else Color(0.10, 0.11, 0.14)
	return {
		"floor": _mat(floor_c, 0.9),
		"wall": _mat(wall_c, 0.8),
		"panel": _mat(panel_c, 0.82),
		"trim": _mat(trim_c, 0.75),
		"accent": _mat(accent_c, 0.7),
		"hull": _mat(Color(0.52, 0.54, 0.58) if dark else Color(0.68, 0.7, 0.73), 0.65),
		"dark": _mat(Color(0.02, 0.022, 0.03), 0.55),
		"emissive": _mat(Color(0.86, 0.91, 1.0), 0.4,
			Color(0.62, 0.75, 1.0), 1.5),
		"red": _mat(Color(1.0, 0.18, 0.12), 0.35, Color(1.0, 0.08, 0.05), 2.0),
		"hazard": _mat(Color(0.85, 0.64, 0.1), 0.6,
			Color(0.8, 0.5, 0.05), 0.25),
		"glass": _mat(Color(0.03, 0.07, 0.13), 0.12,
			Color(0.06, 0.14, 0.3), 0.6),
	}

# ----------------------------------------------------------- shell / env ----

static func _build_shell(ctx: Ctx, wall_h := WALL_H, thick := 1.6) -> void:
	var r := RADIUS
	# Octagonal floor slab (top surface at y=0).
	var floor_faces := ctx.asm.prism("floor", Vector3(0, -0.5, 0),
		r + 0.45, 1.0, SIDES, PI / 8.0)
	ctx.col_faces.append_array(floor_faces)
	# Outer octagon walls.
	var chord := 2.0 * r * sin(PI / SIDES)
	var apothem := r * cos(PI / SIDES)
	for i in SIDES:
		var theta := TAU * float(i) / float(SIDES)
		var c := Vector3(cos(theta) * apothem, wall_h * 0.5,
			sin(theta) * apothem)
		var yaw := PI / 2.0 - theta
		ctx.add_box("wall", c, Vector3(chord * 1.06, wall_h, thick),
			yaw, true, true, true)
		# Base and cornice trims on the inner face.
		var inner_r := apothem - thick * 0.5 - 0.05
		var trim_c := Vector3(cos(theta) * inner_r, 0.22,
			sin(theta) * inner_r)
		ctx.asm.box("trim", trim_c, Vector3(chord * 1.02, 0.42, 0.12),
			Vector3(0, yaw, 0))
		# Cold emissive guide strip above the base trim.
		var strip_c := Vector3(cos(theta) * (inner_r + 0.02), 0.5,
			sin(theta) * (inner_r + 0.02))
		ctx.asm.box("emissive", strip_c, Vector3(chord * 0.62, 0.045, 0.05),
			Vector3(0, yaw, 0))
		var corn_c := Vector3(cos(theta) * inner_r, wall_h - 0.28,
			sin(theta) * inner_r)
		ctx.asm.box("trim", corn_c, Vector3(chord * 1.02, 0.3, 0.12),
			Vector3(0, yaw, 0))
		# Corner ribs visually separate the eight wall bays.
		var va := PI / SIDES + TAU * float(i) / float(SIDES)
		var rib_c := Vector3(cos(va) * (apothem - 0.35), wall_h * 0.5,
			sin(va) * (apothem - 0.35))
		ctx.asm.prism("trim", rib_c, 0.55, wall_h, 8, va)
	# Decorative floor inlay: radial seams + an octagonal centre ring.
	for k in 8:
		var a := TAU * float(k) / 8.0 + PI / 8.0
		var d := Vector3(cos(a), 0, sin(a))
		ctx.asm.box("trim", d * 16.0 + Vector3(0, 0.015, 0),
			Vector3(0.10, 0.03, 16.0), Vector3(0, -a, 0))
	ctx.asm.prism("trim", Vector3(0, 0.012, 0), 9.2, 0.024, 8, PI / 8.0)
	ctx.asm.prism("panel", Vector3(0, 0.014, 0), 8.9, 0.028, 8, PI / 8.0)

static func _omni(parent: Node3D, pos: Vector3, energy: float, range_m: float,
		shadows: bool, color := Color(0.8, 0.86, 1.0)) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.shadow_enabled = shadows
	parent.add_child(l)
	return l

static func _build_environment(map: Node3D, def: Dictionary) -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = 1
	env.background_color = Color(0.004, 0.005, 0.012)
	env.ambient_light_source = 2
	env.ambient_light_color = Color(0.42, 0.47, 0.58)
	env.ambient_light_energy = 0.34
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.15
	env.ssao_enabled = true
	env.ssao_radius = 1.25
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_light_affect = 0.25
	env.fog_enabled = true
	env.fog_light_color = Color(0.025, 0.032, 0.055)
	env.fog_density = 0.0025
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.008
	env.volumetric_fog_albedo = Color(0.52, 0.6, 0.75)
	env.volumetric_fog_anisotropy = 0.45
	env.volumetric_fog_length = 95.0
	env.glow_enabled = true
	env.glow_intensity = 0.62
	env.glow_bloom = 0.13
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.06
	world.environment = env
	map.add_child(world)

	# Cold key light (like sunlight through the observation windows).
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 34, 0)
	sun.light_color = Color(0.78, 0.84, 1.0)
	sun.light_energy = 0.78
	sun.shadow_enabled = true
	sun.shadow_bias = 0.05
	sun.directional_shadow_max_distance = 105.0
	map.add_child(sun)
	# Faint red rim from the ship's warning systems.
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(18, -140, 0)
	fill.light_color = Color(0.55, 0.16, 0.12)
	fill.light_energy = 0.22
	map.add_child(fill)

	# Starfield dome (inverted unshaded sphere).
	var dome := MeshInstance3D.new()
	dome.name = "StarDome"
	var sphere := SphereMesh.new()
	sphere.radius = 175.0
	sphere.height = 350.0
	sphere.radial_segments = 32
	sphere.rings = 16
	dome.mesh = sphere
	var dome_mat := StandardMaterial3D.new()
	dome_mat.albedo_texture = _star_texture()
	dome_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dome_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	dome.material_override = dome_mat
	map.add_child(dome)

	# The monolith's silent witness: a banded gas giant low beyond the rim.
	var planet := MeshInstance3D.new()
	planet.name = "Jupiter"
	var ps := SphereMesh.new()
	ps.radius = 27.0
	ps.height = 54.0
	ps.radial_segments = 40
	ps.rings = 20
	planet.mesh = ps
	var pmat := StandardMaterial3D.new()
	pmat.albedo_texture = _planet_texture()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.cull_mode = BaseMaterial3D.CULL_BACK
	planet.material_override = pmat
	planet.position = Vector3(-88.0, 34.0, -108.0) \
		if String(def.get("id", "")) == "podbay" \
		else Vector3(84.0, 42.0, -118.0)
	map.add_child(planet)

static var _star_cache: ImageTexture = null
static var _planet_cache: ImageTexture = null

static func _star_texture() -> ImageTexture:
	if _star_cache != null:
		return _star_cache
	var size := 512
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(Color(0.003, 0.004, 0.012))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20010101
	for i in 1400:
		var x := rng.randi_range(0, size - 1)
		var y := rng.randi_range(0, size - 1)
		var b := rng.randf_range(0.25, 1.0)
		if rng.randf() < 0.06:
			b = 1.0
		img.set_pixel(x, y, Color(b * 0.9, b * 0.95, b))
	_star_cache = ImageTexture.create_from_image(img)
	return _star_cache

static func _planet_texture() -> ImageTexture:
	if _planet_cache != null:
		return _planet_cache
	var w := 256
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2001
	for y in h:
		var bands := 0.5 + 0.5 * sin(float(y) * 0.35) \
			+ 0.25 * sin(float(y) * 0.91 + 1.7)
		var t := clampf(bands * 0.5, 0.0, 1.0)
		var base := Color(0.55, 0.36, 0.22).lerp(
			Color(0.85, 0.72, 0.54), t)
		if rng.randf() < 0.08:
			base = base.darkened(0.18)
		for x in w:
			var swirl := 0.05 * sin(float(x) * 0.13 + float(y) * 0.2)
			img.set_pixel(x, y, base.lightened(maxf(0.0, swirl)))
	_planet_cache = ImageTexture.create_from_image(img)
	return _planet_cache

# -------------------------------------------------------------- map build ---

static func build(parent: Node, map_id := "") -> Dictionary:
	var def := Maps.get_def(map_id if map_id != "" else "discovery")
	var id := String(def.get("id", "discovery"))
	var map := Node3D.new()
	map.name = "ArenaMap"
	parent.add_child(map)
	var mats := _make_materials(def)
	var ctx := Ctx.new()
	ctx.map = map
	ctx.def = def
	ctx.mats = mats
	if id == "podbay":
		_build_podbay(ctx)
	else:
		_build_discovery(ctx)
	_commit_static(ctx)
	_build_environment(map, def)
	var spawns := _make_spawns(ctx.footprints, id)
	var powerups := _make_powerup_points(spawns, ctx.footprints)
	return {
		"map_id": id,
		"root": map,
		"name": String(def.get("name", id)),
		"player_spawn": spawns[0] if not spawns.is_empty() else Vector3(0, 0.2, 0),
		"spawns": spawns,
		"powerup_points": powerups,
		"footprints": ctx.footprints,
		"ramps": ctx.ramps,
		"props": ctx.props,
		"materials": mats,
		"overlaps": _overlap_violations(ctx.footprints),
	}

static func _commit_static(ctx: Ctx) -> void:
	var holder := Node3D.new()
	holder.name = "Static"
	ctx.map.add_child(holder)
	for key in ctx.asm.order:
		var st: SurfaceTool = ctx.asm.tools[key]
		var mesh := ArrayMesh.new()
		st.commit(mesh)
		var idx := mesh.get_surface_count() - 1
		if idx >= 0:
			mesh.surface_set_material(idx, ctx.mats[key])
		var mi := MeshInstance3D.new()
		mi.name = "Visual_" + String(key)
		mi.mesh = mesh
		holder.add_child(mi)
	if not ctx.col_faces.is_empty():
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_layer = 1
		ctx.map.add_child(body)
		var col := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(ctx.col_faces)
		col.shape = shape
		body.add_child(col)

# ---------------------------------------------------------- prop builders ---

static func _prop_footprint(kind: String, pos: Vector3, yaw: float,
		opts: Dictionary) -> Dictionary:
	match kind:
		"monolith":
			var s: Vector3 = opts.get("size", Vector3(0.75, 3.0, 6.75))
			return {"center": pos + Vector3(0, s.y * 0.5, 0), "size": s,
				"yaw": yaw, "wall": false}
		"table":
			return {"center": pos + Vector3(0, 0.5, 0),
				"size": Vector3(1.7, 1.0, 1.1), "yaw": yaw, "wall": false}
		"chair":
			return {"center": pos + Vector3(0, 0.5, 0),
				"size": Vector3(0.6, 1.0, 0.6), "yaw": yaw, "wall": false}
		"bench":
			return {"center": pos + Vector3(0, 0.3, 0),
				"size": Vector3(2.0, 0.6, 0.65), "yaw": yaw, "wall": false}
		"console":
			return {"center": pos + Vector3(0, 0.55, 0),
				"size": Vector3(1.5, 1.1, 0.8), "yaw": yaw, "wall": false}
		"crate":
			var sz: float = float(opts.get("size", 0.7))
			return {"center": pos + Vector3(0, sz * 0.5, 0),
				"size": Vector3(sz + 0.15, sz, sz + 0.15), "yaw": yaw,
				"wall": false}
		"locker":
			return {"center": pos + Vector3(0, 0.95, 0),
				"size": Vector3(0.65, 1.9, 0.58), "yaw": yaw, "wall": false}
		"pod":
			return {"center": pos + Vector3(0, 1.3, 0),
				"size": Vector3(2.0, 2.6, 2.0), "yaw": yaw, "wall": false}
		"floor_lamp":
			return {"center": pos + Vector3(0, 0.9, 0),
				"size": Vector3(0.4, 1.8, 0.4), "yaw": yaw, "wall": false}
		"holo":
			return {"center": pos + Vector3(0, 0.35, 0),
				"size": Vector3(1.4, 0.7, 1.4), "yaw": yaw, "wall": false}
		_:
			return {}

static func _glow_mat(color: Color, energy := 1.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.25
	return m

static func _build_prop(prop: Prop, pm: Dictionary, kind: String,
		yaw: float, opts: Dictionary) -> void:
	match kind:
		"monolith":
			_build_monolith(prop, pm, opts)
		"console":
			_build_console(prop, pm)
		"table":
			_build_table(prop, pm)
		"chair":
			_build_chair(prop, pm)
		"bench":
			_build_bench(prop, pm)
		"crate":
			_build_crate(prop, pm, float(opts.get("size", 0.7)))
		"locker":
			_build_locker(prop, pm)
		"pod":
			_build_pod(prop, pm)
		"holo":
			_build_holo(prop, pm)
		"sconce":
			_build_sconce(prop, pm)
		"floor_lamp":
			_build_floor_lamp(prop, pm)
		"artframe":
			_build_artframe(prop, pm, int(opts.get("art_seed", 0)),
				bool(opts.get("portrait", false)))
		_:
			push_warning("unknown prop kind: %s" % kind)

static func _build_monolith(prop: Prop, pm: Dictionary,
		opts := {}) -> void:
	var size: Vector3 = opts.get("size", Vector3(0.75, 3.0, 6.75))
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, size.y * 0.5, 0), size)
	# A whisper-thin lit edge so the black slab reads against space.
	ma.box("s", Vector3(0, 0.06, 0), Vector3(size.x + 0.06, 0.04, size.z + 0.06))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, size.y * 0.5, 0), size)

static func _build_console(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.36, 0), Vector3(1.4, 0.72, 0.6))
	ma.box("s", Vector3(0, 0.80, -0.05), Vector3(1.25, 0.06, 0.5),
		Vector3(deg_to_rad(-24), 0, 0))
	ma.box("s", Vector3(-0.24, 0.735, 0.22), Vector3(0.09, 0.03, 0.09))
	ma.box("s", Vector3(-0.08, 0.735, 0.22), Vector3(0.09, 0.03, 0.09))
	ma.box("s", Vector3(0.08, 0.735, 0.22), Vector3(0.09, 0.03, 0.09))
	ma.box("s", Vector3(0.24, 0.735, 0.22), Vector3(0.09, 0.03, 0.09))
	var gmat := _glow_mat(Color(0.72, 0.84, 1.0), 0.9)
	ma.box("g", Vector3(0, 0.835, -0.095), Vector3(0.95, 0.02, 0.34),
		Vector3(deg_to_rad(-24), 0, 0))
	prop.glow_mats.append(gmat)
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary, "g": gmat}))
	prop.add_box_collision(Vector3(0, 0.55, 0), Vector3(1.45, 1.1, 0.66))

static func _build_table(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.76, 0), Vector3(1.5, 0.08, 0.9))
	for sx in [-0.63, 0.63]:
		for sz in [-0.33, 0.33]:
			ma.box("s", Vector3(sx, 0.38, sz), Vector3(0.08, 0.76, 0.08))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0.76, 0), Vector3(1.5, 0.1, 0.9))
	for sx in [-0.63, 0.63]:
		for sz in [-0.33, 0.33]:
			prop.add_box_collision(Vector3(sx, 0.38, sz),
				Vector3(0.08, 0.76, 0.08))

static func _build_chair(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.45, 0), Vector3(0.45, 0.06, 0.45))
	ma.box("p", Vector3(0, 0.72, -0.2), Vector3(0.45, 0.5, 0.06))
	for sx in [-0.17, 0.17]:
		for sz in [-0.17, 0.17]:
			ma.box("s", Vector3(sx, 0.21, sz), Vector3(0.05, 0.42, 0.05))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0.45, 0), Vector3(0.45, 0.1, 0.45))
	prop.add_box_collision(Vector3(0, 0.72, -0.2), Vector3(0.45, 0.5, 0.07))

static func _build_bench(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.46, 0), Vector3(1.8, 0.09, 0.45))
	for sx in [-0.7, 0.7]:
		ma.box("s", Vector3(sx, 0.23, 0), Vector3(0.12, 0.46, 0.4))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0.46, 0), Vector3(1.8, 0.12, 0.45))

static func _build_crate(prop: Prop, pm: Dictionary, size: float) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, size * 0.5, 0), Vector3(size, size, size))
	ma.box("s", Vector3(0, size * 0.12, 0),
		Vector3(size + 0.025, size * 0.08, size + 0.025))
	ma.box("s", Vector3(0, size * 0.88, 0),
		Vector3(size + 0.025, size * 0.08, size + 0.025))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, size * 0.5, 0), Vector3(size, size, size))

static func _build_locker(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.95, 0), Vector3(0.55, 1.9, 0.5))
	ma.box("s", Vector3(0, 1.1, 0.26), Vector3(0.04, 0.5, 0.03))
	ma.box("s", Vector3(0, 0.15, 0), Vector3(0.59, 0.08, 0.54))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0.95, 0), Vector3(0.55, 1.9, 0.5))

static func _build_pod(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.prism("p", Vector3(0, 1.2, 0), 0.95, 2.2, 8, PI / 8.0)
	ma.prism("s", Vector3(0, 2.38, 0), 0.72, 0.26, 8, PI / 8.0)
	ma.box("s", Vector3(0, 0.14, 0), Vector3(1.5, 0.2, 1.5))
	ma.box("p", Vector3(0, 1.25, 0.92), Vector3(0.62, 0.72, 0.12))
	var gmat := _glow_mat(Color(0.55, 0.8, 1.0), 1.2)
	ma.box("g", Vector3(0, 1.42, 0.99), Vector3(0.42, 0.28, 0.04))
	prop.glow_mats.append(gmat)
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary, "g": gmat}))
	prop.add_box_collision(Vector3(0, 1.3, 0), Vector3(1.7, 2.5, 1.7))

static func _build_holo(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.prism("s", Vector3(0, 0.28, 0), 0.72, 0.56, 8)
	ma.prism("p", Vector3(0, 0.6, 0), 0.6, 0.08, 8)
	var gmat := _glow_mat(Color(0.62, 0.78, 1.0), 1.8)
	ma.prism("g", Vector3(0, 0.67, 0), 0.5, 0.05, 8)
	prop.glow_mats.append(gmat)
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary, "g": gmat}))
	prop.add_box_collision(Vector3(0, 0.35, 0), Vector3(1.15, 0.7, 1.15))
	prop.light_node = _omni(prop, Vector3(0, 1.0, 0), 1.5, 13.0, true,
		Color(0.68, 0.8, 1.0))

static func _build_sconce(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0, 0.05), Vector3(0.18, 0.42, 0.1))
	ma.box("s", Vector3(0, 0, 0.16), Vector3(0.08, 0.08, 0.22))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	# HAL-style red eye.
	var eye := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.17
	sphere.height = 0.34
	eye.mesh = sphere
	var gmat := _glow_mat(Color(1.0, 0.12, 0.08), 2.2)
	eye.material_override = gmat
	eye.position = Vector3(0, 0, 0.32)
	prop.add_child(eye)
	prop.glow_mats.append(gmat)
	prop.light_node = _omni(prop, Vector3(0, 0, 0.36), 1.1, 7.0, false,
		Color(1.0, 0.18, 0.12))

static func _build_floor_lamp(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.prism("s", Vector3(0, 0.06, 0), 0.24, 0.12, 8)
	ma.box("p", Vector3(0, 0.85, 0), Vector3(0.09, 1.6, 0.09))
	ma.box("s", Vector3(0, 1.66, 0), Vector3(0.3, 0.08, 0.3))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	var orb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.17
	sphere.height = 0.34
	orb.mesh = sphere
	var gmat := _glow_mat(Color(0.9, 0.94, 1.0), 1.7)
	orb.material_override = gmat
	orb.position = Vector3(0, 1.76, 0)
	prop.add_child(orb)
	prop.glow_mats.append(gmat)
	prop.add_box_collision(Vector3(0, 0.85, 0), Vector3(0.28, 1.7, 0.28))
	prop.light_node = _omni(prop, Vector3(0, 1.8, 0), 1.2, 8.0, false,
		Color(0.82, 0.9, 1.0))

static func _build_artframe(prop: Prop, pm: Dictionary, seed_idx: int,
		portrait: bool) -> void:
	var ma := MeshAssembler.new()
	var w := 1.9
	var h := 1.3
	ma.box("p", Vector3(0, 0, 0.02), Vector3(w, h, 0.06))
	ma.box("s", Vector3(0, h * 0.5, 0.055), Vector3(w + 0.08, 0.08, 0.05))
	ma.box("s", Vector3(0, -h * 0.5, 0.055), Vector3(w + 0.08, 0.08, 0.05))
	ma.box("s", Vector3(w * 0.5, 0, 0.055), Vector3(0.08, h, 0.05))
	ma.box("s", Vector3(-w * 0.5, 0, 0.055), Vector3(0.08, h, 0.05))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0, 0.04), Vector3(w, h, 0.1))
	var art_mat := StandardMaterial3D.new()
	art_mat.albedo_texture = _art_texture(seed_idx, portrait)
	art_mat.roughness = 0.65
	art_mat.albedo_color = Color.WHITE
	prop.art_mat = art_mat
	var art := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(w - 0.18, h - 0.18, 0.04)
	art.mesh = box
	art.material_override = art_mat
	art.position = Vector3(0, 0, 0.07)
	prop.add_child(art)

static var _art_cache := {}
const ART_MOTIFS := ["monolith", "orbit", "eye", "starchart", "centrifuge"]

static func _art_texture(seed_idx: int, portrait: bool) -> ImageTexture:
	var motif := seed_idx % ART_MOTIFS.size()
	var key := "%d_%d" % [motif, int(portrait)]
	if _art_cache.has(key):
		return _art_cache[key]
	var w := 112 if portrait else 148
	var h := 148 if portrait else 112
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.018, 0.021, 0.035))
	var ink := Color(0.86, 0.88, 0.92)
	var red := Color(0.95, 0.15, 0.1)
	match String(ART_MOTIFS[motif]):
		"monolith":
			for y in range(12, h - 12):
				for x in range(int(w * 0.42), int(w * 0.58)):
					img.set_pixel(x, y, Color(0.005, 0.005, 0.008))
			_art_line(img, Vector2(8, h - 14), Vector2(w - 8, h - 14), ink)
			_art_disc(img, Vector2(w * 0.78, h * 0.23), 4.0, red)
		"orbit":
			_art_ring(img, Vector2(w * 0.5, h * 0.5), minf(w, h) * 0.22, ink)
			_art_ring(img, Vector2(w * 0.5, h * 0.5), minf(w, h) * 0.34, ink * 0.55)
			_art_disc(img, Vector2(w * 0.5 + w * 0.22, h * 0.5), 3.0, red)
		"eye":
			_art_ring(img, Vector2(w * 0.5, h * 0.5), minf(w, h) * 0.24, ink)
			_art_ring(img, Vector2(w * 0.5, h * 0.5), minf(w, h) * 0.3, ink * 0.45)
			_art_disc(img, Vector2(w * 0.5, h * 0.5), minf(w, h) * 0.11, red)
		"starchart":
			_art_grid(img, w, h, Color(0.10, 0.13, 0.2))
			var rng := RandomNumberGenerator.new()
			rng.seed = 2001
			for i in 22:
				var p := Vector2(rng.randf_range(8, w - 8),
					rng.randf_range(8, h - 8))
				_art_disc(img, p, 1.8, ink if i % 5 != 0 else red)
		_:
			# centrifuge: concentric segmented rings
			for r in [0.18, 0.3, 0.42]:
				_art_ring(img, Vector2(w * 0.5, h * 0.5), minf(w, h) * r,
					ink if r < 0.4 else ink * 0.5)
			for k in 8:
				var a := TAU * float(k) / 8.0
				_art_line(img, Vector2(w * 0.5, h * 0.5),
					Vector2(w * 0.5, h * 0.5) + Vector2(cos(a), sin(a)) * 3.0, red)
	var tex := ImageTexture.create_from_image(img)
	_art_cache[key] = tex
	return tex

static func _art_px(img: Image, p: Vector2, c: Color) -> void:
	var x := int(p.x)
	var y := int(p.y)
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)

static func _art_line(img: Image, a: Vector2, b: Vector2, c: Color) -> void:
	var steps := maxi(int(absf(b.x - a.x)), int(absf(b.y - a.y)))
	if steps == 0:
		_art_px(img, a, c)
		return
	for s in steps + 1:
		_art_px(img, a.lerp(b, float(s) / float(steps)), c)

static func _art_disc(img: Image, p: Vector2, radius: float, c: Color) -> void:
	for dx in range(-int(radius), int(radius) + 1):
		for dy in range(-int(radius), int(radius) + 1):
			if Vector2(float(dx), float(dy)).length() <= radius:
				_art_px(img, p + Vector2(float(dx), float(dy)), c)

static func _art_ring(img: Image, p: Vector2, radius: float, c: Color) -> void:
	for t in 48:
		var a := TAU * float(t) / 48.0
		_art_px(img, p + Vector2(cos(a), sin(a)) * radius, c)

static func _art_grid(img: Image, w: int, h: int, c: Color) -> void:
	for x in range(0, w, 18):
		for y in h:
			img.set_pixel(x, y, c)
	for y in range(0, h, 18):
		for x in w:
			img.set_pixel(x, y, c)

# ---------------------------------------------------------- shared layout ---

## Wall-mounted prop orientation: local +Z faces inward toward the room.
static func _wall_yaw(theta: float) -> float:
	# inward normal = (-cos theta, -sin theta)
	return atan2(-cos(theta), -sin(theta))

## Place a prop against the inside face of the octagon wall.
static func _wall_pos(theta: float, y: float, tangent_off := 0.0,
		thick := 1.6) -> Vector3:
	var apothem := RADIUS * cos(PI / SIDES)
	var radial := Vector3(cos(theta), 0, sin(theta))
	var tangent := Vector3(-sin(theta), 0, cos(theta))
	return radial * (apothem - thick * 0.5 - 0.04) + tangent * tangent_off \
		+ Vector3(0, y, 0)

static func _add_wall_set(ctx: Ctx, wall_theta: float, art_seed_base: int) -> void:
	# Art frames flank the wall centre; the centre carries a red sensor eye.
	var inward := _wall_yaw(wall_theta)
	for side in [-1.0, 1.0]:
		var p := _wall_pos(wall_theta, 2.65, side * 8.4)
		ctx.add_prop("artframe", p, inward, {"art_seed": art_seed_base,
			"portrait": int(side > 0.0) == 1, "mounted": true})
	ctx.add_prop("sconce", _wall_pos(wall_theta, 3.15, 0.0), inward,
		{"mounted": true, "force": true})

# ------------------------------------------------------------- discovery ----

static func _build_discovery(ctx: Ctx) -> void:
	_build_shell(ctx, WALL_H, 1.6)
	# Four raised galleries at the cardinal edges, reached by gentle ramps.
	ctx.add_deck(Vector3(0, 0, -35), 16.0, 8.5, 2.2, -PI / 2.0, 5.0, 5.5)
	ctx.add_deck(Vector3(0, 0, 35), 16.0, 8.5, 2.2, PI / 2.0, 5.0, 5.5)
	ctx.add_deck(Vector3(35, 0, 0), 8.5, 16.0, 2.2, 0.0, 5.0, 5.5)
	ctx.add_deck(Vector3(-35, 0, 0), 8.5, 16.0, 2.2, PI, 5.0, 5.5)

	# Central black monolith, 1:4:9 proportions.
	ctx.add_prop("monolith", Vector3(0, 0, 0), 0.0, {
		"size": Vector3(0.75, 3.0, 6.75),
		"primary": Color(0.014, 0.015, 0.02),
		"secondary": Color(0.006, 0.006, 0.009),
		"force": true,
	})
	# Hologram pedestal under the oculus; its light is the hero shadow caster.
	ctx.add_prop("holo", Vector3(0, 0, 10.5), 0.0, {"force": true})

	# Wall gallery + red HAL eyes.
	for i in SIDES:
		_add_wall_set(ctx, TAU * float(i) / SIDES, i)
	# Floor lamps in the lanes.
	for spec in [[22.5, 18.0], [157.5, 18.0], [202.5, 18.0],
			[337.5, 18.0], [90.0, 24.0], [270.0, 24.0]]:
		var a := deg_to_rad(float(spec[0]))
		ctx.add_prop("floor_lamp", Vector3(cos(a) * float(spec[1]), 0,
			sin(a) * float(spec[1])), 0.0)

	# Four table clusters (table + two chairs each) on the main deck.
	for spec in [[15.0, 9.0, 0.0], [-15.0, 9.0, 0.0],
			[14.0, -10.0, PI], [-14.0, -10.0, PI]]:
		var p := Vector3(float(spec[0]), 0, float(spec[1]))
		var yaw: float = float(spec[2])
		ctx.add_prop("table", p, yaw)
		var side := Basis(Vector3.UP, yaw) * Vector3(1.32, 0, 0)
		ctx.add_prop("chair", p + side, yaw + PI / 2.0)
		ctx.add_prop("chair", p - side, yaw - PI / 2.0)
	# Benches facing the monolith.
	ctx.add_prop("bench", Vector3(0, 0, 15.5), 0.0)
	ctx.add_prop("bench", Vector3(0, 0, -15.5), 0.0)
	# Consoles on the galleries.
	for spec in [[-5.0, 2.2, -36.2, 0.0], [5.0, 2.2, -36.2, 0.0],
			[-5.0, 2.2, 36.2, PI], [5.0, 2.2, 36.2, PI],
			[36.2, 2.2, -5.0, -PI / 2.0], [36.2, 2.2, 5.0, -PI / 2.0],
			[-36.2, 2.2, -5.0, PI / 2.0], [-36.2, 2.2, 5.0, PI / 2.0]]:
		ctx.add_prop("console", Vector3(float(spec[0]), float(spec[1]),
			float(spec[2])), float(spec[3]))
	# Lockers against the diagonal walls.
	for i in 4:
		var theta := PI / 4.0 + TAU * float(i) / 4.0
		ctx.add_prop("locker", _wall_pos(theta, 0.0, 0.0), _wall_yaw(theta),
			{"force": true})
	# Crate stacks anchor the lanes.
	for spec in [[8.0, -20.0], [-8.0, -20.0], [20.0, 15.0], [-20.0, 15.0]]:
		var p := Vector3(float(spec[0]), 0, float(spec[1]))
		ctx.add_prop("crate", p, 0.2, {"size": 0.85})
		ctx.add_prop("crate", p + Vector3(1.15, 0, 0.25), 0.7, {"size": 0.6})
		ctx.add_prop("crate", p + Vector3(-0.15, 0, 1.15), -0.3, {"size": 0.55})

# --------------------------------------------------------------- pod bay ----

static func _build_podbay(ctx: Ctx) -> void:
	_build_shell(ctx, 4.9, 1.8)
	# North and south gantry catwalks; east/west stay open for pods.
	ctx.add_deck(Vector3(0, 0, -35), 22.0, 7.0, 2.4, -PI / 2.0, 5.0, 6.0)
	ctx.add_deck(Vector3(0, 0, 35), 22.0, 7.0, 2.4, PI / 2.0, 5.0, 6.0)
	# Four big EVA pod bays at the diagonals.
	for i in 4:
		var a := PI / 4.0 + TAU * float(i) / 4.0
		var p := Vector3(cos(a) * 20.0, 0, sin(a) * 20.0)
		# Octagonal pod body + cap + landing pad ring.
		ctx.add_prism("hull", p + Vector3(0, 1.7, 0), 4.0, 3.4, 0.0,
			true, true, 8)
		ctx.add_prism("trim", p + Vector3(0, 3.5, 0), 3.3, 0.25, 0.0,
			false, false, 8)
		ctx.add_prism("hazard", p + Vector3(0, 0.06, 0), 5.0, 0.12, 0.0,
			false, false, 8)
		# Front hatch facing the arena centre.
		var facing := atan2(-p.x, -p.z)
		var hc := p + Vector3(-cos(a), 0, -sin(a)) * 3.95 + Vector3(0, 1.5, 0)
		ctx.add_box("trim", hc, Vector3(1.9, 2.1, 0.25), facing, true, false)
		var wc := p + Vector3(-cos(a), 0, -sin(a)) * 4.1 + Vector3(0, 2.4, 0)
		ctx.add_box("red", wc, Vector3(0.75, 0.28, 0.12), facing, false, false)
		ctx.add_box("glass", p + Vector3(-cos(a), 0, -sin(a)) * 4.12
			+ Vector3(0, 1.55, 0), Vector3(1.15, 0.55, 0.08), facing,
			false, false)
	# Monolith beyond the pod ring.
	ctx.add_prop("monolith", Vector3(0, 0, -14.0), 0.0, {
		"size": Vector3(0.75, 3.0, 6.75),
		"primary": Color(0.014, 0.015, 0.02),
		"secondary": Color(0.006, 0.006, 0.009),
		"force": true,
	})
	ctx.add_prop("holo", Vector3(0, 0, 0), 0.0, {"force": true})
	# Walls: schematic art + red sensor eyes.
	for i in SIDES:
		_add_wall_set(ctx, TAU * float(i) / SIDES, i + 2)
	# Lamps around the bay.
	for spec in [[0.0, 9.0], [90.0, 9.0], [180.0, 9.0], [270.0, 9.0],
			[22.5, 31.0], [157.5, 31.0], [202.5, 31.0], [337.5, 31.0]]:
		var a := deg_to_rad(float(spec[0]))
		ctx.add_prop("floor_lamp", Vector3(cos(a) * float(spec[1]), 0,
			sin(a) * float(spec[1])), 0.0)
	# Catwalk consoles.
	for spec in [[-7.0, 2.4, -36.2, 0.0], [0.0, 2.4, -36.2, 0.0],
			[7.0, 2.4, -36.2, 0.0], [-7.0, 2.4, 36.2, PI],
			[0.0, 2.4, 36.2, PI], [7.0, 2.4, 36.2, PI]]:
		ctx.add_prop("console", Vector3(float(spec[0]), float(spec[1]),
			float(spec[2])), float(spec[3]))
	# Break table near the south gantry.
	ctx.add_prop("table", Vector3(10.5, 0, 22.0), 0.0)
	ctx.add_prop("chair", Vector3(11.9, 0, 22.0), PI / 2.0)
	ctx.add_prop("chair", Vector3(9.1, 0, 22.0), -PI / 2.0)
	ctx.add_prop("bench", Vector3(-11.0, 0, 22.0), PI)
	# Freight crates near the pod pads.
	for i in 4:
		var a := PI / 4.0 + TAU * float(i) / 4.0 + 0.32
		var p := Vector3(cos(a) * 27.5, 0, sin(a) * 27.5)
		ctx.add_prop("crate", p, a, {"size": 0.85})
		ctx.add_prop("crate", p + Vector3(cos(a + 1.5) * 1.15, 0,
			sin(a + 1.5) * 1.15), a + 0.6, {"size": 0.62})
	# Small EVA pods on pads in the open lanes.
	for i in 4:
		var a := PI / 4.0 + TAU * float(i) / 4.0 - 0.32
		var p := Vector3(cos(a) * 31.0, 0, sin(a) * 31.0)
		ctx.add_prop("pod", p, atan2(-p.x, -p.z), {"force": true})
	# Lockers against the diagonal walls.
	for i in 4:
		var theta := PI / 4.0 + TAU * float(i) / 4.0
		ctx.add_prop("locker", _wall_pos(theta, 0.0, 0.0), _wall_yaw(theta),
			{"force": true})

# -------------------------------------------------------- spawn / powerups ---

static func _make_spawns(footprints: Array, map_id: String) -> Array:
	var out: Array = []
	var bands := [[10, 17.5, 0.0], [12, 24.5, 15.0], [10, 29.5, 7.5]]
	for band in bands:
		var count := int(band[0])
		var radius := float(band[1])
		var offset := float(band[2])
		for j in count:
			var angle := deg_to_rad(offset + 360.0 * float(j) / float(count))
			var placed := false
			for nudge in [0.0, 4.0, -4.0, 8.0, -8.0, 12.0, -12.0, 18.0,
					-18.0, 24.0, -24.0]:
				for dr in [0.0, -1.5, 1.5, -3.0, 3.0]:
					var a := angle + deg_to_rad(nudge)
					var p := Vector3((radius + dr) * cos(a), 0.2,
						(radius + dr) * sin(a))
					if clear_of_footprints(p, footprints) \
							and _clear_of_spawns(p, out):
						out.append(p)
						placed = true
						break
				if placed:
					break
	# Fill any shortfall with a deterministic golden-angle sweep.
	var guard := 0
	while out.size() < 32 and guard < 4000:
		guard += 1
		var a := fmod(float(guard) * 137.508, 360.0)
		var r := 15.0 + float(guard % 17) * 1.05
		var p := Vector3(r * cos(deg_to_rad(a)), 0.2,
			r * sin(deg_to_rad(a)))
		if clear_of_footprints(p, footprints) and _clear_of_spawns(p, out):
			out.append(p)
	return out.slice(0, 32)

static func _make_powerup_points(spawns: Array, footprints: Array) -> Array:
	var pts: Array = []
	for spec in [[0.0, 13.0], [60.0, 28.0], [120.0, 15.0], [180.0, 28.0],
			[240.0, 15.0], [300.0, 28.0], [35.0, 34.0], [215.0, 34.0]]:
		var a := deg_to_rad(float(spec[0]))
		for r in [float(spec[1]), float(spec[1]) - 2.0, float(spec[1]) + 2.0]:
			var p := Vector3(cos(a) * r, 0.2, sin(a) * r)
			if clear_of_footprints(p, footprints):
				var near_spawn := false
				for s in spawns:
					if p.distance_to(s) < 2.5:
						near_spawn = true
						break
				if not near_spawn:
					pts.append(p)
					break
	return pts

static func clear_of_footprints(p: Vector3, footprints: Array) -> bool:
	for f in footprints:
		var c: Vector3 = f.center
		var s: Vector3 = f.size
		var yaw: float = f.yaw
		var dx := p.x - c.x
		var dz := p.z - c.z
		var lx := dx * cos(yaw) - dz * sin(yaw)
		var lz := dx * sin(yaw) + dz * cos(yaw)
		if absf(lx) < s.x / 2.0 + 1.2 \
				and absf(lz) < s.z / 2.0 + 1.2 \
				and p.y < c.y + s.y / 2.0 + 1.0:
			return false
	return true

static func _clear_of_spawns(p: Vector3, others: Array) -> bool:
	for o in others:
		if p.distance_to(o) < 6.0:
			return false
	return true

static func _fits_clear(candidate: Dictionary, footprints: Array) -> bool:
	for f in footprints:
		if f.get("proxy", false) or f.get("wall", false):
			continue
		var g: Dictionary = f
		if g.get("wall", false):
			continue
		if _obb_deep_hit(candidate, g):
			return false
	return true

const _AUDIT_MARGIN := 0.15

static func _overlap_violations(footprints: Array) -> int:
	var bad := 0
	for i in footprints.size():
		var fi: Dictionary = footprints[i]
		if fi.get("proxy", false) or fi.get("wall", false):
			continue
		for j in range(i + 1, footprints.size()):
			var fj: Dictionary = footprints[j]
			if fj.get("proxy", false) or fj.get("wall", false):
				continue
			if _obb_deep_hit(fi, fj):
				bad += 1
	return bad

static func _obb_deep_hit(a: Dictionary, b: Dictionary) -> bool:
	var ac: Vector3 = a.center
	var bc: Vector3 = b.center
	var d := bc - ac
	var axes: Array = [Vector3.UP,
		Vector3(cos(a.yaw), 0, -sin(a.yaw)),
		Vector3(sin(a.yaw), 0, cos(a.yaw)),
		Vector3(cos(b.yaw), 0, -sin(b.yaw)),
		Vector3(sin(b.yaw), 0, cos(b.yaw))]
	for axis_raw in axes:
		var axis: Vector3 = axis_raw
		var dist := absf(d.dot(axis))
		var ra := _box_radius(a, axis)
		var rb := _box_radius(b, axis)
		if dist - ra - rb >= -_AUDIT_MARGIN:
			return false
	return true

static func _box_radius(f: Dictionary, axis: Vector3) -> float:
	var s: Vector3 = f.size
	if absf(axis.y) > 0.99:
		return s.y / 2.0
	var lx := Vector3(cos(f.yaw), 0, -sin(f.yaw))
	var lz := Vector3(sin(f.yaw), 0, cos(f.yaw))
	return absf(axis.dot(lx)) * s.x / 2.0 + absf(axis.dot(lz)) * s.z / 2.0
