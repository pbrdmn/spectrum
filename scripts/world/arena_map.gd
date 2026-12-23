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

# Openings cut through interior arc walls (author v0.10.0: interior
# walls get OPEN WINDOWS, not portholes — full-height passages doubling
# as extra maze routes). [ring_radius, centre_deg, width_deg]. Bands
# skip every segment an opening touches; coverage/furnishing/art logic
# treats those angles as bare wall.
const ARC_OPENINGS := [
	[20.0, 90.0, 12.0], [20.0, 330.0, 12.0],
	[28.0, 75.0, 12.0], [28.0, 195.0, 12.0], [28.0, 315.0, 12.0],
	[36.0, 90.0, 12.0], [36.0, 240.0, 12.0], [36.0, 0.0, 12.0],
	[44.0, 135.0, 12.0], [44.0, 255.0, 12.0], [44.0, 15.0, 12.0],
]

## True when (ring radius, angle) falls inside any opening (with a
## half-width margin so mounts never straddle a cut edge).
static func _angle_in_opening(r_ring: float, ang_deg: float) -> bool:
	for op in ARC_OPENINGS:
		if absf(float(op[0]) - r_ring) > 0.6:
			continue
		var diff := fmod(absf(ang_deg - float(op[1])) + 180.0, 360.0) - 180.0
		if absf(diff) <= float(op[2]) * 0.5 + 1.5:
			return true
	return false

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

# ------------------------------------------------------------- props (2001) --
# Furniture / greeblies / wall art: bland greys until struck — and every
# hit repaints ONLY the object hit. Composites are groups of INDEPENDENT
# Props (author v0.9.1: one chair turning red must not drag the table
# with it). Placement = authored landmarks + a deterministic furnishing
# pass that walks each maze ring planting units flush against its walls.
#
# Polar rows:    [kind, angle_deg, radius]; cluster kinds expand into
#                several independent pieces around that spot.
const PROP_POLAR := [
	# Monolith landmarks in the inner plazas.
	["monolith", 40.0, 16.0], ["monolith", 160.0, 16.0],
	["monolith", 280.0, 16.0],
	# Table-and-chair clusters (independent pieces each).
	["table_cluster", 100.0, 24.0], ["table_cluster", 220.0, 24.0],
	["table_cluster", 340.0, 32.0],
	# Consoles flanking the hub ramp.
	["console", 135.0, 10.0], ["console", 315.0, 10.0],
	# Tank pairs + hatch rings in the mid/outer lanes.
	["tanks", 60.0, 52.2], ["tanks", 240.0, 52.2],
	["hatch", 30.0, 40.0], ["hatch", 210.0, 40.0],
	# Benches by the hub; locker banks against the rim.
	["bench", 0.0, 9.0], ["bench", 180.0, 9.0],
	["lockers", 120.0, 52.3], ["lockers", 300.0, 52.3],
	# Crates flank existing structures (anchored stacks read intentional;
	# lone clusters in open lanes read as debris — author v0.10.0).
	["crates", 30.0, 41.8], ["crates", 210.0, 41.8],
	# Galley A — kitchen run backed on the rim's inner face (arc
	# 180-230 covers this stretch; window slits at 160/340 stay clear).
	["counter", 192.0, 49.1], ["counter", 200.0, 49.1],
	["counter", 208.0, 49.1],
	["cabinet", 192.0, 49.42], ["cabinet", 204.0, 49.42],
	["fridge", 215.0, 49.0],
	["table", 200.0, 47.2], ["chair", 200.0, 46.2],
	["chair", 200.0, 48.2], ["stool", 196.0, 47.6],
	# Wall art (mounted flush; no footprints): rim portholes — EXTERIOR
	# boundary only now (author: interior walls carry openings instead) —
	# plus conduit bands hugging four maze rings.
	["porthole", 25.0, 49.55, 1.0], ["porthole", 115.0, 49.55, 1.0],
	["porthole", 205.0, 49.55, 1.0], ["porthole", 295.0, 49.55, 1.0],
	["band", 60.0, 20.4, 12.0, 2.5], ["band", 150.0, 20.4, 12.0, 0.9],
	["band", 240.0, 28.4, 14.0, 2.5], ["band", 330.0, 28.4, 14.0, 0.9],
	["band", 30.0, 36.4, 12.0, 2.5], ["band", 120.0, 36.4, 12.0, 0.9],
	["band", 210.0, 44.4, 14.0, 2.5], ["band", 300.0, 44.4, 14.0, 0.9],
]

# Framed artwork (v0.10.0): [ring_radius, angle_deg, side(-1 inner face,
# +1 outer)]. Angles sit BETWEEN the furnishing cadence grid (14 deg +
# 12k) so frames never collide with wall units; every slot is still
# validated at build time (coverage/openings/stubs) and skipped with a
# warning when invalid. Kind cycles deterministically by index.
const ART_SLOTS := [
	[20.0, 74.0, -1.0], [20.0, 194.0, -1.0], [20.0, 314.0, -1.0],
	[20.0, 206.0, -1.0],
	[28.0, 86.0, 1.0], [28.0, 206.0, 1.0], [28.0, 326.0, 1.0],
	[28.0, 95.0, 1.0], [28.0, 215.0, 1.0],
	[36.0, 110.0, -1.0], [36.0, 218.0, -1.0], [36.0, 338.0, -1.0],
	[36.0, 122.0, -1.0],
	[44.0, 122.0, 1.0], [44.0, 242.0, 1.0], [44.0, 350.0, 1.0],
	[44.0, 130.0, 1.0],
]

# Light fixtures (v0.10.0): sconces ride walls [ring, side, angle]
# (validated like art); floor lamps stand in lane middles. The holo
# pedestal carries the shadow-casting hero light. Painted lamps cast
# their new colour (Prop.take_paint retints light_node + globes).
const SCONCE_SLOTS := [
	[20.0, 1.0, 30.0], [20.0, 1.0, 150.0],
	[20.0, 1.0, 80.0], [20.0, 1.0, 200.0], [20.0, 1.0, 320.0],
	[28.0, -1.0, 60.0], [28.0, -1.0, 180.0], [28.0, -1.0, 300.0],
	[28.0, -1.0, 40.0], [28.0, -1.0, 160.0], [28.0, -1.0, 280.0],
	[36.0, -1.0, 60.0], [36.0, -1.0, 180.0], [36.0, -1.0, 300.0],
	[36.0, -1.0, 80.0], [36.0, -1.0, 200.0], [36.0, -1.0, 320.0],
	[44.0, 1.0, 90.0], [44.0, 1.0, 210.0], [44.0, 1.0, 330.0],
	[44.0, 1.0, 115.0], [44.0, 1.0, 235.0], [44.0, 1.0, 275.0],
	[44.0, 1.0, 355.0],
	[50.0, -1.0, 30.0], [50.0, -1.0, 270.0],
	[50.0, -1.0, 20.0], [50.0, -1.0, 45.0], [50.0, -1.0, 100.0],
	[50.0, -1.0, 135.0], [50.0, -1.0, 280.0], [50.0, -1.0, 315.0],
]
const FLOOR_LAMPS := [
	[16.0, 30.0], [16.0, 210.0], [24.0, 120.0], [32.0, 60.0],
	[40.0, 240.0], [47.0, 60.0], [47.0, 300.0], [9.0, 45.0],
]

# Lane scatter (anti-emptiness, author v0.10.0): multi-piece clusters
# planted in the big void lanes — groups, never lone objects. Same polar
# encoding as PROP_POLAR; cluster kinds expand like the authored ones.
const SCATTER_SPOTS := [
	["table_cluster", 15.0, 16.0], ["table_cluster", 255.0, 24.0],
	["table_cluster", 125.0, 40.0],
	["crates", 140.0, 16.0], ["crates", 325.0, 40.0],
	["tanks", 80.0, 32.0], ["bench", 200.0, 32.0],
	["stool_chair_pair", 285.0, 47.0], ["stool_chair_pair", 45.0, 47.0],
]

# Floor greebles: low vent plates sprinkled near walls (validated clear
# of everything recorded so far — cluttered spots simply drop out).
const VENT_SPOTS := [
	[10.0, 60.0], [10.0, 240.0], [24.0, 80.0], [24.0, 260.0],
	[32.0, 20.0], [32.0, 200.0], [40.0, 160.0], [47.0, 120.0],
	[47.0, 240.0], [52.8, 180.0],
]

# Base conduits ("skirts") run along the ring face OPPOSITE each ring's
# furnishing side — the free face gains industrial base detail without
# ever meeting a wall unit's footprint.
const SKIRT_RINGS := [
	[12.0, 1.0, 12.0], [20.0, -1.0, 12.0], [28.0, 1.0, 14.0],
	[36.0, -1.0, 14.0], [44.0, 1.0, 14.0], [50.0, 1.0, 12.0],
]

