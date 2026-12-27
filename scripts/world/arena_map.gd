class_name ArenaMap

const Maps := preload("res://scripts/world/map_registry.gd")
const Kit := preload("res://scripts/world/ship_kit.gd")
## 2001-inspired octagonal ship arenas. Two maps share one construction kit:
##   • discovery — white-paneled centrifuge atrium, central monolith, four
##     raised galleries, HAL-red sensor eyes
##   • podbay — darker EVA hangar, four pods, north/south gantry catwalks,
##     Jupiter vista
##   • habitat — 15 function-specific 8x8 m rooms joined by 3 m corridors
##   • cargo — stacked crate blocks with 3 m aisles
##   • decks — three deck levels (0 / 3.2 / 6.4 m) linked by gantry ramps
##
## Rendering is batched: all static geometry is merged into one mesh per
## material (a handful of draw calls) and one concave trimesh collider.
## Paintable props are individual bodies with merged visuals/collision.

const MAP_NAME := "the ship"
const RADIUS := 44.0
const SIDES := 8
const WALL_H := 5.2
const HABITAT_WALL_H := 3.4
const HABITAT_ROOM_CLEAR := 8.0
const HABITAT_WALL_T := 0.4
const HABITAT_DOOR_W := 3.0
const HABITAT_DOOR_H := 2.8
const STRUCTURED_CORRIDOR_W := 3.0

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
	var ramp_specs: Array = []
	var rooms: Array = []
	var corridors: Array = []
	var aisles: Array = []
	var levels: Array = []
	var jump_pads: Array = []
	var rooms_meta: Array = []
	var nav_nodes: Array = []
	var nav_edges: Array = []
	var cargo_stacks := 0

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
		var dir0 := Vector3(cos(yaw), 0.0, sin(yaw))
		ramp_specs.append({"base": base, "yaw": yaw, "width": width,
			"run": run, "rise": rise,
			"top": base + dir0 * run + Vector3.UP * rise})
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

	## Interior wall box with base trim; records a wall footprint.
	func add_wall(center: Vector3, size: Vector3) -> void:
		add_box("wall", center, size, 0.0, true, true, true)
		asm.box("trim", Vector3(center.x, 0.12, center.z),
			Vector3(size.x + 0.05, 0.24, size.z + 0.05))

	## Low railing/trim collision (no footprint).
	func add_rail(center: Vector3, size: Vector3) -> void:
		add_box("trim", center, size, 0.0, true, false)

	## Elevated floor slab: top surface at `top_y`, thickness below; the
	## footprint is tagged slab so spawn/pad/overlap audits ignore it.
	func add_floor_slab(center: Vector3, sx: float, sz: float,
			top_y: float, thick := 0.25) -> void:
		var c := Vector3(center.x, top_y - thick * 0.5, center.z)
		add_box("panel", c, Vector3(sx, thick, sz), 0.0, true, false)
		footprints.append({"center": c, "size": Vector3(sx, thick, sz),
			"yaw": 0.0, "wall": false, "slab": true})
		asm.box("floor", Vector3(center.x, top_y + 0.006, center.z),
			Vector3(sx, 0.012, sz))
		asm.box("trim", Vector3(center.x, top_y - 0.02,
			center.z - sz * 0.5), Vector3(sx + 0.06, 0.12, 0.08))
		asm.box("trim", Vector3(center.x, top_y - 0.02,
			center.z + sz * 0.5), Vector3(sx + 0.06, 0.12, 0.08))
		asm.box("trim", Vector3(center.x - sx * 0.5, top_y - 0.02,
			center.z), Vector3(0.08, 0.12, sz + 0.06))
		asm.box("trim", Vector3(center.x + sx * 0.5, top_y - 0.02,
			center.z), Vector3(0.08, 0.12, sz + 0.06))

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
	var id := String(def.get("id", "discovery"))
	var dark := id == "podbay"
	var floor_c := Color(0.56, 0.58, 0.62)
	var wall_c := Color(0.86, 0.87, 0.89)
	var panel_c := Color(0.75, 0.77, 0.8)
	var trim_c := Color(0.20, 0.22, 0.26)
	var accent_c := Color(0.10, 0.11, 0.14)
	if dark:
		floor_c = Color(0.16, 0.17, 0.2)
		wall_c = Color(0.47, 0.49, 0.53)
		panel_c = Color(0.38, 0.40, 0.45)
		trim_c = Color(0.07, 0.075, 0.09)
		accent_c = Color(0.84, 0.83, 0.78)
	elif id == "habitat":
		floor_c = Color(0.5, 0.54, 0.59)
		wall_c = Color(0.89, 0.90, 0.91)
		panel_c = Color(0.79, 0.82, 0.86)
		trim_c = Color(0.17, 0.21, 0.27)
		accent_c = Color(0.12, 0.19, 0.28)
	elif id == "cargo":
		floor_c = Color(0.22, 0.21, 0.19)
		wall_c = Color(0.40, 0.37, 0.32)
		panel_c = Color(0.31, 0.29, 0.25)
		trim_c = Color(0.075, 0.07, 0.06)
		accent_c = Color(0.78, 0.58, 0.22)
	elif id == "decks":
		floor_c = Color(0.30, 0.32, 0.36)
		wall_c = Color(0.63, 0.65, 0.69)
		panel_c = Color(0.48, 0.51, 0.56)
		trim_c = Color(0.09, 0.10, 0.12)
		accent_c = Color(0.72, 0.52, 0.22)
	elif id == "spire":
		floor_c = Color(0.25, 0.29, 0.34)
		wall_c = Color(0.55, 0.61, 0.67)
		panel_c = Color(0.36, 0.43, 0.50)
		trim_c = Color(0.06, 0.08, 0.11)
		accent_c = Color(0.24, 0.80, 0.82)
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
	env.ssao_enabled = GameSettings.ssao_enabled()
	env.ssao_radius = 1.25
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_light_affect = 0.25
	env.fog_enabled = true
	env.fog_light_color = Color(0.025, 0.032, 0.055)
	env.fog_density = 0.0025
	env.volumetric_fog_enabled = GameSettings.volumetric_fog_enabled()
	env.volumetric_fog_density = 0.008
	env.volumetric_fog_albedo = Color(0.52, 0.6, 0.75)
	env.volumetric_fog_anisotropy = 0.45
	env.volumetric_fog_length = 95.0
	env.glow_enabled = GameSettings.glow_enabled()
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
	sun.shadow_enabled = GameSettings.shadows_enabled()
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
	match id:
		"podbay":
			_build_podbay(ctx)
		"habitat":
			_build_habitat(ctx)
		"cargo":
			_build_cargo(ctx)
		"decks":
			_build_decks(ctx)
		"spire":
			_build_spire(ctx)
		_:
			_build_discovery(ctx)
	_commit_static(ctx)
	_build_environment(map, def)
	var spawns: Array = []
	if id == "habitat" or id == "cargo" or id == "decks" or id == "spire":
		spawns = _make_structured_spawns(ctx, id)
	else:
		spawns = _make_spawns(ctx.footprints, id)
	var powerups: Array = []
	if id == "habitat" or id == "cargo" or id == "decks" or id == "spire":
		powerups = _make_structured_powerups(ctx, id)
	else:
		powerups = _make_powerup_points(spawns, ctx.footprints)
	if id == "habitat" or id == "cargo":
		_finalize_floor_nav(ctx)
	return {
		"map_id": id,
		"root": map,
		"name": String(def.get("name", id)),
		"player_spawn": spawns[0] if not spawns.is_empty() else Vector3(0, 0.2, 0),
		"spawns": spawns,
		"powerup_points": powerups,
		"powerup_pool": Maps.powerup_pool(id),
		"footprints": ctx.footprints,
		"ramps": ctx.ramps,
		"ramp_specs": ctx.ramp_specs,
		"rooms": ctx.rooms_meta,
		"corridors": ctx.corridors,
		"aisles": ctx.aisles,
		"levels": ctx.levels,
		"jump_pads": ctx.jump_pads,
		"nav_nodes": ctx.nav_nodes,
		"nav_edges": ctx.nav_edges,
		"cargo_stacks": ctx.cargo_stacks,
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
		"bunk":
			return {"center": pos + Vector3(0, 0.9, 0),
				"size": Vector3(1.95, 1.8, 0.95), "yaw": yaw, "wall": false}
		"bed":
			return {"center": pos + Vector3(0, 0.3, 0),
				"size": Vector3(1.95, 0.6, 0.9), "yaw": yaw, "wall": false}
		"counter":
			return {"center": pos + Vector3(0, 0.48, 0),
				"size": Vector3(2.0, 0.96, 0.85), "yaw": yaw, "wall": false}
		"planter":
			return {"center": pos + Vector3(0, 0.45, 0),
				"size": Vector3(1.8, 0.9, 0.8), "yaw": yaw, "wall": false}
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
		"bunk":
			_build_bunk(prop, pm)
		"bed":
			_build_bed(prop, pm)
		"counter":
			_build_counter(prop, pm)
		"planter":
			_build_planter(prop, pm)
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

static func _build_bunk(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	# Two-tier crew bunk: frame rails + mattresses + pillows.
	for y in [0.42, 1.18]:
		ma.box("p", Vector3(0, y, 0), Vector3(1.95, 0.16, 0.95))
		ma.box("s", Vector3(0, y + 0.12, -0.30), Vector3(0.5, 0.12, 0.28))
		ma.box("s", Vector3(0, y + 0.10, 0.32), Vector3(1.8, 0.06, 0.18))
	for sx in [-0.9, 0.9]:
		ma.box("s", Vector3(sx, 1.0, -0.42), Vector3(0.08, 1.8, 0.08))
		ma.box("s", Vector3(sx, 1.0, 0.42), Vector3(0.08, 1.8, 0.08))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0.9, 0), Vector3(1.95, 1.8, 0.95))

