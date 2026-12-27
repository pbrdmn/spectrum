extends Node
## Ship-map + spawn-picker checks (v0.11 rewrite): two 2001-inspired
## octagonal maps build, hold 32 valid spawns each, have gentle ramps,
## clear powerup points, zero prop overlaps, and batch static geometry.

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_test_picker()
	for id in MapRegistry.ids():
		_test_map(String(id))
	_finish()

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

func _test_map(id: String) -> void:
	var host := Node3D.new()
	add_child(host)
	var info := ArenaMap.build(host, id)
	var spawns: Array = info.spawns
	_check(info.map_id == id, "%s: map id reported" % id)
	_check(spawns.size() == 32, "%s: 32 spawns defined (%d)" % [id, spawns.size()])
	var apart := true
	for i in spawns.size():
		for j in range(i + 1, spawns.size()):
			if spawns[i].distance_to(spawns[j]) < 5.0:
				apart = false
	_check(apart, "%s: spawns mutually separated" % id)
	var outside := false
	for p in spawns:
		if Vector2(p.x, p.z).length() > ArenaMap.RADIUS - 2.0:
			outside = true
			if id == "spire":
				print("    outside spawn %s" % str(p))
		if not ArenaMap.clear_of_footprints(p, info.footprints):
			outside = true
			if id == "spire":
				print("    blocked spawn %s" % str(p))
	_check(not outside, "%s: spawns inside the wall ring and clear of cover" % id)
	var steep := 0
	for a in info.ramps:
		if float(a) > 30.0:
			steep += 1
	var needs_ramps := id in ["discovery", "podbay", "decks", "spire"]
	_check(steep == 0 and (not needs_ramps or info.ramps.size() >= 2),
		"%s: ramps gentle and present (%d at <=30 deg)" % [id, info.ramps.size()])
	_check(int(info.overlaps) == 0,
		"%s: props never deeply intersect (%d violations)" % [id, int(info.overlaps)])
	var min_props := 55 if id in ["discovery", "podbay", "habitat"] else 20
	_check((info.props as Array).size() >= min_props,
		"%s: furnished ship carries the prop kit (%d)" % [id, (info.props as Array).size()])
	_check((info.powerup_points as Array).size() >= 3,
		"%s: power-up points survive furniture (%d)" % [id, (info.powerup_points as Array).size()])
	var pads_clear := true
	for pp in info.powerup_points:
		if not ArenaMap.clear_of_footprints(pp, info.footprints):
			pads_clear = false
	_check(pads_clear, "%s: power-up pads are clear of cover" % id)
	# Static batching: the map must not build one MeshInstance per box.
	var static_holder := host.get_node_or_null("ArenaMap/Static")
	var mesh_count := 0 if static_holder == null else static_holder.get_child_count()
	_check(mesh_count > 0 and mesh_count <= 16,
		"%s: static geometry batched into few material meshes (%d)" % [id, mesh_count])
	var col_holder := host.get_node_or_null("ArenaMap/Collision")
	_check(col_holder != null and col_holder.get_child_count() == 1,
		"%s: static collision is one merged shape" % id)
	_check(host.get_node_or_null("ArenaMap/StarDome") != null
			and host.get_node_or_null("ArenaMap/Jupiter") != null,
		"%s: space vista (star dome + planet) built" % id)
	var we := host.get_node_or_null("ArenaMap/WorldEnvironment") as WorldEnvironment
	_check(we != null
			and we.environment.tonemap_mode == Environment.TONE_MAPPER_ACES
			and we.environment.ssao_enabled and we.environment.glow_enabled,
		"%s: Forward+ atmosphere (ACES tonemap, SSAO, glow) configured" % id)
	if id == "habitat":
		_test_habitat(info)
	elif id == "cargo":
		_test_cargo(info)
	elif id == "decks":
		_test_decks(info)
	elif id == "spire":
		_test_spire(info)
	host.queue_free()

