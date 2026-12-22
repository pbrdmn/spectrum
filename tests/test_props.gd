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
	var expected := ArenaMap.PROP_POLAR.size() + ArenaMap.PROP_ABS.size()
	var props := get_tree().get_nodes_in_group("props")
	_check(props.size() == expected,
		"prop kit built (%d of %d authored)" % [props.size(), expected])
	_check(expected >= 30, "kit is substantial (%d props)" % expected)
	var ids := {}
	for p in props:
		ids[p.prop_id] = true
	_check(ids.size() == props.size(), "prop ids are unique")
	var grey := true
	for p in props:
		if p.is_tinted():
			grey = false
	_check(grey, "every prop starts bland grey")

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
	# Eye height next to the target, 4 m back toward the arena centre.
	var to_center := -Vector2(_target.global_position.x,
		_target.global_position.z).normalized()
	return _target.global_position + Vector3(to_center.x * 4.0, 2.0,
		to_center.y * 4.0)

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