static func _build_bed(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.42, 0), Vector3(1.9, 0.16, 0.85))
	ma.box("s", Vector3(0, 0.56, -0.28), Vector3(0.55, 0.12, 0.28))
	ma.box("s", Vector3(0, 0.55, 0.32), Vector3(1.75, 0.05, 0.16))
	for sx in [-0.86, 0.86]:
		for sz in [-0.34, 0.34]:
			ma.box("s", Vector3(sx, 0.2, sz), Vector3(0.07, 0.4, 0.07))
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary}))
	prop.add_box_collision(Vector3(0, 0.3, 0), Vector3(1.95, 0.6, 0.9))
	# Small monitor strip at the head.
	var gmat := _glow_mat(Color(0.45, 0.85, 1.0), 1.0)
	var gm := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.42, 0.08, 0.04)
	gm.mesh = gb
	gm.material_override = gmat
	gm.position = Vector3(0, 0.92, -0.42)
	prop.add_child(gm)
	prop.glow_mats.append(gmat)
	prop.add_box_collision(Vector3(0, 0.92, -0.42), Vector3(0.5, 0.45, 0.08))

static func _build_counter(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.46, 0), Vector3(2.0, 0.92, 0.85))
	ma.box("s", Vector3(0, 0.95, 0), Vector3(2.08, 0.08, 0.93))
	ma.box("s", Vector3(-0.58, 0.9, 0.22), Vector3(0.5, 0.05, 0.3))
	ma.box("s", Vector3(0.46, 0.94, -0.05), Vector3(0.62, 0.12, 0.46))
	var gmat := _glow_mat(Color(1.0, 0.72, 0.32), 1.0)
	ma.box("g", Vector3(0.46, 1.03, -0.05), Vector3(0.42, 0.03, 0.26))
	prop.glow_mats.append(gmat)
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary, "g": gmat}))
	prop.add_box_collision(Vector3(0, 0.48, 0), Vector3(2.0, 0.96, 0.85))

static func _build_planter(prop: Prop, pm: Dictionary) -> void:
	var ma := MeshAssembler.new()
	ma.box("p", Vector3(0, 0.35, 0), Vector3(1.8, 0.7, 0.8))
	ma.box("s", Vector3(0, 0.73, 0), Vector3(1.7, 0.08, 0.7))
	var gmat := _glow_mat(Color(0.38, 0.92, 0.45), 1.1)
	for i in 4:
		var x := -0.6 + float(i) * 0.4
		ma.box("g", Vector3(x, 0.92, 0.0), Vector3(0.12, 0.34, 0.12))
		ma.box("g", Vector3(x, 1.08, 0.0), Vector3(0.28, 0.18, 0.26))
	prop.glow_mats.append(gmat)
	prop.attach_mesh(ma.commit({"p": pm.primary, "s": pm.secondary, "g": gmat}))
	prop.add_box_collision(Vector3(0, 0.45, 0), Vector3(1.8, 0.9, 0.8))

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

# --------------------------------------------------------------- habitat ----

static func _habitat_room_defs() -> Array:
	# 5 columns x 3 rows; every room is 8x8 m clear with N/S doorways.
	return [
		{"name": "Crew Quarters A", "function": "sleep"},
		{"name": "Crew Quarters B", "function": "sleep"},
		{"name": "Galley / Mess", "function": "eat"},
		{"name": "Medical Bay", "function": "medical"},
		{"name": "Hydroponics", "function": "hydroponics"},
		{"name": "Command Bridge", "function": "work"},
		{"name": "Science Lab", "function": "work"},
		{"name": "Briefing Room", "function": "meeting"},
		{"name": "Comms / Ops", "function": "work"},
		{"name": "Armory", "function": "equipment"},
		{"name": "Crew Quarters C", "function": "sleep"},
		{"name": "Workshop", "function": "work"},
		{"name": "Recreation Lounge", "function": "lounge"},
		{"name": "Cargo Storage", "function": "storage"},
		{"name": "Supply Storage", "function": "storage"},
	]

static func _habitat_wall_run(ctx: Ctx, center: Vector3, length: float,
		along_x: bool, height := HABITAT_WALL_H, thick := HABITAT_WALL_T) -> void:
	var size := Vector3(length, height, thick) if along_x \
		else Vector3(thick, height, length)
	ctx.add_wall(center, size)

static func _build_habitat_room_shell(ctx: Ctx, c: Vector2) -> void:
	var h := HABITAT_WALL_H
	var t := HABITAT_WALL_T
	var door_w := HABITAT_DOOR_W
	var door_h := HABITAT_DOOR_H
	var seg_len := (8.8 - door_w) * 0.5
	# North/South walls with 2.4 m doorway + lintel.
	for side in [-1.0, 1.0]:
		var z := c.y + float(side) * 4.2
		_habitat_wall_run(ctx,
			Vector3(c.x - (door_w * 0.5 + seg_len * 0.5), h * 0.5, z),
			seg_len, true)
		_habitat_wall_run(ctx,
			Vector3(c.x + (door_w * 0.5 + seg_len * 0.5), h * 0.5, z),
			seg_len, true)
		ctx.add_wall(Vector3(c.x, (door_h + h) * 0.5, z),
			Vector3(door_w, h - door_h, t))
		# Door threshold emissive strip.
		ctx.asm.box("emissive", Vector3(c.x, 0.024, z),
			Vector3(door_w, 0.024, 0.12))
	# East/West solid walls (between N/S wall inner faces).
	ctx.add_wall(Vector3(c.x - 4.2, h * 0.5, c.y), Vector3(t, h, 8.0))
	ctx.add_wall(Vector3(c.x + 4.2, h * 0.5, c.y), Vector3(t, h, 8.0))

