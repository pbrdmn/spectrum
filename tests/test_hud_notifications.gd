extends Node
## Streak / bonus labels must be transient notifications, not persistent HUD.

var _game: Node3D
var _hud: GameHUD
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	_hud = _game.hud

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	if _frame < 4:
		return
	_run()

func _run() -> void:
	var state = _game.player.player_state
	_check(state != null, "local player state exists")
	if state == null:
		_finish()
		return
	# First paint: streak increments to 1 -> transient notification appears.
	state.streak = 1
	_hud._update_streak()
	_check(_hud._streak_label.visible,
		"new streak shows a notification")
	_check(_hud._streak_label.text.contains("1"),
		"streak notification names the streak (%s)" % _hud._streak_label.text)
	# Still visible shortly after.
	_hud._process(1.0)
	_check(_hud._streak_label.visible,
		"streak notification stays up briefly")
	# After the flash window it clears without a streak change.
	_hud._process(1.5)
	_check(not _hud._streak_label.visible,
		"streak notification clears automatically after the flash window")
	_hud._process(1.0)
	_check(not _hud._streak_label.visible,
		"cleared streak notification does not reappear on its own")
	# Next increment flashes again, including streak bonus at 5.
	state.streak = 5
	_hud._update_streak()
	_check(_hud._streak_label.visible and _hud._streak_label.text.contains("5"),
		"next streak increment flashes a fresh notification")
	_check(_hud._bonus_label.visible and _hud._bonus_label.text.contains("100"),
		"streak bonus flash shows the bonus (%s)" % _hud._bonus_label.text)
	_hud._process(1.0)
	_hud._process(1.5)
	_check(not _hud._streak_label.visible,
		"streak label clears again")
	_hud._process(1.0)
	_check(not _hud._bonus_label.visible,
		"bonus label clears after its flash window")
	# Losing the streak hides any fresh notification immediately.
	state.streak = 0
	_hud._update_streak()
	state.streak = 2
	_hud._update_streak()
	_check(_hud._streak_label.visible, "streak 2 flashes")
	state.streak = 0
	_hud._update_streak()
	_check(not _hud._streak_label.visible,
		"losing the streak hides the notification immediately")
	_finish()

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	_finished = true
	if _failed == 0 and _passed > 0:
		print("HUD NOTIFICATIONS: PASS (%d checks)" % _passed)
	else:
		printerr("HUD NOTIFICATIONS: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