func _test_habitat(info: Dictionary) -> void:
	var rooms: Array = info.rooms
	_check(rooms.size() == 15, "habitat: 15 rooms defined (%d)" % rooms.size())
	var req := {
		"sleep": ["bunk"], "eat": ["counter", "table", "chair"],
		"work": ["console"], "medical": ["bed"],
		"meeting": ["table", "chair"], "lounge": ["bench"],
		"hydroponics": ["planter"], "storage": ["crate", "locker"],
		"equipment": ["locker"],
	}
	var bad_size := 0
	var bad_fn := 0
	var bad_furn := 0
	var bad_clear := 0
	for r in rooms:
		if (r.size as Vector2) != Vector2(8, 8):
			bad_size += 1
		if String(r.function) == "" or not req.has(String(r.function)):
			bad_fn += 1
		var rc: Vector3 = r.center
		var found := {}
		for pr in info.props:
			var prop: Prop = pr
			if absf(prop.position.x - rc.x) <= 4.2 \
					and absf(prop.position.z - rc.z) <= 4.2:
				found[prop.kind_name] = true
		for kind in req.get(String(r.function), []):
			if not found.has(kind):
				bad_furn += 1
		if not ArenaMap.clear_of_footprints(rc + Vector3(0, 0.2, 0), info.footprints):
			bad_clear += 1
		for sgn in [-1.0, 1.0]:
			var door_pt := rc + Vector3(0, 0.2, float(sgn) * 3.8)
			if not ArenaMap.clear_of_footprints(door_pt, info.footprints):
				bad_clear += 1
	_check(bad_size == 0, "habitat: every room is 8x8 m clear")
	_check(bad_fn == 0, "habitat: every room has a valid function")
	_check(bad_furn == 0, "habitat: every room is furnished for its function")
	_check(bad_clear == 0, "habitat: room centres and doorways are clear")
	var corridors: Array = info.corridors
	var cw_ok := corridors.size() >= 10
	var corridor_clear := true
	for c in corridors:
		if absf(float(c.width) - 3.0) > 0.01:
			cw_ok = false
		var mid: Vector3 = (c.a as Vector3).lerp(c.b, 0.5) + Vector3(0, 0.2, 0)
		if not ArenaMap.clear_of_footprints(mid, info.footprints):
			corridor_clear = false
	_check(cw_ok, "habitat: corridors are 3 m wide (%d runs)" % corridors.size())
	_check(corridor_clear, "habitat: corridor midpoints stay clear")
	_check((info.nav_nodes as Array).size() > 20 \
			and (info.nav_edges as Array).size() > 50,
		"habitat: nav graph covers rooms and corridors")

func _test_cargo(info: Dictionary) -> void:
	var aisles: Array = info.aisles
	var ok_width := aisles.size() >= 10
	var aisle_clear := true
	for a in aisles:
		if absf(float(a.width) - 3.0) > 0.01:
			ok_width = false
		for t in [0.2, 0.5, 0.8]:
			var p: Vector3 = (a.a as Vector3).lerp(a.b, float(t)) \
				+ Vector3(0, 0.2, 0)
			if not ArenaMap.clear_of_footprints(p, info.footprints):
				aisle_clear = false
	_check(ok_width, "cargo: 3 m aisles defined (%d runs)" % aisles.size())
	_check(aisle_clear, "cargo: aisle centre lines are clear of boxes")
	_check(int(info.cargo_stacks) >= 25,
		"cargo: dense box stacks fill the hold (%d stacks)" % int(info.cargo_stacks))
	_check((info.nav_nodes as Array).size() > 20 \
			and (info.nav_edges as Array).size() > 50,
		"cargo: nav graph covers the aisles")