static func _build_habitat(ctx: Ctx) -> void:
	_build_shell(ctx, HABITAT_WALL_H, 1.6)
	var h := HABITAT_WALL_H
	var t := HABITAT_WALL_T
	# Outer perimeter corridor walls: 3 m clear loop around the room block.
	var ox := 31.2
	var oz := 19.4
	ctx.add_wall(Vector3(0, h * 0.5, -oz), Vector3(62.8, h, t))
	ctx.add_wall(Vector3(0, h * 0.5, oz), Vector3(62.8, h, t))
	ctx.add_wall(Vector3(-ox, h * 0.5, 0), Vector3(t, h, 38.8))
	ctx.add_wall(Vector3(ox, h * 0.5, 0), Vector3(t, h, 38.8))
	# Perimeter corridor wall dressing (mounted, no footprints).
	for i in 3:
		var x := -18.0 + float(i) * 18.0
		ctx.add_prop("artframe", Vector3(x, 2.3, -19.14), 0.0,
			{"art_seed": i, "mounted": true, "force": true})
		ctx.add_prop("artframe", Vector3(x, 2.3, 19.14), PI,
			{"art_seed": i + 3, "portrait": true, "mounted": true, "force": true})
	for i in 2:
		var z := -8.0 + float(i) * 16.0
		ctx.add_prop("artframe", Vector3(-30.94, 2.3, z), PI * 0.5,
			{"art_seed": i + 6, "mounted": true, "force": true})
		ctx.add_prop("artframe", Vector3(30.94, 2.3, z), -PI * 0.5,
			{"art_seed": i + 8, "portrait": true, "mounted": true, "force": true})
	for pos in [Vector3(-18, 2.8, -19.12), Vector3(18, 2.8, -19.12),
			Vector3(-18, 2.8, 19.12), Vector3(18, 2.8, 19.12),
			Vector3(-30.92, 2.8, -10), Vector3(-30.92, 2.8, 10),
			Vector3(30.92, 2.8, -10), Vector3(30.92, 2.8, 10)]:
		ctx.add_prop("sconce", pos, 0.0, {"mounted": true, "force": true})
	# Re-orient side sconces inward.
	for i in ctx.props.size():
		var pr: Prop = ctx.props[i]
		if pr.kind_name == "sconce" and absf(pr.position.x) > 30.0:
			pr.rotation.y = PI * 0.5 if pr.position.x < 0.0 else -PI * 0.5
		if pr.kind_name == "sconce" and pr.position.z > 19.0:
			pr.rotation.y = PI
	# Room blocks.
	var defs := _habitat_room_defs()
	for row in 3:
		for col in 5:
			var idx := row * 5 + col
			var def: Dictionary = defs[idx]
			var c := Vector2(-23.6 + float(col) * 11.8,
				-11.8 + float(row) * 11.8)
			_build_habitat_room_shell(ctx, c)
			_furnish_habitat_room(ctx, c, String(def.function), idx)
			ctx.rooms_meta.append({
				"name": String(def.name), "function": String(def.function),
				"center": Vector3(c.x, 0.0, c.y), "size": Vector2(8.0, 8.0),
				"doors": ["north", "south"], "index": idx,
			})
	# Corridor metadata: internal grid corridors + 3 m perimeter loop.
	var vxs := [-17.7, -5.9, 5.9, 17.7]
	var hzs := [-5.9, 5.9]
	for x in vxs:
		ctx.corridors.append({"a": Vector3(x, 0, -19.2), "b": Vector3(x, 0, 19.2),
			"width": 3.0, "axis": "z"})
	for z in hzs:
		ctx.corridors.append({"a": Vector3(-31.0, 0, z), "b": Vector3(31.0, 0, z),
			"width": 3.0, "axis": "x"})
	for x in [-29.5, 29.5]:
		ctx.corridors.append({"a": Vector3(x, 0, -19.2), "b": Vector3(x, 0, 19.2),
			"width": 3.0, "axis": "z", "perimeter": true})
	for z in [-17.7, 17.7]:
		ctx.corridors.append({"a": Vector3(-31.0, 0, z), "b": Vector3(31.0, 0, z),
			"width": 3.0, "axis": "x", "perimeter": true})
	# Nav nodes: room centres, door corridor points, corridor intersections.
	for r in ctx.rooms_meta:
		var rc: Vector3 = r.center + Vector3(0, 0.2, 0)
		_nav_add(ctx, rc)
		for sgn in [-1.0, 1.0]:
			var cz: float = -17.7 if sgn < 0.0 and rc.z < -6.0 \
				else (17.7 if sgn > 0.0 and rc.z > 6.0 \
				else (-5.9 if sgn < 0.0 else 5.9))
			_nav_add(ctx, Vector3(rc.x, 0.2, cz))
	for x in [-29.5, -17.7, -5.9, 5.9, 17.7, 29.5]:
		for z in [-17.7, -5.9, 5.9, 17.7]:
			_nav_add(ctx, Vector3(x, 0.2, z))

static func _room_prop(ctx: Ctx, c: Vector2, kind: String, dx: float, dz: float,
		yaw: float, opts := {}) -> void:
	var p := Vector3(c.x + dx, 0.0, c.y + dz)
	ctx.add_prop(kind, p, yaw, opts)