# Absolute rows: [kind, x, z, y] (+ yaw degrees optional). Deck tops and
# the hub platform carry their own kit; galley B dresses deck 2.
const PROP_ABS := [
	["holo", 0.0, 0.0, 1.0],          # centrepiece pedestal under the oculus
	["console", 21.0, -27.0, 1.2, 200.0],
	["tank", 26.5, -21.0, 1.2, 20.0],
	["table", -27.0, 24.0, 1.2, 90.0],
	["chair", -25.6, 24.0, 1.2, 270.0],
	["bench", -23.5, 27.0, 1.2, 20.0],
	["counter", -29.0, 21.6, 1.2, 135.0],
	["fridge", -24.5, 21.3, 1.2, 315.0],
]

# Deterministic wall-furnishing pass (v0.9.1 "heaps more furniture"):
# walk each ring at the given cadence and plant units FLUSH against the
# chosen face wherever the arc actually covers the angle; every second
# slot drops a companion chair into the lane. Kind cycles by slot index
# — pure arithmetic, identical every run. side: -1 faces map centre,
# +1 faces the rim.
# Rooms (author v0.10.1): storage-dense stretches of wall with a FOCAL
# centrepiece in the lane in front — "walls surrounded in storage and a
# table/desk/focal point in the middle" — separated by passageways (the
# gaps between rooms plus the arc openings). Slots pack each stretch at
# a dense cadence; every third unit drops a companion chair; the focus
# lands mid-room ~2.6 m off the wall (skipped when its ground is
# occupied). Units flush where arcs back them; nothing straddles edges
# or openings. Pure arithmetic — identical every build.
# [ring_radius, side(-1 inner/+1 outer face), start_deg, span_deg, focus]
const ROOMS := [
	[12.0, -1.0, 20.0, 48.0, "crates"],
	[12.0, -1.0, 140.0, 48.0, "crates"],
	[12.0, -1.0, 260.0, 48.0, "crates"],
	[20.0, 1.0, 65.0, 48.0, "table"],
	[20.0, 1.0, 185.0, 48.0, "table"],
	[20.0, 1.0, 305.0, 48.0, "shelf"],
	[28.0, -1.0, 50.0, 48.0, "desk"],
	[28.0, -1.0, 170.0, 48.0, "desk"],
	[28.0, -1.0, 290.0, 48.0, "counter"],
	[36.0, 1.0, 80.0, 48.0, "table"],
	[36.0, 1.0, 200.0, 48.0, "bench"],
	[36.0, 1.0, 320.0, 48.0, "table"],
	[44.0, -1.0, 110.0, 48.0, "crates"],
	[44.0, -1.0, 230.0, 48.0, "table"],
	[44.0, -1.0, 350.0, 48.0, "bookcase"],
	[50.0, -1.0, 5.0, 40.0, "crates"],
	[50.0, -1.0, 95.0, 40.0, "desk"],
	[50.0, -1.0, 275.0, 40.0, "shelf"],
]

const ROOM_STEP_DEG := 7.0

# Furnishing exclusion zones the generator must not double-furnish:
# [angle_min_deg, angle_max_deg, r_min, r_max]. Galley A owns the rim
# stretch 188-220 deg (its counters/cabinets live there); decks and hub
# kit are additionally blocked by proximity to PROP_ABS/DECK positions.
const FURNISH_BLOCK_ZONES := [[188.0, 220.0, 42.0, 52.5]]



static func build(parent: Node) -> Dictionary:
	var map := Node3D.new()
	map.name = "ArenaMap"
	parent.add_child(map)

	var mats := _make_materials()
	var footprints: Array = []
	var ramps: Array = []

	_build_floor(map, mats)
	_build_floor_detail(map, mats)
	_build_outer_ring(map, mats, footprints)
	_build_cover(map, mats, footprints)
	_build_hub(map, mats, footprints, ramps)
	for d in DECKS:
		_build_deck(map, mats, footprints, ramps, d)
	# Everything recorded so far is wall/junction geometry (ring chords
	# overlap by design, windows share posts): exempt from the audit.
	for f in footprints:
		f["wall"] = true
	var props := _build_props(map, mats, footprints)
	_build_dome(map)
	_build_canopy(map, mats)
	_build_planet(map)
	_build_environment(map)

	var spawns := _make_spawns(footprints)
	return {
		"player_spawn": spawns[0],
		"spawns": spawns,
		"powerup_points": _make_powerup_points(spawns, footprints),
		"footprints": footprints,
		"ramps": ramps,
		"props": props,
		"materials": mats,
		# Furnishing contract: zero deep intersections between real
		# geometry footprints (arc spawn-margin proxies excluded).
		"overlaps": _overlap_violations(footprints),
	}

# ------------------------------------------------------------- structure ---

static func _make_materials() -> Dictionary:
	var wall := StandardMaterial3D.new()
	wall.albedo_color = Color(0.82, 0.83, 0.86)
	wall.roughness = 0.85

	var floor_mat := StandardMaterial3D.new()
	# Lightened for readability (v0.10.2): dark floors swallowed paint
	# splats visually ("shooting the ground does nothing") once ambient
	# came down and muted palette entries arrived. Sterile light decks
	# also match the 2001 reference better.
	floor_mat.albedo_color = Color(0.52, 0.53, 0.56)
	floor_mat.roughness = 0.9

	var crate := StandardMaterial3D.new()
	crate.albedo_color = Color(0.5, 0.52, 0.58)
	crate.roughness = 0.8

	# Canopy/structure steel: the dark end of the grey ladder (2001 mood).
	# Culling is DISABLED on all structural surfaces: hand-built geometry
	# must never vanish from one side again (v0.9.0 ghost walls) — Godot
	# shades double-sided correctly, and these are few cheap statics.
	var structure := StandardMaterial3D.new()
	structure.albedo_color = Color(0.16, 0.17, 0.19)
	structure.roughness = 0.9
	structure.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Floor panel-line detailing: slightly darker than the deck.
	var detail := StandardMaterial3D.new()
	detail.albedo_color = Color(0.24, 0.25, 0.28)
	detail.roughness = 0.9
	detail.cull_mode = BaseMaterial3D.CULL_DISABLED

	wall.cull_mode = BaseMaterial3D.CULL_DISABLED

	return {"wall": wall, "floor": floor_mat, "cover": crate,
		"structure": structure, "detail": detail}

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
				# Concentric ARC wall as ONE smooth curved band: a solid
				# ribbon mesh (outer/inner skins + top + end caps) sampled
				# every ~4 degrees, fed to BOTH the renderer and a concave
				# trimesh collider — one geometry for eyes and physics, no
				# overlapping-box ridges (author: the chords read clunky).
				_build_arc_band(map, mats, footprints,
					float(entry[1]), float(entry[2]), float(entry[3]))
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

## Smooth arc wall: a CLOSED solid band swept along the circle, rendered
## as one mesh AND colliding as one concave trimesh. Accepts MULTIPLE
## contiguous sub-spans (openings cut holes through rings): each span is
## its own closed tube, so the soup stays watertight per span. Exposed
## purely so tests can prove manifoldness headlessly. Corner profile:
## [inner-bottom, outer-bottom, outer-top, inner-top]; bottom lifted
## 1 mm so nothing is coplanar with the floor.
static func _arc_band_faces(spans: Array, radius: float, thick: float,
		height: float) -> PackedVector3Array:
	var r_in := radius - thick * 0.5
	var r_out := radius + thick * 0.5
	var faces := PackedVector3Array()
	var corner := func(t: float) -> Array:
		var d := Vector2(cos(t), sin(t))
		return [
			Vector3(d.x * r_in, 0.001, d.y * r_in),
			Vector3(d.x * r_out, 0.001, d.y * r_out),
			Vector3(d.x * r_out, height, d.y * r_out),
			Vector3(d.x * r_in, height, d.y * r_in),
		]
	for span in spans:
		var s0 := float(span[0])
		var s1 := float(span[1])
		var segs := maxi(1, int(round(rad_to_deg(s1 - s0) / 4.0)))
		var prev: Array = corner.call(s0)
		for k in range(1, segs + 1):
			var cur: Array = corner.call(s0 + (s1 - s0) * float(k) / float(segs))
			# Four skins, consistently wound so derived normals point out.
			faces.append_array([prev[1], cur[1], cur[2]])
			faces.append_array([prev[1], cur[2], prev[2]])
			faces.append_array([prev[2], prev[3], cur[3]])
			faces.append_array([prev[2], cur[3], cur[2]])
			faces.append_array([prev[0], prev[3], cur[3]])
			faces.append_array([prev[0], cur[3], cur[0]])
			faces.append_array([prev[0], prev[1], cur[1]])
			faces.append_array([prev[0], cur[1], cur[0]])
			prev = cur
		# End caps: exactly two triangles each.
		var a0: Array = corner.call(s0)
		faces.append_array([a0[0], a0[2], a0[1]])
		faces.append_array([a0[0], a0[3], a0[2]])
		var a1: Array = corner.call(s1)
		faces.append_array([a1[0], a1[1], a1[2]])
		faces.append_array([a1[0], a1[2], a1[3]])
	return faces

