extends Node
## Bot navigation tests (the corner-stall fix).
##
## 1. A bot whose drift path ends in a room corner must escape (unstick
##    logic) — the reference build's open map never exercised this.
## 2. Four room bots + idle player: nobody stays permanently stuck, and
##    encounters happen (at least one paint within budget).
##
## Run:  godot --headless res://tests/test_bot_nav.tscn

const FRAMES_ESCAPE := 600
# The circular arena is ~4x the old deck's area: bots meet far less often,
# so the encounter budget grows with the map (headless frames run uncapped,
# wall-time cost stays small).
const FRAMES_ROAM := 15000

var _game: Node3D
var _frame := 0
var _finished := false
var _checks_passed := 0
var _checks_failed := 0
var _corner_bot: Bot
var _corner_start := Vector3.ZERO
var _roam_bots: Array = []
var _roam_start: Array = []
var _max_moved: Array = []

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	# 1. Corner-bound bot: drifts to the center, stalls in the room corner.
	_corner_bot = _spawn_bot(Vector3(-27, 0.1, -20), "CornerBot")
	_corner_start = _corner_bot.global_position
	# 2. Roaming bots at the four room spawn points.
	_roam_start = [
		Vector3(-24, 0.1, -10), Vector3(24, 0.1, -10),
		Vector3(-24, 0.1, 10), Vector3(13, 0.1, 14),
	]
	for i in _roam_start.size():
		_roam_bots.append(_spawn_bot(_roam_start[i], "RoamBot%d" % (i + 1)))
		_max_moved.append(0.0)

func _spawn_bot(pos: Vector3, bot_name: String) -> Bot:
	var state: PlayerState = _game.rules.add_player(bot_name, true)
	var bot := Bot.new()
	bot.name = bot_name
	# Position BEFORE add_child (transform sync — see game.gd).
	bot.position = pos
	_game.add_child(bot)
	bot.setup(state, _game.rules, _game.config)
	return bot

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	for i in _roam_bots.size():
		_max_moved[i] = maxf(_max_moved[i],
			_roam_bots[i].global_position.distance_to(_roam_start[i]))
	if _frame == FRAMES_ESCAPE:
		var moved := _corner_bot.global_position.distance_to(_corner_start)
		_check(moved > 2.0,
			"corner-stalled bot escaped (%.2f m moved)" % moved)
	if _frame >= FRAMES_ROAM:
		_finish()

func _finish() -> void:
	_finished = true
	for i in _roam_bots.size():
		_check(_max_moved[i] > 1.5,
			"roam bot %d not permanently stuck (%.2f m moved)" % [i + 1, _max_moved[i]])
	var paints := 0
	for p in _game.rules.players:
		paints += p.total_paints
	_check(paints >= 1, "encounters happen: %d paints in %d frames" % [paints, _frame])
	var ran := _checks_passed + _checks_failed
	var passed := _checks_failed == 0 and ran > 0
	if passed:
		print("BOT NAV: PASS (%d checks)" % _checks_passed)
	else:
		printerr("BOT NAV: FAIL (%d passed, %d failed)" % [_checks_passed, _checks_failed])
	get_tree().quit(0 if passed else 1)

func _check(condition: bool, message: String) -> void:
	if condition:
		_checks_passed += 1
		print("  ok  %s" % message)
	else:
		_checks_failed += 1
		printerr("  FAIL %s" % message)