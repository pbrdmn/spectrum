extends Node
## Headless powerup tests (ADR-0007, ADR-0016) — uniform 10 s powerups:
##  1. spawner produces a random-type pickup; touching it auto-collects
##  2. respawn delay is 30 s and respawns with a valid type
##  3. replace rule; speed boost multiplies movement speed
##  4. cluster fire: 3 balls with differing directions
##  5. rapid fire: fixed 20-shot burst, then exhausted ~10 s cooldown
##  6. shield: ball ricochets (keeps color, flies away), shielded player unpainted
##  7. durations tick down and effects clear
##  8. unique type models + 3 s white pulse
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
		5:
			_scenario_spawn()
			_check_pickup_models()
		8: _check_spawned()
		10: _walk_onto_pickup()
		14: _check_collected()
		17: _prepare_respawn()
		22: _check_respawn()
		25: _check_replace_and_speed()
		35: _scenario_cluster()
		60: _check_cluster()
		85: _scenario_rapid_fire1()
		116: _scenario_rapid_fire2()
		147: _check_rapid_count()
		179: _check_rapid_exhausted()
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

func _check_pickup_models() -> void:
	_check(_game.config.powerup_effect_duration == 10.0,
		"all powerups use a uniform 10 s duration")
	_check(_game.config.powerup_respawn_delay == 30.0,
		"pickup respawn delay is 30 s")
	_check(_game.config.rapidfire_ball_count == 20,
		"rapid fire has a fixed 20-ball burst")
	_check(not ("tier" in _spawner.get("config")),
		"powerups are tier-less")
	var host := Node3D.new()
	add_child(host)
	var made := {}
	for t in PowerUpEffect.ALL_TYPES:
		var p := PowerUpPickup.new()
		p.mirror_only = true
		p.powerup_type = t
		host.add_child(p)
		made[t] = p
	# Cluster: 3 spheres arranged as a triangle.
	var cluster: Node3D = (made[PowerUpEffect.TYPE_CLUSTER] as PowerUpPickup)._model
	var c_spheres: Array = []
	for ch in cluster.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is SphereMesh:
			c_spheres.append(ch)
	_check(c_spheres.size() == 3, "cluster model is 3 spheres (%d)" % c_spheres.size())
	if c_spheres.size() == 3:
		var ys := [c_spheres[0].position.y, c_spheres[1].position.y,
			c_spheres[2].position.y]
		ys.sort()
		var xs := [c_spheres[0].position.x, c_spheres[1].position.x,
			c_spheres[2].position.x]
		xs.sort()
		_check(absf(ys[0] - ys[1]) < 0.001 and ys[2] > ys[1] + 0.1
				and absf(xs[0] + xs[2]) < 0.001 and absf(xs[1]) < 0.001,
			"cluster spheres form a triangle (x %s, y %s)" % [str(xs), str(ys)])
	# Rapid: 3 spheres in a line.
	var rapid: Node3D = (made[PowerUpEffect.TYPE_RAPID] as PowerUpPickup)._model
	var r_spheres: Array = []
	for ch in rapid.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is SphereMesh:
			r_spheres.append(ch)
	_check(r_spheres.size() == 3, "rapid model is 3 spheres (%d)" % r_spheres.size())
	if r_spheres.size() == 3:
		var in_line := true
		for ch in r_spheres:
			if absf((ch as Node3D).position.x) > 0.001 \
					or absf((ch as Node3D).position.z) > 0.001:
				in_line = false
		_check(in_line, "rapid spheres form a straight vertical line")
	# Shield: torus / donut.
	var shield: Node3D = (made[PowerUpEffect.TYPE_SHIELD] as PowerUpPickup)._model
	var has_torus := false
	for ch in shield.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is TorusMesh:
			has_torus = true
	_check(has_torus, "shield model is a torus/donut")
	# Speed: stacked chevrons made of box arms.
	var speed: Node3D = (made[PowerUpEffect.TYPE_SPEED] as PowerUpPickup)._model
	var boxes := 0
	for ch in speed.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is BoxMesh:
			boxes += 1
	_check(boxes >= 4, "speed model is built from chevron arms (%d boxes)" % boxes)
	# 3 s white pulse: base at 0 s, white at 1.5 s, base again at 3 s.
	var pulse_pickup: PowerUpPickup = made[PowerUpEffect.TYPE_CLUSTER]
	var base_col := pulse_pickup._material.albedo_color
	pulse_pickup._process(1.5)
	var peak_col := pulse_pickup._material.albedo_color
	pulse_pickup._process(1.5)
	var end_col := pulse_pickup._material.albedo_color
	_check(peak_col.r > 0.93 and peak_col.g > 0.93 and peak_col.b > 0.93,
		"pickup pulses toward white at half-cycle (%s)" % str(peak_col))
	_check(end_col.is_equal_approx(base_col),
		"pickup returns to its base colour after 3 s (%s vs %s)" % [
			str(end_col), str(base_col)])
	host.queue_free()

