class_name ArenaMap
## The circular paintball arena: a sealed bowl — solid outer wall, domed
## starry sky, gentle ramps (never steps) and a central hub.
##
## v0.8.3 turned the interior into a maze: three staggered rings of radial
## spokes plus concentric arc walls partitioning the lanes, so sightlines
## zigzag instead of running clean across the bowl. Geometry comes from
## authored, deterministic tables so tests can assert placement. 32 unique
## spawns live in three bands; the server assigns them fairly at match
## start (see SpawnPicker).

const MAP_NAME := "the arena"

const RADIUS := 55.0            # playfield radius (tightened: less empty space)
const WALL_H := 5.0             # outer wall height
const FULL_WALL_H := 3.2        # interior full walls / spokes
const HALF_WALL_H := 1.1        # waist-high cover
const RING_SEGMENTS := 28       # chord boxes forming the closed outer ring
const RING_OVERLAP := 1.18      # chord length factor: joints overlap, ring closes
const DOME_RADIUS := 160.0

# [count, radius] per band, outermost first: 32 unique spawns. Bands sit
# in the LANES between arc rings (rings live at 12/20/28/36/44/50).
const SPAWN_BANDS := [[8, 47.0], [8, 32.0], [8, 24.0], [8, 16.0]]
const SPAWN_ANGLE_OFFSETS := [0.0, 15.0, 7.5, 22.5]

# Cover table: [kind, ...] — kinds and their field layouts:
#   ringarc - concentric ARC wall:    [_, start_deg, span_deg, radius]
#             chord-box chain hugging the circle (outer-ring technique);
#             the signature maze element from the author's references
#   spoke   - radial stub/connectors: [_, angle, r_inner, r_outer]
#             placed at arc ENDPOINTS so walls meet at T-junctions
#   window  - tangential wall with a mid-height opening (posts/sill/
#             header):                [_, angle, r_low, r_high]
#   half    - radial waist-high obstacle: [_, angle, r_inner, r_outer]
# The v0.8.3 maze: five staggered arc rings (each ring's gaps rotated
# from its neighbours') plus radial stubs joining ring lines — paths
# spiral between lanes instead of running clean across the bowl. Half
# bunkers live in the open lanes; the rim keeps shoot-through slits.
const COVER_TABLE := [
	# Ring 1 (r12) — hub collar; gaps centred 105/225/345.
	["ringarc", 15.0, 60.0, 12.0], ["ringarc", 135.0, 60.0, 12.0],
	["ringarc", 255.0, 60.0, 12.0],
	# Ring 2 (r20) — rotated 60 deg; gaps centred 30/150/270.
	["ringarc", 60.0, 60.0, 20.0], ["ringarc", 180.0, 60.0, 20.0],
	["ringarc", 300.0, 60.0, 20.0],
	# Ring 3 (r28) — gaps centred 15/135/255.
	["ringarc", 45.0, 60.0, 28.0], ["ringarc", 165.0, 60.0, 28.0],
	["ringarc", 285.0, 60.0, 28.0],
	# Ring 4 (r36) — gaps centred 45/165/285.
	["ringarc", 75.0, 60.0, 36.0], ["ringarc", 195.0, 60.0, 36.0],
	["ringarc", 315.0, 60.0, 36.0],
	# Ring 5 (r44) — gaps centred 75/195/315.
	["ringarc", 105.0, 60.0, 44.0], ["ringarc", 225.0, 60.0, 44.0],
	["ringarc", 345.0, 60.0, 44.0],
	# Rim (r50) — four heavier arcs pocketing the outer lane.
	["ringarc", 0.0, 50.0, 50.0], ["ringarc", 90.0, 50.0, 50.0],
	["ringarc", 180.0, 50.0, 50.0], ["ringarc", 270.0, 50.0, 50.0],
	# Radial stubs at arc endpoints: T-junctions that force detours.
	["spoke", 75.0, 12.0, 20.0], ["spoke", 195.0, 12.0, 20.0],
	["spoke", 315.0, 12.0, 20.0],
	["spoke", 30.0, 28.0, 36.0], ["spoke", 150.0, 28.0, 36.0],
	["spoke", 270.0, 28.0, 36.0],
	["spoke", 105.0, 36.0, 44.0], ["spoke", 225.0, 36.0, 44.0],
	["spoke", 345.0, 36.0, 44.0],
	# Shoot-through slits in two rim gaps.
	["window", 160.0, 47.0, 53.0], ["window", 340.0, 47.0, 53.0],
	# Waist-high bunkers scattered in the open lanes (kept scarce).
	["half", 30.0, 14.0, 18.0], ["half", 150.0, 22.0, 26.0],
	["half", 270.0, 14.0, 18.0], ["half", 75.0, 30.0, 34.0],
	["half", 285.0, 38.0, 42.0],
]

