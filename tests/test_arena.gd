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
		if not ArenaMap.clear_of_footprints(p, info.footprints):
			outside = true
	_check(not outside, "%s: spawns inside the wall ring and clear of cover" % id)
	var steep := 0
	for a in info.ramps:
		if float(a) > 30.0:
			steep += 1
	_check(steep == 0 and info.ramps.size() >= 2,
		"%s: ramps gentle and present (%d at <=30 deg)" % [id, info.ramps.size()])
	_check(int(info.overlaps) == 0,
		"%s: props never deeply intersect (%d violations)" % [id, int(info.overlaps)])
	_check((info.props as Array).size() >= 55,
		"%s: furnished ship carries the prop kit (%d)" % [id, (info.props as Array).size()])
	_check((info.powerup_points as Array).size() >= 3,
		"%s: power-up points survive furniture (%d)" % [id, (info.powerup_points as Array).size()])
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
	host.queue_free()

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
