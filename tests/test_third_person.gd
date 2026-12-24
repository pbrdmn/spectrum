extends Node
## Over-the-shoulder camera + crosshair/head/muzzle convergence checks.

var _game: Node3D
var _player: Player
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _camera_center := Vector2.ZERO

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	_player = _game.get_node("Player")

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	match _frame:
		5:
			_check_first_person()
			_player._toggle_camera()
		8:
			_check_third_person()
			_check_head_smoothing()
		45:
			_check_aim_convergence()
			_player._camera_pivot.rotation.x = -PlayerModel.PITCH_LIMIT
		92:
			_check_steep_down_aim()
			_player._camera_pivot.rotation.x = 0.0
			_player._toggle_camera()
		97:
			_check_first_person_again()
			_finish()
		_:
			pass

func _check_first_person() -> void:
	var cam := _player.camera()
	var local := _player.global_transform.basis.inverse() \
		* (cam.global_position - _player.global_position)
	_check(absf(local.x) < 0.01 and absf(local.z) < 0.01
			and absf(local.y - PlayerController.EYE_HEIGHT) < 0.05,
		"first-person camera sits at the eye (local %s)" % str(local))
	_check(not _player.model.visible, "first-person model hidden")

func _check_third_person() -> void:
	var cam := _player.camera()
	var local := _player.global_transform.basis.inverse() \
		* (cam.global_position - _player.global_position)
	_check(local.x > 0.45 and local.x < 0.8,
		"third-person camera is offset to the right shoulder (x=%.2f)" % local.x)
	_check(local.z > 2.5,
		"third-person camera sits behind the droid (z=%.2f)" % local.z)
	_check(local.y > 1.45 and local.y < 2.4,
		"third-person camera is above the droid head (y=%.2f)" % local.y)
	_check(_player.model.visible, "third-person model visible")
	_camera_center = Vector2(1280, 720) * 0.5
	var body_screen := cam.unproject_position(
		_player.global_position + Vector3(0, 0.6, 0))
	var head_screen := cam.unproject_position(
		_player.global_position + Vector3(0, 1.15, 0))
	_check(body_screen.distance_to(_camera_center) > 35.0
			and head_screen.distance_to(_camera_center) > 35.0,
		"droid is off crosshair centre (body %.0fpx, head %.0fpx away)" % [
			body_screen.distance_to(_camera_center),
			head_screen.distance_to(_camera_center)])

func _check_head_smoothing() -> void:
	var host := Node3D.new()
	host.position = Vector3(60, 0, 60)
	add_child(host)
	var model := PlayerModel.new()
	host.add_child(model)
	model.set_aim_pitch(0.0)
	var anchor := host.global_position + Vector3(0, PlayerModel.BODY_RADIUS, 0)
	var target := anchor + Vector3(0, tan(0.8) * 10.0, -10.0)
	model.set_aim_target_world(target, true)
	var goal := model.get_aim_pitch_goal()
	_check(absf(goal - 0.8) < 0.02,
		"smoothing records the new head aim goal (%.3f)" % goal)
	_check(absf(model.get_aim_pitch()) < 0.2,
		"head does not snap instantly to a new aim target (%.3f)" %
		model.get_aim_pitch())
	model._process(0.016)
	var mid := model.get_aim_pitch()
	_check(mid > 0.0 and mid < goal,
		"head eases toward the new aim target (%.3f of %.3f)" % [mid, goal])
	for i in 120:
		model._process(0.016)
	_check(absf(model.get_aim_pitch() - goal) < 0.005,
		"head settles on the aim target (%.3f)" % model.get_aim_pitch())
	# Immediate aim (first person / bots) still updates in one call.
	model.set_aim_pitch(0.0)
	model.set_aim_target_world(anchor + Vector3(0, 10.0, -10.0))
	_check(absf(model.get_aim_pitch() - atan2(10.0, 10.0)) < 0.01,
		"non-smoothed aim still applies immediately (%.3f)" %
		model.get_aim_pitch())
	host.queue_free()

func _check_aim_convergence() -> void:
	var cam := _player.camera()
	var fwd := -cam.global_transform.basis.z
	var cam_pos := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(cam_pos,
		cam_pos + fwd * 120.0, 1 | 2)
	q.exclude = [_player.get_rid()]
	var hit: Dictionary = _game.get_world_3d().direct_space_state.intersect_ray(q)
	var target: Vector3 = hit.position if not hit.is_empty() else cam_pos + fwd * 120.0
	var aim_target := _player.get_aim_target()
	_check(aim_target.distance_to(target) < 0.05,
		"aim target is the camera crosshair hit point")
	var centre := _player.global_position + Vector3(0, 0.5, 0)
	var head_fwd := -_player.model._head_pivot.global_transform.basis.z
	var to_target := (aim_target - centre).normalized()
	_check(head_fwd.dot(to_target) > 0.999,
		"bot head aims at the crosshair target (dot %.3f)" % head_fwd.dot(to_target))
	_check(absf(_player.model.get_aim_yaw_local()) > 0.0001,
		"shoulder aim gives the head a local yaw offset (%.4f)" % _player.model.get_aim_yaw_local())
	var aim_dir := _player.thrower._aim_direction()
	var expected := (aim_target - _player.model.muzzle.global_position).normalized()
	_check(aim_dir.dot(expected) > 0.9999,
		"muzzle aims at the crosshair target (dot %.4f)" % aim_dir.dot(expected))
	# Crosshair ray from the third-person camera cannot hit the shooter's body.
	_check(hit.is_empty() or int(hit.get("collider_id", -1)) != _player.get_instance_id(),
		"crosshair ray ignores the shooter's own collider")

func _check_steep_down_aim() -> void:
	# Steep down aim still converges and stays off our own body.
	var centre := _player.global_position + Vector3(0, 0.5, 0)
	var down_target := _player.get_aim_target()
	var down_head := -_player.model._head_pivot.global_transform.basis.z
	var down_to := (down_target - centre).normalized()
	_check(down_head.dot(down_to) > 0.995,
		"steep-down head still aims at the crosshair target (dot %.3f)" % down_head.dot(down_to))

func _check_first_person_again() -> void:
	var cam := _player.camera()
	var local := _player.global_transform.basis.inverse() \
		* (cam.global_position - _player.global_position)
	_check(absf(local.x) < 0.01 and absf(local.z) < 0.01
			and absf(local.y - PlayerController.EYE_HEIGHT) < 0.05,
		"V returns to the first-person eye camera")
	_check(not _player.model.visible, "V hides the droid again")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	_finished = true
	if _failed == 0 and _passed > 0:
		print("THIRD PERSON: PASS (%d checks)" % _passed)
	else:
		printerr("THIRD PERSON: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