# Raised decks: [x, z, ramp_yaw_deg] — each reached by a <=30 deg ramp.
const DECKS := [[24.0, -24.0, 200.0], [-27.0, 24.0, 20.0]]
const HUB_RAMP_YAW := 90.0


static func build(parent: Node) -> Dictionary:
	var map := Node3D.new()
	map.name = "ArenaMap"
	parent.add_child(map)

	var mats := _make_materials()
	var footprints: Array = []
	var ramps: Array = []

	_build_floor(map, mats)
	_build_outer_ring(map, mats, footprints)
	_build_cover(map, mats, footprints)
	_build_hub(map, mats, footprints, ramps)
	for d in DECKS:
		_build_deck(map, mats, footprints, ramps, d)
	_build_dome(map)
	_build_environment(map)

	var spawns := _make_spawns(footprints)
	return {
		"player_spawn": spawns[0],
		"spawns": spawns,
		"powerup_points": _make_powerup_points(spawns, footprints),
		"footprints": footprints,
		"ramps": ramps,
	}

# ------------------------------------------------------------- structure ---

static func _make_materials() -> Dictionary:
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color(0.82, 0.83, 0.86)
	wall.roughness = 0.85

	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.34, 0.35, 0.38)
	floor_mat.roughness = 0.95

	var crate := StandardMaterial3D.new()
	crate.albedo_color = Color(0.5, 0.52, 0.58)
	crate.roughness = 0.8

	return {"wall": wall, "floor": floor_mat, "cover": crate}

static func _box(map: Node3D, mats: Dictionary, center: Vector3,
		yaw: float, size: Vector3, mat: Material,
		footprints: Array) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = center
	body.rotation.y = yaw
	map.add_child(body)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mat
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	footprints.append({"center": center, "size": size, "yaw": yaw})

