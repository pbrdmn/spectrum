class_name Bot
extends Player
## Server-owned bot (ADR-0009). Vision / track / follow AI ported from the
## reference build's TrackPlayer, with combat sharing the player's 3 s
## cooldown (ADR-0006).
##
## Behaviour:
##  - Acquire the nearest valid target (different color) within tracking
##    range, field of view, and line of sight.
##  - Track: face the target at `bot_tracking_speed`; follow until
##    `bot_min_follow_range`, then hold and shoot.
##  - Fire on cooldown when the target has line of sight.
##  - Wander (with occasional hops) while no target is held; re-acquire
##    after `bot_reacquire_delay`.

const HOP_CHANCE_PER_SECOND := 0.15
const LOS_EYE_HEIGHT := 0.95
const TARGET_CHEST_HEIGHT := 0.75

var _target_node: Player = null
var _reacquire_timer := 0.0
var _ai_wish_direction := Vector3.ZERO
var _ai_wants_jump := false
var _wander_direction := Vector3.ZERO
var _wander_timer := 0.0

func setup(state: PlayerState, match_rules: MatchRules, cfg: GameConfig) -> void:
	super.setup(state, match_rules, cfg)
	if thrower != null:
		thrower.force_override = cfg.bot_throw_force
		thrower.up_force_override = cfg.bot_throw_up_force

## Last seen target position (for seeking through lost line of sight).
var _last_seen_pos := Vector3.ZERO
var _last_seen_age := 1e9

## Stuck detection + unstick: the ship deck's rooms and corners trap bots
## whose wish points into a wall (the reference build's open map never did).
## When a bot wants to move but barely does, it commits to a random escape
## direction for a moment.
const STUCK_CHECK_INTERVAL := 0.5
const STUCK_MOVE_THRESHOLD := 0.15
var _stuck_check_timer := 0.0
var _stuck_check_pos := Vector3.ZERO
var _unstick_dir := Vector3.ZERO
var _unstick_timer := 0.0

func _physics_process(delta: float) -> void:
	_ai_think(delta)
	_movement_tick(delta)  # inherited flow; hooks dispatch to Bot's overrides

# --- movement hooks (override PlayerController's input-driven versions) ----

func _get_wish_direction() -> Vector3:
	return _ai_wish_direction

func _wants_jump() -> bool:
	return _ai_wants_jump

# --------------------------------------------------------------------- AI ---

func _ai_think(delta: float) -> void:
	_ai_wants_jump = false
	_validate_target()
	if _target_node == null:
		_reacquire_timer -= delta
		if _reacquire_timer <= 0.0:
			_try_acquire_target()

	if _target_node != null:
		_track_and_follow(delta)
		_maybe_fire()
	else:
		_wander(delta)
	_apply_unstick(delta)

func _validate_target() -> void:
	if _target_node != null and not is_instance_valid(_target_node):
		_lose_target()
		return
	if _target_node == null:
		return
	var target_state: PlayerState = _target_node.player_state
	if target_state == null or player_state == null:
		_lose_target()
		return
	if target_state.color_index == player_state.color_index:
		_lose_target()  # same color = teammate now
		return
	var dist := global_position.distance_to(_target_node.global_position)
	if dist > config.bot_tracking_range * 1.5:
		_lose_target()  # ran too far

func _lose_target() -> void:
	_target_node = null
	_reacquire_timer = config.bot_reacquire_delay
	if model != null:
		model.set_eye_targeting(false)
		model.reset_eye()

func _try_acquire_target() -> void:
	var best: Player = null
	var best_dist := config.bot_tracking_range
	if player_state == null:
		return
	for node in get_tree().get_nodes_in_group("players"):
		var other := node as Player
		if other == null or other == self or other.player_state == null:
			continue
		if other.player_state.color_index == player_state.color_index:
			continue  # teammate
		var to_other := other.global_position - global_position
		to_other.y = 0.0
		var dist := to_other.length()
		if dist < 0.001 or dist > best_dist:
			continue
		if not _in_fov(to_other.normalized()):
			continue
		if not _has_line_of_sight(other.global_position + Vector3(0, LOS_EYE_HEIGHT, 0)):
			continue
		best = other
		best_dist = dist
	if best != null:
		_target_node = best
		if model != null:
			model.set_eye_targeting(true)  # the lock-on tell (original game)

func _in_fov(direction: Vector3) -> bool:
	var facing := -global_transform.basis.z
	facing.y = 0.0
	if facing.length_squared() < 0.001:
		return false
	facing = facing.normalized()
	var half_fov := deg_to_rad(config.bot_field_of_view_degrees * 0.5)
	return facing.dot(direction) >= cos(half_fov) - 0.001

