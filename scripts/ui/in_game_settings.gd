class_name InGameSettings
extends CanvasLayer
## In-game ESC settings overlay (v0.28.0). Shows only settings that can be
## safely changed while a match is running; the match itself keeps running
## (no pause). Local player input and HUD shortcuts are locked through
## GameFlow.settings_open while the overlay is open.

signal closed
signal leave_requested

const DIM := Color(0.5, 0.52, 0.58)

var _open := false
var _syncing := false
var _root: Control
var _panel: PanelContainer

var _resolution_opt: OptionButton
var _window_opt: OptionButton
var _fullscreen_cb: CheckBox
var _vsync_cb: CheckBox
var _master_slider: HSlider
var _master_label: Label
var _music_slider: HSlider
var _music_label: Label
var _sfx_slider: HSlider
var _sfx_label: Label
var _crosshair_opt: OptionButton
var _scores_cb: CheckBox
var _view_opt: OptionButton
var _leave_btn: Button
var _close_btn: Button

func _ready() -> void:
	layer = 20
	visible = false
	_build()
	if not GameSettings.changed.is_connected(_on_settings_changed):
		GameSettings.changed.connect(_on_settings_changed)

func _exit_tree() -> void:
	if _open:
		GameFlow.settings_open = false

func is_open() -> bool:
	return _open

func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	GameFlow.settings_open = true
	refresh()

func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	GameFlow.settings_open = false
	closed.emit()

func _build() -> void:
	_root = Control.new()
	_root.name = "SettingsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.58)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)

	_panel = PanelContainer.new()
	_panel.name = "SettingsPanel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemeKit.PANEL
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(ThemeKit.ACCENT.r, ThemeKit.ACCENT.g,
		ThemeKit.ACCENT.b, 0.45)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.custom_minimum_size = Vector2(520, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(box)

	var title := Label.new()
	title.text = "SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", ThemeKit.ACCENT)
	box.add_child(title)
	var sub := Label.new()
	sub.text = "MATCH CONTINUES — LIVE SETTINGS ONLY"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", DIM)
	box.add_child(sub)

	_header(box, "DISPLAY")
	_resolution_opt = _option_row(box, "RESOLUTION",
		GameSettings.RESOLUTION_NAMES)
	_resolution_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing:
			GameSettings.set_resolution_mode(idx))
	_window_opt = _option_row(box, "WINDOW MODE",
		GameSettings.WINDOW_MODE_NAMES)
	_window_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing:
			GameSettings.set_window_mode(idx))
	_fullscreen_cb = _checkbox_row(box, "FULLSCREEN", "Fullscreen",
		func(on: bool) -> void:
			if not _syncing:
				GameSettings.set_fullscreen(on))
	_vsync_cb = _checkbox_row(box, "FRAME PACING", "V-Sync",
		func(on: bool) -> void:
			if not _syncing:
				GameSettings.set_vsync(on))

	_header(box, "AUDIO")
	var mr := _slider_row(box, "MASTER VOLUME",
		func(v: float) -> void:
			if not _syncing:
				GameSettings.set_master_volume(v / 100.0))
	_master_slider = mr[0]
	_master_label = mr[1]
	var musr := _slider_row(box, "MUSIC / AMBIENT",
		func(v: float) -> void:
			if not _syncing:
				GameSettings.set_music_volume(v / 100.0))
	_music_slider = musr[0]
	_music_label = musr[1]
	var sfr := _slider_row(box, "SFX / UI",
		func(v: float) -> void:
			if not _syncing:
				GameSettings.set_sfx_volume(v / 100.0))
	_sfx_slider = sfr[0]
	_sfx_label = sfr[1]

	_header(box, "GAMEPLAY & INTERFACE")
	_crosshair_opt = _option_row(box, "CROSSHAIR",
		GameSettings.CROSSHAIR_NAMES)
	_crosshair_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing:
			GameSettings.set_crosshair_index(idx))
	_scores_cb = _checkbox_row(box, "SCOREBOARD", "Show scores / info HUD",
		func(on: bool) -> void:
			if not _syncing:
				GameSettings.set_scores_visible(on))
	_view_opt = _option_row(box, "CAMERA VIEW",
		["First Person", "Third Person"])
	_view_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing:
			GameSettings.set_third_person(idx == 1))

	var hint := Label.new()
	hint.text = "ESC or CLOSE returns to the match"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", DIM)
	box.add_child(hint)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	_leave_btn = Button.new()
	_leave_btn.text = "LEAVE GAME"
	_leave_btn.custom_minimum_size = Vector2(150, 40)
	_leave_btn.pressed.connect(func() -> void:
		leave_requested.emit())
	buttons.add_child(_leave_btn)
	_close_btn = Button.new()
	_close_btn.text = "CLOSE"
	_close_btn.custom_minimum_size = Vector2(130, 40)
	_close_btn.pressed.connect(close)
	buttons.add_child(_close_btn)

func _header(box: VBoxContainer, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", ThemeKit.ACCENT)
	box.add_child(lbl)

func _row_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(185, 0)
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", DIM)
	return lbl

func _option_row(box: VBoxContainer, label_text: String,
		options: Array) -> OptionButton:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	row.add_child(_row_label(label_text))
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(220, 36)
	for o in options:
		opt.add_item(String(o))
	row.add_child(opt)
	return opt

func _slider_row(box: VBoxContainer, label_text: String,
		on_change: Callable) -> Array:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	row.add_child(_row_label(label_text))
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.custom_minimum_size = Vector2(240, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var val := Label.new()
	val.custom_minimum_size = Vector2(52, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_size_override("font_size", 14)
	row.add_child(val)
	slider.value_changed.connect(func(v: float) -> void:
		val.text = "%d%%" % int(round(v))
		on_change.call(v))
	return [slider, val]

func _checkbox_row(box: VBoxContainer, label_text: String, text: String,
		on_toggle: Callable) -> CheckBox:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	row.add_child(_row_label(label_text))
	var cb := CheckBox.new()
	cb.text = text
	cb.add_theme_font_size_override("font_size", 14)
	ThemeKit.style_checkbox(cb)
	cb.toggled.connect(on_toggle)
	row.add_child(cb)
	return cb

func _on_settings_changed(_key: String) -> void:
	if _open:
		refresh()

func refresh() -> void:
	if _resolution_opt == null:
		return
	_syncing = true
	_resolution_opt.select(GameSettings.resolution_mode)
	_window_opt.select(GameSettings.window_mode)
	_fullscreen_cb.button_pressed = GameSettings.is_fullscreen()
	_vsync_cb.button_pressed = GameSettings.vsync
	_master_slider.value = GameSettings.master_volume * 100.0
	_master_label.text = "%d%%" % int(round(GameSettings.master_volume * 100.0))
	_music_slider.value = GameSettings.music_volume * 100.0
	_music_label.text = "%d%%" % int(round(GameSettings.music_volume * 100.0))
	_sfx_slider.value = GameSettings.sfx_volume * 100.0
	_sfx_label.text = "%d%%" % int(round(GameSettings.sfx_volume * 100.0))
	_crosshair_opt.select(GameSettings.crosshair_index)
	_scores_cb.button_pressed = GameSettings.scores_visible
	_view_opt.select(1 if GameSettings.third_person else 0)
	_syncing = false