static func _furnish_habitat_room(ctx: Ctx, c: Vector2, function: String,
		idx: int) -> void:
	var west := PI * 0.5
	var east := -PI * 0.5
	var north := 0.0
	var south := PI
	match function:
		"sleep":
			_room_prop(ctx, c, "bunk", -3.42, -2.0, west)
			_room_prop(ctx, c, "bunk", -3.42, 2.0, west)
			_room_prop(ctx, c, "locker", 3.68, -1.9, east)
			_room_prop(ctx, c, "locker", 3.68, -1.0, east)
			_room_prop(ctx, c, "bench", -2.7, 3.52, south)
		"eat":
			_room_prop(ctx, c, "counter", -3.45, -1.8, west)
			_room_prop(ctx, c, "counter", -3.45, 1.8, west)
			_room_prop(ctx, c, "table", 2.1, -1.9, 0.0)
			_room_prop(ctx, c, "chair", 0.78, -1.9, PI * 0.5)
			_room_prop(ctx, c, "chair", 3.42, -1.9, -PI * 0.5)
			_room_prop(ctx, c, "bench", -2.7, 3.52, south)
			_room_prop(ctx, c, "locker", 2.7, 3.55, south)
		"medical":
			_room_prop(ctx, c, "bed", -3.42, -2.0, west)
			_room_prop(ctx, c, "bed", -3.42, 2.0, west)
			_room_prop(ctx, c, "console", 3.45, -2.0, east)
			_room_prop(ctx, c, "locker", 3.68, 1.7, east)
			_room_prop(ctx, c, "bench", 2.7, 3.52, south)
		"work":
			if idx == 5:  # Command Bridge
				_room_prop(ctx, c, "console", -2.7, -3.5, north)
				_room_prop(ctx, c, "console", 2.7, -3.5, north)
				_room_prop(ctx, c, "console", -3.45, -2.0, west)
				_room_prop(ctx, c, "console", 3.45, -2.0, east)
				_room_prop(ctx, c, "holo", 2.2, 2.2, 0.0)
				_room_prop(ctx, c, "locker", 2.7, 3.55, south)
				_room_prop(ctx, c, "chair", -1.4, -2.0, PI)
			elif idx == 6:  # Science Lab
				_room_prop(ctx, c, "console", -3.45, -2.0, west)
				_room_prop(ctx, c, "console", -3.45, 2.0, west)
				_room_prop(ctx, c, "locker", 3.68, -1.9, east)
				_room_prop(ctx, c, "locker", 3.68, -1.0, east)
				_room_prop(ctx, c, "table", 2.2, -2.4, 0.0)
				_room_prop(ctx, c, "chair", 2.2, -1.25, PI)
				_room_prop(ctx, c, "holo", 2.0, 2.1, 0.0)
			elif idx == 8:  # Comms / Ops
				_room_prop(ctx, c, "console", -3.45, -2.0, west)
				_room_prop(ctx, c, "console", -3.45, 2.0, west)
				_room_prop(ctx, c, "console", 3.45, -2.0, east)
				_room_prop(ctx, c, "locker", 2.7, 3.55, south)
				_room_prop(ctx, c, "locker", -2.7, 3.55, south)
				_room_prop(ctx, c, "chair", 1.4, -2.0, PI)
			else:  # Workshop
				_room_prop(ctx, c, "table", -3.45, -2.0, west)
				_room_prop(ctx, c, "console", -2.7, -3.5, north)
				_room_prop(ctx, c, "crate", 3.35, -2.0, 0.2, {"size": 0.85})
				_room_prop(ctx, c, "crate", 3.45, 2.0, -0.3, {"size": 0.7})
				_room_prop(ctx, c, "locker", 2.7, 3.55, south)
				_room_prop(ctx, c, "bench", -2.7, 3.52, south)
				_room_prop(ctx, c, "chair", -2.0, -1.0, PI)
		"meeting":
			# Briefing table set to the side so the central doorway lane stays clear.
			_room_prop(ctx, c, "table", 2.15, 0.0, PI * 0.5)
			_room_prop(ctx, c, "chair", 2.15, -1.4, 0.0)
			_room_prop(ctx, c, "chair", 2.15, 1.4, PI)
			_room_prop(ctx, c, "locker", -3.68, -2.0, west)
			ctx.add_prop("artframe", Vector3(c.x - 3.94, 2.2, c.y), west,
				{"art_seed": 4, "mounted": true, "force": true})
			ctx.add_prop("sconce", Vector3(c.x - 3.9, 2.9, c.y), west,
				{"mounted": true, "force": true})
		"lounge":
			_room_prop(ctx, c, "bench", -3.4, -2.0, west)
			_room_prop(ctx, c, "bench", 3.4, -2.0, east)
			_room_prop(ctx, c, "table", -2.1, 1.9, 0.0)
			_room_prop(ctx, c, "chair", -2.1, 0.55, 0.0)
			_room_prop(ctx, c, "floor_lamp", 2.9, 2.8, 0.0)
			_room_prop(ctx, c, "crate", 3.3, 1.9, 0.2, {"size": 0.65})
			ctx.add_prop("artframe", Vector3(c.x + 3.94, 2.2, c.y), east,
				{"art_seed": 2, "portrait": true, "mounted": true, "force": true})
		"hydroponics":
			_room_prop(ctx, c, "planter", -3.45, -1.8, west)
			_room_prop(ctx, c, "planter", -3.45, 1.8, west)
			_room_prop(ctx, c, "planter", 3.45, -1.8, east)
			_room_prop(ctx, c, "console", -2.7, -3.5, north)
			_room_prop(ctx, c, "floor_lamp", 2.8, 2.8, 0.0)
			_room_prop(ctx, c, "bench", 2.7, 3.52, south)
		"storage":
			_room_prop(ctx, c, "crate", -3.35, -2.0, 0.2, {"size": 0.85})
			_room_prop(ctx, c, "crate", -3.4, 2.0, -0.2, {"size": 0.8})
			_room_prop(ctx, c, "crate", 3.35, -2.0, 0.4, {"size": 0.85})
			_room_prop(ctx, c, "crate", 3.4, 2.0, -0.4, {"size": 0.75})
			_room_prop(ctx, c, "locker", -2.7, 3.55, south)
			_room_prop(ctx, c, "locker", 2.7, 3.55, south)
			_room_prop(ctx, c, "console", -2.7, -3.5, north)
			_room_prop(ctx, c, "console", 2.7, -3.5, north)
		"equipment":
			_room_prop(ctx, c, "locker", -3.68, -2.0, west)
			_room_prop(ctx, c, "locker", -3.68, -1.1, west)
			_room_prop(ctx, c, "locker", 3.68, -2.0, east)
			_room_prop(ctx, c, "locker", 3.68, -1.1, east)
			_room_prop(ctx, c, "crate", -2.7, 3.5, 0.2, {"size": 0.8})
			_room_prop(ctx, c, "crate", 2.7, 3.5, -0.2, {"size": 0.75})
			_room_prop(ctx, c, "console", 2.7, -3.5, north)
			_room_prop(ctx, c, "bench", -2.7, 3.5, south)
		_:
			_room_prop(ctx, c, "locker", -3.68, -2.0, west)
			_room_prop(ctx, c, "crate", 3.3, 2.0, 0.2)

# ----------------------------------------------------------------- cargo ----

static func _add_static_crate_stack(ctx: Ctx, center: Vector2, seed: int) -> void:
	var hs := [1.4, 1.8, 2.2, 2.6, 3.0, 3.5]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + seed * 31
	# 2x2 top-down boxes filling a 5x5 m block, varied heights and materials.
	# Some blocks have a second layer stacked on one quadrant.
	var half := 1.22
	var qx := [-1.25, 1.25]
	var qz := [-1.25, 1.25]
	var max_h := 0.0
	for ix in 2:
		for iz in 2:
			var h: float = float(hs[rng.randi_range(0, hs.size() - 1)])
			var size := Vector3(2.45, h, 2.45)
			var cx: float = center.x + float(qx[ix])
			var cz: float = center.y + float(qz[iz])
			var key := "panel"
			var roll := rng.randf()
			if roll < 0.22:
				key = "hazard"
			elif roll < 0.42:
				key = "hull"
			elif roll < 0.55:
				key = "trim"
			ctx.add_box(key, Vector3(cx, h * 0.5, cz), size, 0.0, true, false)
			# Trim band near the top of the box.
			ctx.asm.box("trim", Vector3(cx, h - 0.12, cz),
				Vector3(2.52, 0.1, 2.52))
			if h > max_h:
				max_h = h
			if rng.randf() < 0.55:
				var h2 := rng.randf_range(0.6, 1.2)
				var size2 := Vector3(2.05, h2, 2.05)
				ctx.add_box("hull", Vector3(cx, h + h2 * 0.5, cz), size2,
					0.0, true, false)
				ctx.asm.box("hazard", Vector3(cx, h + h2 - 0.08, cz),
					Vector3(2.12, 0.08, 2.12))
				if h + h2 > max_h:
					max_h = h + h2
	ctx.footprints.append({
		"center": Vector3(center.x, max_h * 0.5, center.y),
		"size": Vector3(5.0, max_h, 5.0), "yaw": 0.0, "wall": false,
	})
	ctx.cargo_stacks += 1

