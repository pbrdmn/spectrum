extends Node
## Movement momentum, no-trail projectiles and landing-bounce regression checks.

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	await _run()
	_finish()

func _wait_physics(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame

func _horiz_speed(body: CharacterBody3D) -> float:
	return Vector2(body.velocity.x, body.velocity.z).length()

func _run() -> void:
	# Isolated flat floor far from any map geometry.
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	floor_body.position = Vector3(0, -0.5, 0)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	col.shape = box
	floor_body.add_child(col)
	add_child(floor_body)

	var ctrl := PlayerController.new()
	ctrl.config = GameConfig.new()
	add_child(ctrl)
	ctrl.global_position = Vector3(0, 0.1, 0)
	await _wait_physics(12)
	_check(ctrl.is_on_floor(), "test body settles on the floor")

	# Acceleration ramps instead of snapping to full speed.
	Input.action_press("move_forward")
	await _wait_physics(3)
	var early := _horiz_speed(ctrl)
	_check(early > 0.25 and early < ctrl.config.move_speed - 0.75,
		"acceleration ramps up with momentum (%.2f m/s after 3 ticks)" % early)
	await _wait_physics(32)
	var top := _horiz_speed(ctrl)
	_check(top > ctrl.config.move_speed - 0.25
			and top <= ctrl.config.move_speed + 0.05,
		"reaches move speed without exceeding it (%.2f m/s)" % top)

	# Releasing input glides to a stop instead of halting instantly.
	Input.action_release("move_forward")
	await _wait_physics(3)
	var glide_speed := _horiz_speed(ctrl)
	_check(glide_speed > 1.5,
		"releasing input preserves momentum briefly (%.2f m/s)" % glide_speed)
	var release_pos := ctrl.global_position
	await _wait_physics(50)
	var glided := Vector2(ctrl.global_position.x - release_pos.x,
		ctrl.global_position.z - release_pos.z).length() + 0.4
	_check(_horiz_speed(ctrl) < 0.08,
		"momentum bleeds off to a stop (%.3f m/s)" % _horiz_speed(ctrl))
	_check(glided > 0.8,
		"deceleration glides a short distance (%.2f m)" % glided)

	# Jump height was trimmed for a weightier feel.
	var floor_y := ctrl.global_position.y
	var max_y := floor_y
	Input.action_press("jump")
	for i in 90:
		await get_tree().physics_frame
		max_y = maxf(max_y, ctrl.global_position.y)
		if i == 1:
			Input.action_release("jump")
		ctrl._land_offset = 0.0
		ctrl._land_velocity = 0.0
	var rise := max_y - floor_y
	_check(rise > 1.05 and rise < 1.4,
		"jump apex is trimmed to a little over 1 m (%.2f m)" % rise)
	await _wait_physics(5)

	# Camera landing spring dips, rebounds and settles.
	ctrl._move_accel = Vector3.ZERO
	ctrl._camera_lag = Vector3.ZERO
	ctrl._land_offset = 0.0
	ctrl._land_velocity = 0.0
	ctrl.enable_camera_rig()
	var cam := ctrl.camera()
	var base_y := cam.position.y
	ctrl._on_landed(0.5)
	_check(ctrl._land_offset == 0.0 and ctrl._land_velocity == 0.0,
		"tiny step-down does not trigger a landing bounce")
	ctrl._on_landed(6.0)
	var min_off := 0.0
	var max_off := 0.0
	for i in 120:
		ctrl._process(1.0 / 60.0)
		min_off = minf(min_off, ctrl._land_offset)
		max_off = maxf(max_off, ctrl._land_offset)
	_check(min_off < -0.03,
		"landing camera dips proportionally to fall speed (%.3f m)" % min_off)
	_check(max_off > 0.003,
		"landing camera rebounds past rest (%.3f m)" % max_off)
	_check(absf(ctrl._land_offset) < 0.003,
		"landing spring settles back to rest (%.4f m)" % ctrl._land_offset)
	_check(absf(cam.position.y - base_y) < 0.01,
		"camera returns to its resting height")
	ctrl.queue_free()

	# Droid visual squash-and-rebound.
	var host := Node3D.new()
	add_child(host)
	var model := PlayerModel.new()
	host.add_child(model)
	model.play_land(7.0)
	var min_sy := 1.0
	var max_sy := 1.0
	for i in 120:
		model._process(1.0 / 60.0)
		min_sy = minf(min_sy, model.scale.y)
		max_sy = maxf(max_sy, model.scale.y)
	_check(min_sy < 0.97,
		"landing squashes the droid silhouette (y %.3f)" % min_sy)
	_check(max_sy > 1.0005,
		"droid rebounds slightly past full height (y %.4f)" % max_sy)
	_check(absf(model.scale.y - 1.0) < 0.002,
		"droid returns to full height after landing (y %.4f)" % model.scale.y)
	host.queue_free()

	# Airborne ball keeps its rolling spin with horizontal momentum.
	var air_host := Node3D.new()
	add_child(air_host)
	var air_model := PlayerModel.new()
	air_host.add_child(air_model)
	air_model.set_motion(Vector3(4.0, 0.0, 0.0), false)
	air_model._process(1.0 / 60.0)
	for i in 10:
		air_host.position.x += 0.1
		air_model._process(1.0 / 60.0)
	var air_q := air_model.get_roll_basis().get_rotation_quaternion()
	var air_angle := absf(air_q.get_angle())
	_check(air_angle > 1.5 and air_angle < 2.5,
		"airborne ball keeps rolling/spin with momentum (%.2f rad)" % air_angle)
	air_host.queue_free()

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("MOVEMENT FEEL: PASS (%d checks)" % _passed)
	else:
		printerr("MOVEMENT FEEL: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