func _has_line_of_sight(target_point: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0, LOS_EYE_HEIGHT, 0), target_point, 1)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty()

func _track_and_follow(delta: float) -> void:
	var to_target := _target_node.global_position - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist < 0.001:
		return
	var dir := to_target / dist
	_face_direction(dir, config.bot_tracking_speed, delta)
	if model != null:
		model.aim_eye(_target_node.global_position + Vector3(0, 1.0, 0))
		# Gun stalk pitches with the shot angle (visual parity with humans).
		var chest := _target_node.global_position + Vector3(0, TARGET_CHEST_HEIGHT, 0)
		var to_chest := chest - global_position
		model.set_aim_pitch(atan2(to_chest.y - 1.1,
			Vector2(to_chest.x, to_chest.z).length()))
	_last_seen_pos = _target_node.global_position
	_last_seen_age = 0.0
	if dist > config.bot_min_follow_range:
		_ai_wish_direction = dir * config.bot_follow_speed
	else:
		_ai_wish_direction = Vector3.ZERO  # hold position at follow range

func _face_direction(world_dir: Vector3, rate: float, delta: float) -> void:
	# Yaw so the node's forward (-Z basis) points along world_dir.
	var target_yaw := atan2(-world_dir.x, -world_dir.z)
	var diff := wrapf(target_yaw - rotation.y + PI, -PI, PI)
	rotation.y += clampf(diff, -rate * delta, rate * delta)

func _wander(delta: float) -> void:
	_wander_timer -= delta
	_last_seen_age += delta
	if model != null:
		model.set_aim_pitch(0.0)  # no target: gun rests level
	if _wander_timer <= 0.0 or _wander_direction.length_squared() < 0.01:
		var angle := randf() * TAU
		_wander_direction = Vector3(cos(angle), 0.0, sin(angle))
		_wander_timer = randf_range(1.5, 4.0)

	var wish := _wander_direction
	if _last_seen_age < config.bot_last_seen_expiry:
		# Seek the last seen target position (rooms block sightlines; the
		# reference build's open map never needed this).
		var to_pos := _last_seen_pos - global_position
		to_pos.y = 0.0
		if to_pos.length() > 2.0:
			wish = (wish * 0.35 + to_pos.normalized() * 0.65).normalized()
	else:
		# No fresh lead: drift toward the arena heart so encounters happen.
		var to_center := config.bot_roam_point - global_position
		to_center.y = 0.0
		if to_center.length() > 3.0:
			wish = (wish * 0.45 + to_center.normalized() * 0.55).normalized()

	_ai_wish_direction = wish
	# Face the movement direction while wandering: the FOV test uses facing,
	# so a bot that drifts past an enemy backwards would never acquire it.
	if wish.length_squared() > 0.01:
		_face_direction(wish.normalized(), config.bot_tracking_speed, delta)
	if is_on_floor() and randf() < HOP_CHANCE_PER_SECOND * delta:
		_ai_wants_jump = true

## Detect "wants to move but isn't" and commit to a random escape direction.
func _apply_unstick(delta: float) -> void:
	_stuck_check_timer -= delta
	if _stuck_check_timer <= 0.0:
		_stuck_check_timer = STUCK_CHECK_INTERVAL
		var moved := global_position.distance_to(_stuck_check_pos)
		_stuck_check_pos = global_position
		if moved < STUCK_MOVE_THRESHOLD and _ai_wish_direction.length_squared() > 0.01:
			_unstick_timer = randf_range(0.8, 1.6)
			var angle := randf() * TAU
			_unstick_dir = Vector3(cos(angle), 0.0, sin(angle))
	if _unstick_timer > 0.0:
		_unstick_timer -= delta
		_ai_wish_direction = _unstick_dir
		_face_direction(_unstick_dir, config.bot_tracking_speed * 1.5, delta)

func _maybe_fire() -> void:
	if thrower == null or model == null or not thrower.can_fire():
		return
	var chest := _target_node.global_position + Vector3(0, TARGET_CHEST_HEIGHT, 0)
	if not _has_line_of_sight(chest):
		return
	var muzzle_pos: Vector3 = model.muzzle.global_position
	# Ballistic compensation: the ball launches straight at the aim point
	# but drops under gravity, so aim above the chest by the drop at this
	# range (what the reticle rungs help human players do by hand).
	var to_chest := chest - muzzle_pos
	var flight_time := to_chest.length() / config.bot_throw_force
	var g := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	thrower.aim_override_direction = (chest
		+ Vector3(0, 0.5 * g * flight_time * flight_time, 0)
		- muzzle_pos).normalized()
	thrower.try_fire()
	thrower.aim_override_direction = Vector3.ZERO