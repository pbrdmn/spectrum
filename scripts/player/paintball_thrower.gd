class_name PaintballThrower
extends Node3D
## Firing logic (ADR-0006/0007): the shared 3 s cooldown plus the powerup
## firing modes — burst (3 balls, short delay), rapid (0.5 s cooldown for
## a burst of balls, then a 10 s exhausted cooldown), scatter (3 balls with
## horizontal spread), and shield (no firing change — handled by the
## player/paintball shield logic).
##
## The thrower owns the active PowerUpEffect for its player.

signal fired

var owner_state: PlayerState = null
var rules: MatchRules = null
var config: GameConfig = null

## Active powerup effect (null = normal single fire).
var active_effect: PowerUpEffect = null

var _muzzle: Marker3D
var _aim_camera: Camera3D
var _cooldown := 0.0

## Burst-fire queue state.
var _burst_pending := 0
var _burst_timer := 0.0
var _burst_direction := Vector3.ZERO

## AI aiming override: bots set this to their aim direction before
## try_fire(); zero means "use the camera / fallback".
var aim_override_direction := Vector3.ZERO

## Cosmetic mode (online clients, ADR-0014): balls render and splat
## locally but never resolve hits — the server is the authority.
var cosmetic := false

## Bots can override the launch force/up-force from their own config values.
var force_override := -1.0
var up_force_override := -1.0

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

	_tick_effect(delta)
	_tick_burst(delta)

func _tick_effect(delta: float) -> void:
	if active_effect == null:
		return
	if active_effect.is_rapid():
		# Rapid ends when its exhausted cooldown runs out.
		if active_effect.exhausted and _cooldown <= 0.0:
			active_effect = null
	else:
		active_effect.tick_duration(delta)
		if not active_effect.is_active():
			active_effect = null

func _tick_burst(delta: float) -> void:
	if _burst_pending <= 0:
		return
	_burst_timer -= delta
	if _burst_timer <= 0.0:
		# Fire from the gun's CURRENT position (player may have moved).
		var origin := _muzzle.global_position if _muzzle != null else Vector3.ZERO
		_spawn_ball(origin, _burst_direction)
		Sound.play_at("fire", origin, -9.0, randf_range(0.95, 1.08), 5.0)
		fired.emit()
		_burst_pending -= 1
		_burst_timer = config.burst_ball_delay

func apply_effect(effect: PowerUpEffect) -> void:
	active_effect = effect

func clear_effect() -> void:
	active_effect = null
	_burst_pending = 0

func can_fire() -> bool:
	return _cooldown <= 0.0 and _burst_pending == 0

## Attempt to fire. Returns true if a shot was released.
func try_fire() -> bool:
	if not can_fire() or owner_state == null or _muzzle == null:
		return false
	_fire()
	return true

func _fire() -> void:
	var origin := _muzzle.global_position
	var direction := _aim_direction()
	Sound.play_at("fire", origin, -5.0, randf_range(0.94, 1.06), 6.0)
	fired.emit()
	match _effective_type():
		PowerUpEffect.TYPE_BURST:
			_spawn_ball(origin, direction)
			_burst_pending = 2
			_burst_timer = config.burst_ball_delay
			_burst_direction = direction
			_set_cooldown()
		PowerUpEffect.TYPE_SCATTER:
			var half_spread := config.scatter_spread_degrees * 0.5
			for offset_deg in [-half_spread, 0.0, half_spread]:
				_spawn_ball(origin, direction.rotated(Vector3.UP, deg_to_rad(offset_deg)))
			_set_cooldown()
		PowerUpEffect.TYPE_RAPID:
			_spawn_ball(origin, direction)
			active_effect.shots_remaining -= 1
			if active_effect.shots_remaining <= 0:
				active_effect.exhausted = true
				_cooldown = config.rapidfire_exhausted_cooldown
			else:
				_set_cooldown()
		_:  # single fire (also while shielded)
			_spawn_ball(origin, direction)
			_set_cooldown()

func _effective_type() -> String:
	if active_effect != null and active_effect.is_active():
		return active_effect.type
	return "single"

func _set_cooldown() -> void:
	if active_effect != null and active_effect.is_rapid() and active_effect.shots_remaining > 0:
		_cooldown = config.rapidfire_cooldown
	else:
		_cooldown = config.fire_cooldown

func cooldown_remaining() -> float:
	return _cooldown

func _aim_direction() -> Vector3:
	if aim_override_direction.length_squared() > 0.001:
		return aim_override_direction.normalized()
	var parent := get_parent()
	if parent != null and parent.has_method("get_aim_target"):
		var target: Vector3 = parent.get_aim_target()
		if target.distance_to(_muzzle.global_position) > 0.01:
			return (target - _muzzle.global_position).normalized()
	if _aim_camera != null:
		# Converge on the crosshair point: raycast where the camera looks
		# and aim FROM the muzzle AT that point. Flying parallel to the
		# camera forward from an offset muzzle landed every shot a fixed
		# parallax distance off the crosshair; with gravity off, the ball
		# now flies straight through the point under the crosshair.
		var fwd := -_aim_camera.global_transform.basis.z
		var cam_pos := _aim_camera.global_position
		var query := PhysicsRayQueryParameters3D.create(
			cam_pos, cam_pos + fwd * 120.0, 1 | 2)
		# Never let the crosshair ray hit our own body (steep down shots).
		if get_parent() is CollisionObject3D:
			query.exclude = [(get_parent() as CollisionObject3D).get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var aim_point: Vector3 = hit.position if not hit.is_empty() else cam_pos + fwd * 120.0
		return (aim_point - _muzzle.global_position).normalized()
	# Fallback: the owner's forward direction (thrower shares the player's basis).
	return -global_transform.basis.z

func _spawn_ball(origin: Vector3, direction: Vector3) -> void:
	var ball := Paintball.new()
	ball.name = "Paintball"
	ball.ignore_state = owner_state
	ball.paint_color = rules.palette_color(owner_state.color_index) \
		if owner_state != null else Color.WHITE
	if cosmetic:
		# Online clients: the ball is a local cosmetic (splats, flies);
		# hit resolution belongs to the server (ADR-0014). Prop tints
		# follow the same rule: report contacts, await the echo.
		ball.owner_state = null
		ball.rules = null
		ball.reports_to_server = bool(GameFlow.online)
	else:
		ball.owner_state = owner_state
		ball.rules = rules
	var container := get_tree().current_scene
	if container == null:
		container = get_parent()
	container.add_child(ball)
	ball.global_position = origin
	ball.launch(direction, config.player_throw_force, config.player_throw_up_force)