extends Node
## Headless powerup tests (ADR-0007) — deterministic frame-scheduled scenarios:
##  1. spawner produces a pickup; touching it auto-collects + applies the effect
##  2. replace rule (new effect replaces the active one)
##  3. burst fire: 3 balls per shot
##  4. scatter fire: 3 balls with differing directions
##  5. rapid fire: ball count by tier, then exhausted ~10 s cooldown
##  6. shield: ball ricochets (keeps color, flies away), shielded player unpainted
##  7. durations tick down and effects clear
##
## Run:  godot --headless res://tests/test_powerup.tscn

const FINISH_FRAME := 440

var _game: Node3D
var _player: Player
var _frame := 0
var _checks_passed := 0
var _checks_failed := 0
var _finished := false

# Scenario state
var _spawner: PowerUpSpawner
var _collected_type := ""
var _collected_tier := -1
var _ball_velocities: Array = []
var _seen_ball_ids := {}
var _shooter: Player
var _shooter_state: PlayerState

## Shield-ricochet watch state (see _watch_shield_ball).
var _shield_watch := false
var _shield_saw_retreat := false
var _shield_retreat_vel := Vector3.ZERO
var _shield_kept_color := false

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false  # controlled spawner below
	add_child(_game)
	_player = _game.get_node("Player")

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	_track_balls()
	if _shield_watch:
		_watch_shield_ball()

	match _frame:
		5: _scenario_spawn()
		8: _check_spawned()
		10: _walk_onto_pickup()
		14: _check_collected()
		16: _check_replace_rule()
		30: _scenario_burst()
		55: _check_burst()
		80: _scenario_scatter()
		90: _check_scatter()
		120: _scenario_rapid_fire1()
		151: _scenario_rapid_fire2()
		182: _check_rapid_count()
		214: _check_rapid_exhausted()  # after the 3rd shot's 0.5 s cooldown
		250: _scenario_shield()
		273: _fire_at_shield()
		298: _check_shield()
		330: _scenario_expiry()
		380: _check_expiry()
		FINISH_FRAME:
			_finish()

# ---------------------------------------------------------------- scenarios --

func _scenario_spawn() -> void:
	_spawner = PowerUpSpawner.new()
	_spawner.name = "TestSpawner"
	_spawner.config = _game.config
	# Position BEFORE add_child (shape/transform sync — see game.gd).
	_spawner.position = Vector3(10, 0, 0)
	_game.add_child(_spawner)
	_spawner.respawn_timer = 0.0  # force an immediate spawn

func _check_spawned() -> void:
	_check(_spawner.active_pickup != null, "spawner produced a pickup")
	if _spawner.active_pickup == null:
		return
	_collected_type = _spawner.active_pickup.powerup_type
	_collected_tier = _spawner.active_pickup.tier
	_check(_collected_type in PowerUpEffect.ALL_TYPES,
		"pickup has a valid type (%s)" % _collected_type)
	_check(_collected_tier >= 0 and _collected_tier <= 2, "pickup tier is valid")

func _walk_onto_pickup() -> void:
	# Teleport the player onto the pickup (shape already synced — safe).
	_player.global_position = Vector3(10, 0.2, 0)

func _check_collected() -> void:
	_check(_player.thrower.active_effect != null, "touching the pickup applied an effect")
	if _player.thrower.active_effect == null:
		return
	_check(_player.thrower.active_effect.type == _collected_type,
		"applied effect matches pickup type (%s)" % _collected_type)
	_check(_spawner.active_pickup == null, "pickup consumed")
	_check(_spawner.respawn_timer > 0.0, "spawner respawn started (%.1fs)" % _spawner.respawn_timer)

func _check_replace_rule() -> void:
	var burst := PowerUpEffect.create(PowerUpEffect.TYPE_BURST, PowerUpEffect.TIER_BRONZE, _game.config)
	_player.apply_powerup(burst)
	_check(_player.thrower.active_effect == burst, "manual effect applied")
	var shield := PowerUpEffect.create(PowerUpEffect.TYPE_SHIELD, PowerUpEffect.TIER_SILVER, _game.config)
	_player.apply_powerup(shield)
	_check(_player.thrower.active_effect == shield, "new effect replaces the active one")
	_check(_player.is_shielded(), "player reports shielded")
	_reset_gun()

func _scenario_burst() -> void:
	_reset_gun()
	_ball_velocities.clear()
	_seen_ball_ids.clear()
	_player.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_BURST, PowerUpEffect.TIER_BRONZE, _game.config))
	_player.thrower.try_fire()

func _check_burst() -> void:
	_check(_ball_velocities.size() >= 3, "burst fired 3 balls (saw %d)" % _ball_velocities.size())

func _scenario_scatter() -> void:
	_reset_gun()
	_ball_velocities.clear()
	_seen_ball_ids.clear()
	_player.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_SCATTER, PowerUpEffect.TIER_BRONZE, _game.config))
	_player.thrower.try_fire()

func _check_scatter() -> void:
	_check(_ball_velocities.size() >= 3, "scatter fired 3 balls (saw %d)" % _ball_velocities.size())
	if _ball_velocities.size() >= 2:
		var v0: Vector3 = _ball_velocities[0]
		var differs := false
		for i in range(1, _ball_velocities.size()):
			if v0.distance_to(_ball_velocities[i]) > 0.5:
				differs = true
				break
		_check(differs, "scatter balls have spread directions")

