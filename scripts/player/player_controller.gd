class_name PlayerController
extends CharacterBody3D
## Local player movement + look + camera toggle (ADR-0003: clients own their
## own player's movement; the server sanity-checks and the rules engine owns
## everything else).
##
## Movement constants come from GameConfig (recovered from the reference
## build — ADR-0001): speed 6, jump 8, jump cooldown 0.5 s, air multiplier
## 0.2, max slope 45°.

const MOUSE_SENSITIVITY := 0.0022
const PITCH_LIMIT := 1.3962634  # 80 degrees (matches head tilt limit)
const GROUND_ACCEL := 17.0
const GROUND_DECEL := 11.0
## Landing rebound: underdamped spring on the camera's vertical offset.
const LAND_SPRING_STIFFNESS := 110.0
const LAND_SPRING_DAMPING := 8.0
## Subtle third-person camera lag against horizontal acceleration.
const CAMERA_LAG_GAIN := 0.0035
const CAMERA_LAG_MAX := 0.06
const COYOTE_TIME := 0.12
const JUMP_BUFFER_TIME := 0.12
const THIRD_PERSON_ARM_LENGTH := 3.0
const EYE_HEIGHT := 1.2
const THIRD_PERSON_PIVOT_HEIGHT := 1.95
const THIRD_PERSON_SHOULDER := 0.62
const BASE_FOV := 88.0
const THIRD_PERSON_FOV := 84.0

var config: GameConfig

## Set by Player.setup: the visual model whose gun stalk pitches with aim.
var visual_model: PlayerModel = null

var _camera_pivot: Node3D
var _spring_arm: SpringArm3D
var _camera: Camera3D
var _is_third_person := false
var _jump_timer := 0.0
var _gravity: float = 9.8
var _coyote_timer := 0.0
var _jump_buffer := 0.0
var _was_on_floor := false
var _fov_kick := 0.0
var _land_offset := 0.0
var _land_velocity := 0.0
var _move_accel := Vector3.ZERO
var _camera_lag := Vector3.ZERO
var _trauma := 0.0
var _camera_time := 0.0
var _aim_target := Vector3.ZERO
var _aim_target_valid := false

func _ready() -> void:
	if config == null:
		config = GameConfig.new()
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_is_third_person = GameSettings.third_person
	_build_collider()
	# Layer conventions: 1 = world, 2 = players, 3 = paintballs.
	# Players physically collide with the world and each other — but NOT
	# with paintballs: a RigidBody touching a CharacterBody imparts its
	# momentum (launching players). Paintball-vs-player interaction is
	# exclusively area-based (see Paintball.HitArea).
	collision_layer = 2
	collision_mask = 1 | 2
	# Reference build: max slope 45 degrees.
	floor_max_angle = deg_to_rad(config.max_slope_angle_degrees)
	if not GameSettings.changed.is_connected(_on_settings_changed):
		GameSettings.changed.connect(_on_settings_changed)

func _on_settings_changed(key: String) -> void:
	if key != "third_person" and key != "all":
		return
	var want := GameSettings.third_person
	if want == _is_third_person:
		return
	_is_third_person = want
	if _camera_pivot != null:
		_apply_camera_rig()
	_set_camera_mode(_is_third_person)

func _build_collider() -> void:
	# Capsule matching the BB-8 droid silhouette (radius 0.5, height 1.3).
	# The node origin sits at the feet: collider center at half-height.
	var col := CollisionShape3D.new()
	col.name = "Collision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.5
	capsule.height = 1.3
	col.shape = capsule
	col.position = Vector3(0, 0.65, 0)
	add_child(col)

## Human players call this after being added to the tree; bots skip it.
func enable_camera_rig() -> void:
	if _camera_pivot != null:
		return
	_build_camera_rig()
	_apply_camera_rig()
	_set_camera_mode(_is_third_person)

## Hook: camera mode changed (first/third person). The local player hides
## its own eye assembly in first person — the camera sits right behind it
## and the eye would block the view. Bots never call this.
func _set_camera_mode(_is_third_person: bool) -> void:
	pass

func camera() -> Camera3D:
	return _camera

func _build_camera_rig() -> void:
	_camera_pivot = Node3D.new()
	_camera_pivot.name = "CameraPivot"
	_camera_pivot.position = Vector3(0, EYE_HEIGHT, 0)
	add_child(_camera_pivot)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "CameraArm"
	_spring_arm.spring_length = 0.0  # first person by default
	_spring_arm.margin = 0.25
	_spring_arm.collision_mask = 1  # world only (never own player/remote layer)
	_camera_pivot.add_child(_spring_arm)

	_camera = Camera3D.new()
	_camera.name = "Camera"
	_camera.fov = BASE_FOV
	_camera.current = true
	_spring_arm.add_child(_camera)