static func _build_cargo(ctx: Ctx) -> void:
	_build_shell(ctx, 6.0, 1.8)
	var xs := [-24.0, -16.0, -8.0, 0.0, 8.0, 16.0, 24.0]
	var zs := [-16.0, -8.0, 0.0, 8.0, 16.0]
	# Open loading-bay cells (centre + four bays) host fixed powerup pads.
	var open_cells := {
		Vector2i(3, 2): true, Vector2i(1, 1): true, Vector2i(5, 1): true,
		Vector2i(1, 3): true, Vector2i(5, 3): true,
	}
	var stack_idx := 0
	for col in xs.size():
		for row in zs.size():
			var c := Vector2(float(xs[col]), float(zs[row]))
			if open_cells.has(Vector2i(col, row)):
				# Hazard floor border around the loading bay.
				for side in [-1.0, 1.0]:
					ctx.asm.box("hazard", Vector3(c.x, 0.02, c.y + float(side) * 2.35),
						Vector3(4.7, 0.025, 0.12))
					ctx.asm.box("hazard", Vector3(c.x + float(side) * 2.35, 0.02, c.y),
						Vector3(0.12, 0.025, 4.7))
				continue
			_add_static_crate_stack(ctx, c, stack_idx)
			stack_idx += 1
	# Overhead visual cargo gantry beams (no collision).
	for z in [-12.0, -4.0, 4.0, 12.0]:
		ctx.asm.box("trim", Vector3(0, 5.7, z), Vector3(56.0, 0.22, 0.28))
		ctx.asm.box("hazard", Vector3(0, 5.55, z), Vector3(56.0, 0.05, 0.16))
	for x in [-26.0, -17.5, -8.5, 0.5, 9.5, 18.5, 26.5]:
		ctx.asm.box("trim", Vector3(x, 5.55, 0), Vector3(0.2, 0.2, 37.0))
	# Perimeter lane dressing: lamps, cargo pods, interactive crates.
	for a_deg in [0.0, 90.0, 180.0, 270.0]:
		var a := deg_to_rad(a_deg)
		var p := Vector3(cos(a) * 34.0, 0.0, sin(a) * 34.0)
		if absf(p.x) < 30.0 or absf(p.z) < 23.0:
			ctx.add_prop("floor_lamp", p, 0.0)
	for p in [Vector3(-32.0, 0, -14.0), Vector3(32.0, 0, 14.0),
			Vector3(-8.0, 0, 24.0), Vector3(8.0, 0, -24.0)]:
		ctx.add_prop("locker", p, 0.0)
	for p in [Vector3(31.0, 0, -15.0), Vector3(-31.0, 0, 15.0),
			Vector3(15.0, 0, 24.0), Vector3(-15.0, 0, -24.0)]:
		ctx.add_prop("pod", p, 0.0, {"force": true})
	for p in [Vector3(30.0, 0, 20.0), Vector3(-30.0, 0, -20.0),
			Vector3(-28.0, 0, 16.0), Vector3(28.0, 0, -16.0)]:
		ctx.add_prop("crate", p, 0.3, {"size": 0.8})
	for pos in [Vector3(-18, 2.8, 23.0), Vector3(18, 2.8, -23.0)]:
		ctx.add_prop("holo", pos, 0.0, {"force": true})
	# Corner floor lamps.
	for p in [Vector3(-27.0, 0, -21.0), Vector3(27.0, 0, 21.0)]:
		ctx.add_prop("floor_lamp", p, 0.0)
	# Aisles metadata: vertical gaps between cell columns and horizontal gaps.
	var v_aisles := [-20.0, -12.0, -4.0, 4.0, 12.0, 20.0]
	var h_aisles := [-12.0, -4.0, 4.0, 12.0]
	for x in v_aisles:
		ctx.aisles.append({"a": Vector3(x, 0, -18.5), "b": Vector3(x, 0, 18.5),
			"width": 3.0, "axis": "z"})
	for z in h_aisles:
		ctx.aisles.append({"a": Vector3(-26.5, 0, z), "b": Vector3(26.5, 0, z),
			"width": 3.0, "axis": "x"})
	# Nav nodes: aisle intersections, aisle ends, perimeter corners, bays.
	for x in v_aisles:
		for z in h_aisles:
			_nav_add(ctx, Vector3(x, 0.2, z))
	for x in v_aisles:
		for z in [-22.0, 22.0]:
			_nav_add(ctx, Vector3(x, 0.2, z))
	for z in h_aisles:
		for x in [-30.0, 30.0]:
			_nav_add(ctx, Vector3(x, 0.2, z))
	for x in [-30.0, 30.0]:
		for z in [-22.0, 22.0]:
			_nav_add(ctx, Vector3(x, 0.2, z))
	for key in open_cells.keys():
		var cell: Vector2i = key
		_nav_add(ctx, Vector3(float(xs[cell.x]), 0.2, float(zs[cell.y])))

# ----------------------------------------------------------------- decks ----

const DECKS_LOWER := 0.0
const DECKS_MID := 3.2
const DECKS_UPPER := 6.4
const DECKS_WALL_H := 10.2

static func _build_decks(ctx: Ctx) -> void:
	_build_shell(ctx, DECKS_WALL_H, 1.8)
	ctx.levels = [
		{"name": "Lower Deck", "y": DECKS_LOWER},
		{"name": "Mezzanine", "y": DECKS_MID},
		{"name": "Upper Bridge", "y": DECKS_UPPER},
	]
	# Mid mezzanine ring: 52x52 outer, 26x26 central atrium opening.
	ctx.add_floor_slab(Vector3(0, 0, -19.5), 52.0, 13.0, DECKS_MID)
	ctx.add_floor_slab(Vector3(0, 0, 19.5), 52.0, 13.0, DECKS_MID)
	ctx.add_floor_slab(Vector3(19.5, 0, 0), 13.0, 26.0, DECKS_MID)
	ctx.add_floor_slab(Vector3(-19.5, 0, 0), 13.0, 26.0, DECKS_MID)
	# Railing around the open inner atrium edge (except bridge cross-over is above).
	for side in [-1.0, 1.0]:
		ctx.add_rail(Vector3(0, DECKS_MID + 0.5, float(side) * 13.0),
			Vector3(26.0, 1.0, 0.14))
		ctx.add_rail(Vector3(float(side) * 13.0, DECKS_MID + 0.5, 0.0),
			Vector3(0.14, 1.0, 26.0))
	# Upper gantry bridge across the atrium, x[-4,4], z[-15.8,15.8].
	ctx.add_floor_slab(Vector3(0, 0, 0), 8.0, 31.6, DECKS_UPPER)
	for side in [-1.0, 1.0]:
		ctx.add_rail(Vector3(float(side) * 4.0, DECKS_UPPER + 0.5, 0.0),
			Vector3(0.14, 1.0, 31.6))
		# End rails leave the centre 3 m ramp mouths open.
		for sgn in [-1.0, 1.0]:
			ctx.add_rail(Vector3(float(side) * 2.75, DECKS_UPPER + 0.5,
				float(sgn) * 15.8), Vector3(2.5, 1.0, 0.14))
	# Lower -> mid ramps (east and west outer sides).
	ctx.add_ramp(Vector3(32.2, 0.0, -7.0), PI, 3.0, 6.2, DECKS_MID)
	ctx.add_ramp(Vector3(-32.2, 0.0, 7.0), 0.0, 3.0, 6.2, DECKS_MID)
	# Mid -> upper ramps (north and south ends of the bridge).
	ctx.add_ramp(Vector3(0.0, DECKS_MID, -22.0), PI * 0.5, 3.0, 6.2,
		DECKS_UPPER - DECKS_MID)
	ctx.add_ramp(Vector3(0.0, DECKS_MID, 22.0), -PI * 0.5, 3.0, 6.2,
		DECKS_UPPER - DECKS_MID)
	# Lighting under the slabs for the lower level.
	for p in [Vector3(-18, 2.85, -18), Vector3(18, 2.85, -18),
			Vector3(-18, 2.85, 18), Vector3(18, 2.85, 18),
			Vector3(0, 6.0, -8), Vector3(0, 6.0, 8),
			Vector3(0, 2.85, 0)]:
		_omni(ctx.map, p, 1.25, 15.0, false, Color(0.82, 0.88, 1.0))
	# Lower floor cover (keep the central pad clear).
	ctx.add_prop("holo", Vector3(0, 0, 8.5), 0.0, {"force": true})
	for p in [Vector3(-12, 0, -8), Vector3(12, 0, 8),
			Vector3(-12, 0, 8), Vector3(12, 0, -8)]:
		ctx.add_prop("crate", p, 0.25, {"size": 0.85})
		ctx.add_prop("crate", p + Vector3(1.05, 0, 0.2), -0.3, {"size": 0.6})
	for p in [Vector3(-22, 0, -12), Vector3(22, 0, 12),
			Vector3(-22, 0, 12), Vector3(22, 0, -12)]:
		ctx.add_prop("bench", p, 0.0)
	for p in [Vector3(-32, 0, -6), Vector3(32, 0, 6),
			Vector3(-6, 0, -30), Vector3(6, 0, 30)]:
		ctx.add_prop("floor_lamp", p, 0.0)
	# Mid ring dressing.
	for p in [Vector3(0, DECKS_MID, -23.0), Vector3(0, DECKS_MID, 23.0),
			Vector3(-23.0, DECKS_MID, 0), Vector3(23.0, DECKS_MID, 0)]:
		ctx.add_prop("console", p, 0.0 if absf(p.z) > 10 else PI * 0.5)
	for p in [Vector3(-18, DECKS_MID, -20.0), Vector3(18, DECKS_MID, 20.0),
			Vector3(-20, DECKS_MID, 18.0), Vector3(20, DECKS_MID, -18.0)]:
		ctx.add_prop("locker", p, 0.0)
	for p in [Vector3(-20, DECKS_MID, -22.0), Vector3(20, DECKS_MID, 22.0)]:
		ctx.add_prop("crate", p, 0.2, {"size": 0.8})
	# Upper bridge dressing (benches/crates hug the sides; centre lanes clear).
	for p in [Vector3(-3.65, DECKS_UPPER, -6.0), Vector3(3.65, DECKS_UPPER, 6.0),
			Vector3(-3.65, DECKS_UPPER, 10.0), Vector3(3.65, DECKS_UPPER, -10.0)]:
		ctx.add_prop("bench", p, PI * 0.5)
	for p in [Vector3(3.65, DECKS_UPPER, -2.0), Vector3(-3.65, DECKS_UPPER, 2.0),
			Vector3(3.65, DECKS_UPPER, 12.0), Vector3(-3.65, DECKS_UPPER, -12.0)]:
		ctx.add_prop("crate", p, 0.2, {"size": 0.5})
	# Nav nodes: lower, mid ring, upper bridge; explicit ramp connections.
	for p in [Vector3(0, 0.2, 0), Vector3(0, 0.2, -16), Vector3(0, 0.2, 16),
			Vector3(-16, 0.2, 0), Vector3(16, 0.2, 0),
			Vector3(-24, 0.2, 0), Vector3(24, 0.2, 0),
			Vector3(-16, 0.2, -16), Vector3(16, 0.2, 16),
			Vector3(-16, 0.2, 16), Vector3(16, 0.2, -16),
			Vector3(32.2, 0.2, -7.0), Vector3(-32.2, 0.2, 7.0)]:
		_nav_add(ctx, p)
	for p in [Vector3(0, DECKS_MID + 0.2, -19.5), Vector3(0, DECKS_MID + 0.2, 19.5),
			Vector3(-19.5, DECKS_MID + 0.2, 0), Vector3(19.5, DECKS_MID + 0.2, 0),
			Vector3(-19.5, DECKS_MID + 0.2, -19.5),
			Vector3(19.5, DECKS_MID + 0.2, 19.5),
			Vector3(-19.5, DECKS_MID + 0.2, 19.5),
			Vector3(19.5, DECKS_MID + 0.2, -19.5),
			Vector3(26.0, DECKS_MID + 0.2, -7.0),
			Vector3(-26.0, DECKS_MID + 0.2, 7.0),
			Vector3(0, DECKS_MID + 0.2, -22.0),
			Vector3(0, DECKS_MID + 0.2, 22.0)]:
		_nav_add(ctx, p)
	for p in [Vector3(0, DECKS_UPPER + 0.2, -15.8),
			Vector3(0, DECKS_UPPER + 0.2, -8), Vector3(0, DECKS_UPPER + 0.2, 0),
			Vector3(0, DECKS_UPPER + 0.2, 8),
			Vector3(0, DECKS_UPPER + 0.2, 15.8)]:
		_nav_add(ctx, p)
	# Connect ramp base/top nav nodes explicitly.
	_connect_nearest_nav(ctx, Vector3(32.2, 0.2, -7.0), Vector3(26.0, DECKS_MID + 0.2, -7.0))
	_connect_nearest_nav(ctx, Vector3(-32.2, 0.2, 7.0), Vector3(-26.0, DECKS_MID + 0.2, 7.0))
	_connect_nearest_nav(ctx, Vector3(0, DECKS_MID + 0.2, -22.0),
		Vector3(0, DECKS_UPPER + 0.2, -15.8))
	_connect_nearest_nav(ctx, Vector3(0, DECKS_MID + 0.2, 22.0),
		Vector3(0, DECKS_UPPER + 0.2, 15.8))
	# Second lower->mid connections through the ring inner edge? The two ramps
	# loop via the ring, so add explicit intra-level nav edges.
	_decks_nav_edges(ctx)

