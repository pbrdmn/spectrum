class_name ShipDeckMap

## Human-readable map name for logs and UI ("the map" when unnamed).
const MAP_NAME := "ship deck"
## Map 1 — retro-sci-fi ship deck (ADR-0011): a single enclosed deck with
## cross-shaped hallways, four quadrant rooms, one ramp + overpass platform,
## emissive light strips, and cover crates.
##
## Built entirely from primitive modules (boxes + rotated ramp) with shared
## materials — walls white/light, floors/ceilings medium grey, neutral so
## player colors stay the only saturated elements. The map returns spawn
## points, powerup points, and the player spawn; maps are data, not code —
## later maps are new arrangement sets using the same module kit.
##
## Layout (top-down, x right, z down):
##
##   hull 60 x 44, walls/ceiling height 5
##   +--------------------------------------------------+
##   |  NW room        #  #  NE room                    |
##   |  (-30..-4,     #  #  (4..30, -22..-4)            |
##   |   -22..-4)   ##  ##                              |
##   |             # doorway gaps ##                    |
##   |  ============ cross hallways (8 wide) =========  |
##   |             ##  ##                               |
##   |  SW room        #  #  SE room + ramp/overpass    |
##   |  (-30..-4,      #  #  (4..30, 4..22)             |
##   |   4..22)          #  #                      [==] |
##   +--------------------------------------------------+
##        [# = cover crates, [==] = ramp -> platform]

const HULL_HEIGHT := 5.0
const WALL_T := 0.5
const DOOR_WIDTH := 5.0
const DOOR_HEIGHT := 3.5

# Wall segments: [center_x, center_z, size_x, size_z] — full height.
# Doorway gaps arise between segments; headers close them above DOOR_HEIGHT.
const HULL_WALLS := [
	[0.0, -22.0, 61.0, WALL_T],   # north hull
	[0.0, 22.0, 61.0, WALL_T],    # south hull
	[-30.0, 0.0, WALL_T, 45.0],   # west hull
	[30.0, 0.0, WALL_T, 45.0],    # east hull
]
const INTERIOR_WALLS := [
	# NW room — south wall (z=-4) with doorway at x in [-20,-15]
	[-25.0, -4.0, 10.0, WALL_T],
	[-9.5, -4.0, 11.0, WALL_T],
	# NW room — east wall (x=-4) with doorway at z in [-16,-11]
	[-4.0, -19.0, WALL_T, 6.0],
	[-4.0, -7.5, WALL_T, 7.0],
	# NE room — south wall (z=-4) with doorway at x in [15,20]
	[9.5, -4.0, 11.0, WALL_T],
	[25.0, -4.0, 10.0, WALL_T],
	# NE room — west wall (x=4) with doorway at z in [-16,-11]
	[4.0, -19.0, WALL_T, 6.0],
	[4.0, -7.5, WALL_T, 7.0],
	# SW room — north wall (z=4) with doorway at x in [-20,-15]
	[-25.0, 4.0, 10.0, WALL_T],
	[-9.5, 4.0, 11.0, WALL_T],
	# SW room — east wall (x=-4) with doorway at z in [11,16]
	[-4.0, 7.5, WALL_T, 7.0],
	[-4.0, 19.0, WALL_T, 6.0],
	# SE room — north wall (z=4) with doorway at x in [15,20]
	[9.5, 4.0, 11.0, WALL_T],
	[25.0, 4.0, 10.0, WALL_T],
	# SE room — west wall (x=4) with doorway at z in [11,16]
	[4.0, 7.5, WALL_T, 7.0],
	[4.0, 19.0, WALL_T, 6.0],
]
# Doorway headers: [center_x, center_z, size_x, size_z] — span the gaps.
const DOOR_HEADERS := [
	[-17.5, -4.0, DOOR_WIDTH, WALL_T],
	[-4.0, -13.5, WALL_T, DOOR_WIDTH],
	[17.5, -4.0, DOOR_WIDTH, WALL_T],
	[4.0, -13.5, WALL_T, DOOR_WIDTH],
	[-17.5, 4.0, DOOR_WIDTH, WALL_T],
	[-4.0, 13.5, WALL_T, DOOR_WIDTH],
	[17.5, 4.0, DOOR_WIDTH, WALL_T],
	[4.0, 13.5, WALL_T, DOOR_WIDTH],
]
# Cover crates: [x, y_center, z, size_x, size_y, size_z]
const CRATES := [
	[-20.0, 1.0, -13.0, 3.0, 2.0, 3.0],
	[-10.0, 0.75, -18.0, 2.0, 1.5, 2.0],
	[20.0, 1.0, -13.0, 3.0, 2.0, 3.0],
	[10.0, 0.75, -18.0, 2.0, 1.5, 2.0],
	[-20.0, 1.0, 13.0, 3.0, 2.0, 3.0],
	[-10.0, 0.75, 18.0, 2.0, 1.5, 2.0],
	[10.0, 1.0, 10.0, 3.0, 2.0, 3.0],
	[12.0, 0.75, 18.0, 2.0, 1.5, 2.0],
	# hallway cover, off the center lines
	[-14.0, 1.0, 2.5, 2.0, 2.0, 2.0],
	[14.0, 1.0, -2.5, 2.0, 2.0, 2.0],
]
# Emissive light strips (visual only): [x, y, z, size_x, size_y, size_z]
const LIGHT_STRIPS := [
	[0.0, 4.85, -3.5, 56.0, 0.15, 0.3],   # E-W hallway, north edge
	[0.0, 4.85, 3.5, 56.0, 0.15, 0.3],    # E-W hallway, south edge
	[-3.5, 4.85, 0.0, 0.3, 0.15, 40.0],   # N-S hallway, west edge
	[3.5, 4.85, 0.0, 0.3, 0.15, 40.0],    # N-S hallway, east edge
	[-17.0, 4.85, -13.0, 12.0, 0.15, 0.6], # NW room
	[17.0, 4.85, -13.0, 12.0, 0.15, 0.6],  # NE room
	[-17.0, 4.85, 13.0, 12.0, 0.15, 0.6],  # SW room
	[17.0, 4.85, 13.0, 12.0, 0.15, 0.6],   # SE room
	[26.0, 4.85, 18.0, 4.0, 0.15, 0.6],    # overpass platform
]
# Point lights (actual illumination): [x, y, z, energy, range]
const POINT_LIGHTS := [
	[0.0, 4.3, 0.0, 5.0, 24.0],     # cross center
	[-17.0, 4.3, -13.0, 3.5, 20.0], # NW room
	[17.0, 4.3, -13.0, 3.5, 20.0],  # NE room
	[-17.0, 4.3, 13.0, 3.5, 20.0],  # SW room
	[17.0, 4.3, 13.0, 3.5, 20.0],   # SE room
	[26.0, 4.3, 18.0, 2.5, 12.0],   # overpass
]
# Spawn points: two per room (bots/humans spawn here). Checked clear of
# crates, walls, and the ramp.
const SPAWN_POINTS := [
	[-24.0, 0.1, -10.0], [-13.0, 0.1, -17.0],   # NW
	[24.0, 0.1, -10.0], [13.0, 0.1, -17.0],     # NE
	[-24.0, 0.1, 10.0], [-13.0, 0.1, 17.0],     # SW
	[7.0, 0.1, 6.5], [13.0, 0.1, 14.0],         # SE
]
# Powerup spawner points: room centers, cross center, hallway ends,
# and one on the overpass (a reward spot reachable via the ramp).
const POWERUP_POINTS := [
	[-17.0, 0.0, -13.0], [17.0, 0.0, -13.0],
	[-17.0, 0.0, 13.0], [17.0, 0.0, 13.0],
	[0.0, 0.0, 0.0],          # contested cross center
	[-24.0, 0.0, 0.0], [24.0, 0.0, 0.0],
	[26.0, 2.5, 18.0],        # on the overpass platform
]

