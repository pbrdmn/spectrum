extends Node
## Match-flow test: drives paints through the authoritative rules until one
## color remains, then verifies the match-end pipeline end to end:
## game-over detection -> results overlay -> winner -> standings order.
##
## Paints are driven directly through MatchRules (deterministic) — bot AI
## quality in enclosed maps is a separate tuning concern (see backlog);
## bot acquire/fire/hit is covered by test_bot_smoke.
##
## Run:  godot --headless res://tests/test_match_flow.tscn

const BOT_COUNT := 4

var _game: Node3D
var _frame := 0
var _finished := false
var _checks_passed := 0
var _checks_failed := 0

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false  # bots placed manually below
	_game.spawn_powerups = false
	add_child(_game)
	var spots := [
		Vector3(3, 0.1, 3), Vector3(-3, 0.1, -3),
		Vector3(3, 0.1, -3), Vector3(-3, 0.1, 3),
	]
	for i in spots.size():
		var state: PlayerState = _game.rules.add_player("Bot %d" % (i + 1), true)
		var bot := Bot.new()
		bot.name = "Bot%d" % (i + 1)
		bot.position = spots[i]
		_game.add_child(bot)
		bot.setup(state, _game.rules, _game.config)
	# Drive the match: paint everyone into the first player's color.
	_finish_match()

func _finish_match() -> void:
	var shooter: PlayerState = _game.rules.players[0]
	for p in _game.rules.players.duplicate():
		if p != shooter:
			var result: Dictionary = _game.rules.resolve_hit(shooter, p)
			assert(result.valid, "driven paint should be valid")

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	if _game._match_over or _frame >= 300:
		_finish()

func _finish() -> void:
	_finished = true
	_check(_game.rules.is_game_over(), "rules report game-over (one color)")
	_check(_game._match_over, "game scene flagged match over")
	var hud = _game.hud
	_check(hud != null and hud._results_overlay.visible, "results overlay shown")
	_check(Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE,
		"cursor released at game over (%d)" % Input.get_mouse_mode())
	var click := InputEventMouseButton.new()
	click.pressed = true
	_game._unhandled_input(click)
	_check(Input.get_mouse_mode() == Input.MOUSE_MODE_VISIBLE,
		"post-results click does not recapture the cursor")
	var winner: PlayerState = _game.rules.winner()
	_check(winner == _game.rules.players[0],
		"winner is the player who painted everyone (highest score)")
	var standings: Array = _game.rules.standings()
	_check(standings.size() == BOT_COUNT + 1, "standings list all players")
	var sorted_ok := true
	for i in range(1, standings.size()):
		if standings[i].score > standings[i - 1].score:
			sorted_ok = false
	_check(sorted_ok, "standings sorted by score")
	var ran := _checks_passed + _checks_failed
	var passed := _checks_failed == 0 and ran > 0
	if passed:
		print("MATCH FLOW: PASS (%d checks)" % _checks_passed)
	else:
		printerr("MATCH FLOW: FAIL (%d passed, %d failed)" % [_checks_passed, _checks_failed])
	get_tree().quit(0 if passed else 1)

func _check(condition: bool, message: String) -> void:
	if condition:
		_checks_passed += 1
		print("  ok  %s" % message)
	else:
		_checks_failed += 1
		printerr("  FAIL %s" % message)