static func _decks_nav_edges(ctx: Ctx) -> void:
	var nodes := ctx.nav_nodes
	# Node indices by the order added above:
	# lower 0..12, mid 13..24, upper 25..29.
	# Lower floor star/path connections (same-level clear lines).
	var lower_edges := [[0, 1], [0, 2], [0, 3], [0, 4], [1, 7], [1, 10],
		[2, 8], [2, 9], [3, 7], [3, 9], [4, 8], [4, 10], [0, 5], [0, 6],
		[12, 1], [11, 2], [11, 12], [11, 3], [12, 4]]
	for e in lower_edges:
		_nav_edge(ctx, int(e[0]), int(e[1]))
	# Mid ring loop along the ring centre lane.
	var mid_edges := [[13, 21], [13, 23], [14, 21], [14, 22],
		[15, 17], [15, 20], [16, 19], [16, 18],
		[13, 19], [14, 20], [15, 18], [16, 17],
		[13, 15], [14, 16], [21, 17], [22, 18], [23, 19], [24, 20],
		[21, 22], [23, 24], [13, 17], [14, 18], [15, 19], [16, 20]]
	for e in mid_edges:
		_nav_edge(ctx, int(e[0]), int(e[1]))
	# Upper bridge spine.
	for i in range(25, 29):
		_nav_edge(ctx, i, i + 1)

# ------------------------------------------------------------------ spire ----

const SPIRE_LOWER := 0.0
const SPIRE_L1 := 3.2
const SPIRE_L2 := 6.4
const SPIRE_L3 := 9.6
const SPIRE_L4 := 12.8
const SPIRE_WALL_H := 19.4