# Human spawn: cross center, offset so the player doesn't insta-collect the
# contested center powerup at spawn.
const PLAYER_SPAWN := Vector3(0, 0.1, 2.5)

static func build(parent: Node) -> Dictionary:
	var map := Node3D.new()
	map.name = "ShipDeckMap"
	parent.add_child(map)

	var mats := _make_materials()
	_build_slabs(map, mats)
	_build_walls(map, mats)
	_build_crates(map, mats)
	_build_ramp_and_platform(map, mats)
	_build_light_strips(map, mats)
	_build_lights(map)
	_build_environment(map)

	return {
		"player_spawn": PLAYER_SPAWN,
		"spawns": SPAWN_POINTS.map(func(p: Array) -> Vector3:
			return Vector3(p[0], p[1], p[2])),
		"powerup_points": POWERUP_POINTS.map(func(p: Array) -> Vector3:
			return Vector3(p[0], p[1], p[2])),
	}

# ------------------------------------------------------------- module kit ---

static func _make_materials() -> Dictionary:
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color(0.88, 0.88, 0.85)  # white/light walls
	wall.roughness = 0.85

	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.42, 0.43, 0.45)  # medium grey floor
	floor_mat.roughness = 0.9

	var ceiling := StandardMaterial3D.new()
	ceiling.albedo_color = Color(0.38, 0.39, 0.41)  # medium grey ceiling
	ceiling.roughness = 0.9

	var crate := StandardMaterial3D.new()
	crate.albedo_color = Color(0.55, 0.57, 0.62)
	crate.roughness = 0.8

	var light_strip := StandardMaterial3D.new()
	light_strip.albedo_color = Color(0.9, 0.95, 1.0)
	light_strip.emission_enabled = true
	light_strip.emission = Color(0.85, 0.92, 1.0)
	light_strip.emission_energy_multiplier = 1.3

	return {"wall": wall, "floor": floor_mat, "ceiling": ceiling,
		"crate": crate, "light": light_strip}