static func _build_arc_band(map: Node3D, mats: Dictionary, footprints: Array,
		start_deg: float, span_deg: float, radius: float) -> void:
	var thick := 0.7
	# Split the authored span around every opening touching this ring:
	# sample 1-deg steps, merge contiguous unblocked runs.
	var runs: Array = []
	var run_start := -1.0
	var t := start_deg
	while t <= start_deg + span_deg:
		var blocked := _angle_in_opening(radius, fmod(t, 360.0))
		if not blocked and run_start < 0.0:
			run_start = t
		elif blocked and run_start >= 0.0:
			runs.append([run_start, t])
			run_start = -1.0
		t += 1.0
	if run_start >= 0.0:
		runs.append([run_start, start_deg + span_deg])
	var spans := []
	for run in runs:
		spans.append([deg_to_rad(float(run[0])), deg_to_rad(float(run[1]))])
	if spans.is_empty():
		return  # ring fully open at this angle... unreachable by design
	var faces := _arc_band_faces(spans, radius, thick, FULL_WALL_H)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, faces.size(), 3):
		var va: Vector3 = faces[i]
		var vb: Vector3 = faces[i + 1]
		var vc: Vector3 = faces[i + 2]
		var n := (vb - va).cross(vc - va).normalized()
		for v in [va, vb, vc]:
			st.set_normal(n)
			st.add_vertex(v)
	var mesh := st.commit()
	mesh.surface_set_material(0, mats.wall)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	map.add_child(body)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var col := CollisionShape3D.new()
	var tri_shape := ConcavePolygonShape3D.new()
	tri_shape.set_faces(faces)
	col.shape = tri_shape
	body.add_child(col)

	# Conservative footprint proxies over the BUILT runs only (openings
	# leave real passages; spawns may use them).
	for run in runs:
		var rs := float(run[0])
		var re := float(run[1])
		var fp_segs := maxi(1, int(ceil(re - rs) / 20.0))
		var step := (re - rs) / float(fp_segs)
		for s_i in fp_segs:
			var tt := deg_to_rad(rs + step * (float(s_i) + 0.5))
			var dd := Vector2(cos(tt), sin(tt))
			var chord := radius * deg_to_rad(step) * 1.2 + 0.8
			_footprint_only(Vector3(dd.x * radius, FULL_WALL_H / 2.0,
				dd.y * radius),
				Vector3(thick + 1.2, FULL_WALL_H, chord),
				atan2(-dd.y, dd.x) + PI / 2.0, footprints, true)

## Builds every prop from the authored tables. Ground props record a
## conservative footprint box (spawns/power-ups route around them); wall
## mounts don't (they sit on wall surfaces spawns can never occupy).
## Builds every prop: authored landmarks + deterministic furnishing pass.
## Composites expand into independent Props so each piece tints alone;
## ground pieces record footprints (spawns/power-ups route around them),
## wall-mounted pieces do not (they live on surfaces spawns can't take).
static func _build_props(map: Node3D, mats: Dictionary,
		footprints: Array) -> Array:
	var out: Array = []
	for entry in PROP_POLAR:
		_emit_polar_entry(map, mats, footprints, out, String(entry[0]),
			deg_to_rad(float(entry[1])), float(entry[2]), entry)
	var occupied := _generate_furnish(map, mats, footprints, out)
	_place_art(map, mats, footprints, out, occupied)
	_place_lamps(map, mats, footprints, out, occupied)
	for entry in SCATTER_SPOTS:
		_emit_polar_entry(map, mats, footprints, out, String(entry[0]),
			deg_to_rad(float(entry[1])), float(entry[2]), entry)
	_place_vents(map, mats, footprints, out)
	_generate_skirts(map, mats, footprints, out)
	for entry in PROP_ABS:
		var kind := String(entry[0])
		var px := float(entry[1])
		var pz := float(entry[2])
		var py := float(entry[3])
		var yaw := deg_to_rad(float(entry[4])) if entry.size() > 4 else 0.0
		_place_single(map, mats, footprints, out, kind,
			Vector3(px, py, pz), yaw)
	return out

## One authored/scatter polar entry -> one or more independent Props.
static func _emit_polar_entry(map: Node3D, mats: Dictionary,
		footprints: Array, out: Array, kind: String, ang: float, r: float,
		entry: Array) -> void:
	var d := Vector2(cos(ang), sin(ang))
	var tangent := Vector3(-d.y, 0.0, d.x)
	match kind:
		"table_cluster":
			_place_single(map, mats, footprints, out, "table",
				Vector3(d.x * r, 0.0, d.y * r), PI / 2.0 - ang)
			for side in [-1.35, 1.35]:
				_place_single(map, mats, footprints, out, "chair",
					Vector3(d.x * r, 0.0, d.y * r) + tangent * side,
					PI / 2.0 - ang + (PI if side > 0.0 else 0.0))
		"tanks":
			for side in [-0.5, 0.5]:
				_place_single(map, mats, footprints, out, "tank",
					Vector3(d.x * r, 0.0, d.y * r) + tangent * side,
					PI / 2.0 - ang)
		"lockers":
			for i in 3:
				var off := -0.58 + 0.58 * float(i)
				_place_single(map, mats, footprints, out, "locker",
					Vector3(d.x * r, 0.0, d.y * r) + tangent * off,
					PI / 2.0 - ang)
		"crates":
			_place_single(map, mats, footprints, out, "crate",
				Vector3(d.x * r - 0.45, 0.0, d.y * r + 0.2),
				PI / 2.0 - ang, 0.75)
			_place_single(map, mats, footprints, out, "crate",
				Vector3(d.x * r + 0.6, 0.0, d.y * r - 0.35),
				PI / 2.0 - ang + 0.4, 0.55)
			_place_single(map, mats, footprints, out, "crate",
				Vector3(d.x * r + 0.55, 0.0, d.y * r + 0.95),
				PI / 2.0 - ang + 0.8, 0.45)
		"stool_chair_pair":
			_place_single(map, mats, footprints, out, "stool",
				Vector3(d.x * r, 0.0, d.y * r) + tangent * -0.9,
				PI / 2.0 - ang)
			_place_single(map, mats, footprints, out, "chair",
				Vector3(d.x * r, 0.0, d.y * r) + tangent * 0.9,
				PI / 2.0 - ang + PI)
		"porthole":
			_place_single(map, mats, footprints, out, kind,
				Vector3(d.x * r, 1.7, d.y * r),
				PI / 2.0 - ang + (PI if int(entry[3]) == 1 else 0.0))
		"band":
			_place_single(map, mats, footprints, out, kind,
				Vector3(d.x * r, 0.0, d.y * r), PI / 2.0 - ang,
				0.0, float(entry[3]), float(entry[4]))
		_:
			_place_single(map, mats, footprints, out, kind,
				Vector3(d.x * r, 0.0, d.y * r), PI / 2.0 - ang)

## Wall-mount validity shared by art/sconces: backed by wall across the
## unit's FULL width, clear of stub junctions (openings excluded inside
## _ring_covers).
static func _wall_mount_ok(r_ring: float, ang_deg: float, half_w: float) -> bool:
	if not _ring_covers(r_ring, ang_deg) or _stub_near(r_ring, ang_deg):
		return false
	var pad := rad_to_deg(atan((half_w + 0.15) / maxf(r_ring, 1.0))) + 0.75
	return _ring_covers(r_ring, ang_deg - pad) \
		and _ring_covers(r_ring, ang_deg + pad)

## Mounts must also dodge FURNITURE silhouettes: a sconce inside a
## bookcase (author screenshot) means the mount validator only knew
## about walls. Occupied intervals come from the furnishing pass.
static func _mount_clear_of_units(rr: float, ang_deg: float,
		mount_hw: float, occupied: Array) -> bool:
	for occ in occupied:
		if absf(float(occ.r) - rr) > 0.6:
			continue
		var diff := fmod(absf(ang_deg - float(occ.a)) + 180.0, 360.0) - 180.0
		if absf(diff) < float(occ.hw) + mount_hw + 1.2:
			return false
	return true