## Ascent Spire: five platform heights in a clockwise spiral around an open
## central shaft. Four wide ramps keep every tier reachable on foot; a stack
## of small jump-only pads fills the shaft as a vertical skill route. The
## 19.4 m ceiling leaves room for a triple-height super jump from the top.
static func _build_spire(ctx: Ctx) -> void:
	_build_shell(ctx, SPIRE_WALL_H, 1.8)
	ctx.levels = [
		{"name": "Dock Deck", "y": SPIRE_LOWER},
		{"name": "Lower Gantry", "y": SPIRE_L1},
		{"name": "Upper Gantry", "y": SPIRE_L2},
		{"name": "High Walk", "y": SPIRE_L3},
		{"name": "Crown Deck", "y": SPIRE_L4},
	]
	# Four raised platforms. The ground deck is the fifth tier.
	ctx.add_floor_slab(Vector3(-15, 0, -13), 24.0, 26.0, SPIRE_L1, 0.25)
	ctx.add_floor_slab(Vector3(15, 0, -13), 24.0, 26.0, SPIRE_L2, 0.25)
	ctx.add_floor_slab(Vector3(15, 0, 16), 24.0, 20.0, SPIRE_L3, 0.25)
	ctx.add_floor_slab(Vector3(-15, 0, 16), 24.0, 20.0, SPIRE_L4, 0.25)
	# Emissive edge inlays make each tier read at a distance.
	for spec in [
			[Vector3(-15, SPIRE_L1 + 0.012, -13), Vector3(24.0, 0.03, 0.12)],
			[Vector3(15, SPIRE_L2 + 0.012, -13), Vector3(24.0, 0.03, 0.12)],
			[Vector3(15, SPIRE_L3 + 0.012, 16), Vector3(24.0, 0.03, 0.12)],
			[Vector3(-15, SPIRE_L4 + 0.012, 16), Vector3(24.0, 0.03, 0.12)]]:
		ctx.asm.box("accent", spec[0], spec[1])
	# Four 4 m ramps, each rising one tier (3.2 m over 6.2 m, ~27 degrees).
	ctx.add_ramp(Vector3(-15.0, SPIRE_LOWER, 6.2), -PI * 0.5, 4.0, 6.2,
		SPIRE_L1 - SPIRE_LOWER)
	ctx.add_ramp(Vector3(-3.2, SPIRE_L1, -16.0), 0.0, 4.0, 6.2,
		SPIRE_L2 - SPIRE_L1)
	ctx.add_ramp(Vector3(20.0, SPIRE_L2, -0.2), PI * 0.5, 4.0, 6.2,
		SPIRE_L3 - SPIRE_L2)
	ctx.add_ramp(Vector3(3.2, SPIRE_L3, 16.0), PI, 4.0, 6.2,
		SPIRE_L4 - SPIRE_L3)
	# Jump-only pads zig-zag up the central shaft. Each step is 1.8 m, above
	# a single jump's ~1.3 m apex but inside a double jump's ~2.55 m apex.
	var jump_defs := [
		[Vector3(0.0, 1.6, 3.0), 1.8],
		[Vector3(1.35, 3.4, 1.5), 1.5],
		[Vector3(-1.35, 5.2, 1.5), 1.5],
		[Vector3(1.25, 7.0, 4.5), 1.5],
		[Vector3(-1.25, 8.8, 4.5), 1.5],
		[Vector3(1.25, 10.6, 1.5), 1.5],
		[Vector3(-1.25, 12.4, 3.0), 1.5],
	]
	for jd in jump_defs:
		var p: Vector3 = jd[0]
		var sz: float = float(jd[1])
		ctx.add_floor_slab(Vector3(p.x, 0, p.z), sz, sz, p.y, 0.12)
		ctx.jump_pads.append({"pos": p + Vector3(0, 0.2, 0), "height": p.y})
	# Structural ribs out by the hull and a little vertical guide lighting.
	for i in 8:
		var a := PI / 8.0 + TAU * float(i) / 8.0
		var rr := 34.5
		ctx.asm.box("trim", Vector3(cos(a) * rr, SPIRE_WALL_H * 0.5,
			sin(a) * rr), Vector3(0.45, SPIRE_WALL_H, 0.45), Vector3(0, -a, 0))
	for y in [4.0, 8.0, 12.0, 16.0]:
		_omni(ctx.map, Vector3(0, y, 3.0), 1.1, 18.0, false,
			Color(0.72, 0.86, 1.0))
	# Ground-level cover, kept away from the ramp mouth and central pads.
	for spec in [[Vector3(26, 0, 10), 0.85], [Vector3(28, 0, 12), 0.6],
			[Vector3(-26, 0, 10), 0.85], [Vector3(-28, 0, 12), 0.6],
			[Vector3(24, 0, -8), 0.8], [Vector3(-24, 0, -8), 0.8]]:
		ctx.add_prop("crate", spec[0], 0.25, {"size": spec[1]})
	ctx.add_prop("holo", Vector3(0, 0, 12.0), 0.0, {"force": true})
	ctx.add_prop("bench", Vector3(-30, 0, 20), PI * 0.5)
	ctx.add_prop("bench", Vector3(30, 0, 20), -PI * 0.5)
	ctx.add_prop("floor_lamp", Vector3(-32, 0, -2), 0.0)
	ctx.add_prop("floor_lamp", Vector3(32, 0, 2), 0.0)
	# Platform dressing: each tier has its own silhouette from the ground.
	for spec in [
			[Vector3(-24.5, SPIRE_L1, -25.0), "bench", 0.0],
			[Vector3(-5.5, SPIRE_L1, -25.0), "console", 0.0],
			[Vector3(7.5, SPIRE_L2, -25.0), "bench", 0.0],
			[Vector3(24.5, SPIRE_L2, -25.0), "console", 0.0],
			[Vector3(7.5, SPIRE_L3, 25.0), "bench", 0.0],
			[Vector3(24.5, SPIRE_L3, 25.0), "console", 0.0],
			[Vector3(-24.5, SPIRE_L4, 25.0), "bench", 0.0],
			[Vector3(-5.5, SPIRE_L4, 25.0), "console", 0.0]]:
		ctx.add_prop(String(spec[1]), spec[0], float(spec[2]))
	# Perimeter wall dressing is high enough to clear all platforms.
	for i in SIDES:
		var theta := TAU * float(i) / float(SIDES)
		ctx.add_prop("sconce", _wall_pos(theta, 15.0, 0.0, 1.8),
			_wall_yaw(theta), {"mounted": true, "force": true})
	_build_spire_nav(ctx)

static func _build_spire_nav(ctx: Ctx) -> void:
	# 0..2 ground, 3..5 lower gantry, 6..8 upper gantry, 9..11 high walk,
	# 12..13 crown deck. Edges follow the ramp chain around the spiral.
	var nodes := [
		Vector3(-15, SPIRE_LOWER + 0.2, 8.0),
		Vector3(0, SPIRE_LOWER + 0.2, 18.0),
		Vector3(25, SPIRE_LOWER + 0.2, 4.0),
		Vector3(-15, SPIRE_L1 + 0.2, -1.5),
		Vector3(-15, SPIRE_L1 + 0.2, -13.0),
		Vector3(-5, SPIRE_L1 + 0.2, -16.0),
		Vector3(4, SPIRE_L2 + 0.2, -16.0),
		Vector3(15, SPIRE_L2 + 0.2, -13.0),
		Vector3(20, SPIRE_L2 + 0.2, -0.8),
		Vector3(20, SPIRE_L3 + 0.2, 6.8),
		Vector3(15, SPIRE_L3 + 0.2, 16.0),
		Vector3(4.2, SPIRE_L3 + 0.2, 16.0),
		Vector3(-3.2, SPIRE_L4 + 0.2, 16.0),
		Vector3(-15, SPIRE_L4 + 0.2, 16.0),
	]
	for n in nodes:
		_nav_add(ctx, n)
	for e in [[0, 1], [0, 2], [0, 3], [3, 4], [4, 5], [5, 6], [6, 7],
			[7, 8], [8, 9], [9, 10], [10, 11], [11, 12], [12, 13]]:
		_nav_edge(ctx, int(e[0]), int(e[1]))

static func _finalize_floor_nav(ctx: Ctx) -> void:
	# Auto visibility edges for single-floor structured maps (habitat, cargo).
	var n := ctx.nav_nodes.size()
	for i in n:
		for j in range(i + 1, n):
			var a: Vector3 = ctx.nav_nodes[i]
			var b: Vector3 = ctx.nav_nodes[j]
			if absf(a.y - b.y) > 0.35:
				continue
			if _nav_path_clear(a, b, ctx.footprints):
				_nav_edge(ctx, i, j)

static func _nav_add(ctx: Ctx, pos: Vector3) -> int:
	for i in ctx.nav_nodes.size():
		if (ctx.nav_nodes[i] as Vector3).distance_to(pos) < 0.1:
			return i
	ctx.nav_nodes.append(pos)
	return ctx.nav_nodes.size() - 1

static func _nav_edge(ctx: Ctx, a: int, b: int) -> void:
	if a == b:
		return
	for e in ctx.nav_edges:
		if (int(e[0]) == a and int(e[1]) == b) \
				or (int(e[0]) == b and int(e[1]) == a):
			return
	ctx.nav_edges.append([a, b])

static func _connect_nearest_nav(ctx: Ctx, a: Vector3, b: Vector3) -> void:
	var ia := -1
	var ib := -1
	for i in ctx.nav_nodes.size():
		if (ctx.nav_nodes[i] as Vector3).distance_to(a) < 0.25:
			ia = i
		if (ctx.nav_nodes[i] as Vector3).distance_to(b) < 0.25:
			ib = i
	if ia >= 0 and ib >= 0:
		_nav_edge(ctx, ia, ib)

static func _nav_point_clear(p: Vector3, footprints: Array, radius := 0.55) -> bool:
	for f in footprints:
		if f.get("slab", false):
			continue
		var c: Vector3 = f.center
		var sz: Vector3 = f.size
		if p.y >= c.y + sz.y * 0.5 - 0.05:
			continue
		if p.y + 1.25 <= c.y - sz.y * 0.5:
			continue
		var dx := p.x - c.x
		var dz := p.z - c.z
		var yaw: float = f.yaw
		var lx := dx * cos(yaw) - dz * sin(yaw)
		var lz := dx * sin(yaw) + dz * cos(yaw)
		if absf(lx) <= sz.x * 0.5 + radius \
				and absf(lz) <= sz.z * 0.5 + radius:
			return false
	return true

