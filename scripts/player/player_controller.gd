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
const PITCH_LIMIT := 1.48  # ~85 degrees
const GROUND_ACCEL := 24.0
const THIRD_PERSON_ARM_LENGTH := 4.0
const EYE_HEIGHT := 1.6

var config: GameConfig

## Set by Player.setup: the visual model whose gun stalk pitches with aim.
var visual_model: PlayerModel = null

var _camera_pivot: Node3D
var _spring_arm: SpringArm3D
var _camera: Camera3D
var _is_third_person := false
var _jump_timer := 0.0
var _gravity: float = 9.8

func _ready() -> void:
	if config == null:
		config = GameConfig.new()
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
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

func _build_collider() -> void:
	# Capsule matching the pill body (radius 0.4, height 1.3, ADR-0010).
	# The node origin sits at the feet: collider center at half-height.
	var col := CollisionShape3D.new()
	col.name = "Collision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.3
	col.shape = capsule
	col.position = Vector3(0, 0.65, 0)
	add_child(col)

## Human players call this after being added to the tree; bots skip it.
func enable_camera_rig() -> void:
	if _camera_pivot != null:
		return
	_build_camera_rig()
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
	_spring_arm.margin = 0.3
	_camera_pivot.add_child(_spring_arm)

	_camera = Camera3D.new()
	_camera.name = "Camera"
	_camera.current = true
	_spring_arm.add_child(_camera)

func _unhandled_input(event: InputEvent) -> void:
	if _camera_pivot == null:
		return  # bots have no camera rig
	if event is InputEventMouseMotion:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
			return
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		_camera_pivot.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		_camera_pivot.rotation.x = clampf(_camera_pivot.rotation.x, -PITCH_LIMIT, PITCH_LIMIT)

func _physics_process(delta: float) -> void:
	_movement_tick(delta)
	# Push aim pitch to the model so the gun stalk tracks vertical aim
	# (the body inherits yaw only; pitch lives on the camera pivot).
	if visual_model != null and _camera_pivot != null:
		visual_model.set_aim_pitch(_camera_pivot.rotation.x)

## The movement flow: jump timer, camera toggle, gravity, movement hooks,
## move_and_slide. Bots call this directly from their own _physics_process
## (after running AI), overriding the _get_wish_direction / _wants_jump
## hooks instead of reimplementing the flow.
func _movement_tick(delta: float) -> void:
	if _jump_timer > 0.0:
		_jump_timer -= delta

	if _camera_pivot != null and Input.is_action_just_pressed("camera_toggle"):
		_toggle_camera()

	if not is_on_floor():
		# Snappier jumps: heavier gravity while falling (config: fall_multiplier).
		var g := _gravity
		if velocity.y < 0.0:
			g *= config.fall_multiplier
		velocity.y -= g * delta

	_apply_movement(delta)
	_apply_jump()
	move_and_slide()

## World-space movement intent. Humans read input; bots override this (ADR-0009).
func _get_wish_direction() -> Vector3:
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish_dir := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	wish_dir.y = 0.0
	return wish_dir.normalized()

func _apply_movement(delta: float) -> void:
	var wish_dir := _get_wish_direction()
	var target_velocity := wish_dir * config.move_speed
	var accel := GROUND_ACCEL
	if not is_on_floor():
		accel *= config.air_multiplier
	velocity.x = move_toward(velocity.x, target_velocity.x, accel * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, accel * delta)

## Jump intent. Humans read input; bots override this.
func _wants_jump() -> bool:
	return Input.is_action_just_pressed("jump")

func _apply_jump() -> void:
	if _wants_jump() and is_on_floor() and _jump_timer <= 0.0:
		velocity.y = config.jump_velocity
		_jump_timer = config.jump_cooldown

func _toggle_camera() -> void:
	_is_third_person = not _is_third_person
	_spring_arm.spring_length = THIRD_PERSON_ARM_LENGTH if _is_third_person else 0.0
	_set_camera_mode(_is_third_person)

func is_third_person() -> bool:
	return _is_third_person

## Current aim pitch (radians, + = up): the online input stream sends it.
func aim_pitch() -> float:
	return _camera_pivot.rotation.x if _camera_pivot != null else 0.0