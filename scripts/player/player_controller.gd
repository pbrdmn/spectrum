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

## Vertical powerup state. Normal walking/jumping never touches the
## magnetic branch, so existing movement behavior is unchanged when no
## powerup is active.
var _collider: CollisionShape3D
var _capsule_shape: CapsuleShape3D
var _sphere_shape: SphereShape3D
var _magnetic_collider_active := false
var _magnetic_attached := false
var _surface_normal := Vector3.UP
var _magnetic_heading := Vector3.FORWARD
const BODY_CENTER_HEIGHT := 0.65
const BALL_RADIUS := 0.5
const BALL_CENTER_HEIGHT := 0.5
## Magnetic surfaces stick by a small constant contact speed instead of
## gravity. Gravity is completely disabled while attached.
const MAGNETIC_STICK_SPEED := 1.6
## Minimum change of surface normal before a contact counts as a surface
## transition. ~20 degrees avoids re-attaching to the same face.
const MAGNETIC_SAME_SURFACE_DOT := 0.94
const MAGNETIC_CONTACT_PROBE := 0.14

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
	# Magnetic mode swaps this for a sphere matching the droid's ball body.
	_collider = CollisionShape3D.new()
	_collider.name = "Collision"
	_capsule_shape = CapsuleShape3D.new()
	_capsule_shape.radius = 0.5
	_capsule_shape.height = 1.3
	_sphere_shape = SphereShape3D.new()
	_sphere_shape.radius = BALL_RADIUS
	_collider.shape = _capsule_shape
	_collider.position = Vector3(0, 0.65, 0)
	add_child(_collider)

func _set_magnetic_collider(active: bool) -> void:
	if _collider == null or active == _magnetic_collider_active:
		return
	_magnetic_collider_active = active
	if active:
		_collider.shape = _sphere_shape
		_collider.position = Vector3(0, BALL_CENTER_HEIGHT, 0)
	else:
		_collider.shape = _capsule_shape
		_collider.position = Vector3(0, 0.65, 0)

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
		apply_mouse_look(event.relative)

## Shared first-person look path (also callable by tests). Yaw rotates the
## upright player root, pitch rotates the camera pivot; neither is part of
## the magnetic contact state, and pitch is intentionally unclamped.
func apply_mouse_look(relative: Vector2) -> void:
	if _camera_pivot == null:
		return
	rotate_y(-relative.x * MOUSE_SENSITIVITY)
	_camera_pivot.rotate_x(-relative.y * MOUSE_SENSITIVITY)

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
		# Only the visual droid tilts to the contact plane; the root,
		# collider and camera stay world-upright.
		visual_model.set_magnetic_contact(_magnetic_attached,
			_surface_normal, global_transform.basis)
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

	if not _has_effect("magnetic") and _magnetic_attached:
		_detach_magnetic()

	var on_floor := is_on_floor()
	if on_floor:
		_coyote_timer = COYOTE_TIME
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
	if _wants_jump():
		_jump_buffer = JUMP_BUFFER_TIME
	else:
		_jump_buffer = maxf(0.0, _jump_buffer - delta)

	if _magnetic_attached:
		_magnetic_tick(delta)
	else:
		_normal_tick(delta)

func _normal_tick(delta: float) -> void:
	if not is_on_floor():
		# Snappier jumps: heavier gravity while falling (config: fall_multiplier).
		var g := _gravity
		if velocity.y < 0.0:
			g *= config.fall_multiplier
		velocity.y -= g * delta

	_apply_movement(delta)
	_apply_jump()
	var attempt_velocity := velocity
	var fall_speed := maxf(0.0, -velocity.y)
	move_and_slide()
	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor:
		_on_landed(fall_speed)
	_was_on_floor = now_floor
	# Entering a wall/ceiling while Magnetic is active turns that surface
	# into our floor. Requires intent or momentum into the surface.
	if _has_effect("magnetic") and not _magnetic_attached:
		_try_magnetic_attach(attempt_velocity)

## Virtual hooks implemented by Player from its active effect. Tests that
## drive PlayerController directly remain powerup-free.
func _has_effect(_type: String) -> bool:
	return false

func _jump_velocity_multiplier() -> float:
	if _has_effect("super_jump"):
		return sqrt(maxf(1.0, config.super_jump_height_multiplier))
	if _has_effect("rocket_jump"):
		return sqrt(maxf(1.0, config.rocket_jump_height_multiplier))
	return 1.0

func _on_jump_fx(_kind: String) -> void:
	pass

func _on_magnetic_changed(_attached: bool, _normal: Vector3) -> void:
	pass

