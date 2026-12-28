extends Node
## Menu scene test: main buttons HOST / JOIN / SETTINGS, host setup panel,
## join/LAN panel, settings panel, and dead-port JOIN failure reporting.
##
## Run:  godot --headless res://tests/test_menu.tscn

const FINISH_FRAME := 90

var _menu: Control
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_menu = load("res://scenes/menu.tscn").instantiate()
	add_child(_menu)
	_check(_menu != null and _menu._ready_button != null
		and _menu._status_label != null, "menu builds its lobby widgets")
	_check(_menu._main_host_btn != null and _menu._main_host_btn.text == "HOST" \
			and _menu._main_join_btn != null and _menu._main_join_btn.text == "JOIN" \
			and _menu._main_settings_btn != null \
			and _menu._main_settings_btn.text == "SETTINGS" \
			and _menu._main_quit_btn != null \
			and _menu._main_quit_btn.text == "QUIT",
		"main menu shows HOST / JOIN / SETTINGS / QUIT")
	_check(_menu._main_quit_btn.pressed.get_connections().size() > 0,
		"QUIT button is wired")
	_check(_menu._main_selected == "",
		"no main menu item is highlighted before a panel opens")
	_check(GameFlow.player_name == GameFlow.default_player_name()
			and GameFlow.player_name != "",
		"default player name comes from the computer username (%s)" %
			GameFlow.player_name)
	var unselected_style := _menu._main_join_btn.get_theme_stylebox("normal") as StyleBoxTexture
	_check(unselected_style != null and unselected_style.texture != null \
			and String(unselected_style.texture.resource_path).ends_with("_normal.png"),
		"unselected menu items use a paint splat texture")
	var hover_style := _menu._main_join_btn.get_theme_stylebox("hover") as StyleBoxTexture
	_check(hover_style != null and hover_style.texture != null \
			and hover_style.texture != unselected_style.texture \
			and String(hover_style.texture.resource_path).ends_with("_hover.png"),
		"menu items have a distinct splat hover highlight")
	# Highlighted splats are vivid paint: one saturated colour per button,
	# not a rainbow sweep, and each button has its own distinct hue.
	var normal_img: Image = unselected_style.texture.get_image()
	var hover_img: Image = hover_style.texture.get_image()
	var normal_sat := 0.0
	var hover_sat := 0.0
	var hover_hues := {}
	var samples := 0
	for yy in range(0, hover_img.get_height(), 6):
		for xx in range(0, hover_img.get_width(), 6):
			var cn := normal_img.get_pixel(xx, yy)
			if cn.a > 0.5:
				normal_sat += maxf(cn.r, maxf(cn.g, cn.b)) - minf(cn.r, minf(cn.g, cn.b))
			var ch := hover_img.get_pixel(xx, yy)
			if ch.a > 0.5:
				var hs := maxf(ch.r, maxf(ch.g, ch.b)) - minf(ch.r, minf(ch.g, ch.b))
				hover_sat += hs
				if hs > 0.25:
					hover_hues[int(floor(ch.h * 12.0))] = true
				samples += 1
	normal_sat /= maxf(1.0, float(samples))
	hover_sat /= maxf(1.0, float(samples))
	_check(hover_sat > normal_sat + 0.15 and hover_hues.size() <= 2,
		"highlighted splat is vivid single-colour paint (%d hues, sat %.2f vs %.2f)" % [
			hover_hues.size(), hover_sat, normal_sat])
	var button_hues := {}
	for i in 4:
		var tex := load("res://assets/ui/splat_btn_%d_selected.png" % i) as Texture2D
		var img := tex.get_image()
		var hue_bins := {}
		for yy in range(0, img.get_height(), 8):
			for xx in range(0, img.get_width(), 8):
				var c := img.get_pixel(xx, yy)
				if c.a > 0.5 and maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)) > 0.25:
					hue_bins[int(floor(c.h * 12.0))] = true
		var dominant := -1
		for b in hue_bins:
			dominant = int(b)
			break
		button_hues[dominant] = true
	_check(button_hues.size() == 4,
		"each highlighted button has its own distinct paint colour (%d hues)" 			% button_hues.size())
	_check(_menu._lan_list != null and _menu._lobby_map_option != null
			and _menu._lobby_timer_option != null
			and _menu._lobby_bots_option != null
			and _menu._lobby_voting_cb != null and _menu._vote_bar != null,
		"join popup builds LAN browser + lobby settings + voting controls")
	_check(_checkbox_icons_visible(_menu._lobby_voting_cb),
		"Allow player votes checkbox has visible unchecked/checked box icons")
	_check(_menu._lobby_reset_scores_btn != null
			and _menu._lobby_reset_scores_btn.text == "RESET SCORES"
			and not _menu._lobby_reset_scores_btn.visible,
		"lobby builds a host-only RESET SCORES control")
	var reset_confirm: ConfirmationDialog = _menu._ensure_reset_scores_confirm()
	_check(reset_confirm != null
			and reset_confirm.ok_button_text == "Reset Scores"
			and reset_confirm.cancel_button_text == "Cancel"
			and "zero" in reset_confirm.dialog_text.to_lower(),
		"RESET SCORES opens a confirmation prompt")
	# Host setup is a top-level panel with name, map, timer and bots.
	_menu._open_host_setup()
	_check(_menu._main_selected == "host" \
			and String((_menu._main_host_btn.get_theme_stylebox("normal") as StyleBoxTexture).texture.resource_path).ends_with("_selected.png") \
			and String((_menu._main_join_btn.get_theme_stylebox("normal") as StyleBoxTexture).texture.resource_path).ends_with("_normal.png"),
		"opening HOST highlights the HOST splat")
	_check(_menu._host_popup != null and _menu._host_popup.visible
			and _menu._host_player_name_edit != null
			and _menu._host_name_edit != null
			and _menu._host_map_option != null
			and _menu._host_bots_spin != null,
		"HOST opens the host setup panel (map/timer/bots)")
	_check(_menu._host_map_option.item_count == MapRegistry.choices().size() \
			and _menu._host_map_option.item_count >= 6,
		"host map selector lists Random + all ship maps (%d)" \
			% _menu._host_map_option.item_count)
	var has_random_choice := false
	for i in _menu._host_map_option.item_count:
		if _menu._host_map_option.get_item_text(i) == "Random":
			has_random_choice = true
	_check(has_random_choice and _menu._lobby_map_option.item_count \
			== MapRegistry.choices().size(),
		"host and lobby map selectors include the Random option")
	_check(_menu._host_map_option.get_item_text(
			_menu._host_map_option.selected) == "Random" \
			and int(_menu._host_bots_spin.value) == 0,
		"new host setup defaults to Random map and 0 bots")
	_check(_menu._host_voting_cb != null and _menu._host_voting_cb.button_pressed,
		"host setup exposes Allow voting (default ON)")
	_check(_checkbox_icons_visible(_menu._host_voting_cb),
		"host setup Allow voting checkbox has visible box icons")
	var args_on: PackedStringArray = _menu._build_server_args(8001, "tok", "Host",
		"discovery", 600, 2, true)
	var args_off: PackedStringArray = _menu._build_server_args(8001, "tok", "Host",
		"discovery", 600, 2, false)
	_check("--voting=1" in args_on and "--voting=0" in args_off,
		"host child process receives the voting setting")
	_check(int(_menu._host_bots_spin.min_value) == 0 \
			and int(_menu._host_bots_spin.max_value) == 23,
		"host bot selector supports bots-only games (0-23)")
	_menu._host_url_edit.text = "ws://127.0.0.1:7901"
	_menu._check_server()
	_check(_menu._url_edit.text == _menu._host_url_edit.text,
		"host address edits sync to the JOIN field")
	_menu._copy_invite()
	_menu._open_join()
	_check(_menu._main_selected == "join" \
			and String((_menu._main_join_btn.get_theme_stylebox("normal") as StyleBoxTexture).texture.resource_path).ends_with("_selected.png") \
			and String((_menu._main_host_btn.get_theme_stylebox("normal") as StyleBoxTexture).texture.resource_path).ends_with("_normal.png"),
		"opening JOIN moves the highlight to JOIN")
	# is_visible_in_tree(): a child's own .visible stays true while a
	# parent row hides it; effective visibility is what the check wants.
	_check(not _menu._ready_button.is_visible_in_tree()
			and not _menu._start_button.is_visible_in_tree()
			and not _menu._leave_btn.is_visible_in_tree()
			and _menu._join_btn.is_visible_in_tree(),
		"disconnected lobby hides ready/start/leave")
	_check(_menu._popup_blocker.visible,
		"open popup dims and blocks the background buttons")
	_menu._online_close_btn.pressed.emit()
	_check(not _menu._popup_blocker.visible and _menu._main_selected == "",
		"closing the popup releases the background and clears the highlight")
	# Settings panel builds from GameSettings with expected defaults.
	_menu._open_settings()
	_check(_menu._main_selected == "settings" \
			and String((_menu._main_settings_btn.get_theme_stylebox("normal") as StyleBoxTexture).texture.resource_path).ends_with("_selected.png") \
			and String((_menu._main_join_btn.get_theme_stylebox("normal") as StyleBoxTexture).texture.resource_path).ends_with("_normal.png"),
		"opening SETTINGS highlights the SETTINGS splat")
	_check(_menu._settings_popup != null and _menu._settings_popup.visible \
			and _menu._set_crosshair_opt != null \
			and _menu._set_view_opt != null \
			and _menu._set_scores_cb != null \
			and _menu._set_quality_opt != null \
			and _menu._set_master_slider != null,
		"SETTINGS opens the settings panel")
	_check(_menu._set_scores_cb.button_pressed,
		"settings show Scores / Info HUD ON by default")
	_check(_menu._set_quality_opt.item_count == GameSettings.QUALITY_NAMES.size() \
			and _menu._set_crosshair_opt.item_count == 4 \
			and _menu._set_view_opt.item_count == 2,
		"settings controls cover quality, crosshair and camera view")
	_menu._open_join()
	_menu._url_edit.text = "ws://127.0.0.1:7901"
	_menu._name_edit.text = "Alice"
	_menu._save_name("Alice")
	_check(_menu._load_name() == "Alice", "name persists across sessions")
	# user:// survives between runs: clean up so later runs (and native
	# sessions) don't inherit the test's name.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		"user://spectrum.cfg"))
	_menu._join()
	_check(Net.local_name == "Alice",
		"name edit before joining is what gets sent")

func _checkbox_icons_visible(box: CheckBox) -> bool:
	if box == null:
		return false
	for icon_name in ["unchecked", "checked", "unchecked_disabled", "checked_disabled"]:
		if not box.has_theme_icon_override(icon_name):
			return false
	var un: Texture2D = box.get_theme_icon("unchecked")
	if un == null:
		return false
	var img := un.get_image()
	var opaque := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.1:
				opaque += 1
	return opaque >= 20

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	if _frame == 60:
		_check("connection failed" in _menu._status_label.text,
			"dead-port JOIN reports the failure (%s)" % _menu._status_label.text)
	if _frame >= FINISH_FRAME:
		_finish()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  ok  %s" % message)
	else:
		_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("MENU: PASS (%d checks)" % _passed)
	else:
		printerr("MENU: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
