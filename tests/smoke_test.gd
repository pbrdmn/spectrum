extends Node
## Headless smoke test for the Phase 1 game scene.
##
## Run:  godot --headless res://tests/smoke_test.tscn
##
## Verifies the full offline loop end-to-end:
##   player spawns -> moves on input -> fires -> paintball hits a target ->
##   target is painted -> scores/streaks update -> game over (one color).
## Prints SMOKE: PASS / SMOKE: FAIL and exits 0/1.

const SETTLE_FRAMES := 90

var _game: Node3D
var _player: Player
var _target: Player
var _frame := 0
var _checks_passed := 0
var _checks_failed := 0
var _start_pos := Vector3.ZERO
var _finished := false

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false  # deterministic: no bot interference
	add_child(_game)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	_player = _game.get_node_or_null("Player")

	match _frame:
		5:
			_check(_player != null, "player spawned")
			# First person at spawn: the local player's own eye must be
			# hidden (the camera sits right behind it).
			_check(_player.model != null and not _player.model._eye_mount.visible,
				"own eye hidden in first person")
			if _player != null:
				_check(_player.is_in_group("players"), "player joined 'players' group")
				_check(_player.player_state != null, "player has match state")
				_check(_player.player_state.color_index == 0, "player got first palette color")
				_check(_player.model != null and _player.thrower != null, "player has model + thrower")
		10:
			_start_pos = _player.global_position
			Input.action_press("move_forward")
		40:
			Input.action_release("move_forward")
			var moved := _start_pos.distance_to(_player.global_position)
			_check(moved > 1.0, "player moved on input (distance %.2f)" % moved)
			# Spawn a target 3 m ahead of the muzzle, in the ball's flight path.
			_spawn_target()
		44:
			# The history sampler runs from match start.
			_check(_game._dist_history.size() >= 1,
				"colour-distribution history is sampling (%d)" %
				_game._dist_history.size())
		45:
			Input.action_press("fire")
		47:
			Input.action_release("fire")
			_check(_player.thrower.cooldown_remaining() > 0.0,
				"fire started the cooldown (remaining %.2f)" % _player.thrower.cooldown_remaining())
		50:
			# Pie wiring: refresh once directly and check the slices match
			# the colours in play. The HUD's 0.2 s refresh is wall-clock and
			# races the frame-indexed checks headless (no vsync).
			_game.hud._update_colorboard()
			_check(_game.hud._color_pie.slices.size() == 2,
				"pie chart shows one slice per colour in play (%d)" %
				_game.hud._color_pie.slices.size())
		60:
			_verify_hit()
			# Splats live under current_scene (the game scene in play, the
			# test node when run headless).
			var splats := get_node_or_null("Splats")
			_check(splats != null and splats.get_child_count() >= 1,
				"paint splat spawned on hit (%d splats)" %
				(splats.get_child_count() if splats != null else 0))
			# Splat shape: round head-on, stretched oval when grazing.
			var tmp := Node3D.new()
			tmp.name = "SplatShapeProbe"
			add_child(tmp)
			Splat.spawn(tmp, Vector3.ZERO, Vector3.UP, Color.RED, 0.7, Vector3.DOWN)
			Splat.spawn(tmp, Vector3.ZERO, Vector3.UP, Color.BLUE, 0.7, Vector3(1, 0, 0))
			var probe := tmp.get_node_or_null("Splats")
			if probe != null and probe.get_child_count() == 2:
				var head_on: Vector2 = (probe.get_child(0).mesh as QuadMesh).size
				var grazing: Vector2 = (probe.get_child(1).mesh as QuadMesh).size
				_check(absf(head_on.y - head_on.x) < 0.01,
					"head-on splat is round (%s)" % str(head_on))
				# Stretch axis is local X (travel direction projected on surface).
				_check(grazing.x / grazing.y > 1.5,
					"grazing splat is a stretched oval (%s)" % str(grazing))
			else:
				_check(false, "splat shape probe spawned")
			tmp.queue_free()
		65:
			Input.action_press("camera_toggle")
		70:
			Input.action_release("camera_toggle")
			_check(_player.model._eye_mount.visible,
				"own eye visible in third person")
			# Game over showed the results: it must be scrollable so long
			# standings (many players) can't push chart/buttons off screen.
			_check(_game.hud._results_overlay.visible
					and _game.hud._results_scroll != null,
				"results overlay is scrollable")
		75:
			Input.action_press("camera_toggle")
		80:
			Input.action_release("camera_toggle")
			_check(not _player.model._eye_mount.visible,
				"own eye hidden again after toggling back")
		85:
			# Aim: pitch the camera; the gun stalk must follow. Also probe
			# a ball's gravity scale (straight-line flight).
			_player._camera_pivot.rotation.x = 0.5
			var probe_ball := Paintball.new()
			probe_ball.name = "GravProbe"
			# Spawn in mid-air: at the test node's origin the ball would
			# start inside the map floor and die on its first contact.
			probe_ball.position = Vector3(0, 3, 0)
			add_child(probe_ball)
			_check(probe_ball.gravity_scale == 1.0,
				"paintballs are ballistic (gravity_scale %.2f)" % probe_ball.gravity_scale)
		88:
			_check(absf(_player.model._gun_stalk.rotation.x - 0.5) < 0.001,
				"gun stalk pitches with the camera (%.3f)" %
				_player.model._gun_stalk.rotation.x)
			_player._camera_pivot.rotation.x = 0.0
			var probe_ball := get_node_or_null("GravProbe") as Paintball
			if probe_ball != null:
				probe_ball.queue_free()
			# Convergence: the launch direction must aim from the muzzle at
			# the crosshair point — not fly parallel to the camera forward
			# (the old parallax that landed shots beside the crosshair).
			var cam := _player.camera()
			var fwd := -cam.global_transform.basis.z
			var cam_pos := cam.global_position
			var hit: Dictionary = _game.get_world_3d().direct_space_state.intersect_ray(
				PhysicsRayQueryParameters3D.create(cam_pos, cam_pos + fwd * 120.0, 1 | 2))
			if not hit.is_empty():
				var aim := _player.thrower._aim_direction()
				var expected: Vector3 = (hit.position
					- _player.model.muzzle.global_position).normalized()
				_check(aim.distance_to(expected) < 0.001,
					"launch aims at the crosshair point (%s)" % str(aim))
			# 0.8.1 (author): the gun mount sits NEAR the eye axis now so
			# window-plane shots clear the sill — the convergence above
			# still holds, but the parallax angle is deliberately small.
			# Pin the real invariant: at rest, the muzzle stays within
			# 0.16 m of the eye line laterally and vertically.
			var stalk := _player.model._gun_stalk
			var prev_pitch := stalk.rotation.x
			stalk.rotation.x = 0.0
			var off := _player.model.muzzle.global_position - cam_pos
			stalk.rotation.x = prev_pitch
			var lateral := absf(off.dot(cam.global_transform.basis.x))
			var vertical := absf(off.dot(cam.global_transform.basis.y))
			_check(lateral <= 0.16 and vertical <= 0.16,
				"muzzle sits near the eye axis (lateral %.2f, vertical %.2f)"
					% [lateral, vertical])
		_:
			if _frame >= SETTLE_FRAMES:
				_finish()