static func _box(parent: Node, box_name: String, size: Vector3, at: Vector3,
		material: Material, rotation_x := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = box_name
	body.collision_layer = 1  # world
	body.position = at
	body.rotation.x = rotation_x
	parent.add_child(body)

	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	mesh.material_override = material
	body.add_child(mesh)

	var col := CollisionShape3D.new()
	col.name = "Collision"
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	return body

static func _build_slabs(map: Node3D, mats: Dictionary) -> void:
	_box(map, "Floor", Vector3(61, 1, 45), Vector3(0, -0.5, 0), mats.floor)
	_box(map, "Ceiling", Vector3(61, 1, 45), Vector3(0, HULL_HEIGHT + 0.5, 0), mats.ceiling)

static func _build_walls(map: Node3D, mats: Dictionary) -> void:
	var idx := 0
	for seg in HULL_WALLS + INTERIOR_WALLS:
		idx += 1
		_box(map, "Wall%d" % idx,
			Vector3(seg[2], HULL_HEIGHT, seg[3]),
			Vector3(seg[0], HULL_HEIGHT * 0.5, seg[1]), mats.wall)
	for seg in DOOR_HEADERS:
		idx += 1
		var header_h := HULL_HEIGHT - DOOR_HEIGHT
		_box(map, "Header%d" % idx,
			Vector3(seg[2], header_h, seg[3]),
			Vector3(seg[0], DOOR_HEIGHT + header_h * 0.5, seg[1]), mats.wall)

static func _build_crates(map: Node3D, mats: Dictionary) -> void:
	var idx := 0
	for c in CRATES:
		idx += 1
		_box(map, "Crate%d" % idx, Vector3(c[3], c[4], c[5]),
			Vector3(c[0], c[1], c[2]), mats.crate)

static func _build_ramp_and_platform(map: Node3D, mats: Dictionary) -> void:
	# Overpass platform (SE room corner), top at y=2.5.
	_box(map, "Platform", Vector3(7, 0.5, 6), Vector3(26, 2.25, 18), mats.wall)
	# Support pillars.
	_box(map, "Pillar1", Vector3(0.5, 2.2, 0.5), Vector3(23.5, 1.1, 16), mats.wall)
	_box(map, "Pillar2", Vector3(0.5, 2.2, 0.5), Vector3(28.5, 1.1, 20), mats.wall)
	# Ramp: rises 2.5 over a 5.5 run (~24.4°) toward +Z, from the SE room
	# floor up to the platform edge. Walkable (max slope is 45°).
	var rise := 2.5
	var run := 5.5
	var length := sqrt(rise * rise + run * run)
	var angle := atan2(rise, run)
	_box(map, "Ramp", Vector3(3.0, 0.4, length), Vector3(26.0, rise * 0.5, 12.25),
		mats.floor, -angle)

static func _build_light_strips(map: Node3D, mats: Dictionary) -> void:
	var idx := 0
	for s in LIGHT_STRIPS:
		idx += 1
		var mesh := MeshInstance3D.new()
		mesh.name = "LightStrip%d" % idx
		var box_mesh := BoxMesh.new()
		box_mesh.size = Vector3(s[3], s[4], s[5])
		mesh.mesh = box_mesh
		mesh.material_override = mats.light
		mesh.position = Vector3(s[0], s[1], s[2])
		map.add_child(mesh)

static func _build_lights(map: Node3D) -> void:
	var idx := 0
	for l in POINT_LIGHTS:
		idx += 1
		var light := OmniLight3D.new()
		light.name = "RoomLight%d" % idx
		light.position = Vector3(l[0], l[1], l[2])
		light.light_energy = l[3]
		light.omni_range = l[4]
		light.light_color = Color(0.9, 0.93, 1.0)
		map.add_child(light)

static func _build_environment(map: Node3D) -> void:
	var env := Environment.new()
	# Numeric enum values verified against Godot 4.7 property hints
	# (constant names vary between versions):
	#   background_mode:        0=Clear, 1=Custom Color, 2=Sky
	#   ambient_light_source:   0=Background, 1=Disabled, 2=Color, 3=Sky
	env.background_mode = 1  # custom color
	env.background_color = Color(0.05, 0.055, 0.07)
	env.ambient_light_source = 2  # color
	env.ambient_light_color = Color(0.45, 0.48, 0.55)
	env.ambient_light_energy = 1.3
	var probe := WorldEnvironment.new()
	probe.name = "MapEnvironment"
	probe.environment = env
	map.add_child(probe)