extends Node
## GameSettings persistence, menu settings controls/hotkeys, HUD/camera sync,
## quality/audio application and spectator crosshair suppression.

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	await _run()
	_finish()

func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _key_event(key: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = true
	return ev

func _run() -> void:
	await _wait_frames(2)
	# Defaults (fresh headless process; persistence disabled).
	_check(GameSettings.scores_visible, "scores HUD default is ON")
	_check(GameSettings.crosshair_index == 0, "default crosshair is T drop")
	_check(not GameSettings.third_person, "default camera is first person")
	_check(GameSettings.quality_preset == 2, "default quality preset is High")
	_check(GameSettings.resolution_mode == 0,
		"default resolution is Auto (detect display)")
	_check(GameSettings.RESOLUTION_NAMES.size() == 3
			and GameSettings.RESOLUTION_NAMES[1].contains("720p")
			and GameSettings.RESOLUTION_NAMES[2].contains("1080p"),
		"resolution choices expose Auto / 720p / 1080p")
	_check(GameSettings.resolve_window_size(0, Vector2i(1920, 1080)) \
			== Vector2i(1920, 1080)
			and GameSettings.resolve_window_size(1, Vector2i(1920, 1080)) \
			== Vector2i(1280, 720)
			and GameSettings.resolve_window_size(2, Vector2i(2560, 1440)) \
			== Vector2i(1920, 1080),
		"resolution presets and Auto map to the expected pixel sizes")
	var clamped := GameSettings.resolve_window_size(2, Vector2i(1366, 768))
	_check(clamped.x <= 1366 and clamped.y <= 768
			and absf(float(clamped.x) / float(clamped.y) - 16.0 / 9.0) < 0.02,
		"1080p clamps to smaller displays preserving 16:9 (%s)" % str(clamped))
	var auto_small := GameSettings.resolve_window_size(0, Vector2i(1024, 600))
	_check(auto_small.x <= 1024 and auto_small.y <= 600
			and absf(float(auto_small.x) / float(auto_small.y) - 16.0 / 9.0) < 0.02,
		"Auto fits the largest 16:9 window inside the usable display (%s)" \
			% str(auto_small))
	_check(not GameSettings.is_fullscreen(), "default window mode is windowed")
	_check(AudioServer.get_bus_index("Music") >= 0 \
			and AudioServer.get_bus_index("SFX") >= 0,
		"Music and SFX audio buses exist")

	# Persistence round-trip using an isolated config file (preserves other sections).
	GameSettings.config_path = "user://test_settings.cfg"
	GameSettings.persist_enabled = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.config_path))
	var cf := ConfigFile.new()
	cf.set_value("player", "name", "KeepMe")
	cf.save(GameSettings.config_path)
	GameSettings.reset_defaults()
	GameSettings.set_window_mode(1)
	GameSettings.set_resolution_mode(2)
	GameSettings.set_vsync(false)
	GameSettings.set_quality_preset(0)
	GameSettings.set_render_scale(0.65)
	GameSettings.set_shadows_enabled(false)
	GameSettings.set_master_volume(0.4)
	GameSettings.set_music_volume(0.25)
	GameSettings.set_sfx_volume(0.7)
	GameSettings.set_crosshair_index(2)
	GameSettings.set_scores_visible(false)
	GameSettings.set_third_person(true)
	# Mutate in memory (bypassing setters), then reload from disk.
	GameSettings.window_mode = 0
	GameSettings.resolution_mode = 0
	GameSettings.vsync = true
	GameSettings.quality_preset = 2
	GameSettings.render_scale = 1.0
	GameSettings.shadows = true
	GameSettings.crosshair_index = 0
	GameSettings.scores_visible = true
	GameSettings.third_person = false
	GameSettings.load_from_disk()
	_check(GameSettings.window_mode == 1 and not GameSettings.vsync
			and GameSettings.resolution_mode == 2,
		"window mode, resolution and vsync persist")
	_check(GameSettings.quality_preset == 0 \
			and absf(GameSettings.render_scale - 0.65) < 0.01 \
			and not GameSettings.shadows,
		"quality and render settings persist")
	_check(absf(GameSettings.master_volume - 0.4) < 0.01 \
			and absf(GameSettings.music_volume - 0.25) < 0.01 \
			and absf(GameSettings.sfx_volume - 0.7) < 0.01,
		"audio volumes persist")
	_check(GameSettings.crosshair_index == 2 \
			and not GameSettings.scores_visible and GameSettings.third_person,
		"crosshair / scores / camera view persist")
	cf = ConfigFile.new()
	cf.load(GameSettings.config_path)
	_check(String(cf.get_value("player", "name", "")) == "KeepMe",
		"saving settings preserves the player section")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.config_path))
	GameSettings.config_path = GameSettings.CONFIG_PATH
	GameSettings.persist_enabled = false
	GameSettings.reset_defaults()

	# Audio bus volume mapping is live.
	GameSettings.set_master_volume(0.5)
	_check(absf(GameSettings.bus_volume_linear("Master") - 0.5) < 0.02,
		"master volume maps to the Master bus (%.2f)" %
		GameSettings.bus_volume_linear("Master"))
	GameSettings.set_music_volume(0.0)
	_check(GameSettings.bus_volume_linear("Music") < 0.01,
		"music volume 0 mutes the Music bus")
	GameSettings.set_sfx_volume(0.75)
	_check(absf(GameSettings.bus_volume_linear("SFX") - 0.75) < 0.03,
		"SFX volume maps to the SFX bus")
	GameSettings.reset_defaults()

	# Quality preset updates viewport + map atmosphere flags.
	GameSettings.set_quality_preset(0)
	_check(absf(GameSettings.render_scale - 0.7) < 0.001 \
			and GameSettings.msaa_mode == 0 \
			and not GameSettings.shadows \
			and not GameSettings.ssao_enabled() \
			and not GameSettings.volumetric_fog_enabled() \
			and not GameSettings.glow_enabled(),
		"Low preset disables heavy features and lowers render scale")
	_check(absf(get_viewport().scaling_3d_scale - 0.7) < 0.01,
		"render scale applies to the viewport")
	var host := Node3D.new()
	add_child(host)
	var info := ArenaMap.build(host, "discovery")
	var we := host.get_node_or_null("ArenaMap/WorldEnvironment") as WorldEnvironment
	var sun := host.get_node_or_null("ArenaMap/DirectionalLight3D") as DirectionalLight3D
	_check(we != null and not we.environment.ssao_enabled \
			and not we.environment.volumetric_fog_enabled \
			and not we.environment.glow_enabled,
		"map atmosphere respects Low quality flags")
	var has_sun_shadow_off := true
	for ch in host.get_node("ArenaMap").get_children():
		if ch is DirectionalLight3D and (ch as DirectionalLight3D).shadow_enabled:
			has_sun_shadow_off = false
	_check(has_sun_shadow_off, "map directional shadows respect Low quality")
	host.queue_free()
	GameSettings.set_quality_preset(3)
	_check(GameSettings.msaa_mode == 2 and GameSettings.render_scale == 1.0,
		"Ultra preset enables 4x MSAA and full render scale")
	GameSettings.reset_defaults()

	# Menu settings screen controls + V/X/TAB hotkeys sync.
	var menu: Control = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await _wait_frames(2)
	menu._open_settings()
	_check(menu._set_scores_cb.button_pressed \
			and menu._set_crosshair_opt.selected == 0 \
			and menu._set_view_opt.selected == 0,
		"settings screen initialises from GameSettings defaults")
	var styled := true
	var empty_visible := true
	var checked_extra := true
	for cb in [menu._set_fullscreen_cb, menu._set_vsync_cb,
			menu._set_shadows_cb, menu._set_ssao_cb, menu._set_fog_cb,
			menu._set_glow_cb, menu._set_scores_cb]:
		var box: CheckBox = cb
		if not box.has_theme_icon_override("unchecked") \
				or not box.has_theme_icon_override("checked"):
			styled = false
			continue
		var ui: ImageTexture = box.get_theme_icon("unchecked")
		var ci: ImageTexture = box.get_theme_icon("checked")
		if ui == null or ci == null:
			styled = false
			continue
		var img_u := ui.get_image()
		var img_c := ci.get_image()
		var opaque_u := 0
		var opaque_c := 0
		for y in img_u.get_height():
			for x in img_u.get_width():
				if img_u.get_pixel(x, y).a > 0.1:
					opaque_u += 1
				if img_c.get_pixel(x, y).a > 0.1:
					opaque_c += 1
		if opaque_u < 20:
			empty_visible = false
		if opaque_c <= opaque_u:
			checked_extra = false
	_check(styled, "all settings checkboxes use custom box icons")
	_check(empty_visible,
		"off checkboxes show a visible empty box outline")
	_check(checked_extra, "checked glyph draws check strokes over the box")
	_check(menu._set_window_opt.item_count == 3 \
			and menu._set_window_opt.get_item_text(0) == "Windowed" \
			and menu._set_window_opt.get_item_text(1) == "Fullscreen" \
			and not menu._set_fullscreen_cb.button_pressed,
		"settings menu exposes Windowed / Fullscreen modes")
	_check(menu._set_resolution_opt != null \
			and menu._set_resolution_opt.item_count == 3 \
			and menu._set_resolution_opt.selected == 0,
		"settings menu exposes Resolution Auto / 720p / 1080p")
	menu._set_resolution_opt.item_selected.emit(1)
	_check(GameSettings.resolution_mode == 1,
		"Resolution control updates GameSettings")
	menu._set_resolution_opt.item_selected.emit(0)
	menu._set_fullscreen_cb.button_pressed = true
	_check(GameSettings.window_mode == 1 and GameSettings.is_fullscreen() \
			and menu._set_window_opt.selected == 1,
		"Fullscreen toggle switches to Fullscreen mode")
	menu._set_fullscreen_cb.button_pressed = false
	_check(GameSettings.window_mode == 0 and not GameSettings.is_fullscreen() \
			and menu._set_window_opt.selected == 0,
		"Fullscreen toggle returns to Windowed mode")
	menu._set_window_opt.item_selected.emit(1)
	_check(GameSettings.is_fullscreen() and menu._set_fullscreen_cb.button_pressed,
		"Window Mode Fullscreen syncs the Fullscreen toggle")
	menu._set_fullscreen_cb.button_pressed = false
	menu._unhandled_input(_key_event(KEY_V))
	_check(GameSettings.third_person and menu._set_view_opt.selected == 1,
		"V in settings toggles camera view + control")
	menu._unhandled_input(_key_event(KEY_X))
	_check(GameSettings.crosshair_index == 1 \
			and menu._set_crosshair_opt.selected == 1,
		"X in settings cycles crosshair + control")
	menu._unhandled_input(_key_event(KEY_TAB))
	_check(not GameSettings.scores_visible \
			and not menu._set_scores_cb.button_pressed,
		"TAB in settings toggles scores + checkbox")
	# Changing controls updates GameSettings.
	menu._set_quality_opt.item_selected.emit(1)
	_check(GameSettings.quality_preset == 1 \
			and absf(GameSettings.render_scale - 0.85) < 0.001,
		"quality OptionButton updates GameSettings")
	menu._set_view_opt.item_selected.emit(0)
	menu._set_crosshair_opt.item_selected.emit(3)
	menu._set_scores_cb.button_pressed = true
	_check(not GameSettings.third_person \
			and GameSettings.crosshair_index == 3 and GameSettings.scores_visible,
		"view/crosshair/scores controls update GameSettings")
	menu.queue_free()
	await _wait_frames(2)

	# HUD + PlayerController pick up settings and hotkeys update settings.
	GameSettings.config_path = "user://test_settings.cfg"
	GameSettings.set_crosshair_index(1)  # plus
	GameSettings.set_scores_visible(true)
	GameSettings.set_third_person(true)
	GameFlow.online = false
	GameFlow.spectator = false
	var game: Node3D = load("res://scenes/game.tscn").instantiate()
	game.spawn_bots = false
	game.spawn_powerups = false
	add_child(game)
	await _wait_frames(4)
	var hud: GameHUD = game.hud
	var player: Player = game.player
	_check(player.is_third_person(),
		"new match starts in the saved third-person view")
	_check(hud._reticle.mode == "plus" and hud._reticle.visible,
		"HUD starts with the saved crosshair (plus)")
	_check(hud._score_panel.visible and hud._color_panel.visible,
		"scores/info HUD visible by default")
	hud._unhandled_input(_key_event(KEY_TAB))
	_check(not hud._score_panel.visible and not hud._color_panel.visible \
			and not GameSettings.scores_visible,
		"first TAB hides scores/info HUD and saves OFF")
	hud._unhandled_input(_key_event(KEY_TAB))
	_check(hud._score_panel.visible and GameSettings.scores_visible,
		"second TAB shows scores/info HUD again and saves ON")
	hud._unhandled_input(_key_event(KEY_X))
	_check(GameSettings.crosshair_index == 2 and hud._reticle.mode == "dot",
		"X cycles crosshair and updates the saved setting")
	# V in-game toggles camera and writes GameSettings.
	_check(GameSettings.third_person and player.is_third_person(),
		"third-person state active before V")
	Input.action_press("camera_toggle")
	await _wait_frames(2)
	Input.action_release("camera_toggle")
	await _wait_frames(2)
	_check(not GameSettings.third_person and not player.is_third_person(),
		"V in-game toggles camera and updates the saved setting")
	game.queue_free()
	await _wait_frames(2)

	# Spectator HUD never shows a crosshair and ignores X.
	GameFlow.online = true
	GameFlow.spectator = true
	var sh := GameHUD.new()
	add_child(sh)
	await _wait_frames(2)
	_check(sh._spectating, "HUD recognises spectator mode")
	var any_visible := false
	for idx in 4:
		GameSettings.set_crosshair_index(idx)
		if sh._reticle.visible:
			any_visible = true
	_check(not any_visible, "spectator has no reticle for any crosshair style")
	var before_idx := GameSettings.crosshair_index
	sh._unhandled_input(_key_event(KEY_X))
	_check(GameSettings.crosshair_index == before_idx \
			and not sh._reticle.visible and not sh._crosshair_label.visible,
		"X is ignored in spectator mode")
	sh.queue_free()
	GameFlow.online = false
	GameFlow.spectator = false
	GameSettings.reset_defaults()
	await _wait_frames(2)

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
		print("SETTINGS: PASS (%d checks)" % _passed)
	else:
		printerr("SETTINGS: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
