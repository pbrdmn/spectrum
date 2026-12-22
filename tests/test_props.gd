extends Node
## v0.9.0 prop-kit checks: the 2001 furniture/greeblie set builds into
## the map, starts bland grey, and repaints WHOLE on paintball contact —
## including recolour-on-second-hit — while awarding NO score anywhere.
##
## Run:  godot --headless res://tests/test_props.tscn

const SETTLE_FRAMES := 95

var _game: Node3D
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _target: Prop = null
var _balls: Array = []

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false  # deterministic: no bot interference
	add_child(_game)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	match _frame:
		5:
			_assert_kit()
			# Tall landmark, wide target: fire a fast flat ball straight
			# at it from 4 m out (drop over ~0.1 s flight is negligible).
			_target = _pick_monolith()
			if _target != null:
				_launch_at(_target.global_position + Vector3(0, 2.0, 0),
					Color(1.0, 0.0, 0.0))
		40:
			var first := _primary_of(_target)
			_check(first == Color(1.0, 0.0, 0.0),
				"prop takes the paint colour (%s)" % str(first))
			_no_score_change()
			# Last writer wins: a blue ball recolors the red one.
			_launch_at(_target.global_position + Vector3(0, 2.0, 0),
				Color(0.0, 0.0, 1.0))
		75:
			var second := _primary_of(_target)
			_check(second == Color(0.0, 0.0, 1.0),
				"second hit recolours the prop (%s)" % str(second))
			_no_score_change()
		_:
			if _frame >= SETTLE_FRAMES:
				_finish()

func _assert_kit() -> void:
	var props := get_tree().get_nodes_in_group("props")
	_check(props.size() >= 140,
		"furnished arena carries the kit (%d props)" % props.size())
	var ids := {}
	for p in props:
		ids[p.prop_id] = true
	_check(ids.size() == props.size(), "prop ids are unique")
	var grey := true
	for p in props:
		if p.is_tinted():
			grey = false
	_check(grey, "every prop starts bland grey")
	# Independence contract (author v0.9.1): a table and a chair sharing
	# space tint SEPARATELY — striking one must never drag its neighbour.
	var table: Prop = null
	var chair: Prop = null
	for p in props:
		if p.kind_name == "table" and table == null:
			table = p
		elif p.kind_name == "chair" and chair == null \
				and table != null and p.global_position.distance_to(
					table.global_position) < 2.5:
			chair = p
	if table != null and chair != null:
		table.take_paint(Color(1.0, 0.0, 0.0))
		_check(chair.primary_material().albedo_color != Color(1.0, 0.0, 0.0),
			"neighbouring chair stays grey when the table is struck")
	else:
		_check(false, "found a table+chair pair to test independence")
	_assert_gallery_and_lights(props)

## v0.10.0 gallery + lighting contracts: framed procedural art with
## real textures; fixtures carrying live lights; painted lamps casting
## their new colour; exactly ONE shadow-casting fixture (the hero).
func _assert_gallery_and_lights(props: Array) -> void:
	var arts := 0
	var texes := {}
	for p in props:
		if p.kind_name == "artframe":
			arts += 1
			var t: ImageTexture = p.art_mat.albedo_texture
			if t != null:
				texes[t.get_rid()] = true
	_check(arts >= 10, "framed artwork hangs on the walls (%d)" % arts)
	_check(texes.size() >= 4, "artwork textures vary (%d distinct)"
		% texes.size())
	var lamps := 0
	var lit := 0
	var shadow_casters := 0
	for p in props:
		if p.kind_name in ["sconce", "floor_lamp", "holo"]:
			lamps += 1
			if p.light_node != null:
				lit += 1
				if p.light_node.shadow_enabled:
					shadow_casters += 1
	_check(lamps >= 12 and lit == lamps,
		"every fixture carries a light (%d/%d)" % [lit, lamps])
	_check(shadow_casters == 1,
		"exactly one shadow-casting hero light (%d)" % shadow_casters)
	# Painted sconce recasts its colour.
	var sconce: Prop = null
	for p in props:
		if p.kind_name == "sconce":
			sconce = p
			break
	if sconce != null:
		sconce.take_paint(Color(0.0, 1.0, 0.0))
		_check(sconce.light_node.light_color.is_equal_approx(Color(0, 1, 0)),
			"struck sconce casts its paint colour")
	else:
		_check(false, "sconce present for the light-retint check")

func _pick_monolith() -> Prop:
	for p in get_tree().get_nodes_in_group("props"):
		# Monoliths are the tallest props; find one by mesh footprint.
		for c in p.get_children():
			if c is MeshInstance3D and c.mesh is BoxMesh \
					and (c.mesh as BoxMesh).size.y > 3.5:
				return p
	return null

func _launch_at(point: Vector3, color: Color) -> void:
	var dir := (point - _aim_origin()).normalized()
	var ball := Paintball.new()
	ball.name = "PropProbeBall"
	ball.paint_color = color
	ball.position = _aim_origin() - dir * 4.0
	add_child(ball)
	ball.linear_velocity = dir * 40.0
	_balls.append(ball)

func _aim_origin() -> Vector3:
	# Eye height 4 m OUTSIDE the target (away from the arena centre):
	# the furnished rings block inside-out shots — e.g. ring 12's arc
	# backs every monolith — while the rim side faces open lane gaps.
	var away := Vector2(_target.global_position.x,
		_target.global_position.z).normalized()
	return _target.global_position + Vector3(away.x * 4.0, 2.0, away.y * 4.0)

func _primary_of(p: Prop) -> Color:
	return p.primary_material().albedo_color

func _no_score_change() -> void:
	var scored := false
	for st in _game.rules.players:
		if int(st.score) != 0 or int(st.total_paints) != 0:
			scored = true
	_check(not scored, "painting props awards no score / paints")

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
		print("PROPS: PASS (%d checks)" % _passed)
	else:
		printerr("PROPS: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)