## Framed artwork lives on the PASSAGE WALLS — the radial stub connectors
## (author v0.10.1: rooms hold storage, passages carry the gallery).
## Dense cabinetry blankets the rings themselves, so frames mount on the
## stub FACES flanking every junction: one per side, mid-span (clear of
## both ring joints), validated against everything recorded so far.
static func _place_art(map: Node3D, mats: Dictionary, footprints: Array,
		out: Array, occupied: Array) -> void:
	var i := 0
	for entry in COVER_TABLE:
		if String(entry[0]) != "spoke":
			continue
		var ang := deg_to_rad(float(entry[1]))
		var r0 := float(entry[2])
		var r1 := float(entry[3])
		var d := Vector2(cos(ang), sin(ang))
		var tangent := Vector3(-d.y, 0.0, d.x)
		var mid_r := (r0 + r1) * 0.5
		for sgn_raw in [-1.0, 1.0]:
			var sgn: float = sgn_raw
			var n: Vector3 = tangent * sgn  # face normal points into the lane
			var pos: Vector3 = Vector3(d.x * mid_r, 0.0, d.y * mid_r) \
				+ n * (0.3 + 0.07)
			# Keep clear of anything already standing at the junction.
			var cand := {"center": pos + Vector3(0, 1.75, 0),
				"size": Vector3(0.1, 1.1, 1.3), "yaw": 0.0}
			# yaw set below before the hit test; approximate here with
			# an axis-aligned-ish probe (frames are thin either way).
			cand["yaw"] = atan2(n.x, n.z)
			if not _fits_clear(cand, footprints):
				continue
			var yaw_f := atan2(n.x, n.z)  # local +Z follows the normal
			_place_single(map, mats, footprints, out, "artframe", pos,
				yaw_f, 0.0, float(i % 2))
			i += 1

## Sconces ride validated wall slots; floor lamps stand where the ground
## beneath them is clear of everything recorded so far.
static func _place_lamps(map: Node3D, mats: Dictionary, footprints: Array,
		out: Array, occupied: Array) -> void:
	for slot in SCONCE_SLOTS:
		var rr := float(slot[0])
		var side := float(slot[1])
		var a := float(slot[2])
		if not _wall_mount_ok(rr, a, 0.3) or _slot_blocked(a, rr) \
				or not _mount_clear_of_units(rr, a, 0.35, occupied):
			continue
		var d := Vector2(cos(deg_to_rad(a)), sin(deg_to_rad(a)))
		var face_r := rr + side * (0.35 + 0.1)
		_place_single(map, mats, footprints, out, "sconce",
			Vector3(d.x * face_r, 0.0, d.y * face_r),
			PI / 2.0 - deg_to_rad(a) + (PI if side < 0.0 else 0.0))
	for spot in FLOOR_LAMPS:
		var lr := float(spot[0])
		var la := deg_to_rad(float(spot[1]))
		var p := Vector3(lr * cos(la), 0.2, lr * sin(la))
		if not clear_of_footprints(p, footprints):
			continue
		_place_single(map, mats, footprints, out, "floor_lamp",
			Vector3(p.x, 0.0, p.z), la)

## Floor vent plates: drop wherever the ground is cluttered.
static func _place_vents(map: Node3D, mats: Dictionary, footprints: Array,
		out: Array) -> void:
	for spot in VENT_SPOTS:
		var vr := float(spot[0])
		var va := deg_to_rad(float(spot[1]))
		var p := Vector3(vr * cos(va), 0.2, vr * sin(va))
		if not clear_of_footprints(p, footprints):
			continue
		_place_single(map, mats, footprints, out, "vent",
			Vector3(p.x, 0.0, p.z), va)

## Continuous base conduits on each ring's FREE face (opposite the
## furnishing side), split by cadence into panel-length runs.
static func _generate_skirts(map: Node3D, mats: Dictionary,
		footprints: Array, out: Array) -> void:
	for spec in SKIRT_RINGS:
		var rr: float = spec[0]
		var side: float = spec[1]
		var step_deg: float = spec[2]
		var a := 6.0
		while a < 366.0:
			var aa := a if a < 360.0 else a - 360.0
			if _ring_covers(rr, aa) and not _stub_near(rr, aa) \
					and not _half_near(rr, aa) and not _slot_blocked(aa, rr):
				var len := rr * deg_to_rad(step_deg) * 0.96
				var pad := rad_to_deg(len / 2.0 / maxf(rr, 1.0)) + 0.5
				if _ring_covers(rr, aa - pad) and _ring_covers(rr, aa + pad):
					var d := Vector2(cos(deg_to_rad(aa)), sin(deg_to_rad(aa)))
					var face_r := rr + side * (0.35 + 0.07)
					_place_single(map, mats, footprints, out, "skirt",
						Vector3(d.x * face_r, 0.0, d.y * face_r),
						PI / 2.0 - deg_to_rad(aa) + (PI if side < 0.0 else 0.0),
						0.0, len)
			a += step_deg

## The furnishing generator: pack each ROOM's stretch with wall units at
## a dense cadence, thin companion chairs, then drop the room's focal
## centrepiece in the lane. Returns the occupied angular intervals per
## ring ({r, a, hw} dicts) so mounts (art/sconces) never land inside a
## unit's silhouette. Pure arithmetic — no RNG — identical every run.
static func _generate_furnish(map: Node3D, mats: Dictionary,
		footprints: Array, out: Array) -> Array:
	var occupied: Array = []
	for spec in ROOMS:
		var rr: float = spec[0]
		var side: float = spec[1]
		var start_deg: float = spec[2]
		var span_deg: float = spec[3]
		var focus := String(spec[4])
		var slot := 0
		var k := 0.0
		# Radius-aware cadence: a fixed 7 deg fits big cabinetry only on
		# far rings — at r12 a counter NEEDS ~12 deg or neighbours
		# intersect (author screenshot: colliding objects).
		var min_step := maxf(ROOM_STEP_DEG, rad_to_deg(2.5 / maxf(rr, 1.0)))
		while k < span_deg + 0.01:
			var a := fmod(start_deg + k, 360.0)
			if _ring_covers(rr, a) and not _stub_near(rr, a) \
					and not _half_near(rr, a) and not _slot_blocked(a, rr):
				var kind := _room_kind(slot)
				var depth := _kind_depth(kind)
				var face_r := rr + side * (0.35 + depth * 0.5 + 0.03)
				# Footprint-wide coverage: units near an arc END or an
				# opening need their WHOLE width backed by wall.
				var half_w := _kind_width(kind) * 0.5 + 0.15
				var pad := rad_to_deg(atan(half_w / maxf(face_r, 1.0))) + 0.75
				if _ring_covers(rr, a - pad) and _ring_covers(rr, a + pad):
					var d := Vector2(cos(deg_to_rad(a)), sin(deg_to_rad(a)))
					_place_single(map, mats, footprints, out, kind,
						Vector3(d.x * face_r, 0.0, d.y * face_r),
						PI / 2.0 - deg_to_rad(a) + (PI if side < 0.0 else 0.0))
					occupied.append({"r": rr, "a": a,
						"hw": rad_to_deg(half_w / maxf(face_r, 1.0))})
					if slot % 3 == 0:
						var chair_r := rr + side * 2.4
						var chair_pos := Vector3(d.x * chair_r, 0.0,
							d.y * chair_r)
						# Companions sit tight against cabinetry — the
						# spawn-margin validator is too blunt here, so
						# test the real boxes directly (audit semantics).
						var chair_fp := {"center": chair_pos + Vector3(0, 0.5, 0),
							"size": Vector3(0.6, 1.0, 0.6),
							"yaw": PI / 2.0 - deg_to_rad(a)}
						if _fits_clear(chair_fp, footprints):
							_place_single(map, mats, footprints, out, "chair",
								chair_pos,
								PI / 2.0 - deg_to_rad(a)
									+ (0.0 if side < 0.0 else PI))
					slot += 1
			k += min_step
		# Focal centrepiece: mid-room, ~2.6 m off the wall into the lane.
		var mid_a := fmod(start_deg + span_deg * 0.5, 360.0)
		var focal_r := rr + side * 2.6
		var md := Vector2(cos(deg_to_rad(mid_a)), sin(deg_to_rad(mid_a)))
		var fp := Vector3(md.x * focal_r, 0.2, md.y * focal_r)
		if clear_of_footprints(fp, footprints) \
				and not _slot_blocked(mid_a, focal_r):
			_emit_polar_entry(map, mats, footprints, out, focus,
				deg_to_rad(mid_a), focal_r, [focus, mid_a, focal_r])
	return occupied

## Dense storage runs alternate bookcase/shelf/desk/counter so a room
## reads as varied cabinetry, not one repeated box.
static func _room_kind(slot: int) -> String:
	const CYCLE := ["bookcase", "shelf", "desk", "counter", "shelf"]
	return CYCLE[slot % CYCLE.size()]

## Audit-semantics clearance test for tight furniture placement: deep
## OBB intersection against every REAL recorded box (wall junctions and
## spawn-margin proxies exempt, exactly like _overlap_violations).
static func _fits_clear(candidate: Dictionary, footprints: Array) -> bool:
	for f in footprints:
		if f.get("proxy", false) or f.get("wall", false):
			continue
		if _obb_deep_hit(candidate, f):
			return false
	return true

static func _kind_width(kind: String) -> float:
	match kind:
		"shelf":
			return 1.2
		"desk":
			return 1.4
		"bookcase":
			return 1.0
		"counter":
			return 1.8
		_:
			return 1.0