## World-space movement intent. Humans read input; bots override this (ADR-0009).
func _get_wish_direction() -> Vector3:
	if GameFlow.settings_open:
		return Vector3.ZERO
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish_dir := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	var local_up := global_transform.basis.y.normalized()
	wish_dir -= local_up * wish_dir.dot(local_up)
	if wish_dir.length_squared() < 0.0001:
		return Vector3.ZERO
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
	if _jump_buffer <= 0.0:
		return
	if _magnetic_attached:
		if _jump_timer <= 0.0:
			_surface_jump()
		return
	if _coyote_timer > 0.0 and _jump_timer <= 0.0:
		var super_jump := _has_effect("super_jump")
		var rocket_jump := _has_effect("rocket_jump")
		velocity.y = config.jump_velocity * _jump_velocity_multiplier()
		if rocket_jump and not super_jump:
			# Rocket Jump: less vertical lift than Super Jump, but a strong
			# forward launch along the player's movement/facing direction.
			var boost_dir := _get_wish_direction()
			if boost_dir.length_squared() < 0.01:
				boost_dir = -global_transform.basis.z
				boost_dir.y = 0.0
			if boost_dir.length_squared() > 0.0001:
				boost_dir = boost_dir.normalized()
				velocity.x += boost_dir.x * config.rocket_jump_forward_boost
				velocity.z += boost_dir.z * config.rocket_jump_forward_boost
		_jump_timer = config.jump_cooldown
		_jump_buffer = 0.0
		_coyote_timer = 0.0
		_was_on_floor = false
		Sound.play_at("jump", global_position, -10.0,
			randf_range(0.94, 1.08), 5.0)
		_on_jump_fx("super" if super_jump else ("rocket" if rocket_jump else "ground"))
		return

func _surface_jump() -> void:
	# Magnetic: jump straight away from the current surface, keeping the
	# tangential momentum we had while rolling on it.
	var n := _surface_normal
	var tangent := velocity - n * velocity.dot(n)
	velocity = tangent + n * config.jump_velocity
	_jump_timer = config.jump_cooldown
	_jump_buffer = 0.0
	_coyote_timer = 0.0
	_was_on_floor = false
	_detach_magnetic()
	Sound.play_at("jump", global_position, -10.0, 0.9, 5.0)

func _surface_attach_ok(n: Vector3) -> bool:
	# Initial attachment is only for walls and ceilings; ordinary floors and
	# ramps stay ordinary walkable surfaces. Once already magnetically
	# attached, corner transitions may continue onto any adjacent face.
	return n.dot(Vector3.UP) < 0.5

func _is_world_collider(collider: Object) -> bool:
	if collider is CollisionObject3D:
		return ((collider as CollisionObject3D).collision_layer & 1) != 0
	return false

func _sphere_center() -> Vector3:
	return global_position + Vector3.UP * BALL_RADIUS

func _probe_surface(origin: Vector3, normal: Vector3, distance: float) -> Dictionary:
	if not is_inside_tree():
		return {}
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(origin,
		origin - normal * distance, 1)
	query.exclude = [get_rid()]
	return space.intersect_ray(query)

func _magnetic_view_basis() -> Basis:
	if _camera != null:
		return _camera.global_transform.basis.orthonormalized()
	return global_transform.basis.orthonormalized()

func _set_magnetic_heading(normal: Vector3, old_normal: Vector3) -> void:
	var view_basis := _magnetic_view_basis()
	var cam_fwd := -view_basis.z
	var fwd_t := cam_fwd - normal * cam_fwd.dot(normal)
	if fwd_t.length() > 0.15:
		_magnetic_heading = fwd_t.normalized()
		return
	# Looking straight into the new face: continue around the corner using
	# the old contact normal (floor->wall = up the wall,
	# ceiling->opposite wall = down that wall).
	var from_old := old_normal - normal * old_normal.dot(normal)
	if from_old.length() > 0.15:
		_magnetic_heading = from_old.normalized()
		return
	var kept := _magnetic_heading - normal * _magnetic_heading.dot(normal)
	if kept.length() > 0.001:
		_magnetic_heading = kept.normalized()
		return
	var right := view_basis.x - normal * view_basis.x.dot(normal)
	if right.length() > 0.001:
		_magnetic_heading = right.normalized()
		return
	_magnetic_heading = Vector3.FORWARD if absf(normal.dot(Vector3.FORWARD)) < 0.9 \
		else Vector3.RIGHT

## View-relative tangent input. WASD follows the camera's look direction,
## projected onto the contact plane; if the camera points perpendicularly
## into the surface, forward/back reuse the last surface heading.
func _get_magnetic_wish_direction(normal: Vector3) -> Vector3:
	if GameFlow.settings_open:
		return Vector3.ZERO
	var input_dir := Input.get_vector("move_left", "move_right",
		"move_forward", "move_back")
	if input_dir.length_squared() < 0.0001:
		return Vector3.ZERO
	var view_basis := _magnetic_view_basis()
	var cam_fwd := -view_basis.z
	var fwd_t := cam_fwd - normal * cam_fwd.dot(normal)
	if fwd_t.length() > 0.15:
		fwd_t = fwd_t.normalized()
		_magnetic_heading = fwd_t
	else:
		fwd_t = _magnetic_heading - normal * _magnetic_heading.dot(normal)
		if fwd_t.length() < 0.001:
			return Vector3.ZERO
		fwd_t = fwd_t.normalized()
	var cam_right := view_basis.x
	var right_t := cam_right - normal * cam_right.dot(normal)
	right_t -= fwd_t * right_t.dot(fwd_t)
	if right_t.length() > 0.1:
		right_t = right_t.normalized()
	else:
		right_t = fwd_t.cross(normal).normalized()
	var wish := right_t * input_dir.x - fwd_t * input_dir.y
	if wish.length_squared() < 0.0001:
		return Vector3.ZERO
	return wish.normalized()

