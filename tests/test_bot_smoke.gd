extends Node
## Headless bot AI smoke test (ADR-0009) — deterministic setup:
## a bot is placed 12 m in front of the (stationary) human player, facing
## them. Expected: the bot acquires, closes to its min-follow range, waits
## out the 5 s match-start fire delay, fires on cooldown, and paints the
## player; scores/streaks follow ADR-0006.
##
## Run:  godot --headless res://tests/test_bot_smoke.tscn

const FINISH_FRAME := 480

var _game: Node3D
var _player: Player
var _bot: Bot
var _frame := 0
var _checks_passed := 0
var _checks_failed := 0
var _finished := false
var _initial_dist := 0.0
var _min_dist_seen := 1e9
var _painted_frame := -1

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	_player = _game.get_node("Player")

	var bot_state: PlayerState = _game.rules.add_player("TestBot", true)
	assert(bot_state != null)
	_bot = Bot.new()
	_bot.name = "TestBot"
	# 12 m in front of the player (player faces -Z by default); bot faces
	# the player immediately (yaw PI) so acquisition is deterministic.
	# Position BEFORE add_child (shape-sync ordering — see game.gd).
	_bot.position = _player.global_position + Vector3(0, 0.2, -12.0)
	_bot.rotation.y = PI
	_game.add_child(_bot)
	_bot.setup(bot_state, _game.rules, _game.config)
	_initial_dist = _player.global_position.distance_to(_bot.global_position)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1

	# Track closest approach during the chase phase (the bot wanders after
	# the paint, so end-position distance is not meaningful).
	if _frame <= 40:
		_min_dist_seen = minf(_min_dist_seen,
			_player.global_position.distance_to(_bot.global_position))
	if _painted_frame < 0 \
			and _player.player_state.color_index == _bot.player_state.color_index:
		_painted_frame = _frame

	match _frame:
		10:
			_check(_bot.player_state != null, "bot has match state")
			_check(_bot.player_state.color_index != _player.player_state.color_index,
				"bot starts with a unique color")
			_check(_bot.model != null and _bot.thrower != null, "bot has model + thrower")
			_check(_bot.model.visible and _bot.model._eye_mount.visible,
				"bot model + eye are visible in first-person solo mode")
			_check(absf(_game.config.bot_initial_fire_delay - 5.0) < 0.01,
				"bot opening fire delay defaults to 5 s")
		20:
			# The lock-on tell (original game): eye red while targeting.
			_check(_bot.model != null and _bot.model.is_eye_red(),
				"bot eye turns red while targeting")
		40:
			_check(_min_dist_seen < _initial_dist - 0.5,
				"bot closed distance while chasing (%.2f -> min %.2f)" % [_initial_dist, _min_dist_seen])
		290:
			_check(_painted_frame < 0 and _bot.fire_delay_remaining() > 0.0,
				"bot does not shoot during the first 5 s")
		_:
			if _painted_frame >= 0 and _frame >= _painted_frame + 4:
				_check(_painted_frame >= 300,
					"bot's first shot lands only after 5 s (frame %d)" % _painted_frame)
				_verify_paint()
				_finish()
			elif _frame >= FINISH_FRAME:
				_check(false, "bot fires after the 5 s delay (not painted after %.1f s)" %
					(float(_frame) / 60.0))
				_finish()

func _verify_paint() -> void:
	var bot_state := _bot.player_state
	var player_state := _player.player_state
	_check(player_state.color_index == bot_state.color_index,
		"bot painted the player (player color %d == bot color %d)" %
		[player_state.color_index, bot_state.color_index])
	_check(bot_state.score == 10, "bot scored +10 (got %d)" % bot_state.score)
	_check(bot_state.streak == 1, "bot streak is 1 (got %d)" % bot_state.streak)
	_check(player_state.score == 0, "player score floored at 0 (got %d)" % player_state.score)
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
	# A test that recorded no checks was aborted by a runtime error.
	var ran_checks := _checks_passed + _checks_failed
	var passed := _checks_failed == 0 and ran_checks > 0
	if passed:
		print("BOT SMOKE: PASS (%d checks)" % _checks_passed)
	else:
		printerr("BOT SMOKE: FAIL (%d passed, %d failed, %d checks ran)" %
			[_checks_passed, _checks_failed, ran_checks])
	get_tree().quit(0 if passed else 1)