static func _build_floor(map: Node3D, mats: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	map.add_child(body)
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = RADIUS
	cyl.bottom_radius = RADIUS
	cyl.height = 1.0
	mesh.mesh = cyl
	mesh.material_override = mats.floor
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = RADIUS
	shape.height = 1.0
	col.shape = shape
	col.position = Vector3(0, -0.5, 0)  # top surface at y=0
	body.add_child(col)

static func _build_outer_ring(map: Node3D, mats: Dictionary,
		footprints: Array) -> void:
	# Closed ring of overlapping chords: no gates, nobody leaves the bowl.
	var seg := TAU / float(RING_SEGMENTS)
	var chord := 2.0 * RADIUS * sin(seg / 2.0)
	var mid_r := RADIUS * cos(seg / 2.0)
	for s in RING_SEGMENTS:
		var theta := seg * (float(s) + 0.5)
		var c := Vector3(mid_r * cos(theta), WALL_H / 2.0, mid_r * sin(theta))
		_box(map, mats, c, -theta,
			Vector3(1.5, WALL_H, chord * RING_OVERLAP), mats.wall, footprints)

static func _build_cover(map: Node3D, mats: Dictionary, footprints: Array) -> void:
	for entry in COVER_TABLE:
		var kind := String(entry[0])
		var angle := deg_to_rad(float(entry[1]))
		var r0 := float(entry[2])
		var r1 := float(entry[3])
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		match kind:
			"spoke":
				var mid := (r0 + r1) / 2.0
				_box(map, mats, Vector3(dir.x * mid, FULL_WALL_H / 2.0, dir.z * mid),
					PI / 2.0 - angle, Vector3(0.6, FULL_WALL_H, r1 - r0),
					mats.wall, footprints)
			"half":
				var mid_h := (r0 + r1) / 2.0
				_box(map, mats, Vector3(dir.x * mid_h, HALF_WALL_H / 2.0, dir.z * mid_h),
					PI / 2.0 - angle, Vector3(0.6, HALF_WALL_H, r1 - r0),
					mats.cover, footprints)
			"ringarc":
				# Concentric ARC wall: a span of degrees at the given
				# radius, approximated by overlapping chord boxes hugging
				# the circle (the outer ring's technique). Fields here are
				# [start_deg, span_deg, radius], not inner/outer radii.
				var start_a := deg_to_rad(float(entry[1]))
				var span_a := deg_to_rad(float(entry[2]))
				var r_a := float(entry[3])
				var segs := maxi(2, int(round(rad_to_deg(span_a) / 12.0)))
				var seg_ang := span_a / float(segs)
				var chord := 2.0 * r_a * sin(seg_ang / 2.0) * 1.15
				for s_i in segs:
					var t := start_a + seg_ang * (float(s_i) + 0.5)
					var cd := Vector3(cos(t), 0.0, sin(t))
					# Local +Z must follow the tangent (-sin t, 0, cos t):
					# yaw = -t gives sin(yaw) = -sin t, cos(yaw) = cos t.
					_box(map, mats,
						Vector3(cd.x * r_a, FULL_WALL_H / 2.0, cd.z * r_a),
						-t, Vector3(0.7, FULL_WALL_H, chord),
						mats.wall, footprints)
			"window":
				# Tangential wall split around a mid-height opening:
				# sill, header and side posts leave a shoot-through gap.
				var mid_w := (r0 + r1) / 2.0
				var span := r1 - r0
				var tangent := Vector3(-dir.z, 0.0, dir.x)
				var yaw_w := atan2(tangent.x, tangent.z)
				var base := dir * mid_w
				var post := 1.2
				# side posts
				var off := -(span / 2.0 - post / 2.0)
				for side in [off, -off]:
					var pc: Vector3 = base + tangent * side
					_box(map, mats, Vector3(pc.x, FULL_WALL_H / 2.0, pc.z),
						yaw_w, Vector3(0.6, FULL_WALL_H, post),
						mats.wall, footprints)
				# sill (0..1.1) and header (2.3..top) span the opening
				var sc := base
				_box(map, mats, Vector3(sc.x, 0.55, sc.z), yaw_w,
					Vector3(0.6, 1.1, span - 2.0 * post), mats.wall, footprints)
				_box(map, mats, Vector3(sc.x, (2.3 + FULL_WALL_H) / 2.0, sc.z), yaw_w,
					Vector3(0.6, FULL_WALL_H - 2.3, span - 2.0 * post),
					mats.wall, footprints)

static func _build_hub(map: Node3D, mats: Dictionary, footprints: Array,
		ramps: Array) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	map.add_child(body)
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 6.0
	cyl.bottom_radius = 6.0
	cyl.height = 1.0
	mesh.mesh = cyl
	mesh.material_override = mats.cover
	mesh.position = Vector3(0, 0.5, 0)
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 6.0
	shape.height = 1.0
	col.shape = shape
	col.position = Vector3(0, 0.5, 0)
	body.add_child(col)
	# Ramp climbs FROM the floor OUTWARD point INTO the hub rim: rise 1.0
	# (hub top) over run 2.6 (~21 deg), walking on/off without jumping.
	var out_dir := Vector3(cos(deg_to_rad(HUB_RAMP_YAW)), 0.0,
		sin(deg_to_rad(HUB_RAMP_YAW)))
	var hub_run := 2.6
	_ramp(map, mats, ramps, out_dir * (6.0 + hub_run),
		deg_to_rad(HUB_RAMP_YAW + 180.0), 4.0, hub_run, 1.0)

static func _build_deck(map: Node3D, mats: Dictionary, footprints: Array,
		ramps: Array, spec: Array) -> void:
	var px := float(spec[0])
	var pz := float(spec[1])
	var ramp_yaw := deg_to_rad(float(spec[2]))
	var body := StaticBody3D.new()
	body.collision_layer = 1
	map.add_child(body)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(8.0, 1.2, 8.0)
	mesh.mesh = box
	mesh.material_override = mats.cover
	mesh.position = Vector3(px, 0.6, pz)
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(8.0, 1.2, 8.0)
	col.shape = shape
	col.position = Vector3(px, 0.6, pz)
	body.add_child(col)
	footprints.append({"center": Vector3(px, 0.6, pz),
		"size": Vector3(8.0, 1.2, 8.0), "yaw": 0.0})
	# Ramp from just outside the deck edge up onto the deck top (1.2 high,
	# ~25 deg): walkable both ways, no jump.
	var out_dir := Vector3(cos(ramp_yaw), 0.0, sin(ramp_yaw))
	var deck_run := 2.6
	_ramp(map, mats, ramps,
		Vector3(px, 0, pz) + out_dir * (4.0 + deck_run),
		ramp_yaw + PI, 4.0, deck_run, 1.2)

## Gentle ramp: rise `rise` over `run`, slope asserted <= 30 deg elsewhere.
## Walkable on/off without jumping (climb limit is 45 deg).
static func _ramp(map: Node3D, mats: Dictionary, ramps: Array,
		base: Vector3, yaw: float, width: float, run: float, rise: float) -> void:
	var slope := atan2(rise, run)
	ramps.append(rad_to_deg(slope))
	var length := sqrt(run * run + rise * rise)
	var dir := Vector3(cos(yaw), 0.0, sin(yaw))
	var center := base + dir * (run / 2.0) + Vector3(0, rise / 2.0, 0)
	var b := Basis(Vector3.UP, -yaw + PI / 2.0) * Basis(Vector3.RIGHT, -slope)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.global_transform = Transform3D(b, center)
	map.add_child(body)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width, 0.4, length)
	mesh.mesh = box
	mesh.material_override = mats.cover
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, 0.4, length)
	col.shape = shape
	body.add_child(col)