static func _nav_path_clear(a: Vector3, b: Vector3, footprints: Array) -> bool:
	var d2 := Vector2(b.x - a.x, b.z - a.z).length()
	var steps := maxi(1, int(ceil(d2 / 0.45)))
	for s in range(steps + 1):
		var p := a.lerp(b, float(s) / float(steps))
		if not _nav_point_clear(p, footprints, 0.55):
			return false
	return true

# ---------------------------------------------------- structured spawns ----

static func _spire_spawn_points() -> Array:
	# Eight on the dock, six on each raised platform. The three hero points
	# below are validated against props/ramps by the builder; each tier is
	# filled with a small deterministic candidate pool if any spot is blocked.
	var out: Array = [
		Vector3(0, SPIRE_LOWER + 0.2, -22),
		Vector3(-24, SPIRE_LOWER + 0.2, -3),
		Vector3(24, SPIRE_LOWER + 0.2, -3),
		Vector3(-34, SPIRE_LOWER + 0.2, 8),
		Vector3(34, SPIRE_LOWER + 0.2, 8),
		Vector3(-22, SPIRE_LOWER + 0.2, 30),
		Vector3(22, SPIRE_LOWER + 0.2, 30),
		Vector3(0, SPIRE_LOWER + 0.2, 34),
	]
	for spec in [
			[SPIRE_L1, [[-20, -5], [-8, -5], [-22, -13], [-7, -11],
				[-23, -21], [-7, -21]]],
			[SPIRE_L2, [[8, -5], [22, -5], [8, -11], [22, -11],
				[7, -21], [22, -21]]],
			[SPIRE_L3, [[8, 10], [22, 10], [8, 16], [22, 16],
				[8, 22], [22, 22]]],
			[SPIRE_L4, [[-22, 10], [-8, 10], [-22, 16], [-8, 16],
				[-22, 22], [-8, 22]]]]:
		var y: float = float(spec[0]) + 0.2
		for xz in spec[1]:
			out.append(Vector3(float(xz[0]), y, float(xz[1])))
	return out

static func _make_structured_spawns(ctx: Ctx, id: String) -> Array:
	var out: Array = []
	if id == "spire":
		out = _spire_spawn_points()
		return out
	if id == "habitat":
		var pad_rooms := {2: true, 3: true, 5: true, 7: true, 12: true}
		for i in ctx.rooms_meta.size():
			if pad_rooms.has(i):
				continue
			var c: Vector3 = ctx.rooms_meta[i].center
			out.append(c + Vector3(0, 0.2, 0))
		for x in [-17.7, -5.9, 5.9, 17.7]:
			for z in [-5.9, 5.9]:
				out.append(Vector3(x, 0.2, z))
		for x in [-17.7, -5.9, 5.9, 17.7]:
			for z in [-17.7, 17.7]:
				out.append(Vector3(x, 0.2, z))
		for x in [-29.5, 29.5]:
			for z in [-11.8, 0.0, 11.8]:
				out.append(Vector3(x, 0.2, z))
	elif id == "cargo":
		for x in [-20.0, -12.0, -4.0, 4.0, 12.0, 20.0]:
			for z in [-12.0, -4.0, 4.0, 12.0]:
				out.append(Vector3(x, 0.2, z))
		for p in [Vector3(30, 0.2, 22), Vector3(30, 0.2, -22),
				Vector3(-30, 0.2, 22), Vector3(-30, 0.2, -22),
				Vector3(30, 0.2, 4), Vector3(30, 0.2, -4),
				Vector3(-30, 0.2, 4), Vector3(-30, 0.2, -4)]:
			out.append(p)
	elif id == "decks":
		# Level-aware candidate pools: 12 lower, 12 mezzanine, 8 upper bridge.
		var lower: Array = []
		var mid: Array = []
		var upper: Array = []
		for ix in range(-7, 8):
			for iz in range(-7, 8):
				var p := Vector3(float(ix) * 4.0, 0.2, float(iz) * 4.0)
				if Vector2(p.x, p.z).length() > 32.0:
					continue
				if clear_of_footprints(p, ctx.footprints):
					lower.append(p)
		for ix in range(-6, 7):
			for iz in range(-6, 7):
				var p := Vector3(float(ix) * 4.0, DECKS_MID + 0.2,
					float(iz) * 4.0)
				var ax := absf(p.x)
				var az := absf(p.z)
				if ax < 13.0 and az < 13.0:
					continue  # central atrium void
				if ax > 26.0 or az > 26.0:
					continue
				if ax < 13.0 or az < 13.0:
					if ax > 26.0 or az > 26.0:
						continue
				if clear_of_footprints(p, ctx.footprints):
					mid.append(p)
		for i in 8:
			var z := -14.0 + float(i) * 4.0
			var x := 2.0 if i % 2 == 0 else -2.0
			var p := Vector3(x, DECKS_UPPER + 0.2, z)
			if clear_of_footprints(p, ctx.footprints):
				upper.append(p)
		var picked: Array = []
		_greedy_pick_spawns(picked, lower, 12, 5.2)
		_greedy_pick_spawns(picked, mid, 12, 5.2)
		_greedy_pick_spawns(picked, upper, 8, 5.0)
		out = picked
	return out

static func _greedy_pick_spawns(existing: Array, pool: Array, wanted: int,
		min_dist: float) -> void:
	var remaining := pool.duplicate()
	var added := 0
	while added < wanted and not remaining.is_empty():
		var best_i := -1
		var best_score := -1.0
		for i in remaining.size():
			var c: Vector3 = remaining[i]
			var d := INF
			for q in existing:
				d = minf(d, c.distance_to(q))
			if d > best_score:
				best_score = d
				best_i = i
		if best_i < 0 or (not existing.is_empty() and best_score < min_dist):
			break
		existing.append(remaining[best_i])
		remaining.remove_at(best_i)
		added += 1

static func _make_structured_powerups(ctx: Ctx, id: String) -> Array:
	var out: Array = []
	if id == "spire":
		# One pad per tier plus a bonus pad on the top of the jump shaft.
		return [
			Vector3(0, SPIRE_LOWER + 0.2, 3),
			Vector3(-15, SPIRE_L1 + 0.2, -13),
			Vector3(15, SPIRE_L2 + 0.2, -13),
			Vector3(15, SPIRE_L3 + 0.2, 16),
			Vector3(-15, SPIRE_L4 + 0.2, 16),
			Vector3(0, 12.4 + 0.2, 3),
		]
	if id == "habitat":
		for i in [2, 3, 5, 7, 12]:
			var c: Vector3 = ctx.rooms_meta[i].center
			out.append(c + Vector3(0, 0.2, 0))
	elif id == "cargo":
		var xs := [-24.0, -16.0, -8.0, 0.0, 8.0, 16.0, 24.0]
		var zs := [-16.0, -8.0, 0.0, 8.0, 16.0]
		for cell in [Vector2i(3, 2), Vector2i(1, 1), Vector2i(5, 1),
				Vector2i(1, 3), Vector2i(5, 3)]:
			out.append(Vector3(float(xs[cell.x]), 0.2, float(zs[cell.y])))
	elif id == "decks":
		out = [Vector3(0, 0.2, 0), Vector3(-16, 0.2, 16),
			Vector3(10, DECKS_MID + 0.2, -19.5),
			Vector3(19.5, DECKS_MID + 0.2, 0),
			Vector3(0, DECKS_UPPER + 0.2, 0)]
	return out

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
		if f.get("slab", false):
			continue
		var c: Vector3 = f.center
		var s: Vector3 = f.size
		# Standing on top of the footprint (e.g. an upper deck / ramp top)
		# or well below it (lower deck under an upper ramp) is clear.
		if p.y >= c.y + s.y * 0.5 - 0.08:
			continue
		if p.y + 1.35 <= c.y - s.y * 0.5:
			continue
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
		if f.get("proxy", false) or f.get("wall", false) \
				or f.get("slab", false):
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
		if fi.get("proxy", false) or fi.get("wall", false) \
				or fi.get("slab", false):
			continue
		for j in range(i + 1, footprints.size()):
			var fj: Dictionary = footprints[j]
			if fj.get("proxy", false) or fj.get("wall", false) \
					or fj.get("slab", false):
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