## Generator keeps OFF authored territory: block-zone rectangles (the
## galley run) and a 3 m halo around every absolute prop spot and deck
## (deck tops carry their own kitchen; the hub pedestal anchors center).
static func _slot_blocked(ang_deg: float, ring_r: float) -> bool:
	for z in FURNISH_BLOCK_ZONES:
		var rel := fmod(ang_deg - float(z[0]) + 360.0, 360.0)
		if rel <= float(z[1]) - float(z[0]) and ring_r >= float(z[2]) \
				and ring_r <= float(z[3]):
			return true
	for entry in PROP_ABS:
		var p := Vector2(float(entry[1]), float(entry[2]))
		if Vector2(ring_r * cos(deg_to_rad(ang_deg)),
				ring_r * sin(deg_to_rad(ang_deg))).distance_to(p) < 3.0:
			return true
	for deck in DECKS:
		var dc := Vector2(float(deck[0]), float(deck[1]))
		if Vector2(ring_r * cos(deg_to_rad(ang_deg)),
				ring_r * sin(deg_to_rad(ang_deg))).distance_to(dc) < 6.0:
			return true
	return false

## Does a maze wall back this (ring radius, angle)? Arc spans count with
## wraparound; window slits count as their angular chord extent; OPENINGS
## cut holes — nothing may mount across one.
static func _ring_covers(r_ring: float, ang_deg: float) -> bool:
	if _angle_in_opening(r_ring, ang_deg):
		return false
	for entry in COVER_TABLE:
		var kind := String(entry[0])
		if kind == "ringarc":
			if absf(float(entry[3]) - r_ring) > 0.6:
				continue
			var rel := fmod(ang_deg - float(entry[1]) + 360.0, 360.0)
			if rel <= float(entry[2]):
				return true
		elif kind == "window":
			var mid_w := (float(entry[2]) + float(entry[3])) / 2.0
			if absf(mid_w - r_ring) > 1.0:
				continue
			var half_ext := rad_to_deg(asin(minf(0.99,
				(float(entry[3]) - float(entry[2])) / 2.0 / mid_w)))
			var rel_w := fmod(absf(ang_deg - float(entry[1])) + 180.0, 360.0) - 180.0
			if absf(rel_w) <= half_ext:
				return true
	return false

## Radial stubs terminate ON ring lines — furniture there would impale
## the junction. Block angles within 5 deg of any stub crossing this ring.
static func _stub_near(r_ring: float, ang_deg: float) -> bool:
	for entry in COVER_TABLE:
		if String(entry[0]) != "spoke":
			continue
		var r0 := float(entry[2])
		var r1 := float(entry[3])
		if r0 - 1.0 <= r_ring and r_ring <= r1 + 1.0:
			var diff := fmod(absf(ang_deg - float(entry[1])) + 180.0, 360.0) - 180.0
			if absf(diff) < 5.0:
				return true
	return false

## Waist-high bunkers stand in lanes near rings — keep chairs/units off
## their shoulders (conservative angular+radial guard).
static func _half_near(r_ring: float, ang_deg: float) -> bool:
	for entry in COVER_TABLE:
		if String(entry[0]) != "half":
			continue
		var mid_h := (float(entry[2]) + float(entry[3])) / 2.0
		if absf(mid_h - r_ring) > 3.0:
			continue
		var diff := fmod(absf(ang_deg - float(entry[1])) + 180.0, 360.0) - 180.0
		if absf(diff) < 8.0:
			return true
	return false

static func _kind_depth(kind: String) -> float:
	match kind:
		"shelf":
			return 0.35
		"bookcase":
			return 0.4
		"counter":
			return 0.65
		"desk":
			return 0.7
		_:
			return 0.5

## Deep-intersection audit. Wall-vs-wall pairs are EXEMPT by design:
## the sealed ring's chord joints overlap, window assemblies share their
## posts, and stubs meet rings at T-junctions — junctions, not bugs.
## Everything else (furniture vs anything, prop vs prop) is checked with
## exact 2.5D OOB separation (SAT on the vertical axis + each box's two
## horizontal axes); a pair only counts when it penetrates deeper than
## 15 cm on EVERY axis (flush contact and generous margins pass).
static func _overlap_violations(footprints: Array) -> int:
	var bad := 0
	for i in footprints.size():
		var fi: Dictionary = footprints[i]
		if fi.get("proxy", false) or fi.get("wall", false):
			continue
		for j in range(i + 1, footprints.size()):
			var fj: Dictionary = footprints[j]
			if fj.get("proxy", false):
				continue
			if not fi.get("wall", false) and _obb_deep_hit(fi, fj):
				bad += 1
	return bad

const _AUDIT_MARGIN := 0.15

static func _obb_deep_hit(a: Dictionary, b: Dictionary) -> bool:
	var ac: Vector3 = a.center
	var bc: Vector3 = b.center
	var d := bc - ac
	# True local bases under rotation.y: X -> (cos, 0, -sin),
	# Z -> (sin, 0, cos). Any perpendicular horizontal pair spans the
	# plane, but the radii below MUST use the same convention.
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
		# Separated unless the boxes INTERPENETRATE by more than the
		# margin on THIS axis: flush contact and near-touches (the common
		# furniture-around-furniture case) pass freely.
		if dist - ra - rb >= -_AUDIT_MARGIN:
			return false
	return true

static func _box_radius(f: Dictionary, axis: Vector3) -> float:
	var s: Vector3 = f.size
	# Horizontal extent of the rotated box projected on `axis` (the local
	# X/Z basis mix), or the plain half-height on the vertical axis.
	if absf(axis.y) > 0.99:
		return s.y / 2.0
	var lx := Vector3(cos(f.yaw), 0, -sin(f.yaw))
	var lz := Vector3(sin(f.yaw), 0, cos(f.yaw))
	return absf(axis.dot(lx)) * s.x / 2.0 + absf(axis.dot(lz)) * s.z / 2.0



## Footprint entry without geometry. `proxy` marks deliberately inflated
## spawn-clearance margins (arc bands): real geometry checks (the overlap
## audit) skip them; only spawn/power-up placement honours them.
static func _footprint_only(center: Vector3, size: Vector3, yaw: float,
		footprints: Array, proxy := false) -> void:
	footprints.append({"center": center, "size": size, "yaw": yaw,
		"proxy": proxy})

## ---- prop placement + per-kind geometry ---------------------------------
## One independent Prop per piece. `mounted` kinds live flush on walls
## (no footprint — spawns can never be there anyway); everything else
## records a conservative footprint box for spawn/power-up clearance.
static func _place_single(map: Node3D, mats: Dictionary, footprints: Array,
		out: Array, kind: String, pos: Vector3, yaw: float,
		size := 0.0, band_len := 0.0, band_y := 0.0,
		mounted := false) -> void:
	var prop := Prop.new()
	prop.prop_id = out.size()
	prop.kind_name = kind
	map.add_child(prop)
	var pm := prop.make_materials()
	prop.position = pos
	prop.rotation.y = yaw
	match kind:
		"monolith":
			_build_monolith(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 2.1, 0),
					Vector3(1.6, 4.2, 2.9), yaw, footprints)
		"table":
			_build_table(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.5, 0),
					Vector3(1.7, 1.0, 1.1), yaw, footprints)
		"chair":
			_build_chair(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.5, 0),
					Vector3(0.6, 1.0, 0.6), yaw, footprints)
		"stool":
			_build_stool(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.3, 0),
					Vector3(0.5, 0.6, 0.5), yaw, footprints)
		"shelf":
			_build_shelf(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.95, 0),
					Vector3(1.3, 1.9, 0.5), yaw, footprints)
		"desk":
			_build_desk(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.45, 0),
					Vector3(1.5, 0.9, 0.8), yaw, footprints)
		"bookcase":
			_build_bookcase(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 1.15, 0),
					Vector3(1.1, 2.3, 0.5), yaw, footprints)
		"counter":
			_build_counter(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.5, 0),
					Vector3(1.9, 1.0, 0.75), yaw, footprints)
		"cabinet":
			_build_cabinet(prop, pm)  # wall-hung: no footprint
		"fridge":
			_build_fridge(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 1.0, 0),
					Vector3(0.95, 2.0, 0.85), yaw, footprints)
		"locker":
			_build_locker(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 1.0, 0),
					Vector3(0.6, 2.0, 0.65), yaw, footprints)
		"tank":
			_build_tank(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.95, 0),
					Vector3(0.85, 1.9, 0.85), yaw, footprints)
		"crate":
			_build_crate(prop, pm, size if size > 0.0 else 0.7)
			if not mounted:
				var s := size if size > 0.0 else 0.7
				_footprint_only(pos + Vector3(0, s / 2.0, 0),
					Vector3(s + 0.3, s + 0.2, s + 0.3), yaw, footprints)
		"console":
			_build_console(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.6, 0),
					Vector3(1.7, 1.2, 0.8), yaw, footprints)
		"hatch":
			_build_hatch(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 1.3, 0),
					Vector3(2.6, 2.6, 0.7), yaw, footprints)
		"bench":
			_build_bench(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.3, 0),
					Vector3(2.0, 0.6, 0.6), yaw, footprints)
		"holo":
			_build_holo(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.4, 0),
					Vector3(1.8, 0.8, 1.8), yaw, footprints)
		"porthole":
			_build_porthole(prop, pm)  # flush on a wall face
		"band":
			_build_band(prop, pm, band_len, band_y)  # flush on a wall
		"artframe":
			_build_artframe(prop, pm, prop.prop_id, band_len > 0.5)
		"sconce":
			_build_sconce(prop, pm)
		"floor_lamp":
			_build_floor_lamp(prop, pm)
			if not mounted:
				_footprint_only(pos + Vector3(0, 0.15, 0),
					Vector3(0.45, 0.3, 0.45), yaw, footprints)
		"vent":
			_build_vent(prop, pm, size if size > 0.0 else 0.4)
		"skirt":
			_build_skirt(prop, pm, band_len)
		_:
			push_warning("unknown prop kind: %s" % kind)
	out.append(prop)

