extends Node
## In-game ESC settings overlay (v0.28.0): opens on ESC without pausing,
## locks local input, exposes only mid-game-safe settings (including
## Resolution), applies live, closes via ESC/CLOSE and restores capture.

var _passed := 0
var _failed := 0
var _finished := false
var _game: Node3D
var _overlay: InGameSettings
var _player: Player

func _ready() -> void:
	GameSettings.config_path = "user://test_ingame_settings.cfg"
	GameSettings.persist_enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		GameSettings.config_path))
	GameSettings.reset_defaults()
	GameFlow.online = false
	GameFlow.spectator = false
	GameFlow.settings_open = false
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	await _run()
	_finish()

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _key(key: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = true
	return ev

func _push_escape() -> void:
	get_viewport().push_input(_key(KEY_ESCAPE))
	await _frames(2)

func _count_type(node: Node, type_name: String) -> int:
	var n := 0
	if node.is_class(type_name):
		n += 1
	for ch in node.get_children():
		n += _count_type(ch, type_name)
	return n

func _contains_label(node: Node, needle: String) -> bool:
	if node is Label and String((node as Label).text).contains(needle):
		return true
	for ch in node.get_children():
		if _contains_label(ch, needle):
			return true
	return false

func _checkbox_icons_visible(box: CheckBox) -> bool:
	if box == null:
		return false
	for n in ["unchecked", "checked", "unchecked_disabled", "checked_disabled"]:
		if not box.has_theme_icon_override(n):
			return false
	var img := (box.get_theme_icon("unchecked") as Texture2D).get_image()
	var opaque := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.1:
				opaque += 1
	return opaque >= 20

func _run() -> void:
	await _frames(4)
	_overlay = _game._settings_overlay
	_player = _game.player
	_check(_overlay != null and not _overlay.is_open()
			and not GameFlow.settings_open,
		"in-game settings overlay starts closed")

	# ESC opens the overlay without pausing the match.
	await _push_escape()
	_check(_overlay.is_open() and _overlay.visible,
		"ESC opens the in-game settings overlay")
	_check(GameFlow.settings_open and not get_tree().paused,
		"settings overlay locks input without pausing the game")
	_check(_game._last_mouse_mode == Input.MOUSE_MODE_VISIBLE,
		"opening settings releases the mouse cursor")
	var frames_before := Engine.get_physics_frames()
	Input.action_press("move_forward")
	await _frames(3)
	Input.action_release("move_forward")
	_check(Engine.get_physics_frames() > frames_before
			and _player._get_wish_direction().is_zero_approx()
			and not _player._wants_jump(),
		"match keeps running while local movement/jump input is locked")

	# Only mid-game-safe controls are present (no quality/reset controls).
	_check(_overlay._resolution_opt != null
			and _overlay._resolution_opt.item_count == 3
			and _overlay.get("_quality_opt") == null
			and _overlay.get("_render_slider") == null
			and _overlay.get("_reset_btn") == null,
		"overlay exposes Resolution and omits quality/render/reset controls")
	_check(_count_type(_overlay, "OptionButton") == 4
			and _count_type(_overlay, "CheckBox") == 3
			and _count_type(_overlay, "HSlider") == 3,
		"overlay contains only the compact live-settings subset")
	var has_quality_text := _contains_label(_overlay, "QUALITY PRESET") \
		or _contains_label(_overlay, "RENDER SCALE") \
		or _contains_label(_overlay, "SHADOWS") \
		or _contains_label(_overlay, "SSAO")
	_check(not has_quality_text,
		"overlay has no menu-only quality/effects rows")
	_check(_checkbox_icons_visible(_overlay._scores_cb)
			and _checkbox_icons_visible(_overlay._fullscreen_cb),
		"overlay checkboxes show the custom visible box icons")
	_check(_overlay._leave_btn != null
			and _overlay._leave_btn.text == "LEAVE GAME"
			and not _overlay._leave_btn.pressed.get_connections().is_empty(),
		"overlay exposes a wired LEAVE GAME button")
	_check(not _overlay.leave_requested.get_connections().is_empty(),
		"LEAVE GAME request is wired to the game leave flow")

	# Live changes apply immediately mid-match.
	_overlay._resolution_opt.item_selected.emit(2)
	_check(GameSettings.resolution_mode == 2,
		"in-game Resolution setting updates immediately")
	_overlay._master_slider.value = 40.0
	_check(absf(GameSettings.master_volume - 0.4) < 0.01
			and _overlay._master_label.text == "40%",
		"in-game audio slider updates GameSettings")
	_overlay._crosshair_opt.item_selected.emit(2)
	_check(GameSettings.crosshair_index == 2
			and _game.hud._reticle.mode == "dot",
		"in-game crosshair change applies to the HUD")
	_overlay._scores_cb.button_pressed = false
	_check(not GameSettings.scores_visible
			and not _game.hud._score_panel.visible,
		"in-game scoreboard toggle hides the HUD panels live")
	_overlay._scores_cb.button_pressed = true
	_overlay._view_opt.item_selected.emit(1)
	_check(GameSettings.third_person and _player.is_third_person(),
		"in-game camera view changes the player rig immediately")
	_overlay._view_opt.item_selected.emit(0)
	_check(not GameSettings.third_person and not _player.is_third_person(),
		"in-game camera view switches back to first person")
	_overlay._window_opt.item_selected.emit(1)
	_check(GameSettings.window_mode == 1 and _overlay._fullscreen_cb.button_pressed,
		"in-game Window Mode updates Fullscreen state")
	_overlay._window_opt.item_selected.emit(0)
	_check(GameSettings.window_mode == 0,
		"in-game Window Mode returns to windowed")

	# Closing with ESC hides overlay and recaptures the mouse.
	await _push_escape()
	_check(not _overlay.is_open() and not GameFlow.settings_open,
		"ESC closes the settings overlay")
	_check(_game._last_mouse_mode == Input.MOUSE_MODE_CAPTURED,
		"closing settings recaptures the mouse in an active match")
	Input.action_press("move_forward")
	await _frames(1)
	_check(_player._get_wish_direction().length() > 0.5,
		"movement input is restored after closing settings")
	Input.action_release("move_forward")

	# CLOSE button works and results screen keeps the cursor visible.
	await _push_escape()
	_check(_overlay.is_open(), "ESC reopens the settings overlay")
	_overlay._close_btn.pressed.emit()
	await _frames(2)
	_check(not _overlay.is_open()
			and _game._last_mouse_mode == Input.MOUSE_MODE_CAPTURED,
		"CLOSE button closes settings and restores capture")

	_game._match_over = true
	_game.hud.show_results([_player.player_state], _player.player_state,
		_player.player_state, [_game.rules.color_counts()])
	await _frames(2)
	await _push_escape()
	_check(_overlay.is_open() and _game._match_over,
		"ESC still opens settings on the results screen")
	_overlay._close_btn.pressed.emit()
	await _frames(2)
	_check(_game._last_mouse_mode == Input.MOUSE_MODE_VISIBLE,
		"closing settings on results keeps the cursor visible")

	# Cleanup isolated settings.
	GameFlow.settings_open = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		GameSettings.config_path))
	GameSettings.config_path = GameSettings.CONFIG_PATH
	GameSettings.persist_enabled = false
	GameSettings.reset_defaults()
	await _frames(2)

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("IN GAME SETTINGS: PASS (%d checks)" % _passed)
	else:
		printerr("IN GAME SETTINGS: FAIL (%d passed, %d failed)" %
			[_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