func _check_spawned() -> void:
	_check(_spawner.active_pickup != null, "spawner produced a pickup")
	if _spawner.active_pickup == null:
		return
	_collected_type = _spawner.active_pickup.powerup_type
	_check(_collected_type in PowerUpEffect.ALL_TYPES,
		"pickup has a valid type (%s)" % _collected_type)

func _walk_onto_pickup() -> void:
	_player.global_position = Vector3(10, 0.2, 0)

func _check_collected() -> void:
	_check(_player.thrower.active_effect != null, "touching the pickup applied an effect")
	if _player.thrower.active_effect == null:
		return
	_check(_player.thrower.active_effect.type == _collected_type,
		"applied effect matches pickup type (%s)" % _collected_type)
	_check(_spawner.active_pickup == null, "pickup consumed")
	_check(absf(_spawner.respawn_timer - 30.0) < 1.0,
		"spawner respawn timer is ~30 s (%.1fs)" % _spawner.respawn_timer)
	_player.thrower.clear_effect()
	_player.global_position = Vector3(12, 0.2, 0)

func _prepare_respawn() -> void:
	_spawner.respawn_timer = 0.01

func _check_respawn() -> void:
	_check(_spawner.active_pickup != null, "spawner respawns after its timer")
	if _spawner.active_pickup != null:
		_check(_spawner.active_pickup.powerup_type in PowerUpEffect.ALL_TYPES,
			"respawned pickup has a valid random type (%s)" %
			_spawner.active_pickup.powerup_type)
	_spawner.queue_free()

func _check_replace_and_speed() -> void:
	var cluster := PowerUpEffect.create(PowerUpEffect.TYPE_CLUSTER, _game.config)
	_check(cluster.duration_remaining == 10.0,
		"cluster effect starts at 10 s")
	_player.apply_powerup(cluster)
	_check(_player.thrower.active_effect == cluster, "manual effect applied")
	var speed := PowerUpEffect.create(PowerUpEffect.TYPE_SPEED, _game.config)
	_check(speed.duration_remaining == 10.0, "speed effect starts at 10 s")
	_player.apply_powerup(speed)
	_check(_player.thrower.active_effect == speed, "new effect replaces the active one")
	_check(absf(_player._move_speed_multiplier() - 1.35) < 0.001,
		"speed boost multiplies movement speed (%.2fx)" %
		_player._move_speed_multiplier())
	var shield := PowerUpEffect.create(PowerUpEffect.TYPE_SHIELD, _game.config)
	_player.apply_powerup(shield)
	_check(_player.is_shielded(), "shield applies immediately")
	_check(absf(_player._move_speed_multiplier() - 1.0) < 0.001,
		"speed boost ends when replaced (%.2fx)" %
		_player._move_speed_multiplier())
	_reset_gun()

func _scenario_cluster() -> void:
	_reset_gun()
	_ball_velocities.clear()
	_seen_ball_ids.clear()
	_player.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_CLUSTER, _game.config))
	_player.thrower.try_fire()

func _check_cluster() -> void:
	_check(_ball_velocities.size() >= 3, "cluster fired 3 balls (saw %d)" % _ball_velocities.size())
	if _ball_velocities.size() >= 2:
		var v0: Vector3 = _ball_velocities[0]
		var differs := false
		for i in range(1, _ball_velocities.size()):
			if v0.distance_to(_ball_velocities[i]) > 0.5:
				differs = true
				break
		_check(differs, "cluster balls have spread directions")

func _scenario_rapid_fire1() -> void:
	_reset_gun()
	var rapid := PowerUpEffect.create(PowerUpEffect.TYPE_RAPID, _game.config)
	_player.apply_powerup(rapid)
	_check(rapid.shots_remaining == _game.config.rapidfire_ball_count,
		"rapid starts with %d balls" % _game.config.rapidfire_ball_count)
	_player.thrower.try_fire()

func _scenario_rapid_fire2() -> void:
	_player.thrower.try_fire()  # after the 0.5 s rapid cooldown

func _check_rapid_count() -> void:
	_player.thrower.try_fire()
	var expected: int = _game.config.rapidfire_ball_count - 3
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
	_player.global_position = Vector3(6, 0.2, 12.5)
	_player.apply_powerup(PowerUpEffect.create(PowerUpEffect.TYPE_SHIELD, _game.config))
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

func _watch_shield_ball() -> void:
	if _shield_saw_retreat:
		return
	for b in get_tree().get_nodes_in_group("paintballs"):
		if not (b is Paintball) or b.owner_state != _shooter_state:
			continue
		var vel: Vector3 = (b as Paintball).linear_velocity
		if vel.z < 0.0:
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
	var speed := PowerUpEffect.create(PowerUpEffect.TYPE_SPEED, _game.config)
	speed.duration_remaining = 0.3  # shortened for the test
	_player.apply_powerup(speed)
	_check(_player.thrower.active_effect == speed, "short-duration effect applied")

func _check_expiry() -> void:
	_check(_player.thrower.active_effect == null, "effect cleared after duration expired")
	_check(absf(_player._move_speed_multiplier() - 1.0) < 0.001,
		"speed boost expires cleanly")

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
