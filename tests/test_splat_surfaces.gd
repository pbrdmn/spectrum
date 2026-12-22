extends Node
## Splat-on-every-surface regression (v0.8.3 author report: paint landed
## on walls but not on the floor; undersides of decks/hubs are the same
## class of "ceiling"). Minimal isolated world — a floor box and an
## overhead platform box — so results attribute purely to the ball's
## contact->splat path, not map tables.
##
## Probes:
##   1. steep lob        -> round splat, up normal, on the floor
##   2. shallow flat lob -> SAME surface, shallow incidence (the reported
##      miss class: the launch fan used to skip it)
##   3. shallow rising   -> splat on the platform UNDERSIDE, down normal
##
## Run:  godot --headless res://tests/test_splat_surfaces.tscn

const FLOOR_V := Vector3(7.0, -0.5, 0.0)     # steep-ish lob onto floor
const SHALLOW_V := Vector3(20.0, -0.1, 0.0)  # flat drive: lands shallow
const CEIL_V := Vector3(8.0, 5.5, 0.0)       # rises into the platform
const PLATE_CENTER := Vector3(2.0, 2.5, 10.0)
const PLATE_SIZE := Vector3(6.0, 0.5, 4.0)   # underside at y = 2.25

var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _balls: Array = []

func _ready() -> void:
	_build_world()
	# Fire all three probes up front; they resolve within ~a second.
	_launch(Vector3(0.0, 0.6, 0.0), FLOOR_V)
	_launch(Vector3(0.0, 0.3, 20.0), SHALLOW_V)
	_launch(Vector3(0.0, 0.8, 10.0), CEIL_V)

func _build_world() -> void:
	# Floor EXACTLY like ArenaMap._build_floor: a CylinderShape3D disc
	# (not a box) — the reported bug lives in that difference.
	var fbody := StaticBody3D.new()
	fbody.collision_layer = 1
	add_child(fbody)
	var fcol := CollisionShape3D.new()
	var fcyl := CylinderShape3D.new()
	fcyl.radius = 60.0
	fcyl.height = 1.0
	fcol.shape = fcyl
	fcol.position = Vector3(0, -0.5, 0)  # top surface at y=0
	fbody.add_child(fcol)
	_static_box(PLATE_CENTER, PLATE_SIZE)

func _static_box(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = center
	add_child(body)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)

func _launch(pos: Vector3, vel: Vector3) -> void:
	var ball := Paintball.new()
	ball.name = "ProbeBall"
	ball.position = pos
	add_child(ball)
	ball.linear_velocity = vel
	_balls.append(ball)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	if _frame >= 120:
		_assertions()
		_finish()

## Splats live under current_scene (this node when run headless). Each
## probe is identified by its splat normal + height band.
func _assertions() -> void:
	var container := get_node_or_null("Splats") as Node3D
	_check(container != null, "splat container spawned")
	if container == null:
		return
	var up_hits := 0    # floor-facing splats near y=0
	var down_hits := 0  # ceiling-facing splats near the plate underside
	var stray := 0
	for s in container.get_children():
		var tf: Transform3D = s.global_transform
		var nz := tf.basis.z.dot(Vector3.UP)
		if nz > 0.9 and tf.origin.y > -0.05 and tf.origin.y < 0.2:
			up_hits += 1
		elif nz < -0.9 and tf.origin.y > 1.9 and tf.origin.y < 2.4:
			down_hits += 1
		else:
			stray += 1
			printerr("  DBG stray splat: pos=", tf.origin, " nz=", nz)
	# Every ball died (none left flying) — sanity that contacts fired.
	var alive := 0
	for b in _balls:
		if is_instance_valid(b) and not b._dead:
			alive += 1
	_check(alive == 0, "all probe balls resolved (%d still flying)" % alive)
	_check(up_hits >= 2, "floor splats for steep AND shallow lobs (got %d)"
		% up_hits)
	_check(down_hits >= 1, "underside splat on the platform ceiling (got %d)"
		% down_hits)
	_check(stray == 0, "no misplaced splats (%d stray)" % stray)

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
		print("SPLAT SURFACES: PASS (%d checks)" % _passed)
	else:
		printerr("SPLAT SURFACES: FAIL (%d passed, %d failed)"
			% [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)