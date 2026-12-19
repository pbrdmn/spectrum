class_name PaintballThrower
extends Node3D
## Firing logic: the shared 3 s cooldown (ADR-0006) and, later, the
## powerup firing modes (ADR-0007: burst / rapid / scatter).
##
## Phase 1 implements single-fire only; the mode structure is in place so
## powerups plug in without rework.

var owner_state: PlayerState = null
var rules: MatchRules = null
var config: GameConfig = null

var _muzzle: Marker3D
var _aim_camera: Camera3D
var _cooldown := 0.0

## Active firing mode: "single" now; "burst"/"rapid"/"scatter" via powerups.
var firing_mode := "single"

func setup(state: PlayerState, match_rules: MatchRules, cfg: GameConfig,
		muzzle: Marker3D, aim_camera: Camera3D) -> void:
	owner_state = state
	rules = match_rules
	config = cfg
	_muzzle = muzzle
	_aim_camera = aim_camera

func _process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta

func cooldown_remaining() -> float:
	return _cooldown

func can_fire() -> bool:
	return _cooldown <= 0.0

## Attempt to fire. Returns true if a shot was released.
func try_fire() -> bool:
	if _cooldown > 0.0 or owner_state == null or _muzzle == null:
		return false
	_fire()
	_cooldown = config.fire_cooldown
	return true

func _fire() -> void:
	var origin := _muzzle.global_position
	var direction := _aim_direction()
	match firing_mode:
		"single":
			_spawn_ball(origin, direction)
		"burst", "scatter", "rapid":
			# Powerup modes land with the powerups phase (ADR-0007);
			# for now they degrade to single fire.
			_spawn_ball(origin, direction)
		_:
			_spawn_ball(origin, direction)

## AI aiming override: bots set this to their aim direction before
## try_fire(); zero means "use the camera / fallback".
var aim_override_direction := Vector3.ZERO

func _aim_direction() -> Vector3:
	if aim_override_direction.length_squared() > 0.001:
		return aim_override_direction.normalized()
	if _aim_camera != null:
		return -_aim_camera.global_transform.basis.z
	# Fallback: the owner's forward direction (thrower shares the player's basis).
	return -global_transform.basis.z

func _spawn_ball(origin: Vector3, direction: Vector3) -> void:
	var ball := Paintball.new()
	ball.name = "Paintball"
	ball.paint_color = rules.palette_color(owner_state.color_index)
	ball.owner_state = owner_state
	ball.rules = rules
	var container := get_tree().current_scene
	if container == null:
		container = get_parent()
	container.add_child(ball)
	ball.global_position = origin
	ball.launch(direction, config.player_throw_force, config.player_throw_up_force)