extends Node
## Integration repro for "shooting the ground doesn't work": real game
## scene world (furniture, lamps, everything), real launch parameters,
## SHALLOW tangential shots down the rim lane — the exact incidence class
## where floor splats used to vanish. Asserts up-normal splats land near
## y=0 at plausible impact points.
##
## Run:  godot --headless res://tests/test_floor_splats.tscn

const EYE_Y := 1.45
const FORCE := 22.0          # config.player_throw_force parity
const RANGE_LAUNCHES := 6    # three azimuths x two speeds

var _game: Node3D
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _launched := 0

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	add_child(_game)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	match _frame:
		10:
			# Rim-lane corridor: fire TANGENTIALLY along r~47 so the ball
			# stays between ring 44 and the rim wall — long flight, slow
			# descent, shallowest possible floor impacts.
			for spec in [[10.0, FORCE], [120.0, FORCE], [250.0, FORCE],
					[10.0, 30.0], [120.0, 30.0], [250.0, 30.0]]:
				var a := deg_to_rad(float(spec[0]))
				var tangent_dir := Vector3(-sin(a), 0.0, cos(a))
				var pos := Vector3(cos(a) * 47.0, EYE_Y, sin(a) * 47.0)
				var ball := Paintball.new()
				ball.name = "GroundProbe"
				ball.paint_color = Color(1.0, 0.0, 0.0)
				_game.add_child(ball)
				ball.global_position = pos
				ball.linear_velocity = tangent_dir * float(spec[1])
				_launched += 1
		_:
			if _frame >= 200:
				_assert_floor_splats()
				_finish()

func _assert_floor_splats() -> void:
	_check(_launched == RANGE_LAUNCHES, "probe balls launched (%d)" % _launched)
	var container := get_node_or_null("Splats") as Node3D
	if container == null:
		container = _game.get_node_or_null("Splats") as Node3D
	_check(container != null, "splat container exists under the game scene")
	if container == null:
		return
	var up_hits := 0
	var positions: Array = []
	for s in container.get_children():
		var tf: Transform3D = s.global_transform
		if tf.basis.z.dot(Vector3.UP) > 0.9 \
				and tf.origin.y > -0.05 and tf.origin.y < 0.25:
			up_hits += 1
			positions.append(tf.origin)
	_check(up_hits >= 4,
		"shallow shots paint the floor (%d up-splats; want >= 4)" % up_hits)
	# Every probe must have DIED on the ground path (none still flying).
	var alive := 0
	for b in _game.get_tree().get_nodes_in_group("paintballs"):
		if is_instance_valid(b) and not b._dead and b.name == "GroundProbe":
			alive += 1
	_check(alive == 0, "all probes resolved (%d stuck alive)" % alive)
	for p in positions:
		print("DBG splat @", p)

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
		print("FLOOR SPLATS: PASS (%d checks)" % _passed)
	else:
		printerr("FLOOR SPLATS: FAIL (%d passed, %d failed)"
			% [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)