static func _pbox(parent: Node3D, mat: Material, center: Vector3,
		size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = center
	parent.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = center
	parent.add_child(col)

static func _pcyl(parent: Node3D, mat: Material, center: Vector3,
		radius: float, height: float, rot_x_deg := 0.0, rot_z_deg := 0.0) -> void:
	var mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	mesh.mesh = cyl
	mesh.material_override = mat
	mesh.position = center
	mesh.rotation_degrees = Vector3(rot_x_deg, 0.0, rot_z_deg)
	parent.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	col.position = center
	col.rotation = mesh.rotation
	parent.add_child(col)

static func _ptorus(parent: Node3D, mat: Material, center: Vector3,
		major: float, minor: float) -> void:
	var mesh := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = major - minor
	torus.outer_radius = major + minor
	torus.rings = 32
	mesh.mesh = torus
	mesh.material_override = mat
	mesh.position = center
	mesh.rotation_degrees.x = 90.0  # stand upright, hole faces local Z
	parent.add_child(mesh)

static func _screen_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.78, 0.82)
	m.emission_enabled = true
	m.emission = Color(0.5, 0.56, 0.68)
	m.emission_energy_multiplier = 0.9
	return m

static func _build_monolith(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.secondary, Vector3(0, 2.1, 0), Vector3(1.05, 4.2, 2.36))

static func _build_table(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.76, 0), Vector3(1.5, 0.08, 0.9))
	for sx in [-0.63, 0.63]:
		for sz in [-0.33, 0.33]:
			_pbox(prop, pm.secondary, Vector3(sx, 0.38, sz),
				Vector3(0.08, 0.76, 0.08))

static func _build_chair(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.45, 0), Vector3(0.45, 0.06, 0.45))
	_pbox(prop, pm.primary, Vector3(0, 0.72, -0.2), Vector3(0.45, 0.5, 0.06))
	for sx in [-0.17, 0.17]:
		for sz in [-0.17, 0.17]:
			_pbox(prop, pm.secondary, Vector3(sx, 0.21, sz),
				Vector3(0.05, 0.42, 0.05))

static func _build_stool(prop: Prop, pm: Dictionary) -> void:
	_pcyl(prop, pm.primary, Vector3(0, 0.52, 0), 0.22, 0.06)
	_pcyl(prop, pm.secondary, Vector3(0, 0.25, 0), 0.05, 0.5)
	_pcyl(prop, pm.secondary, Vector3(0, 0.02, 0), 0.2, 0.04)

static func _build_shelf(prop: Prop, pm: Dictionary) -> void:
	for sx in [-0.57, 0.57]:
		_pbox(prop, pm.primary, Vector3(sx, 0.9, 0),
			Vector3(0.06, 1.8, 0.35))
	for y in [0.35, 0.9, 1.45]:
		_pbox(prop, pm.secondary, Vector3(0, y, 0),
			Vector3(1.08, 0.05, 0.33))
	_pbox(prop, pm.primary, Vector3(0, 1.78, 0), Vector3(1.2, 0.05, 0.35))

static func _build_desk(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.74, 0), Vector3(1.4, 0.07, 0.7))
	for sx in [-0.65, 0.65]:
		_pbox(prop, pm.secondary, Vector3(sx, 0.37, 0),
			Vector3(0.06, 0.74, 0.66))

static func _build_bookcase(prop: Prop, pm: Dictionary) -> void:
	for sx in [-0.47, 0.47]:
		_pbox(prop, pm.primary, Vector3(sx, 1.1, 0),
			Vector3(0.06, 2.2, 0.4))
	for y in [0.4, 1.0, 1.6]:
		_pbox(prop, pm.secondary, Vector3(0, y, 0),
			Vector3(0.88, 0.05, 0.36))
	_pbox(prop, pm.primary, Vector3(0, 2.18, 0), Vector3(1.0, 0.05, 0.4))

static func _build_counter(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.43, 0), Vector3(1.7, 0.86, 0.6))
	_pbox(prop, pm.secondary, Vector3(0, 0.89, 0), Vector3(1.8, 0.06, 0.68))

static func _build_cabinet(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 1.95, 0), Vector3(1.5, 0.7, 0.35))
	_pbox(prop, pm.secondary, Vector3(0, 1.75, -0.19),
		Vector3(1.3, 0.04, 0.03))

static func _build_fridge(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.93, 0), Vector3(0.75, 1.85, 0.7))
	_pbox(prop, pm.secondary, Vector3(0.3, 1.1, -0.36),
		Vector3(0.05, 0.6, 0.03))

static func _build_locker(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.95, 0), Vector3(0.55, 1.9, 0.5))
	_pbox(prop, pm.secondary, Vector3(0.2, 1.0, -0.27),
		Vector3(0.04, 0.5, 0.03))

static func _build_tank(prop: Prop, pm: Dictionary) -> void:
	_pcyl(prop, pm.primary, Vector3(0, 0.85, 0), 0.34, 1.7)
	_pcyl(prop, pm.secondary, Vector3(0, 1.74, 0), 0.36, 0.1)
	_pcyl(prop, pm.secondary, Vector3(0, 1.5, 0.3), 0.07, 0.25, 90.0)

static func _build_crate(prop: Prop, pm: Dictionary, size: float) -> void:
	_pbox(prop, pm.primary, Vector3(0, size / 2.0, 0),
		Vector3(size, size, size))

## Console station (v0.10.0 rebuild): solid base cabinet, recessed bezel
## screen on a gentle wedge, key row. The old flat tilted slab read as a
## glitching display; geometry now layers cleanly (no coplanar fights).
static func _build_console(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.36, 0), Vector3(1.4, 0.72, 0.6))
	var tilt := Node3D.new()
	tilt.position = Vector3(0, 0.78, -0.08)
	tilt.rotation_degrees.x = -24.0
	prop.add_child(tilt)
	var panel := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.25, 0.05, 0.5)
	panel.mesh = box
	panel.material_override = pm.secondary
	tilt.add_child(panel)
	var screen := MeshInstance3D.new()
	var sbox := BoxMesh.new()
	sbox.size = Vector3(0.95, 0.02, 0.34)
	screen.mesh = sbox
	var sm := _screen_mat()
	sm.emission_energy_multiplier = 0.55
	screen.material_override = sm
	screen.position = Vector3(0, 0.036, 0.02)
	tilt.add_child(screen)
	for k in 4:
		_pbox(prop, pm.secondary, Vector3(-0.24 + 0.16 * float(k), 0.735, 0.22),
			Vector3(0.09, 0.03, 0.09))

static func _build_hatch(prop: Prop, pm: Dictionary) -> void:
	_ptorus(prop, pm.primary, Vector3(0, 1.35, 0), 1.05, 0.16)
	_ptorus(prop, pm.secondary, Vector3(0, 1.35, 0), 0.65, 0.11)
	_pcyl(prop, pm.secondary, Vector3(0, 1.35, 0), 0.45, 0.12, 90.0)
	for sx in [-0.8, 0.8]:
		_pbox(prop, pm.primary, Vector3(sx, 0.25, 0),
			Vector3(0.25, 0.5, 0.4))

static func _build_bench(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 0.46, 0), Vector3(1.8, 0.09, 0.45))
	for sx in [-0.7, 0.7]:
		_pbox(prop, pm.secondary, Vector3(sx, 0.23, 0),
			Vector3(0.12, 0.46, 0.4))

static func _build_porthole(prop: Prop, pm: Dictionary) -> void:
	_ptorus(prop, pm.primary, Vector3.ZERO, 0.55, 0.09)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.06, 0.07, 0.09)
	glass_mat.roughness = 0.4
	_pcyl(prop, glass_mat, Vector3.ZERO, 0.5, 0.06, 90.0)

static func _build_band(prop: Prop, pm: Dictionary, length: float,
		y: float) -> void:
	_pbox(prop, pm.secondary, Vector3(0, y, 0), Vector3(length, 0.22, 0.12))

## ---------------------------------------------------------------- lights --