func _spawn_target() -> void:
	var state: PlayerState = _game.rules.add_player("Target")
	assert(state != null)
	var muzzle_pos: Vector3 = _player.model.muzzle.global_position
	var forward := -_player.camera().global_transform.basis.z
	var spawn_pos := muzzle_pos + forward * 3.0
	spawn_pos.y = 0.2
	_target = Player.new()
	_target.name = "Target"
	# Position BEFORE add_child (shape-sync ordering — see game.gd).
	_target.position = spawn_pos
	_game.add_child(_target)
	_target.setup(state, _game.rules, _game.config)

func _verify_hit() -> void:
	if _target == null:
		_check(false, "target was spawned")
		return
	var shooter_state := _player.player_state
	var target_state := _target.player_state
	_check(target_state.color_index == shooter_state.color_index,
		"target was painted (color %d == shooter color %d)" % [target_state.color_index, shooter_state.color_index])
	_check(shooter_state.score == 10, "shooter scored +10 (got %d)" % shooter_state.score)
	_check(shooter_state.streak == 1, "shooter streak is 1 (got %d)" % shooter_state.streak)
	_check(shooter_state.total_paints == 1, "shooter total_paints is 1")
	_check(target_state.score == 0, "target score floored at 0 (got %d)" % target_state.score)
	_check(target_state.streak == 0, "target streak reset to 0")
	_check(_game.rules.is_game_over(), "game over: both players share one color")

func _check(condition: bool, message: String) -> void:
	if condition:
		_checks_passed += 1
		print("  ok  %s" % message)
	else:
		_checks_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	_finished = true
	var passed := _checks_failed == 0
	if passed:
		print("SMOKE: PASS (%d checks)" % _checks_passed)
	else:
		printerr("SMOKE: FAIL (%d passed, %d failed)" % [_checks_passed, _checks_failed])
	get_tree().quit(0 if passed else 1)