extends Node
## Arena map + spawn picker checks (v0.8.0): fair-spawn property, spawn
## placement vs built geometry, ramp gentleness, closed outer ring.
##
## Run:  godot --headless res://tests/test_arena.tscn

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_test_picker()
	_test_map()
	_finish()

## Greedy max-min property + basic sanity on a synthetic ring of spots.
func _test_picker() -> void:
	var cands: Array = []
	for i in 32:
		var a := TAU * float(i) / 32.0
		cands.append(Vector3(40.0 * cos(a), 0.2, 40.0 * sin(a)))
	var picks := SpawnPicker.assign(5, cands, 42)
	_check(picks.size() == 5, "picker returns one pick per player")
	var seen := {}
	var dup := false
	for p in picks:
		if seen.has(p):
			dup = true
		seen[p] = true
		_check(cands.has(p), "pick comes from the candidate set")
	_check(not dup, "picks are unique")
	var used: Array = [picks[0]]
	var greedy_ok := true
	for i in range(1, picks.size()):
		var best_d := -1.0
		var bests: Array = []
		for c in cands:
			var md := INF
			for u in used:
				md = minf(md, c.distance_to(u))
			if md > best_d + 1e-6:
				best_d = md
				bests = [c]
			elif is_equal_approx(md, best_d):
				bests.append(c)
		var md_pick := INF
		for u in used:
			md_pick = minf(md_pick, picks[i].distance_to(u))
		if absf(md_pick - best_d) > 1e-6 or not bests.has(picks[i]):
			greedy_ok = false
		used.append(picks[i])
	_check(greedy_ok, "every later pick maximises distance to placed players")

## Built-geometry assertions.
func _test_map() -> void:
	var host := Node3D.new()
	add_child(host)
	var info := ArenaMap.build(host)
	var spawns: Array = info.spawns
	_check(spawns.size() == 32, "32 spawns defined (%d)" % spawns.size())
	var apart := true
	for i in spawns.size():
		for j in range(i + 1, spawns.size()):
			if spawns[i].distance_to(spawns[j]) < 5.0:
				apart = false
	_check(apart, "spawns mutually separated")
	var outside := false
	for p in spawns:
		if Vector2(p.x, p.z).length() > ArenaMap.RADIUS - 2.0:
			outside = true
		if not ArenaMap.clear_of_footprints(p, info.footprints):
			outside = true
	_check(not outside, "spawns inside the wall ring and clear of cover")
	var steep := 0
	for a in info.ramps:
		if float(a) > 30.0:
			steep += 1
	_check(steep == 0 and info.ramps.size() >= 3,
		"ramps gentle and present (%d at <=30 deg)" % info.ramps.size())
	_check(ArenaMap.RING_OVERLAP > 1.0,
		"outer ring chords overlap: closed wall, nobody falls off")
	var halves := 0
	var windows := 0
	var fulls := 0
	var arcs := 0
	var stubs := 0
	for entry in ArenaMap.COVER_TABLE:
		match String(entry[0]):
			"half":
				halves += 1
			"window":
				windows += 1
				fulls += 1
			"ringarc":
				arcs += 1
				fulls += 1
			"spoke":
				stubs += 1
				fulls += 1
			_:
				fulls += 1
	# Maze balance (v0.8.3 author references): concentric arc rings are
	# the signature walls; radial stubs join them at T-junctions; half
	# bunkers stay scarce lane obstacles.
	_check(arcs >= 15 and stubs >= 6 and windows >= 2
			and fulls >= 24 and halves >= 4 and halves <= 6,
		"maze balance: %d full (%d arc rings' pieces, %d stubs, %d windows)"
			% [fulls, arcs, stubs, windows])
	_check(info.player_spawn != null, "offline solo spawn provided")

	# v0.9.1 ghost-wall guards ------------------------------------------------
	# 1. Arc bands must be CLOSED solids: every undirected edge shared by
	#    exactly two triangles (a hole-winding or missing skin fails here,
	#    headlessly — no renderer needed).
	var faces := ArenaMap._arc_band_faces([[0.0, 1.0472]], 20.0, 0.7, 3.2)
	# Watertight proof: every UNDIRECTED edge key appears exactly twice
	# (each border shared by precisely two triangles).
	var undirected := {}
	for i in range(0, faces.size(), 3):
		var t2 := [faces[i], faces[i + 1], faces[i + 2]]
		for e in 3:
			var a2: Vector3 = t2[e]
			var b2: Vector3 = t2[(e + 1) % 3]
			var ka := "%d,%d,%d" % [int(a2.x * 1000.0), int(a2.y * 1000.0),
				int(a2.z * 1000.0)]
			var kb := "%d,%d,%d" % [int(b2.x * 1000.0), int(b2.y * 1000.0),
				int(b2.z * 1000.0)]
			var uk := ka + "|" + kb if ka < kb else kb + "|" + ka
			undirected[uk] = int(undirected.get(uk, 0)) + 1
	var non_manifold := 0
	for count in undirected.values():
		if int(count) != 2:
			non_manifold += 1
	_check(non_manifold == 0,
		"arc band is watertight (%d tris, %d non-manifold edges)"
			% [faces.size() / 3, non_manifold])
	# 2. Structural materials render double-sided: a winding regression can
	#    never hide a wall again.
	var mats: Dictionary = info.materials
	var cull_ok := true
	for m_name in ["wall", "structure", "detail"]:
		if (mats[m_name] as StandardMaterial3D).cull_mode != \
				BaseMaterial3D.CULL_DISABLED:
			cull_ok = false
	_check(cull_ok, "structural materials are double-sided (no ghost walls)")
	# 3. Furnishing contract: no deep geometry intersections anywhere.
	_check(int(info.overlaps) == 0,
		"furniture never intersects walls/furniture (%d violations)"
			% int(info.overlaps))
	_check(info.powerup_points.size() >= 3,
		"power-up points survive the furniture (%d)"
			% info.powerup_points.size())
	# Interior rings carry open passages (author v0.10.0); mounting logic
	# must treat them as bare wall.
	_check(ArenaMap.ARC_OPENINGS.size() >= 8
			and ArenaMap._angle_in_opening(28.0, 75.0)
			and not ArenaMap._angle_in_opening(28.0, 45.0),
		"arc openings cut interior walls (%d slots)"
			% ArenaMap.ARC_OPENINGS.size())
	print("DBG props=", info.props.size(), " footprints=",
		info.footprints.size(), " powerups=",
		info.powerup_points.size())

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  ok  %s" % message)
	else:
		_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("ARENA: PASS (%d checks)" % _passed)
	else:
		printerr("ARENA: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)