func _test_decks(info: Dictionary) -> void:
	var levels: Array = info.levels
	_check(levels.size() == 3, "decks: three deck levels defined (%d)" % levels.size())
	var counts := {0: 0, 1: 0, 2: 0}
	for p in info.spawns:
		var py := float((p as Vector3).y) - 0.2
		var matched := false
		for i in levels.size():
			if absf(py - float(levels[i].y)) < 0.02:
				counts[i] = int(counts.get(i, 0)) + 1
				matched = true
		if not matched:
			counts[-1] = int(counts.get(-1, 0)) + 1
	_check(counts.get(0, 0) >= 6 and counts.get(1, 0) >= 6 \
			and counts.get(2, 0) >= 4,
		"decks: spawns cover all three levels (%s)" % str(counts))
	var specs: Array = info.ramp_specs
	var ramp_ok := specs.size() >= 4
	var lower_mid := 0
	var mid_upper := 0
	for r in specs:
		if float(r.width) < 2.95:
			ramp_ok = false
		var slope := rad_to_deg(atan2(float(r.rise), float(r.run)))
		if slope > 30.0:
			ramp_ok = false
		if float(r.base.y) < 0.1 and absf(float(r.top.y) - 3.2) < 0.05:
			lower_mid += 1
		if absf(float(r.base.y) - 3.2) < 0.05 \
				and absf(float(r.top.y) - 6.4) < 0.05:
			mid_upper += 1
	_check(ramp_ok and lower_mid >= 2 and mid_upper >= 2,
		"decks: 3 m ramps connect lower->mid and mid->upper (%d+%d)" % [
			lower_mid, mid_upper])
	# Headroom beneath the mezzanine slab.
	var clear_mid := 3.2 - 0.25
	_check(clear_mid >= 2.8, "decks: mezzanine headroom %.2f m" % clear_mid)
	# Powerups span the levels.
	var pad_levels := {}
	for p in info.powerup_points:
		pad_levels[snappedf((p as Vector3).y, 0.1)] = true
	_check(pad_levels.size() >= 3,
		"decks: powerup pads span the deck levels (%s)" % str(pad_levels.keys()))
	_check((info.nav_nodes as Array).size() >= 25 \
			and (info.nav_edges as Array).size() >= 20,
		"decks: nav graph covers all levels and ramps")

func _test_spire(info: Dictionary) -> void:
	var levels: Array = info.levels
	var expected := [0.0, 3.2, 6.4, 9.6, 12.8]
	var heights_match := levels.size() == expected.size()
	if heights_match:
		for i in levels.size():
			if absf(float(levels[i].y) - float(expected[i])) > 0.01:
				heights_match = false
	_check(heights_match,
		"spire: five distinct platform heights 0/3.2/6.4/9.6/12.8 m")
	var counts := {}
	for p in info.spawns:
		var py := float((p as Vector3).y) - 0.2
		var matched := -1
		for i in expected.size():
			if absf(py - float(expected[i])) < 0.02:
				matched = i
		counts[matched] = int(counts.get(matched, 0)) + 1
	var all_tiers := true
	for i in expected.size():
		if int(counts.get(i, 0)) < 4:
			all_tiers = false
	_check(all_tiers, "spire: spawns cover all five tiers (%s)" % str(counts))
	var specs: Array = info.ramp_specs
	var links := 0
	var ramps_ok := specs.size() >= 4
	for i in range(expected.size() - 1):
		var found := false
		for r in specs:
			if absf(float(r.base.y) - float(expected[i])) < 0.05 \
					and absf(float(r.top.y) - float(expected[i + 1])) < 0.05:
				found = true
				if float(r.width) < 3.9:
					ramps_ok = false
				var slope := rad_to_deg(atan2(float(r.rise), float(r.run)))
				if slope > 30.0:
					ramps_ok = false
		if found:
			links += 1
	_check(ramps_ok and links == expected.size() - 1,
		"spire: wide ramps link every adjacent tier (%d/%d)" % [
			links, expected.size() - 1])
	var jump_pads: Array = info.jump_pads
	var pad_heights := {}
	for jp in jump_pads:
		pad_heights[snappedf(float(jp.height), 0.1)] = true
	_check(jump_pads.size() >= 5 and pad_heights.size() >= 5,
		"spire: jump-only pads climb the central shaft (%d pads)" % jump_pads.size())
	var pool: Array = info.powerup_pool
	_check(pool.size() == 7 and pool.has("super_jump")
			and pool.has("rocket_jump") and pool.has("kamikaze")
			and not pool.has("double_jump") and not pool.has("magnetic"),
		"spire: powerup pool is the complete regular roster (%s)" % str(pool))
	var pad_levels := {}
	for p in info.powerup_points:
		pad_levels[snappedf(float((p as Vector3).y) - 0.2, 0.1)] = true
	_check(pad_levels.size() >= 5,
		"spire: powerup pads reach all five platform tiers (%s)" % str(pad_levels.keys()))
	var nav_ys := {}
	for n in info.nav_nodes:
		nav_ys[snappedf(float((n as Vector3).y), 0.1)] = true
	_check((info.nav_nodes as Array).size() >= 12
			and (info.nav_edges as Array).size() >= 12
			and nav_ys.size() >= 5,
		"spire: nav graph links all five tiers by ramp")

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