static func _build_dome(map: Node3D) -> void:
	# Inverted sphere with a procedural starfield: the "domed skybox".
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = DOME_RADIUS
	sphere.height = DOME_RADIUS * 2.0
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _star_texture()
	mat.cull_mode = BaseMaterial3D.CULL_FRONT  # seen from inside
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material_override = mat
	map.add_child(mesh)

static func _star_texture() -> ImageTexture:
	var size := 512
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	img.fill(Color(0.015, 0.017, 0.035))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	for i in 900:
		var x := rng.randi_range(0, size - 1)
		var y := rng.randi_range(0, size - 1)
		var bright := rng.randf_range(0.35, 1.0)
		if rng.randf() < 0.08:
			bright = 1.0
		img.set_pixel(x, y, Color(bright, bright, bright * rng.randf_range(0.9, 1.0)))
	return ImageTexture.create_from_image(img)

static func _build_environment(map: Node3D) -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = 1  # solid colour (enum names differ per build)
	env.background_color = Color(0.01, 0.012, 0.03)
	env.ambient_light_source = 2  # colour
	env.ambient_light_color = Color(0.55, 0.6, 0.75)
	env.ambient_light_energy = 0.55
	world.environment = env
	map.add_child(world)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-55, 30, 0)
	moon.light_color = Color(0.75, 0.8, 0.95)
	moon.light_energy = 0.9
	map.add_child(moon)

# ------------------------------------------------------------------ spawns ---

## 32 unique spawns in four lane bands, nudged clear of every wall
## footprint. Angle nudges slide along the band; radius jitter stays
## inside the lane so a candidate can also duck under/over a stray
## footprint edge without crossing a ring wall.
static func _make_spawns(footprints: Array) -> Array:
	var out: Array = []
	for band_i in SPAWN_BANDS.size():
		var count := int(SPAWN_BANDS[band_i][0])
		var radius := float(SPAWN_BANDS[band_i][1])
		var offset: float = float(SPAWN_ANGLE_OFFSETS[band_i])
		for j in count:
			var angle := deg_to_rad(offset + 360.0 * float(j) / float(count))
			var placed := false
			for nudge in [0.0, 8.0, -8.0, 16.0, -16.0, 24.0, -24.0, 32.0, -32.0]:
				for dr in [0.0, -2.5, 2.5]:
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
	return out

static func _make_powerup_points(spawns: Array, footprints: Array) -> Array:
	var pts: Array = []
	for ring in [[16.0, 20.0], [32.0, 80.0], [24.0, 200.0], [40.0, 300.0]]:
		var radius := float(ring[0])
		var base := float(ring[1])
		for j in 3:
			var a := deg_to_rad(base + 120.0 * float(j))
			var p := Vector3(radius * cos(a), 0.2, radius * sin(a))
			if clear_of_footprints(p, footprints):
				pts.append(p)
	return pts

## Public so tests can assert spawn placement against built geometry.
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