func _try_magnetic_attach(motion_velocity: Vector3) -> bool:
	var wish := _get_wish_direction()
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		if not _is_world_collider(hit.get_collider()):
			continue
		var n := hit.get_normal().normalized()
		if n.length_squared() < 0.001 or not _surface_attach_ok(n):
			continue
		if motion_velocity.dot(n) < -0.08 or wish.dot(n) < -0.08:
			_begin_magnetic(n, Vector3.UP, true)
			return true
	return false

func _begin_magnetic(normal: Vector3, old_normal: Vector3, snap: bool) -> void:
	_set_magnetic_collider(true)
	if snap:
		# Put the sphere in exact contact without changing its tangential
		# position. Important when attaching to a ceiling during a jump,
		# where the capsule hit with its head and the ball starts higher up.
		var center := _sphere_center()
		var hit := _probe_surface(center, normal, BALL_RADIUS + 0.75)
		if not hit.is_empty() \
				and (hit.normal as Vector3).dot(normal) > 0.35:
			center = (hit.position as Vector3) + normal * BALL_RADIUS
			global_position = center - Vector3.UP * BALL_RADIUS
	_surface_normal = normal
	_magnetic_attached = true
	_set_magnetic_heading(normal, old_normal)
	velocity -= normal * velocity.dot(normal)
	_was_on_floor = true
	_on_magnetic_changed(true, normal)

func _try_magnetic_transition(attempt_velocity: Vector3) -> bool:
	var best := Vector3.ZERO
	var best_dot := 0.0
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		if not _is_world_collider(hit.get_collider()):
			continue
		var n := hit.get_normal().normalized()
		if n.length_squared() < 0.001 \
				or n.dot(_surface_normal) > MAGNETIC_SAME_SURFACE_DOT:
			continue
		var d := attempt_velocity.dot(n)
		if d < -0.08 and d < best_dot:
			best_dot = d
			best = n
	if best == Vector3.ZERO:
		return false
	_begin_magnetic(best, _surface_normal, false)
	return true

func _has_magnetic_support() -> bool:
	var hit := _probe_surface(_sphere_center(), _surface_normal,
		BALL_RADIUS + MAGNETIC_CONTACT_PROBE)
	if hit.is_empty():
		return false
	return (hit.normal as Vector3).dot(_surface_normal) > 0.35

func _detach_magnetic() -> void:
	if not _magnetic_attached:
		return
	# Both shapes share their bottom at the player origin, but the capsule
	# top is 0.3 m higher than the ball. Nudge down when leaving a ceiling so
	# the restored capsule does not start inside it.
	if _surface_normal.y < -0.25:
		global_position.y -= 0.3
	_set_magnetic_collider(false)
	_magnetic_attached = false
	_surface_normal = Vector3.UP
	_magnetic_heading = Vector3.FORWARD
	_was_on_floor = false
	_on_magnetic_changed(false, Vector3.UP)

func _magnetic_tick(delta: float) -> void:
	var n := _surface_normal
	# Gravity is disabled while magnetically attached: movement is purely
	# tangential plus a constant magnetic contact speed into the surface.
	var tangent := velocity - n * velocity.dot(n)
	var wish := _get_magnetic_wish_direction(n)
	var target := wish * config.move_speed * _move_speed_multiplier()
	tangent = tangent.move_toward(target, GROUND_ACCEL * delta)
	velocity = tangent - n * MAGNETIC_STICK_SPEED
	_apply_jump()
	var attempt := velocity
	move_and_slide()
	if not _magnetic_attached:
		return
	# Corner transition before the support test: the sphere can be touching
	# both faces while moving into a new one.
	if _try_magnetic_transition(attempt):
		return
	if not _has_magnetic_support():
		_detach_magnetic()
		return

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

## World rotation sent in INPUT/STATE. While magnetically attached the root
## stays upright (for the camera) but remote clients should render the droid
## tilted onto the contact plane, so stream the visual model's rotation.
func network_rotation() -> Quaternion:
	if _magnetic_attached and visual_model != null:
		return visual_model.global_transform.basis.orthonormalized().get_rotation_quaternion()
	return global_transform.basis.orthonormalized().get_rotation_quaternion()