func _unhandled_input(event: InputEvent) -> void:
	if _camera_pivot == null:
		return  # bots have no camera rig
	if GameFlow.settings_open:
		return
	if event is InputEventMouseMotion:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
			return
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		_camera_pivot.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		_camera_pivot.rotation.x = clampf(_camera_pivot.rotation.x, -PITCH_LIMIT, PITCH_LIMIT)

func _apply_camera_rig() -> void:
	if _camera_pivot == null or _spring_arm == null or _camera == null:
		return
	if _is_third_person:
		_camera_pivot.position = Vector3(0, THIRD_PERSON_PIVOT_HEIGHT, 0)
		_spring_arm.position = Vector3(THIRD_PERSON_SHOULDER, 0, 0)
		_spring_arm.spring_length = THIRD_PERSON_ARM_LENGTH
		_camera.fov = THIRD_PERSON_FOV
	else:
		_camera_pivot.position = Vector3(0, EYE_HEIGHT, 0)
		_spring_arm.position = Vector3.ZERO
		_spring_arm.spring_length = 0.0
		_camera.fov = BASE_FOV

func _update_aim_target() -> void:
	if _camera == null or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var origin := _camera.global_position
	var fwd := -_camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(
		origin, origin + fwd * 120.0, 1 | 2)
	if self is CollisionObject3D:
		query.exclude = [(self as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(query)
	_aim_target = hit.position if not hit.is_empty() else origin + fwd * 120.0
	_aim_target_valid = true

## Canonical aim point under the screen centre crosshair (used by head,
## gun, HUD hit feedback and the online input stream).
func get_aim_target() -> Vector3:
	if _camera == null:
		return global_position - global_transform.basis.z * 120.0
	_update_aim_target()
	return _aim_target

func _physics_process(delta: float) -> void:
	_movement_tick(delta)
	if visual_model != null:
		if _camera_pivot != null:
			_update_aim_target()
			visual_model.set_aim_target_world(_aim_target, _is_third_person)
		visual_model.set_motion(velocity, is_on_floor())

func _process(delta: float) -> void:
	if _camera == null:
		return
	_camera_time += delta
	_fov_kick = move_toward(_fov_kick, 0.0, delta * 26.0)
	var step := minf(delta, 0.033)
	_land_velocity += (-LAND_SPRING_STIFFNESS * _land_offset \
		- LAND_SPRING_DAMPING * _land_velocity) * step
	_land_offset += _land_velocity * step
	if absf(_land_offset) < 0.0005 and absf(_land_velocity) < 0.005:
		_land_offset = 0.0
		_land_velocity = 0.0
	_trauma = move_toward(_trauma, 0.0, delta * 1.7)
	var shake := Vector2(sin(_camera_time * 57.0), cos(_camera_time * 43.0)) \
		* (_trauma * _trauma) * 0.04
	var speed_boost := 0.0
	var horiz := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz > config.move_speed * 0.75:
		speed_boost = 1.5
	var bob := Vector3.ZERO
	if is_on_floor() and horiz > 0.4:
		var amt := clampf(horiz / maxf(config.move_speed, 0.1), 0.0, 1.0)
		bob = Vector3(cos(_camera_time * 9.0) * 0.010,
			sin(_camera_time * 12.0) * 0.014, 0.0) * amt
	var base_fov := THIRD_PERSON_FOV if _is_third_person else BASE_FOV
	_camera.fov = base_fov + _fov_kick + speed_boost
	var lag_target := Vector3.ZERO
	if _is_third_person:
		lag_target = Vector3(-_move_accel.x, 0.0, -_move_accel.z) \
			* CAMERA_LAG_GAIN
		lag_target = lag_target.limit_length(CAMERA_LAG_MAX)
	_camera_lag = _camera_lag.lerp(lag_target,
		1.0 - exp(-10.0 * delta))
	_camera.position = Vector3(
		shake.x + bob.x + _camera_lag.x,
		_land_offset + shake.y + bob.y + _camera_lag.y,
		_camera_lag.z)
	if _is_third_person and visual_model != null:
		# Never let the droid cover the crosshair when the arm is compressed
		# against a wall.
		visual_model.visible = _spring_arm.get_hit_length() >= 0.9
	if _camera_pivot != null and visual_model != null:
		_update_aim_target()
		visual_model.set_aim_target_world(_aim_target, _is_third_person)

func kick_fov(amount: float) -> void:
	_fov_kick = minf(9.0, _fov_kick + amount)

func add_shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount)

func on_weapon_fired() -> void:
	kick_fov(3.5)
	add_shake(0.12)

func on_damaged() -> void:
	add_shake(0.72)
	kick_fov(-2.2)

## The movement flow: jump timer, camera toggle, gravity, movement hooks,
## move_and_slide. Bots call this directly from their own _physics_process
## (after running AI), overriding the _get_wish_direction / _wants_jump
## hooks instead of reimplementing the flow.
func _movement_tick(delta: float) -> void:
	if _jump_timer > 0.0:
		_jump_timer -= delta

	if _camera_pivot != null and not GameFlow.settings_open \
			and Input.is_action_just_pressed("camera_toggle"):
		_toggle_camera()

	var on_floor := is_on_floor()
	if on_floor:
		_coyote_timer = COYOTE_TIME
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
	if _wants_jump():
		_jump_buffer = JUMP_BUFFER_TIME
	else:
		_jump_buffer = maxf(0.0, _jump_buffer - delta)

	if not on_floor:
		# Snappier jumps: heavier gravity while falling (config: fall_multiplier).
		var g := _gravity
		if velocity.y < 0.0:
			g *= config.fall_multiplier
		velocity.y -= g * delta

	_apply_movement(delta)
	_apply_jump()
	var fall_speed := maxf(0.0, -velocity.y)
	move_and_slide()
	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor:
		_on_landed(fall_speed)
	_was_on_floor = now_floor

## World-space movement intent. Humans read input; bots override this (ADR-0009).
func _get_wish_direction() -> Vector3:
	if GameFlow.settings_open:
		return Vector3.ZERO
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish_dir := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	wish_dir.y = 0.0
	return wish_dir.normalized()

## Movement speed multiplier hook (speed boost powerup overrides in Player).
func _move_speed_multiplier() -> float:
	return 1.0

func _apply_movement(delta: float) -> void:
	var before_x := velocity.x
	var before_z := velocity.z
	var wish_dir := _get_wish_direction()
	var target_velocity := wish_dir * config.move_speed * _move_speed_multiplier()
	var accel := GROUND_ACCEL
	if not is_on_floor():
		accel *= config.air_multiplier
	else:
		# Momentum: softer deceleration than acceleration lets the droid glide
		# a little when input is released while keeping starts/turns responsive.
		var current := Vector2(velocity.x, velocity.z)
		var target := Vector2(target_velocity.x, target_velocity.z)
		if current.length() > target.length() and wish_dir.length_squared() < 0.01:
			accel = GROUND_DECEL
	velocity.x = move_toward(velocity.x, target_velocity.x, accel * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, accel * delta)
	var inv_dt := 1.0 / maxf(delta, 0.0001)
	_move_accel = Vector3((velocity.x - before_x) * inv_dt, 0.0,
		(velocity.z - before_z) * inv_dt)

## Jump intent. Humans read input; bots override this.
func _wants_jump() -> bool:
	if GameFlow.settings_open:
		return false
	return Input.is_action_just_pressed("jump")

func _apply_jump() -> void:
	if _jump_buffer > 0.0 and _coyote_timer > 0.0 and _jump_timer <= 0.0:
		velocity.y = config.jump_velocity
		_jump_timer = config.jump_cooldown
		_jump_buffer = 0.0
		_coyote_timer = 0.0
		_was_on_floor = false
		Sound.play_at("jump", global_position, -10.0,
			randf_range(0.94, 1.08), 5.0)

func _on_landed(fall_speed: float) -> void:
	if fall_speed > 1.2:
		_land_velocity -= clampf(fall_speed * 0.22, 0.4, 1.9)
		if visual_model != null:
			visual_model.play_land(fall_speed)
		Sound.play_at("land", global_position, -7.0,
			clampf(1.15 - fall_speed * 0.015, 0.75, 1.1), 6.0)

func _toggle_camera() -> void:
	_is_third_person = not _is_third_person
	_apply_camera_rig()
	_set_camera_mode(_is_third_person)
	GameSettings.set_third_person(_is_third_person)

func is_third_person() -> bool:
	return _is_third_person

## Current aim pitch (radians, + = up): the online input stream sends it.
func aim_pitch() -> float:
	return _camera_pivot.rotation.x if _camera_pivot != null else 0.0