func _scenario_rapid_fire1() -> void:
	_reset_gun()
	var rapid := PowerUpEffect.create(PowerUpEffect.TYPE_RAPID, PowerUpEffect.TIER_BRONZE, _game.config)
	_player.apply_powerup(rapid)
	_check(rapid.shots_remaining == _game.config.rapid_bronze_balls,
		"rapid starts with %d balls (bronze)" % _game.config.rapid_bronze_balls)
	_player.thrower.try_fire()

func _scenario_rapid_fire2() -> void:
	_player.thrower.try_fire()  # after the 0.5 s rapid cooldown

func _check_rapid_count() -> void:
	_player.thrower.try_fire()
	var expected: int = _game.config.rapid_bronze_balls - 3
	_check(_player.thrower.active_effect.shots_remaining == expected,
		"rapid counted down to %d balls (got %d)" %
		[expected, _player.thrower.active_effect.shots_remaining])

func _check_rapid_exhausted() -> void:
	var effect: PowerUpEffect = _player.thrower.active_effect
	effect.shots_remaining = 1
	_player.thrower.try_fire()
	_check(effect.exhausted, "rapid exhausted after its final ball")
	_check(absf(_player.thrower.cooldown_remaining() - _game.config.rapidfire_exhausted_cooldown) < 0.3,
		"exhausted cooldown is ~10 s (got %.1f)" % _player.thrower.cooldown_remaining())
	_check(not _player.thrower.can_fire(), "gun locked while exhausted")
	_reset_gun()

func _scenario_shield() -> void:
	# Move the player back to the origin (the collection test teleported
	# them to x=10) so the shield shot flies straight and lands predictably.
	_player.global_position = Vector3(6, 0.2, 12.5)
	_player.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_SHIELD, PowerUpEffect.TIER_GOLD, _game.config))
	_check(_player.is_shielded(), "shield active")
	_shooter_state = _game.rules.add_player("ShieldAttacker")
	_shooter = Player.new()
	_shooter.name = "ShieldAttacker"
	_shooter.position = Vector3(6, 0.2, 4.5)
	_shooter.rotation.y = PI  # face the player (+Z)
	_game.add_child(_shooter)
	_shooter.setup(_shooter_state, _game.rules, _game.config)

func _fire_at_shield() -> void:
	var chest := _player.global_position + Vector3(0, 0.9, 0)
	var muzzle_pos: Vector3 = _shooter.model.muzzle.global_position
	_shooter.thrower.aim_override_direction = (chest - muzzle_pos).normalized()
	_shooter.thrower.try_fire()
	_shield_watch = true

## Watch for the ricocheted ball during its flight window: with ballistic
## drop it dies shortly after the ricochet, so the check polls instead of
## sampling once (a single sample can miss it entirely).
func _watch_shield_ball() -> void:
	if _shield_saw_retreat:
		return
	for b in get_tree().get_nodes_in_group("paintballs"):
		if not (b is Paintball) or b.owner_state != _shooter_state:
			continue
		var vel: Vector3 = (b as Paintball).linear_velocity
		if vel.z < 0.0:  # bounced off the shield: flying back away
			_shield_saw_retreat = true
			_shield_retreat_vel = vel
			_shield_kept_color = (b as Paintball).paint_color == \
				_game.rules.palette_color(_shooter_state.color_index)
			return

func _check_shield() -> void:
	_check(_player.player_state.color_index == 0,
		"shielded player not repainted (color %d)" % _player.player_state.color_index)
	_check(_shooter_state.score == 0, "attacker scored nothing through the shield")
	_check(_shooter_state.streak == 0, "attacker streak untouched")
	_check(_shield_saw_retreat, "ricocheted ball still in flight (kept its color)")
	if _shield_saw_retreat:
		_check(_shield_retreat_vel.z < 0.0,
			"ricocheted ball flies away from the player (vel.z=%.1f)" % _shield_retreat_vel.z)
		_check(_shield_kept_color, "ricocheted ball kept its paint color")
	_shooter.queue_free()
	_reset_gun()

func _scenario_expiry() -> void:
	var burst := PowerUpEffect.create(PowerUpEffect.TYPE_BURST, PowerUpEffect.TIER_BRONZE, _game.config)
	burst.duration_remaining = 0.3  # shortened for the test
	_player.apply_powerup(burst)
	_check(_player.thrower.active_effect == burst, "short-duration effect applied")

func _check_expiry() -> void:
	_check(_player.thrower.active_effect == null, "effect cleared after duration expired")

# ------------------------------------------------------------------ helpers --

func _track_balls() -> void:
	for b in get_tree().get_nodes_in_group("paintballs"):
		var id := b.get_instance_id()
		if not _seen_ball_ids.has(id):
			_seen_ball_ids[id] = true
			if b is RigidBody3D:
				_ball_velocities.append((b as RigidBody3D).linear_velocity)

func _reset_gun() -> void:
	_player.thrower.clear_effect()
	_player.thrower._cooldown = 0.0
	_player.thrower._burst_pending = 0

func _check(condition: bool, message: String) -> void:
	if condition:
		_checks_passed += 1
		print("  ok  %s" % message)
	else:
		_checks_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	_finished = true
	var ran_checks := _checks_passed + _checks_failed
	var passed := _checks_failed == 0 and ran_checks > 0
	if passed:
		print("POWERUP TEST: PASS (%d checks)" % _checks_passed)
	else:
		printerr("POWERUP TEST: FAIL (%d passed, %d failed, %d ran)" %
			[_checks_passed, _checks_failed, ran_checks])
	get_tree().quit(0 if passed else 1)