static func _omni(parent: Node3D, pos: Vector3, energy: float, range_m: float,
		shadows: bool, color := Color(0.75, 0.8, 0.9)) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.shadow_enabled = shadows
	parent.add_child(l)
	return l

static func _globe_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.88, 0.92)
	m.emission_enabled = true
	m.emission = Color(0.65, 0.72, 0.85)
	m.emission_energy_multiplier = 1.3
	return m

## Wall sconce: bracket + arm + glowing globe with a cheap point light.
## Painted globes recast their new colour (Prop.take_paint).
static func _build_sconce(prop: Prop, pm: Dictionary) -> void:
	_pbox(prop, pm.primary, Vector3(0, 2.05, 0.02), Vector3(0.14, 0.34, 0.1))
	_pbox(prop, pm.secondary, Vector3(0, 2.12, 0.12), Vector3(0.06, 0.06, 0.16))
	var globe := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.13
	sph.height = 0.26
	globe.mesh = sph
	var gm := _globe_mat()
	globe.material_override = gm
	globe.position = Vector3(0, 2.12, 0.22)
	prop.add_child(globe)
	prop.glow_mats.append(gm)
	prop.light_node = _omni(prop, Vector3(0, 2.12, 0.26), 0.65, 7.5, false)

## Floor lamp: base, pole, shade and bulb — lane-lit corners of the maze.
static func _build_floor_lamp(prop: Prop, pm: Dictionary) -> void:
	_pcyl(prop, pm.secondary, Vector3(0, 0.02, 0), 0.16, 0.04)
	_pcyl(prop, pm.primary, Vector3(0, 0.8, 0), 0.035, 1.56)
	_pcyl(prop, pm.secondary, Vector3(0, 1.62, 0), 0.1, 0.26)
	var bulb := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.08
	sph.height = 0.16
	bulb.mesh = sph
	var gm := _globe_mat()
	bulb.material_override = gm
	bulb.position = Vector3(0, 1.5, 0)
	prop.add_child(bulb)
	prop.glow_mats.append(gm)
	prop.light_node = _omni(prop, Vector3(0, 1.52, 0), 0.8, 8.5, false)

## Low vent plate flush on the floor (greeble; paintable like anything).
static func _build_vent(prop: Prop, pm: Dictionary, r: float) -> void:
	_pcyl(prop, pm.primary, Vector3(0, 0.025, 0), r, 0.05)
	_ptorus(prop, pm.secondary, Vector3(0, 0.05, 0), r, 0.03)

## Base conduit run hugging a wall's foot.
static func _build_skirt(prop: Prop, pm: Dictionary, length: float) -> void:
	_pbox(prop, pm.secondary, Vector3(0, 0.1, 0), Vector3(length, 0.2, 0.12))

## ------------------------------------------------------------ wall art ---

static func _build_artframe(prop: Prop, pm: Dictionary, seed_idx: int,
		portrait: bool) -> void:
	var w := 0.8 if portrait else 1.15
	var h := 1.1 if portrait else 0.85
	var cy := 1.75
	# One collision box across the whole frame: any ball contact paints.
	_pcol(prop, Vector3(0, cy, 0), Vector3(w, h, 0.08))
	# Backing panel + border rails (visual only).
	_vis_box(prop, pm.secondary, Vector3(0, cy, 0.005), Vector3(w - 0.1, h - 0.1, 0.03))
	for sx in [-w / 2.0 + 0.035, w / 2.0 - 0.035]:
		_vis_box(prop, pm.primary, Vector3(sx, cy, 0.02),
			Vector3(0.07, h, 0.06))
	for sy in [-h / 2.0 + 0.035, h / 2.0 - 0.035]:
		_vis_box(prop, pm.primary, Vector3(0, cy + sy, 0.02),
			Vector3(w - 0.14, 0.07, 0.06))
	# Artwork quad (faces local +Z = the lane side).
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w - 0.18, h - 0.18)
	quad.mesh = qm
	var am := StandardMaterial3D.new()
	am.albedo_texture = _art_texture(seed_idx, portrait)
	am.roughness = 0.9
	quad.material_override = am
	quad.position = Vector3(0, cy, 0.035)
	prop.add_child(quad)
	prop.art_mat = am

static func _vis_box(parent: Node3D, mat: Material, center: Vector3,
		size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = center
	parent.add_child(mesh)

static func _pcol(parent: Node3D, center: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = center
	parent.add_child(col)

## Procedural gallery: five deterministic motifs cycled by index —
## constellations, solar systems, robot blueprints, circuit traces and
## orbit diagrams. Seeded per frame so every build is identical; muted
## cold palettes keep them 2001-quiet next to the curated player colours.
const ART_MOTIFS := ["constellation", "solar", "robot", "circuit", "orbit"]
static var _art_cache := {}

static func _art_texture(seed_idx: int, portrait: bool) -> ImageTexture:
	var motif_i := seed_idx % ART_MOTIFS.size()
	var key := "%d_%d" % [motif_i, int(portrait)]
	if _art_cache.has(key):
		return _art_cache[key]
	var w := 120 if portrait else 160
	var h := 160 if portrait else 120
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.045, 0.055, 0.085))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * seed_idx + 131 * motif_i + 17
	var ink := Color(0.62, 0.68, 0.78)
	var faint := Color(0.16, 0.19, 0.26)
	match String(ART_MOTIFS[motif_i]):
		"constellation":
			_art_grid(img, w, h, faint)
			var stars: Array = []
			for i in 14:
				stars.append(Vector2(rng.randf_range(12, w - 12),
					rng.randf_range(12, h - 12)))
			for i in 5:
				_art_line(img, stars[i], stars[i + 1], ink * 0.8)
			for s in stars:
				_art_dot(img, s, Color(0.85, 0.88, 0.95), 2)
		"solar":
			var cx := w / 2.0
			var cy := h / 2.0
			_art_disc(img, Vector2(cx, cy), 5.0, Color(0.8, 0.7, 0.5))
			var hues := [Color(0.5, 0.55, 0.72), Color(0.62, 0.52, 0.42),
				Color(0.45, 0.6, 0.55), Color(0.6, 0.5, 0.62)]
			for orb_i in 4:
				var ra := 14.0 + 13.0 * float(orb_i)
				var rb := ra * 0.62
				for t in 48:
					var ang := TAU * float(t) / 48.0
					_art_dot(img, Vector2(cx + cos(ang) * ra,
						cy + sin(ang) * rb), faint, 1)
				var pt := rng.randf() * TAU
				_art_dot(img, Vector2(cx + cos(pt) * ra,
					cy + sin(pt) * rb), hues[orb_i % hues.size()], 2)
		"robot":
			var bx := w / 2.0
			var by := h / 2.0
			_art_rect(img, Vector2(bx, by - h * 0.26), 26.0, 20.0, ink)
			_art_rect(img, Vector2(bx, by + 4.0), 34.0, 40.0, ink)
			for sgn in [-1.0, 1.0]:
				_art_line(img, Vector2(bx + sgn * 20.0, by - 10.0),
					Vector2(bx + sgn * 30.0, by + 22.0), ink)
				_art_line(img, Vector2(bx + sgn * 8.0, by + 24.0),
					Vector2(bx + sgn * 12.0, by + h * 0.34), ink)
				_art_ring(img, Vector2(bx + sgn * 20.0, by - 8.0), 3.0, ink)
			for t in range(0, w, 8):
				_art_dot(img, Vector2(float(t), by + h * 0.42), faint, 1)
		"circuit":
			for tr in 6:
				var p := Vector2(rng.randf_range(10, w - 10),
					rng.randf_range(10, h - 10))
				_art_dot(img, p, ink, 2)
				for leg in 3:
					var horiz := rng.randf() < 0.5
					var q := p + (Vector2(rng.randf_range(-34, 34), 0) \
						if horiz else Vector2(0, rng.randf_range(-34, 34)))
					q.x = clampf(q.x, 4, w - 5)
					q.y = clampf(q.y, 4, h - 5)
					_art_line(img, p, q, ink * 0.85)
					_art_dot(img, q, ink, 1)
					p = q
		"orbit":
			var ox := w * 0.5
			var oy := h * 0.62
			for ring_i in 3:
				var rr := 12.0 + 11.0 * float(ring_i)
				var a0 := rng.randf() * TAU
				for t in 26:
					var ang := a0 + 1.6 * float(t) / 26.0
					_art_dot(img, Vector2(ox + cos(ang) * rr,
						oy + sin(ang) * rr * 0.7),
						faint if ring_i > 0 else ink, 1)
			for hatch in 8:
				var ha := rng.randf() * TAU
				_art_line(img,
					Vector2(ox + cos(ha) * 12.0, oy + sin(ha) * 8.4),
					Vector2(ox + cos(ha) * 23.0, oy + sin(ha) * 16.1),
					faint)
	var tex := ImageTexture.create_from_image(img)
	_art_cache[key] = tex
	return tex

static func _art_grid(img: Image, w: int, h: int, c: Color) -> void:
	for x in range(0, w, 20):
		for y in h:
			img.set_pixel(x, y, c)
	for y in range(0, h, 20):
		for x in w:
			img.set_pixel(x, y, c)

static func _art_px(img: Image, p: Vector2, c: Color) -> void:
	var x := int(p.x)
	var y := int(p.y)
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)

## Bresenham segment (1 px).
static func _art_line(img: Image, a: Vector2, b: Vector2, c: Color) -> void:
	var steps := maxi(int(absf(b.x - a.x)), int(absf(b.y - a.y)))
	if steps == 0:
		_art_px(img, a, c)
		return
	for s in steps + 1:
		var t := float(s) / float(steps)
		_art_px(img, a.lerp(b, t), c)

static func _art_dot(img: Image, p: Vector2, c: Color, r := 1) -> void:
	for dx in range(-r + 1, r):
		for dy in range(-r + 1, r):
			_art_px(img, p + Vector2(float(dx), float(dy)), c)

static func _art_disc(img: Image, p: Vector2, radius: float, c: Color) -> void:
	for dx in range(-int(radius), int(radius) + 1):
		for dy in range(-int(radius), int(radius) + 1):
			if Vector2(float(dx), float(dy)).length() <= radius:
				_art_px(img, p + Vector2(float(dx), float(dy)), c)

static func _art_ring(img: Image, p: Vector2, radius: float, c: Color) -> void:
	for t in 24:
		var ang := TAU * float(t) / 24.0
		_art_px(img, p + Vector2(cos(ang), sin(ang)) * radius, c)

static func _art_rect(img: Image, p: Vector2, w: float, h: float,
		c: Color) -> void:
	_art_line(img, p + Vector2(-w / 2, -h / 2), p + Vector2(w / 2, -h / 2), c)
	_art_line(img, p + Vector2(w / 2, -h / 2), p + Vector2(w / 2, h / 2), c)
	_art_line(img, p + Vector2(w / 2, h / 2), p + Vector2(-w / 2, h / 2), c)
	_art_line(img, p + Vector2(-w / 2, h / 2), p + Vector2(-w / 2, -h / 2), c)

static func _build_holo(prop: Prop, pm: Dictionary) -> void:
	_pcyl(prop, pm.secondary, Vector3(0, 0.25, 0), 0.8, 0.5)
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.7
	cyl.bottom_radius = 0.7
	cyl.height = 0.05
	disc.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.83, 0.88)
	mat.emission_enabled = true
	mat.emission = Color(0.55, 0.65, 0.8)
	mat.emission_energy_multiplier = 2.0
	disc.material_override = mat
	disc.position = Vector3(0, 0.55, 0)
	prop.add_child(disc)
	# Hero light (v0.10.0): the ONE shadow-casting fixture — painted, it
	# casts its new colour across the hub (registered for take_paint).
	prop.glow_mats.append(mat)
	prop.light_node = _omni(prop, Vector3(0, 0.9, 0), 1.6, 13.0, true,
		Color(0.6, 0.68, 0.85))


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
	_ramp(map, mats, footprints, ramps, out_dir * (6.0 + hub_run),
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
	_ramp(map, mats, footprints, ramps,
		Vector3(px, 0, pz) + out_dir * (4.0 + deck_run),
		ramp_yaw + PI, 4.0, deck_run, 1.2)

static func _ramp(map: Node3D, mats: Dictionary, footprints: Array,
		ramps: Array,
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
	# Ramps USED to record nothing — every validator (spawns, lamps,
	# scatter) walked straight into slopes and perched props on them
	# (author screenshots). A conservative upright box over the wedge
	# keeps furniture and spawn candidates off; NOT tagged "wall", so
	# prop-vs-ramp intersections stay auditable.
	footprints.append({"center": center + Vector3(0, 0.15, 0),
		"size": Vector3(width + 0.3, rise + 0.9, length + 0.3),
		"yaw": PI / 2.0 - yaw})

## The hangar roof overhead (author: enclose the dome, keep the stars):
## radial girders from a hub collar to the rim plus concentric ring
## girders at staggered heights. Stars stay visible BETWEEN the members;
## balls splat on their undersides (they are real colliders). Ground-level
## spawn/power-up checks ignore them — nothing is recorded in footprints
## because a ground point is always "under" the canopy by definition.
static func _build_canopy(map: Node3D, mats: Dictionary) -> void:
	# Radial girders every 30 deg, r6 -> rim.
	for k in 12:
		var a := deg_to_rad(15.0 + 30.0 * float(k))
		var d := Vector2(cos(a), sin(a))
		var run := RADIUS - 0.5 - 6.0
		var mid_r := 6.0 + run / 2.0
		_struct_box(map, mats,
			Vector3(d.x * mid_r, 14.0, d.y * mid_r), PI / 2.0 - a,
			Vector3(1.2, 1.0, run))
	# Concentric ring girders: chord chains at three radii/heights.
	for spec in [[20.0, 13.2], [35.0, 14.2], [50.0, 15.2]]:
		var rr := float(spec[0])
		var yy := float(spec[1])
		var seg := TAU / float(RING_SEGMENTS)
		var chord := 2.0 * rr * sin(seg / 2.0)
		var mid_r := rr * cos(seg / 2.0)
		for s_i in RING_SEGMENTS:
			var t := seg * (float(s_i) + 0.5)
			_struct_box(map, mats,
				Vector3(mid_r * cos(t), yy, mid_r * sin(t)), -t,
				Vector3(0.9, 0.8, chord * RING_OVERLAP))
	# Oculus collar over the hub with a cold emissive strip (glow bait on
	# Forward+; ignored gracefully on Compatibility).
	var collar_seg := TAU / 12.0
	var collar_chord := 2.0 * 6.0 * sin(collar_seg / 2.0)
	for s_i in 12:
		var t := collar_seg * (float(s_i) + 0.5)
		_struct_box(map, mats,
			Vector3(6.0 * cos(t), 16.0, 6.0 * sin(t)), -t,
			Vector3(1.0, 1.2, collar_chord * 1.1))
	var strip := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 5.7
	torus.outer_radius = 5.9
	torus.rings = 48
	strip.mesh = torus
	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color(0.7, 0.75, 0.8)
	strip_mat.emission_enabled = true
	strip_mat.emission = Color(0.55, 0.62, 0.75)
	strip_mat.emission_energy_multiplier = 1.4
	strip.material_override = strip_mat
	strip.position = Vector3(0, 15.6, 0)
	map.add_child(strip)

## One huge dim planet low beyond the rim: the establishing-shot anchor,
## seen between the ribs and through the oculus.
static func _build_planet(map: Node3D) -> void:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 26.0
	sphere.height = 52.0
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.1, 0.13)
	mat.roughness = 1.0
	mesh.material_override = mat
	mesh.position = Vector3(-80.0, 26.0, -95.0)
	map.add_child(mesh)

## Decorative floor panel lines (meshes only, no collision): chord rings
## under each maze ring plus radial seams aligned with the canopy beams.
## Segment gaps read as panel joints — deliberate, not broken.
static func _build_floor_detail(map: Node3D, mats: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = "FloorDetail"
	map.add_child(holder)
	for rr_raw in [12.0, 20.0, 28.0, 36.0, 44.0, 50.0]:
		var rr: float = rr_raw
		var n: int = maxi(16, int(rr))
		var seg := TAU / float(n)
		var chord: float = 2.0 * rr * sin(seg / 2.0)
		var mid_r: float = rr * cos(seg / 2.0)
		for s_i in n:
			var t := seg * (float(s_i) + 0.5)
			_flat_box(holder, mats,
				Vector3(mid_r * cos(t), 0.025, mid_r * sin(t)), -t,
				Vector3(0.3, 0.05, chord))
	for k in 12:
		var a := deg_to_rad(15.0 + 30.0 * float(k))
		var d := Vector2(cos(a), sin(a))
		var run := 50.0 - 6.0
		var mid_r := 6.0 + run / 2.0
		_flat_box(holder, mats, Vector3(d.x * mid_r, 0.025, d.y * mid_r),
			PI / 2.0 - a, Vector3(0.25, 0.05, run))

static func _struct_box(map: Node3D, mats: Dictionary, center: Vector3,
		yaw: float, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = center
	body.rotation.y = yaw
	map.add_child(body)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mats.structure
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)

static func _flat_box(parent: Node3D, mats: Dictionary, center: Vector3,
		yaw: float, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mats.detail
	mesh.position = center
	mesh.rotation.y = yaw
	parent.add_child(mesh)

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
	# Dropped for v0.10.0: real fixtures now carry the scene's light, so
	# ambient steps back and lamps register as actual illumination.
	env.ambient_light_energy = 0.42
	# Cold haze toward the rim adds depth on every renderer (Compatibility
	# supports basic distance fog).
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.062, 0.09)
	env.fog_density = 0.0045
	# Bloom on Forward+ desktop exports; the Compatibility renderer simply
	# ignores these (emissives render as flat lighter surfaces there).
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.15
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