extends Control
## Main menu: HOST / JOIN / SETTINGS buttons and their panels — host setup
## (local headless server), join/LAN browser + lobby, and settings.
## Menus keep the cursor free (ADR-0012).

const MIN_BOTS := 1
const MAX_BOTS := 23
const Maps := preload("res://scripts/world/map_registry.gd")
const BuildInfo := preload("res://scripts/build_info.gd")

## Player-name persistence: localStorage on web (via the JS bridge
## singleton, looked up by name so native builds parse fine), with a
## user:// ConfigFile fallback on every platform.
const NAME_KEY := "spectrum_player_name"
const HEAD_KEY := "spectrum_player_head"
const BODY_KEY := "spectrum_player_body"
const PREFS_PATH := "user://spectrum.cfg"
const BotStylePreviewScript := preload("res://scripts/ui/bot_style_preview.gd")
const DEFAULT_PORT := 8001
const DISCOVERY_PORT := 8002
const TIMER_CHOICES := [120, 300, 600, 900, 0]
const TIMER_LABELS := ["2 min", "5 min", "10 min", "15 min", "Unlimited"]
const LanDiscoveryClass := preload("res://scripts/net/lan_discovery.gd")

func _load_profile_value(storage_key: String, config_key: String) -> String:
	var jsb := Engine.get_singleton("JavaScriptBridge")
	if jsb != null:
		var v: Variant = jsb.call("eval",
			"localStorage.getItem('" + storage_key + "')")
		if v != null and String(v) != "":
			return String(v)
	var cf := ConfigFile.new()
	if cf.load(PREFS_PATH) == OK:
		return String(cf.get_value("player", config_key, ""))
	return ""

func _save_profile_value(storage_key: String, config_key: String,
		value: String) -> void:
	var jsb := Engine.get_singleton("JavaScriptBridge")
	if jsb != null:
		jsb.call("eval", "localStorage.setItem('" + storage_key + "', "
			+ JSON.stringify(value) + ")")
	var cf := ConfigFile.new()
	cf.load(PREFS_PATH)
	cf.set_value("player", config_key, value)
	cf.save(PREFS_PATH)

func _load_name() -> String:
	return _load_profile_value(NAME_KEY, "name")

func _save_name(name: String) -> void:
	_save_profile_value(NAME_KEY, "name", name)

func _load_head_style() -> String:
	return BotCustomization.normalize_head(
		_load_profile_value(HEAD_KEY, "head"))

func _save_head_style(value: String) -> void:
	_save_profile_value(HEAD_KEY, "head",
		BotCustomization.normalize_head(value))

func _load_body_style() -> String:
	return BotCustomization.normalize_body(
		_load_profile_value(BODY_KEY, "body"))

func _save_body_style(value: String) -> void:
	_save_profile_value(BODY_KEY, "body",
		BotCustomization.normalize_body(value))

const ACCENT := ThemeKit.ACCENT   # palette "zenith" — one system, one accent
const DIM := Color(0.5, 0.52, 0.58)

var _version_label: Label
var _name_edit: LineEdit
var _url_edit: LineEdit
var _status_label: Label
var _ready_button: Button
var _start_button: Button
var _online_popup: PanelContainer
var _settings_popup: PanelContainer
var _main_host_btn: Button
var _main_join_btn: Button
var _main_settings_btn: Button
var _main_quit_btn: Button
var _online_title_label: Label
var _main_selected := ""
var _splat_style_cache := {}
var _syncing_settings := false
var _set_window_opt: OptionButton
var _set_resolution_opt: OptionButton
var _set_fullscreen_cb: CheckBox
var _set_vsync_cb: CheckBox
var _set_quality_opt: OptionButton
var _set_render_slider: HSlider
var _set_render_label: Label
var _set_msaa_opt: OptionButton
var _set_shadows_cb: CheckBox
var _set_ssao_cb: CheckBox
var _set_fog_cb: CheckBox
var _set_glow_cb: CheckBox
var _set_master_slider: HSlider
var _set_master_label: Label
var _set_music_slider: HSlider
var _set_music_label: Label
var _set_sfx_slider: HSlider
var _set_sfx_label: Label
var _set_crosshair_opt: OptionButton
var _set_scores_cb: CheckBox
var _set_view_opt: OptionButton
var _countdown_locked := false
var _icon_cache := {}
var _lan_discovery: Node
var _lan_title: Label
var _lan_scroll: ScrollContainer
var _lan_list: VBoxContainer
var _lan_servers: Array = []
var _favourites: Array = []
var _recent: Array = []
var _lan_scan_timer := 0.0
var _lobby_settings_box: VBoxContainer
var _lobby_settings_label: Label
var _lobby_map_option: OptionButton
var _lobby_timer_option: OptionButton
var _lobby_bots_option: OptionButton
var _lobby_voting_cb: CheckBox
var _lobby_reset_scores_btn: Button
var _reset_scores_confirm: ConfirmationDialog
var _syncing_lobby_settings := false
var _host_name_edit: LineEdit
var _host_player_name_edit: LineEdit
var _host_map_option: OptionButton
var _host_timer_option: OptionButton
var _host_bots_spin: SpinBox
var _host_voting_cb: CheckBox
var _host_style_btn: Button
var _vote_bar: PanelContainer
var _vote_label: Label
var _pending_vote: Dictionary = {}
var _vote_result_data: Dictionary = {}
var _vote_result_timer := 0.0
var _vote_flash_kind := ""
var _vote_flash_timer := 0.0
var _host_start_btn: Button
var _host_stop_btn: Button
var _host_connect_pending := false
var _host_connect_url := ""
var _host_connect_retry_ms := 0
var _host_connect_deadline_ms := 0
var _host_leave_confirm: ConfirmationDialog

## Online popup parts, shown/hidden by connection state.
var _name_row: HBoxContainer
var _server_row: HBoxContainer
var _join_row: HBoxContainer
var _join_btn: Button
var _online_close_btn: Button
var _join_style_btn: Button
var _lobby_style_btn: Button
var _roster_scroll: ScrollContainer
var _roster_list: VBoxContainer
var _ready_count: Label
var _actions_row: HBoxContainer
var _leave_btn: Button
var _primary_sb: StyleBoxFlat

## Bot Style popup + draggable 3D preview.
var _style_popup: PanelContainer
var _style_preview: BotStylePreview
var _style_head_label: Label
var _style_body_label: Label
var _style_color_slider: HSlider
var _style_color_label: Label
var _style_palette: GameConfig
var _style_color_index := 0
var _style_preview_seed := 0
var _style_head_prev: Button
var _style_head_next: Button
var _style_body_prev: Button
var _style_body_next: Button
var _style_backdrop: ColorRect
## Full-screen opaque blocker shown while any popup is open, so the
## menu and any other modal behind it are neither visible nor clickable.
var _popup_blocker: ColorRect
var _menu_background_material: ShaderMaterial

func _ready() -> void:
	# Menus release the cursor so buttons are clickable.
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_load_server_lists()
	_build_ui()
	GameFlow.head_style = _load_head_style()
	GameFlow.body_style = _load_body_style()
	Net.local_head_style = GameFlow.head_style
	Net.local_body_style = GameFlow.body_style
	_lan_discovery = LanDiscoveryClass.new()
	add_child(_lan_discovery)
	_lan_discovery.servers_updated.connect(_on_lan_servers_updated)
	_lan_discovery.start(DISCOVERY_PORT)
	Net.connected.connect(_on_net_connected)
	Net.disconnected.connect(_on_net_disconnected)
	Net.connection_failed.connect(_on_net_failed)
	Net.message.connect(_on_net_message)
	if not GameSettings.changed.is_connected(_on_settings_changed):
		GameSettings.changed.connect(_on_settings_changed)
	# Returning from a match (READY on the results screen) lands here
	# mid-connection: open straight into the lobby, not the bare menu
	# (author: "pressing Ready actually returns to the main menu").
	if Net.is_open():
		_open_join()

func _make_background_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	vec2 uv = UV;
	float aspect = 1.777;
	vec2 p = vec2(uv.x * aspect, uv.y);
	float t = TIME * 0.11;
	// Slow flowing paint ribbons: layered waves drifting in different directions.
	vec2 q = p * 1.35;
	float n = sin(q.x * 2.1 + sin(q.y * 1.7 + t) * 0.9 + t * 1.3)
		+ 0.62 * sin(q.y * 3.2 - q.x * 1.2 - t * 0.9)
		+ 0.35 * sin((q.x + q.y) * 4.3 + t * 1.7);
	float band = 0.5 + 0.5 * sin(n * 1.7 + t * 0.8);
	vec3 rainbow = 0.5 + 0.5 * cos(6.28318 * (band + t * 0.08
		+ vec3(0.0, 0.33, 0.67)));
	float blob = smoothstep(0.12, 0.82, 0.5 + 0.5 * sin(q.x * 1.8
		- q.y * 2.1 + t * 0.6));
	float radial = length((uv - 0.5) * vec2(1.22, 1.0));
	float mask = (1.0 - smoothstep(0.18, 0.95, radial)) * 0.70 + 0.18;
	vec3 base = vec3(0.024, 0.027, 0.052);
	vec3 col = base + rainbow * (0.09 + 0.19 * blob) * mask;
	// Fine drifting paint specks.
	vec2 cell = floor(uv * vec2(90.0, 52.0));
	float speck = hash(cell);
	if (speck > 0.992) {
		col += rainbow * 0.35 * (0.5 + 0.5 * sin(t * 2.0 + speck * 40.0));
	}
	// Vignette keeps the logo and menus readable.
	float vign = smoothstep(0.98, 0.24, radial);
	col *= 0.50 + 0.50 * vign;
	col += (hash(uv * vec2(1280.0, 720.0) + floor(TIME * 6.0)) - 0.5) * 0.012;
	COLOR = vec4(col, 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.name = "AnimatedBackground"
	bg.color = ThemeKit.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_background_material = _make_background_shader()
	bg.material = _menu_background_material
	add_child(bg)

	# Fullscreen transparent logo over the animated colour-shift backdrop.
	# The art is 16:9, same as the viewport, so a uniform scale covers it
	# exactly. The buttons overlay it, slanted to echo the tagline banner.
	var logo_box := Control.new()
	logo_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	logo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(logo_box)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/spectrum_title_transparent.png")
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# TextureRect's minimum size is its native texture size and cannot be
	# shrunk (custom_minimum_size is ignored for it), so scale the node
	# instead: 1280/1344 == 720/756, a uniform fit of the art to screen.
	logo.position = Vector2.ZERO
	logo.scale = Vector2(1280.0 / 1344.0, 720.0 / 756.0)
	logo_box.add_child(logo)

	# Button row overlaid on the logo, slanted to echo the tagline banner.
	# Each button is a painted splat with drips and splatter droplets.
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	row.rotation = deg_to_rad(-8)
	var total_w := 210.0 + 14.0 + 190.0 + 14.0 + 230.0 + 14.0 + 140.0
	row.pivot_offset = Vector2(total_w / 2.0, 39)
	row.position = Vector2((1280 - total_w) / 2.0, 530)
	logo_box.add_child(row)

	_main_host_btn = Button.new()
	_main_host_btn.text = "HOST"
	_main_host_btn.custom_minimum_size = Vector2(210, 78)
	_main_host_btn.add_theme_font_size_override("font_size", 24)
	_main_host_btn.pressed.connect(_open_host_setup)
	row.add_child(_main_host_btn)

	_main_join_btn = Button.new()
	_main_join_btn.text = "JOIN"
	_main_join_btn.custom_minimum_size = Vector2(190, 78)
	_main_join_btn.add_theme_font_size_override("font_size", 24)
	_main_join_btn.pressed.connect(_open_join)
	row.add_child(_main_join_btn)

	_main_settings_btn = Button.new()
	_main_settings_btn.text = "SETTINGS"
	_main_settings_btn.custom_minimum_size = Vector2(230, 78)
	_main_settings_btn.add_theme_font_size_override("font_size", 24)
	_main_settings_btn.pressed.connect(_open_settings)
	row.add_child(_main_settings_btn)

	_main_quit_btn = Button.new()
	_main_quit_btn.text = "QUIT"
	_main_quit_btn.custom_minimum_size = Vector2(140, 78)
	_main_quit_btn.add_theme_font_size_override("font_size", 24)
	_main_quit_btn.pressed.connect(func() -> void: get_tree().quit())
	row.add_child(_main_quit_btn)

	# Version label (ADR-0012).
	_version_label = Label.new()
	var version := str(ProjectSettings.get_setting("application/config/version", "dev"))
	_version_label.text = "Spectrum v%s (dev build %s%s)" % [version,
		BuildInfo.COMMIT, "-dirty" if BuildInfo.DIRTY else ""]
	_version_label.add_theme_font_size_override("font_size", 13)
	_version_label.add_theme_color_override("font_color", DIM)
	# Wide enough for "Spectrum v0.0.0 (dev build 0000000)" at font 13:
	# the old 224 px box clipped the commit stamp (author report).
	_version_label.position = Vector2(1280 - 420, 700)
	_version_label.size = Vector2(404, 20)
	_version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_version_label)

	# Blocker sits under the popups (added before them) and over the
	# background buttons: clicks land on it, not on HOST / JOIN / SETTINGS.
	# It is fully opaque so background UI never shows through a modal.
	_popup_blocker = _make_modal_backdrop()
	add_child(_popup_blocker)

	_online_popup = _build_online_popup()
	_build_vote_bar()
	_refresh_main_buttons()

# ---------------------------------------------------------------- popups ----

func _make_modal_backdrop() -> ColorRect:
	var backdrop := ColorRect.new()
	backdrop.color = Color.WHITE
	if _menu_background_material == null:
		_menu_background_material = _make_background_shader()
	backdrop.material = _menu_background_material
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false
	return backdrop

func _make_popup(title_text: String) -> PanelContainer:
	var popup := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemeKit.PANEL_SOLID
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(18)
	popup.add_theme_stylebox_override("panel", sb)
	popup.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	popup.grow_horizontal = Control.GROW_DIRECTION_BOTH
	popup.grow_vertical = Control.GROW_DIRECTION_BOTH
	popup.visible = false
	add_child(popup)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	popup.add_child(vbox)

	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", ACCENT)
	vbox.add_child(title)
	return popup

func _popup_box(popup: PanelContainer) -> VBoxContainer:
	return popup.get_child(0) as VBoxContainer

func _style_arrow_button(text: String, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(48, 40)
	btn.add_theme_font_size_override("font_size", 20)
	btn.pressed.connect(on_press)
	return btn

func _build_style_popup() -> PanelContainer:
	# Style can open over HOST/JOIN/lobby, so it gets its own opaque layer
	# above the other modals instead of showing multiple stacked panels.
	_style_backdrop = _make_modal_backdrop()
	add_child(_style_backdrop)
	var popup := _make_popup("BOT STYLE")
	var box := _popup_box(popup)
	_style_palette = GameConfig.new()

	_style_preview = BotStylePreviewScript.new()
	_style_preview.name = "StylePreview"
	_style_preview.custom_minimum_size = Vector2(420, 300)
	box.add_child(_style_preview)

	var hint := Label.new()
	hint.text = "Drag the preview to rotate"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", DIM)
	box.add_child(hint)

	var head_row := HBoxContainer.new()
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	head_row.add_theme_constant_override("separation", 12)
	box.add_child(head_row)
	_style_head_prev = _style_arrow_button("<",
		func() -> void: _cycle_style_head(-1))
	head_row.add_child(_style_head_prev)
	_style_head_label = Label.new()
	_style_head_label.custom_minimum_size = Vector2(240, 36)
	_style_head_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_head_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_head_label.add_theme_font_size_override("font_size", 18)
	head_row.add_child(_style_head_label)
	_style_head_next = _style_arrow_button(">",
		func() -> void: _cycle_style_head(1))
	head_row.add_child(_style_head_next)

	var body_row := HBoxContainer.new()
	body_row.alignment = BoxContainer.ALIGNMENT_CENTER
	body_row.add_theme_constant_override("separation", 12)
	box.add_child(body_row)
	_style_body_prev = _style_arrow_button("<",
		func() -> void: _cycle_style_body(-1))
	body_row.add_child(_style_body_prev)
	_style_body_label = Label.new()
	_style_body_label.custom_minimum_size = Vector2(240, 36)
	_style_body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_body_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_body_label.add_theme_font_size_override("font_size", 18)
	body_row.add_child(_style_body_label)
	_style_body_next = _style_arrow_button(">",
		func() -> void: _cycle_style_body(1))
	body_row.add_child(_style_body_next)

	var color_row := HBoxContainer.new()
	color_row.alignment = BoxContainer.ALIGNMENT_CENTER
	color_row.add_theme_constant_override("separation", 10)
	box.add_child(color_row)
	var color_tip := Label.new()
	color_tip.text = "COLOUR PREVIEW"
	color_tip.add_theme_color_override("font_color", DIM)
	color_row.add_child(color_tip)
	_style_color_slider = HSlider.new()
	_style_color_slider.min_value = 0
	_style_color_slider.max_value = _style_palette.palette_size - 1
	_style_color_slider.step = 1
	_style_color_slider.custom_minimum_size = Vector2(220, 28)
	_style_color_slider.value_changed.connect(_on_style_color_changed)
	color_row.add_child(_style_color_slider)
	_style_color_label = Label.new()
	_style_color_label.custom_minimum_size = Vector2(92, 0)
	_style_color_label.add_theme_color_override("font_color", ACCENT)
	color_row.add_child(_style_color_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var reset := Button.new()
	reset.text = "RESET VIEW"
	reset.custom_minimum_size = Vector2(140, 40)
	reset.pressed.connect(func() -> void: _style_preview.reset_view())
	buttons.add_child(reset)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(120, 40)
	close.pressed.connect(_close_style_popup)
	buttons.add_child(close)
	return popup

func _assigned_preview_color_index() -> int:
	var size := _style_palette.palette_size if _style_palette != null \
		else GameConfig.new().palette_size
	if Net.is_open():
		for row in Net.roster:
			if int(row.get("ws", -2)) == Net.my_ws_id:
				return clampi(int(row.get("color", 0)), 0, size - 1)
	return 0

func _refresh_style_popup() -> void:
	if _style_popup == null or _style_preview == null:
		return
	_style_head_label.text = "HEAD — %s" % BotCustomization.head_name(
		GameFlow.head_style).to_upper()
	_style_body_label.text = "BODY — %s" % BotCustomization.body_name(
		GameFlow.body_style).to_upper()
	var col := _style_palette.palette_color(_style_color_index)
	_style_color_label.text = _style_palette.palette_color_name(
		_style_color_index)
	_style_preview.set_style(GameFlow.head_style, GameFlow.body_style, col,
		_style_preview_seed)

func _open_style_popup() -> void:
	if _style_popup == null:
		_style_popup = _build_style_popup()
	_style_color_index = _assigned_preview_color_index()
	_style_preview_seed = randi()
	_style_color_slider.set_value_no_signal(_style_color_index)
	_refresh_style_popup()
	_style_backdrop.visible = true
	_style_backdrop.move_to_front()
	_style_popup.visible = true
	_style_popup.move_to_front()
	_update_blocker()

func _close_style_popup() -> void:
	if _style_backdrop != null:
		_style_backdrop.visible = false
	if _style_popup != null:
		_style_popup.visible = false
	_update_blocker()

func _on_style_color_changed(value: float) -> void:
	_style_color_index = clampi(int(round(value)), 0,
		_style_palette.palette_size - 1)
	_refresh_style_popup()

func _cycle_style_head(delta: int) -> void:
	GameFlow.head_style = BotCustomization.cycle_head(GameFlow.head_style, delta)
	if GameFlow.head_style == BotCustomization.RANDOM_ID:
		_style_preview_seed = randi()
	_save_head_style(GameFlow.head_style)
	Net.local_head_style = GameFlow.head_style
	if Net.is_open():
		Net.send_style(GameFlow.head_style, GameFlow.body_style)
	_refresh_style_popup()

func _cycle_style_body(delta: int) -> void:
	GameFlow.body_style = BotCustomization.cycle_body(GameFlow.body_style, delta)
	if GameFlow.body_style == BotCustomization.RANDOM_ID:
		_style_preview_seed = randi()
	_save_body_style(GameFlow.body_style)
	Net.local_body_style = GameFlow.body_style
	if Net.is_open():
		Net.send_style(GameFlow.head_style, GameFlow.body_style)
	_refresh_style_popup()

## The blocker tracks popup visibility: while any popup is open the
## background (SOLO / PLAY ONLINE) is dimmed and unclickable.
func _update_blocker() -> void:
	_popup_blocker.visible = _online_popup.visible \
		or (_host_popup != null and _host_popup.visible) \
		or (_settings_popup != null and _settings_popup.visible) \
		or (_style_popup != null and _style_popup.visible)
	_refresh_main_buttons()

## The main row highlights whichever item is currently open/selected (HOST,
## JOIN or SETTINGS) — not a permanently accent HOST button. Unselected
## buttons use a dark slab with a distinct hover/pressed highlight.
# ----------------------------------------------------------------- voting ---

func _build_vote_bar() -> void:
	_vote_bar = PanelContainer.new()
	_vote_bar.name = "VoteBar"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.075, 0.12, 0.94)
	sb.set_corner_radius_all(8)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = ACCENT
	sb.set_content_margin_all(10)
	_vote_bar.add_theme_stylebox_override("panel", sb)
	_vote_bar.anchor_left = 0.5
	_vote_bar.anchor_right = 0.5
	_vote_bar.anchor_top = 1.0
	_vote_bar.anchor_bottom = 1.0
	_vote_bar.offset_left = -470.0
	_vote_bar.offset_right = 470.0
	_vote_bar.offset_top = -72.0
	_vote_bar.offset_bottom = -18.0
	_vote_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_vote_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_vote_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vote_bar)
	_vote_label = Label.new()
	_vote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vote_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_vote_label.add_theme_font_size_override("font_size", 16)
	_vote_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	_vote_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vote_bar.add_child(_vote_label)
	_vote_bar.visible = false

func _vote_map_name(map_id: String) -> String:
	return Maps.display_name(map_id)

func _vote_round_label(seconds: int) -> String:
	for i in TIMER_CHOICES.size():
		if int(TIMER_CHOICES[i]) == seconds:
			return String(TIMER_LABELS[i])
	if seconds == 0:
		return "Unlimited"
	if seconds % 60 == 0:
		return "%d min" % int(seconds / 60)
	return "%d sec" % seconds

func _vote_action_text(v: Dictionary) -> String:
	var kind := String(v.get("kind", ""))
	match kind:
		"map":
			return "change map to %s" % _vote_map_name(String(v.get("map_id", "")))
		"round":
			return "change round timer to %s" % _vote_round_label(int(v.get("value", 0)))
		"bots":
			var n := int(v.get("value", 0))
			return "change bots to %d bot%s" % [n, "" if n == 1 else "s"]
	return "change lobby setting"

func _capitalize_first(text: String) -> String:
	if text.is_empty():
		return text
	return text.substr(0, 1).to_upper() + text.substr(1)

func _start_pending_vote(kind: String, map_id: String, value: int) -> void:
	if not Net.is_open() or Net.is_host or Net.is_spectator:
		return
	if not bool(Net.lobby_state.get("voting_enabled", true)):
		return
	if _countdown_locked or bool(Net.vote_state.get("active", false)):
		return
	_pending_vote = {"kind": kind, "map_id": map_id, "value": value}
	_vote_result_data = {}
	_vote_result_timer = 0.0
	_update_vote_bar()

func _on_lobby_map_selected(index: int) -> void:
	if _syncing_lobby_settings:
		return
	if Net.is_host:
		_lobby_settings_changed()
		return
	var defs: Array = Maps.choices()
	if index >= 0 and index < defs.size():
		var map_id := String(defs[index].get("id", ""))
		if map_id != String(Net.lobby_state.get("map_id", "")):
			_start_pending_vote("map", map_id, 0)
	_sync_lobby_settings()

func _on_lobby_timer_selected(index: int) -> void:
	if _syncing_lobby_settings:
		return
	if Net.is_host:
		_lobby_settings_changed()
		return
	if index >= 0 and index < TIMER_CHOICES.size():
		var round_s := int(TIMER_CHOICES[index])
		if round_s != int(Net.lobby_state.get("round_seconds", 600)):
			_start_pending_vote("round", "", round_s)
	_sync_lobby_settings()

func _on_lobby_bots_selected(index: int) -> void:
	if _syncing_lobby_settings:
		return
	if Net.is_host:
		_lobby_settings_changed()
		return
	if index >= 0:
		if index != int(Net.lobby_state.get("bot_count", 0)):
			_start_pending_vote("bots", "", index)
	_sync_lobby_settings()

func _lobby_voting_changed() -> void:
	if _syncing_lobby_settings or not Net.is_host:
		return
	_lobby_settings_changed()

func _handle_vote_key(key: int) -> bool:
	if not Net.is_open() or _online_popup == null or not _online_popup.visible:
		return false
	if key != KEY_Y and key != KEY_N:
		return false
	var yes := key == KEY_Y
	if not _pending_vote.is_empty():
		if yes:
			var pending := _pending_vote
			_pending_vote = {}
			Net.send_vote_start(String(pending.get("kind", "")),
				String(pending.get("map_id", "")),
				int(pending.get("value", 0)))
		else:
			_pending_vote = {}
		_update_vote_bar()
		return true
	if bool(Net.vote_state.get("active", false)):
		Net.send_vote_cast(int(Net.vote_state.get("vote_id", 0)), yes)
		return true
	return false

func _on_vote_state(msg: Dictionary) -> void:
	if bool(msg.get("active", false)):
		_pending_vote.clear()
		_vote_result_data = {}
		_vote_result_timer = 0.0
		return
	var result := String(msg.get("result", ""))
	if result != "":
		_vote_result_data = msg.duplicate(true)
		_vote_result_timer = 2.8
		if result == "passed":
			_vote_flash_kind = String(msg.get("kind", ""))
			_vote_flash_timer = 1.0
			_apply_vote_flash()
	else:
		_vote_result_data = {}
		_vote_result_timer = 0.0

func _update_vote_bar() -> void:
	if _vote_bar == null:
		return
	var show := Net.is_open() and _online_popup != null and _online_popup.visible
	if not show:
		_vote_bar.visible = false
		return
	var vs: Dictionary = Net.vote_state
	var voting_on := bool(Net.lobby_state.get("voting_enabled", true))
	if bool(vs.get("active", false)):
		if not _pending_vote.is_empty():
			_pending_vote.clear()
		var eligible := int(vs.get("eligible", 0))
		var needed := int(ceil(float(eligible) * 0.5))
		_vote_label.text = "Vote to %s   ·   Y YES %d  /  N NO %d   ·   %ds   ·   %d/%d YES needed" % [
			_vote_action_text(vs), int(vs.get("yes", 0)),
			int(vs.get("no", 0)), int(vs.get("remaining", 0)),
			needed, eligible]
		_vote_bar.visible = true
		return
	if not _pending_vote.is_empty():
		if not voting_on or _countdown_locked or Net.is_host or Net.is_spectator:
			_pending_vote.clear()
		else:
			_vote_label.text = "Vote to %s?   Y = start vote (YES)   N = cancel" % _vote_action_text(_pending_vote)
			_vote_bar.visible = true
			return
	if _vote_result_timer > 0.0 and not _vote_result_data.is_empty():
		var result := String(_vote_result_data.get("result", ""))
		var action := _vote_action_text(_vote_result_data)
		match result:
			"passed":
				_vote_label.text = "VOTE PASSED — %s" % _capitalize_first(action)
			"failed":
				_vote_label.text = "VOTE FAILED — %s (%d YES / %d NO, %d players)" % [
					_capitalize_first(action), int(_vote_result_data.get("yes", 0)),
					int(_vote_result_data.get("no", 0)),
					int(_vote_result_data.get("eligible", 0))]
			_:
				_vote_label.text = "VOTE CANCELLED — %s" % _capitalize_first(action)
		_vote_bar.visible = true
		return
	_vote_bar.visible = false

func _apply_vote_flash() -> void:
	var controls := {"map": _lobby_map_option, "round": _lobby_timer_option,
		"bots": _lobby_bots_option}
	for key in controls:
		var ctrl = controls[key]
		if ctrl != null:
			ctrl.modulate = Color.WHITE
	if _vote_flash_timer > 0.0 and _vote_flash_kind != "":
		var target = controls.get(_vote_flash_kind)
		if target != null:
			var strength := clampf(_vote_flash_timer / 0.9, 0.0, 1.0)
			target.modulate = Color.WHITE.lerp(Color(0.35, 1.0, 0.5), strength)

func _clear_vote_ui_state() -> void:
	_pending_vote.clear()
	_vote_result_data = {}
	_vote_result_timer = 0.0
	_vote_flash_kind = ""
	_vote_flash_timer = 0.0
	_apply_vote_flash()

func _refresh_main_buttons() -> void:
	if _main_host_btn == null:
		return
	var selected := ""
	if _settings_popup != null and _settings_popup.visible:
		selected = "settings"
	elif _host_popup != null and _host_popup.visible:
		selected = "host"
	elif _online_popup != null and _online_popup.visible:
		selected = "join"
	_main_selected = selected
	_style_main_button(_main_host_btn, selected == "host", 0)
	_style_main_button(_main_join_btn, selected == "join", 1)
	_style_main_button(_main_settings_btn, selected == "settings", 2)
	_style_main_button(_main_quit_btn, false, 3)

func _splat_style(btn_id: int, state: String) -> StyleBoxTexture:
	var key := "%d_%s" % [btn_id, state]
	if _splat_style_cache.has(key):
		return _splat_style_cache[key]
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/ui/splat_btn_%d_%s.png" % [btn_id, state])
	# Stretch the whole splat image to the button bounds.
	sb.texture_margin_left = 0
	sb.texture_margin_right = 0
	sb.texture_margin_top = 0
	sb.texture_margin_bottom = 0
	sb.set_content_margin_all(10)
	_splat_style_cache[key] = sb
	return sb

func _style_main_button(btn: Button, selected: bool, btn_id: int) -> void:
	if btn == null:
		return
	var normal_state := "selected" if selected else "normal"
	var hover_state := "selected" if selected else "hover"
	var pressed_state := "selected" if selected else "pressed"
	btn.add_theme_stylebox_override("normal", _splat_style(btn_id, normal_state))
	btn.add_theme_stylebox_override("hover", _splat_style(btn_id, hover_state))
	btn.add_theme_stylebox_override("pressed", _splat_style(btn_id, pressed_state))
	btn.add_theme_stylebox_override("focus", _splat_style(btn_id, hover_state))
	btn.add_theme_stylebox_override("disabled", _splat_style(btn_id, "normal"))
	var dark_ink := Color(0.035, 0.075, 0.10)
	var light_ink := Color(0.97, 0.98, 1.0)
	if selected:
		for fc in ["font_color", "font_hover_color", "font_pressed_color",
				"font_focus_color", "font_disabled_color"]:
			btn.add_theme_color_override(fc, dark_ink)
	else:
		# Hover/focus uses the bright colourful splat (dark ink); normal and
		# pressed use the dark paint splat (light ink).
		btn.add_theme_color_override("font_color", light_ink)
		btn.add_theme_color_override("font_hover_color", dark_ink)
		btn.add_theme_color_override("font_focus_color", dark_ink)
		btn.add_theme_color_override("font_pressed_color", light_ink)
		btn.add_theme_color_override("font_disabled_color", light_ink)

func _build_online_popup() -> PanelContainer:
	var popup := _make_popup("JOIN GAME")
	var box := _popup_box(popup)
	_online_title_label = box.get_child(0) as Label

	# Name row (always visible).
	_name_row = HBoxContainer.new()
	_name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_name_row)
	var name_prompt := Label.new()
	name_prompt.text = "NAME"
	name_prompt.add_theme_color_override("font_color", DIM)
	_name_row.add_child(name_prompt)
	_name_edit = LineEdit.new()
	# Persisted name wins over the default (author: don't retype it
	# every session).
	var stored := _load_name()
	_name_edit.text = stored if stored != "" else GameFlow.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(160, 40)
	_name_row.add_child(_name_edit)
	_join_style_btn = Button.new()
	_join_style_btn.text = "STYLE"
	_join_style_btn.custom_minimum_size = Vector2(84, 40)
	_join_style_btn.pressed.connect(_open_style_popup)
	_name_row.add_child(_join_style_btn)

	# Server row + join/host/close: disconnected state only.
	_server_row = HBoxContainer.new()
	_server_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_server_row)
	var url_prompt := Label.new()
	url_prompt.text = "SERVER"
	url_prompt.add_theme_color_override("font_color", DIM)
	_server_row.add_child(url_prompt)
	_url_edit = LineEdit.new()
	_url_edit.text = GameFlow.server_url
	_url_edit.custom_minimum_size = Vector2(260, 40)
	_server_row.add_child(_url_edit)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 16)
	box.add_child(_status_label)

	# LAN browser: auto-discovered servers + favourites + recent addresses.
	_lan_title = Label.new()
	_lan_title.text = "LAN GAMES"
	_lan_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lan_title.add_theme_font_size_override("font_size", 14)
	_lan_title.add_theme_color_override("font_color", ACCENT)
	box.add_child(_lan_title)
	_lan_scroll = ScrollContainer.new()
	_lan_scroll.custom_minimum_size = Vector2(440, 150)
	_lan_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_lan_scroll)
	_lan_list = VBoxContainer.new()
	_lan_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list.add_theme_constant_override("separation", 4)
	_lan_scroll.add_child(_lan_list)

	_join_row = HBoxContainer.new()
	_join_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_join_row.add_theme_constant_override("separation", 12)
	box.add_child(_join_row)
	_join_btn = Button.new()
	_join_btn.text = "JOIN"
	_join_btn.custom_minimum_size = Vector2(140, 48)
	_join_btn.add_theme_font_size_override("font_size", 20)
	_join_btn.pressed.connect(_join)
	_join_row.add_child(_join_btn)
	_online_close_btn = Button.new()
	_online_close_btn.text = "CLOSE"
	_online_close_btn.custom_minimum_size = Vector2(120, 48)
	_online_close_btn.pressed.connect(func() -> void:
		_online_popup.visible = false
		_update_blocker())
	_join_row.add_child(_online_close_btn)

	# Connected state: scrollable roster (me first), ready counter, actions.
	_roster_scroll = ScrollContainer.new()
	_roster_scroll.custom_minimum_size = Vector2(320, 170)
	_roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_roster_scroll.visible = false
	box.add_child(_roster_scroll)
	_roster_list = VBoxContainer.new()
	_roster_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_scroll.add_child(_roster_list)

	_ready_count = Label.new()
	_ready_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ready_count.add_theme_font_size_override("font_size", 15)
	_ready_count.add_theme_color_override("font_color", DIM)
	_ready_count.visible = false
	box.add_child(_ready_count)

	# Lobby settings: editable by the host, read-only for everyone else.
	_lobby_settings_box = VBoxContainer.new()
	_lobby_settings_box.add_theme_constant_override("separation", 6)
	_lobby_settings_box.visible = false
	box.add_child(_lobby_settings_box)
	_lobby_settings_label = Label.new()
	_lobby_settings_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_settings_label.add_theme_font_size_override("font_size", 14)
	_lobby_settings_label.add_theme_color_override("font_color", DIM)
	_lobby_settings_box.add_child(_lobby_settings_label)
	var lrow := HBoxContainer.new()
	lrow.alignment = BoxContainer.ALIGNMENT_CENTER
	lrow.add_theme_constant_override("separation", 8)
	_lobby_settings_box.add_child(lrow)
	var lmap_lbl := Label.new(); lmap_lbl.text = "MAP"; lmap_lbl.add_theme_color_override("font_color", DIM)
	lrow.add_child(lmap_lbl)
	_lobby_map_option = OptionButton.new()
	_lobby_map_option.custom_minimum_size = Vector2(150, 36)
	for d in Maps.choices():
		_lobby_map_option.add_item(String(d.get("name", d.get("id", "?"))))
	_lobby_map_option.item_selected.connect(_on_lobby_map_selected)
	lrow.add_child(_lobby_map_option)
	var ltimer_lbl := Label.new(); ltimer_lbl.text = "ROUND"; ltimer_lbl.add_theme_color_override("font_color", DIM)
	lrow.add_child(ltimer_lbl)
	_lobby_timer_option = OptionButton.new()
	_lobby_timer_option.custom_minimum_size = Vector2(120, 36)
	for lbl in TIMER_LABELS:
		_lobby_timer_option.add_item(String(lbl))
	_lobby_timer_option.item_selected.connect(_on_lobby_timer_selected)
	lrow.add_child(_lobby_timer_option)
	var lbots_lbl := Label.new(); lbots_lbl.text = "BOTS"; lbots_lbl.add_theme_color_override("font_color", DIM)
	lrow.add_child(lbots_lbl)
	_lobby_bots_option = OptionButton.new()
	_lobby_bots_option.custom_minimum_size = Vector2(70, 36)
	for i in 24:
		_lobby_bots_option.add_item(str(i))
	_lobby_bots_option.item_selected.connect(_on_lobby_bots_selected)
	lrow.add_child(_lobby_bots_option)
	# Host-toggled server setting: allow non-host players to suggest votes.
	var lvote_row := HBoxContainer.new()
	lvote_row.alignment = BoxContainer.ALIGNMENT_CENTER
	lvote_row.add_theme_constant_override("separation", 8)
	_lobby_settings_box.add_child(lvote_row)
	var lvote_lbl := Label.new(); lvote_lbl.text = "VOTING"; lvote_lbl.add_theme_color_override("font_color", DIM)
	lvote_row.add_child(lvote_lbl)
	_lobby_voting_cb = CheckBox.new()
	_lobby_voting_cb.text = "Allow player votes"
	_lobby_voting_cb.add_theme_font_size_override("font_size", 13)
	_style_settings_checkbox(_lobby_voting_cb)
	_lobby_voting_cb.button_pressed = true
	_lobby_voting_cb.toggled.connect(func(_on: bool) -> void: _lobby_voting_changed())
	lvote_row.add_child(_lobby_voting_cb)

	var reset_row := HBoxContainer.new()
	reset_row.alignment = BoxContainer.ALIGNMENT_CENTER
	reset_row.add_theme_constant_override("separation", 8)
	_lobby_settings_box.add_child(reset_row)
	_lobby_reset_scores_btn = Button.new()
	_lobby_reset_scores_btn.name = "ResetScoresButton"
	_lobby_reset_scores_btn.text = "RESET SCORES"
	_lobby_reset_scores_btn.custom_minimum_size = Vector2(150, 30)
	_lobby_reset_scores_btn.add_theme_font_size_override("font_size", 13)
	_lobby_reset_scores_btn.visible = false
	_lobby_reset_scores_btn.pressed.connect(_request_reset_scores)
	reset_row.add_child(_lobby_reset_scores_btn)

	_actions_row = HBoxContainer.new()
	_actions_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions_row.add_theme_constant_override("separation", 12)
	_actions_row.visible = false
	box.add_child(_actions_row)
	_lobby_style_btn = Button.new()
	_lobby_style_btn.text = "STYLE"
	_lobby_style_btn.custom_minimum_size = Vector2(100, 44)
	_lobby_style_btn.pressed.connect(_open_style_popup)
	_actions_row.add_child(_lobby_style_btn)
	_ready_button = Button.new()
	_ready_button.text = "READY"
	_ready_button.custom_minimum_size = Vector2(140, 44)
	_ready_button.pressed.connect(_toggle_ready)
	_actions_row.add_child(_ready_button)
	_start_button = Button.new()
	_start_button.text = "START MATCH"
	_start_button.custom_minimum_size = Vector2(180, 44)
	_start_button.pressed.connect(func() -> void: Net.send_start_request())
	_actions_row.add_child(_start_button)
	_leave_btn = Button.new()
	_leave_btn.text = "LEAVE"
	_leave_btn.custom_minimum_size = Vector2(120, 44)
	_leave_btn.pressed.connect(_leave)
	_actions_row.add_child(_leave_btn)

	return popup

## Connection state drives what the popup shows, and the next primary
## action (JOIN -> READY -> START) gets the accent style so the flow is
## obvious at a glance.
func _refresh_online_state() -> void:
	var connected := Net.is_open()
	# The name is sent once at HELLO: editing it after joining would
	# silently do nothing, so the field disappears with the join row.
	_name_row.visible = not connected
	_server_row.visible = not connected
	_join_row.visible = not connected
	_lan_title.visible = not connected
	_lan_scroll.visible = not connected
	_roster_scroll.visible = connected
	_ready_count.visible = connected
	_lobby_settings_box.visible = connected
	_actions_row.visible = connected
	_start_button.visible = connected and Net.is_host
	var host_can_start := connected and Net.is_host \
		and not _countdown_locked and _host_can_force_start()
	_style_button(_join_btn, not connected)
	_style_button(_ready_button, connected and not Net.is_spectator \
		and not Net.is_ready and not _countdown_locked and not host_can_start)
	_style_button(_start_button, host_can_start)
	if _online_title_label != null:
		_online_title_label.text = ("HOST LOBBY" if Net.is_host else "LOBBY") \
			if connected else "JOIN GAME"
	if connected:
		_refresh_lobby()
	else:
		_refresh_lan_list()
	_update_vote_bar()

func _active_roster_rows() -> Array:
	var out := []
	for row in Net.roster:
		if not bool(row.get("spectator", false)):
			out.append(row)
	return out

func _all_roster_ready() -> bool:
	var rows := _active_roster_rows()
	if rows.size() < 2:
		return false
	for row in rows:
		if not bool(row.get("ready", false)):
			return false
	return true

## Host force-start includes the host (auto-readied) and every ready active
## player; needs at least two ready players. Unready players become spectators.
func _host_can_force_start() -> bool:
	if not Net.is_open() or not Net.is_host:
		return false
	var rows := _active_roster_rows()
	if rows.size() < 2:
		return false
	var ready := 0
	var host_ready := false
	for row in rows:
		if bool(row.get("ready", false)):
			ready += 1
		if int(row.get("ws", -2)) == Net.my_ws_id:
			host_ready = bool(row.get("ready", false))
	if not host_ready:
		ready += 1
	return ready >= 2

## Accent style for the next primary action; plain for the rest.
func _style_button(btn: Button, primary: bool) -> void:
	if primary:
		if _primary_sb == null:
			_primary_sb = StyleBoxFlat.new()
			_primary_sb.bg_color = ACCENT
			_primary_sb.set_corner_radius_all(6)
			_primary_sb.set_content_margin_all(12)
		btn.add_theme_stylebox_override("normal", _primary_sb)
		btn.add_theme_stylebox_override("hover", _primary_sb)
		btn.add_theme_stylebox_override("pressed", _primary_sb)
		btn.add_theme_color_override("font_color",
			Color(0.05, 0.08, 0.1))
	else:
		btn.remove_theme_stylebox_override("normal")
		btn.remove_theme_stylebox_override("hover")
		btn.remove_theme_stylebox_override("pressed")
		btn.remove_theme_color_override("font_color")

func _close_button() -> Button:
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(120, 40)
	close.pressed.connect(func() -> void:
		_online_popup.visible = false
		if _host_popup != null:
			_host_popup.visible = false
		if _settings_popup != null:
			_settings_popup.visible = false
		if _style_backdrop != null:
			_style_backdrop.visible = false
		if _style_popup != null:
			_style_popup.visible = false
		_update_blocker())
	return close

func _open_join() -> void:
	if _host_popup != null:
		_host_popup.visible = false
	if _settings_popup != null:
		_settings_popup.visible = false
	if _style_backdrop != null:
		_style_backdrop.visible = false
	if _style_popup != null:
		_style_popup.visible = false
	_online_popup.visible = true
	_update_blocker()
	_refresh_online_state()
	if _lan_discovery != null:
		_lan_discovery.scan()
	_lan_scan_timer = 2.0

# ------------------------------------------------------------- settings ----

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: int = 0
	if event.physical_keycode != 0:
		key = int(event.physical_keycode)
	else:
		key = int(event.keycode)
	if _style_popup != null and _style_popup.visible:
		if key == KEY_ESCAPE:
			_close_style_popup()
			get_viewport().set_input_as_handled()
		return
	if _settings_popup != null and _settings_popup.visible:
		match key:
			KEY_V:
				GameSettings.toggle_third_person()
				get_viewport().set_input_as_handled()
			KEY_X:
				GameSettings.cycle_crosshair()
				get_viewport().set_input_as_handled()
			KEY_TAB:
				GameSettings.toggle_scores()
				get_viewport().set_input_as_handled()
		return
	if _handle_vote_key(key):
		get_viewport().set_input_as_handled()

func _settings_header(box: VBoxContainer, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", ACCENT)
	box.add_child(lbl)

func _settings_row_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(185, 0)
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", DIM)
	return lbl

func _settings_option_row(box: VBoxContainer, label_text: String,
		items: Array) -> OptionButton:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	row.add_child(_settings_row_label(label_text))
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(240, 34)
	for item in items:
		opt.add_item(String(item))
	row.add_child(opt)
	return opt

func _settings_slider_row(box: VBoxContainer, label_text: String,
		min_v: float, max_v: float, step_v: float,
		on_change: Callable) -> Array:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	row.add_child(_settings_row_label(label_text))
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.custom_minimum_size = Vector2(260, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var val := Label.new()
	val.custom_minimum_size = Vector2(52, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_size_override("font_size", 14)
	row.add_child(val)
	slider.value_changed.connect(func(v: float) -> void:
		val.text = "%d%%" % int(round(v))
		if not _syncing_settings:
			on_change.call(v))
	return [slider, val]

## Settings checkboxes need a visible empty box on the dark panel (the
## default theme's unchecked glyph is almost invisible). Use the same
## crisp custom border/check art as the lobby roster.
func _style_settings_checkbox(cb: CheckBox) -> void:
	var unchecked_ink := Color(0.80, 0.83, 0.89)
	var checked_ink := ThemeKit.ACCENT
	cb.add_theme_icon_override("checked", _box_icon(checked_ink, true))
	cb.add_theme_icon_override("unchecked", _box_icon(unchecked_ink, false))
	cb.add_theme_icon_override("checked_disabled", _box_icon(checked_ink, true))
	cb.add_theme_icon_override("unchecked_disabled",
		_box_icon(unchecked_ink, false))
	for fc in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color"]:
		cb.add_theme_color_override(fc, ThemeKit.TEXT)

func _build_settings_popup() -> PanelContainer:
	var popup := _make_popup("SETTINGS")
	var box := _popup_box(popup)
	box.add_theme_constant_override("separation", 6)

	_settings_header(box, "DISPLAY & QUALITY")
	_set_resolution_opt = _settings_option_row(box, "RESOLUTION",
		GameSettings.RESOLUTION_NAMES)
	_set_resolution_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_settings:
			GameSettings.set_resolution_mode(idx))
	_set_window_opt = _settings_option_row(box, "WINDOW MODE",
		GameSettings.WINDOW_MODE_NAMES)
	_set_window_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_settings:
			GameSettings.set_window_mode(idx))
	_set_fullscreen_cb = CheckBox.new()
	_set_fullscreen_cb.text = "Fullscreen"
	_set_fullscreen_cb.add_theme_font_size_override("font_size", 14)
	_style_settings_checkbox(_set_fullscreen_cb)
	_set_fullscreen_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_fullscreen(on))
	var fs_row := HBoxContainer.new()
	fs_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(fs_row)
	fs_row.add_child(_settings_row_label("FULLSCREEN"))
	fs_row.add_child(_set_fullscreen_cb)
	_set_vsync_cb = CheckBox.new()
	_set_vsync_cb.text = "V-Sync"
	_set_vsync_cb.add_theme_font_size_override("font_size", 14)
	_style_settings_checkbox(_set_vsync_cb)
	_set_vsync_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_vsync(on))
	var vs_row := HBoxContainer.new()
	vs_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(vs_row)
	vs_row.add_child(_settings_row_label("FRAME PACING"))
	vs_row.add_child(_set_vsync_cb)
	_set_quality_opt = _settings_option_row(box, "QUALITY PRESET",
		GameSettings.QUALITY_NAMES)
	_set_quality_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_settings:
			GameSettings.set_quality_preset(idx))
	var rr := _settings_slider_row(box, "RENDER SCALE", 50.0, 100.0, 5.0,
		func(v: float) -> void: GameSettings.set_render_scale(v / 100.0))
	_set_render_slider = rr[0]
	_set_render_label = rr[1]
	_set_msaa_opt = _settings_option_row(box, "ANTI-ALIASING",
		GameSettings.MSAA_NAMES)
	_set_msaa_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_settings:
			GameSettings.set_msaa_mode(idx))
	var fx_row := HBoxContainer.new()
	fx_row.alignment = BoxContainer.ALIGNMENT_CENTER
	fx_row.add_theme_constant_override("separation", 4)
	box.add_child(fx_row)
	fx_row.add_child(_settings_row_label("EFFECTS"))
	_set_shadows_cb = CheckBox.new()
	_set_shadows_cb.text = "Shadows"
	_set_shadows_cb.add_theme_font_size_override("font_size", 13)
	_style_settings_checkbox(_set_shadows_cb)
	_set_shadows_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_shadows_enabled(on))
	fx_row.add_child(_set_shadows_cb)
	_set_ssao_cb = CheckBox.new()
	_set_ssao_cb.text = "SSAO"
	_set_ssao_cb.add_theme_font_size_override("font_size", 13)
	_style_settings_checkbox(_set_ssao_cb)
	_set_ssao_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_ssao_enabled(on))
	fx_row.add_child(_set_ssao_cb)
	_set_fog_cb = CheckBox.new()
	_set_fog_cb.text = "Fog"
	_set_fog_cb.add_theme_font_size_override("font_size", 13)
	_style_settings_checkbox(_set_fog_cb)
	_set_fog_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_volumetric_fog_enabled(on))
	fx_row.add_child(_set_fog_cb)
	_set_glow_cb = CheckBox.new()
	_set_glow_cb.text = "Glow"
	_set_glow_cb.add_theme_font_size_override("font_size", 13)
	_style_settings_checkbox(_set_glow_cb)
	_set_glow_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_glow_enabled(on))
	fx_row.add_child(_set_glow_cb)

	_settings_header(box, "AUDIO")
	var mr := _settings_slider_row(box, "MASTER VOLUME", 0.0, 100.0, 1.0,
		func(v: float) -> void: GameSettings.set_master_volume(v / 100.0))
	_set_master_slider = mr[0]
	_set_master_label = mr[1]
	var musr := _settings_slider_row(box, "MUSIC / AMBIENT", 0.0, 100.0, 1.0,
		func(v: float) -> void: GameSettings.set_music_volume(v / 100.0))
	_set_music_slider = musr[0]
	_set_music_label = musr[1]
	var sfr := _settings_slider_row(box, "SFX / UI", 0.0, 100.0, 1.0,
		func(v: float) -> void: GameSettings.set_sfx_volume(v / 100.0))
	_set_sfx_slider = sfr[0]
	_set_sfx_label = sfr[1]

	_settings_header(box, "GAMEPLAY & INTERFACE")
	_set_crosshair_opt = _settings_option_row(box, "CROSSHAIR",
		GameSettings.CROSSHAIR_NAMES)
	_set_crosshair_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_settings:
			GameSettings.set_crosshair_index(idx))
	_set_scores_cb = CheckBox.new()
	_set_scores_cb.text = "Show scores / info HUD"
	_set_scores_cb.add_theme_font_size_override("font_size", 14)
	_style_settings_checkbox(_set_scores_cb)
	_set_scores_cb.toggled.connect(func(on: bool) -> void:
		if not _syncing_settings:
			GameSettings.set_scores_visible(on))
	var sc_row := HBoxContainer.new()
	sc_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(sc_row)
	sc_row.add_child(_settings_row_label("SCOREBOARD"))
	sc_row.add_child(_set_scores_cb)
	_set_view_opt = _settings_option_row(box, "CAMERA VIEW",
		["First Person", "Third Person"])
	_set_view_opt.item_selected.connect(func(idx: int) -> void:
		if not _syncing_settings:
			GameSettings.set_third_person(idx == 1))

	var hint := Label.new()
	hint.text = "Shortcuts: V camera  ·  X crosshair  ·  TAB scores"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", DIM)
	box.add_child(hint)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var reset := Button.new()
	reset.text = "RESET DEFAULTS"
	reset.custom_minimum_size = Vector2(170, 40)
	reset.pressed.connect(func() -> void:
		GameSettings.reset_defaults()
		_refresh_settings_ui())
	buttons.add_child(reset)
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(120, 40)
	close.pressed.connect(func() -> void:
		_settings_popup.visible = false
		_update_blocker())
	buttons.add_child(close)
	return popup

func _open_settings() -> void:
	if _settings_popup == null:
		_settings_popup = _build_settings_popup()
	_refresh_settings_ui()
	_online_popup.visible = false
	if _host_popup != null:
		_host_popup.visible = false
	if _style_backdrop != null:
		_style_backdrop.visible = false
	if _style_popup != null:
		_style_popup.visible = false
	_settings_popup.visible = true
	_update_blocker()

func _on_settings_changed(_key: String) -> void:
	if _settings_popup != null and _settings_popup.visible:
		_refresh_settings_ui()

func _refresh_settings_ui() -> void:
	if _settings_popup == null or _set_window_opt == null:
		return
	_syncing_settings = true
	_set_resolution_opt.select(GameSettings.resolution_mode)
	_set_window_opt.select(GameSettings.window_mode)
	_set_fullscreen_cb.button_pressed = GameSettings.is_fullscreen()
	_set_vsync_cb.button_pressed = GameSettings.vsync
	_set_quality_opt.select(GameSettings.quality_preset)
	_set_render_slider.value = GameSettings.render_scale * 100.0
	_set_render_label.text = "%d%%" % int(round(GameSettings.render_scale * 100.0))
	_set_msaa_opt.select(GameSettings.msaa_mode)
	_set_shadows_cb.button_pressed = GameSettings.shadows
	_set_ssao_cb.button_pressed = GameSettings.ssao
	_set_fog_cb.button_pressed = GameSettings.volumetric_fog
	_set_glow_cb.button_pressed = GameSettings.glow
	_set_master_slider.value = GameSettings.master_volume * 100.0
	_set_master_label.text = "%d%%" % int(round(GameSettings.master_volume * 100.0))
	_set_music_slider.value = GameSettings.music_volume * 100.0
	_set_music_label.text = "%d%%" % int(round(GameSettings.music_volume * 100.0))
	_set_sfx_slider.value = GameSettings.sfx_volume * 100.0
	_set_sfx_label.text = "%d%%" % int(round(GameSettings.sfx_volume * 100.0))
	_set_crosshair_opt.select(GameSettings.crosshair_index)
	_set_scores_cb.button_pressed = GameSettings.scores_visible
	_set_view_opt.select(1 if GameSettings.third_person else 0)
	_syncing_settings = false

# ------------------------------------------------------------ online ------

func _join() -> void:
	var url := _url_edit.text.strip_edges()
	if not url.begins_with("ws://") and not url.begins_with("wss://"):
		url = "ws://" + url
	_url_edit.text = url
	_connect_to_server(url, "")

# ------------------------------------------------------------- host --------

var _host_popup: PanelContainer
var _host_url_edit: LineEdit
var _host_status: Label
var _probe_peer := WebSocketPeer.new()
var _probing := false
var _joined_address := ""
var _pending_recent_name := ""

func _load_server_lists() -> void:
	var cf := ConfigFile.new()
	if cf.load(PREFS_PATH) != OK:
		return
	var favs: Variant = cf.get_value("servers", "favourites", [])
	var recs: Variant = cf.get_value("servers", "recent", [])
	_favourites = favs if favs is Array else []
	_recent = recs if recs is Array else []

func _save_server_lists() -> void:
	var cf := ConfigFile.new()
	cf.load(PREFS_PATH)
	cf.set_value("servers", "favourites", _favourites)
	cf.set_value("servers", "recent", _recent)
	cf.save(PREFS_PATH)

func _is_favourite(address: String) -> bool:
	for f in _favourites:
		if String(f.get("address", "")) == address:
			return true
	return false

func _toggle_favourite(address: String, display_name: String) -> void:
	for i in _favourites.size():
		if String(_favourites[i].get("address", "")) == address:
			_favourites.remove_at(i)
			_save_server_lists()
			_refresh_lan_list()
			return
	_favourites.append({"address": address, "name": display_name})
	_save_server_lists()
	_refresh_lan_list()

func _remember_recent(address: String, display_name := "") -> void:
	if address == "":
		return
	for i in _recent.size():
		if String(_recent[i].get("address", "")) == address:
			var old: Dictionary = _recent[i]
			_recent.remove_at(i)
			if display_name == "":
				display_name = String(old.get("name", ""))
			break
	if display_name == "":
		display_name = address
	_recent.push_front({"address": address, "name": display_name})
	if _recent.size() > 8:
		_recent.resize(8)
	_save_server_lists()

func _on_lan_servers_updated(servers: Array) -> void:
	_lan_servers = servers
	_refresh_lan_list()

func _refresh_lan_list() -> void:
	if _lan_list == null:
		return
	for child in _lan_list.get_children():
		_lan_list.remove_child(child)
		child.queue_free()
	var entries: Array = []
	var seen := {}
	for s in _lan_servers:
		var e: Dictionary = (s as Dictionary).duplicate()
		e["online"] = true
		e["favourite"] = _is_favourite(String(e.get("address", "")))
		entries.append(e)
		seen[String(e.get("address", ""))] = true
	for fav in _favourites:
		var addr := String(fav.get("address", ""))
		if addr == "" or seen.has(addr):
			continue
		entries.append({"name": String(fav.get("name", addr)),
			"address": addr, "online": false, "favourite": true,
			"source": "favourite"})
		seen[addr] = true
	for rec in _recent:
		var addr2 := String(rec.get("address", ""))
		if addr2 == "" or seen.has(addr2):
			continue
		entries.append({"name": String(rec.get("name", addr2)),
			"address": addr2, "online": false, "favourite": false,
			"source": "recent"})
		seen[addr2] = true
	if entries.is_empty():
		var none := Label.new()
		none.text = "No LAN games found — refresh, host one, or enter an address"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.add_theme_font_size_override("font_size", 13)
		none.add_theme_color_override("font_color", DIM)
		_lan_list.add_child(none)
		return
	for e in entries:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_lan_list.add_child(row)
		var addr := String(e.get("address", ""))
		var disp := String(e.get("name", addr))
		var info := ""
		if bool(e.get("online", false)):
			info = "%s · %d/%d · %s" % [String(e.get("map_name", e.get("map_id", "?"))),
				int(e.get("players", 0)), int(e.get("max_players", 24)),
				"in match" if bool(e.get("in_match", false)) else "lobby"]
		elif String(e.get("source", "")) == "favourite":
			info = "favourite · offline"
		else:
			info = "recent · offline"
		var name_lbl := Label.new()
		name_lbl.text = disp
		name_lbl.custom_minimum_size = Vector2(150, 0)
		name_lbl.clip_text = true
		row.add_child(name_lbl)
		var info_lbl := Label.new()
		info_lbl.text = info
		info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_lbl.add_theme_font_size_override("font_size", 12)
		info_lbl.add_theme_color_override("font_color", DIM)
		row.add_child(info_lbl)
		var join_btn := Button.new()
		join_btn.text = "JOIN"
		join_btn.custom_minimum_size = Vector2(64, 30)
		join_btn.pressed.connect(func() -> void:
			_join_address(addr, disp))
		row.add_child(join_btn)
		var star := Button.new()
		star.text = "★" if bool(e.get("favourite", false)) else "☆"
		star.custom_minimum_size = Vector2(34, 30)
		star.pressed.connect(func() -> void:
			_toggle_favourite(addr, disp))
		row.add_child(star)

func _open_host_setup() -> void:
	if _host_popup == null:
		_host_popup = _build_host_popup()
	if _style_backdrop != null:
		_style_backdrop.visible = false
	if _style_popup != null:
		_style_popup.visible = false
	var stored := _load_name()
	var pname := stored if stored != "" else GameFlow.player_name
	_host_url_edit.text = GameFlow.server_url
	_url_edit.text = GameFlow.server_url
	_host_player_name_edit.text = pname
	_host_name_edit.text = "%s's game" % pname
	# New hosts default to Random map and zero bots.
	var host_def_idx := 0
	var defs: Array = Maps.choices()
	for i in defs.size():
		if String(defs[i].get("id", "")) == Maps.RANDOM_ID:
			host_def_idx = i
	_host_map_option.select(host_def_idx)
	_host_timer_option.select(2)  # 10 min default
	if _host_bots_spin != null:
		_host_bots_spin.value = 0
	if _host_voting_cb != null:
		_host_voting_cb.button_pressed = true
	_host_status.text = ""
	if Net.hosting_pid > 0:
		_host_status.text = "Hosting on port %d" % Net.hosting_port
		_host_status.add_theme_color_override("font_color", ACCENT)
	_host_start_btn.disabled = Net.hosting_pid > 0 or Net.is_open()
	_host_stop_btn.visible = Net.hosting_pid > 0
	_online_popup.visible = false
	if _settings_popup != null:
		_settings_popup.visible = false
	_host_popup.visible = true
	_update_blocker()

func _build_host_popup() -> PanelContainer:
	var popup := _make_popup("HOST GAME")
	var box := _popup_box(popup)
	var explain := Label.new()
	explain.text = "Host on this PC — other players on your LAN will discover it automatically."
	explain.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	explain.add_theme_font_size_override("font_size", 14)
	explain.add_theme_color_override("font_color", DIM)
	box.add_child(explain)

	var pname_row := HBoxContainer.new()
	pname_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(pname_row)
	var pname_prompt := Label.new()
	pname_prompt.text = "YOUR NAME"
	pname_prompt.add_theme_color_override("font_color", DIM)
	pname_row.add_child(pname_prompt)
	_host_player_name_edit = LineEdit.new()
	_host_player_name_edit.max_length = 16
	_host_player_name_edit.custom_minimum_size = Vector2(210, 40)
	pname_row.add_child(_host_player_name_edit)
	_host_style_btn = Button.new()
	_host_style_btn.text = "STYLE"
	_host_style_btn.custom_minimum_size = Vector2(84, 40)
	_host_style_btn.pressed.connect(_open_style_popup)
	pname_row.add_child(_host_style_btn)

	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(name_row)
	var name_prompt := Label.new()
	name_prompt.text = "SERVER NAME"
	name_prompt.add_theme_color_override("font_color", DIM)
	name_row.add_child(name_prompt)
	_host_name_edit = LineEdit.new()
	_host_name_edit.max_length = 32
	_host_name_edit.custom_minimum_size = Vector2(260, 40)
	name_row.add_child(_host_name_edit)

	var url_row := HBoxContainer.new()
	url_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(url_row)
	var url_prompt := Label.new()
	url_prompt.text = "ADDRESS"
	url_prompt.add_theme_color_override("font_color", DIM)
	url_row.add_child(url_prompt)
	_host_url_edit = LineEdit.new()
	_host_url_edit.text = GameFlow.server_url
	_host_url_edit.custom_minimum_size = Vector2(260, 40)
	url_row.add_child(_host_url_edit)

	var opts_row := HBoxContainer.new()
	opts_row.alignment = BoxContainer.ALIGNMENT_CENTER
	opts_row.add_theme_constant_override("separation", 8)
	box.add_child(opts_row)
	var map_lbl := Label.new(); map_lbl.text = "MAP"; map_lbl.add_theme_color_override("font_color", DIM)
	opts_row.add_child(map_lbl)
	_host_map_option = OptionButton.new()
	_host_map_option.custom_minimum_size = Vector2(160, 36)
	for d in Maps.choices():
		_host_map_option.add_item(String(d.get("name", d.get("id", "?"))))
	opts_row.add_child(_host_map_option)
	var t_lbl := Label.new(); t_lbl.text = "ROUND"; t_lbl.add_theme_color_override("font_color", DIM)
	opts_row.add_child(t_lbl)
	_host_timer_option = OptionButton.new()
	_host_timer_option.custom_minimum_size = Vector2(120, 36)
	for lbl in TIMER_LABELS:
		_host_timer_option.add_item(String(lbl))
	_host_timer_option.select(2)
	opts_row.add_child(_host_timer_option)
	var hb_lbl := Label.new(); hb_lbl.text = "BOTS"; hb_lbl.add_theme_color_override("font_color", DIM)
	opts_row.add_child(hb_lbl)
	_host_bots_spin = SpinBox.new()
	_host_bots_spin.min_value = 0
	_host_bots_spin.max_value = 23
	_host_bots_spin.value = 0
	_host_bots_spin.custom_minimum_size = Vector2(70, 36)
	opts_row.add_child(_host_bots_spin)
	var hv_row := HBoxContainer.new()
	hv_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(hv_row)
	_host_voting_cb = CheckBox.new()
	_host_voting_cb.text = "Allow player voting in the lobby"
	_host_voting_cb.button_pressed = true
	_style_settings_checkbox(_host_voting_cb)
	hv_row.add_child(_host_voting_cb)

	_host_status = Label.new()
	_host_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_host_status.add_theme_font_size_override("font_size", 15)
	box.add_child(_host_status)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	box.add_child(btn_row)
	_host_start_btn = Button.new()
	_host_start_btn.text = "HOST GAME"
	_host_start_btn.custom_minimum_size = Vector2(150, 44)
	_host_start_btn.pressed.connect(_start_hosting)
	_style_button(_host_start_btn, true)
	btn_row.add_child(_host_start_btn)
	_host_stop_btn = Button.new()
	_host_stop_btn.text = "STOP HOSTING"
	_host_stop_btn.custom_minimum_size = Vector2(150, 44)
	_host_stop_btn.visible = false
	_host_stop_btn.pressed.connect(_stop_hosting)
	btn_row.add_child(_host_stop_btn)

	var btn_row2 := HBoxContainer.new()
	btn_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row2.add_theme_constant_override("separation", 10)
	box.add_child(btn_row2)
	var check := Button.new()
	check.text = "CHECK SERVER"
	check.custom_minimum_size = Vector2(140, 40)
	check.pressed.connect(_check_server)
	btn_row2.add_child(check)
	var copy := Button.new()
	copy.text = "COPY INVITE"
	copy.custom_minimum_size = Vector2(140, 40)
	copy.pressed.connect(_copy_invite)
	btn_row2.add_child(copy)
	box.add_child(_close_button_named(popup))
	return popup

func _close_button_named(popup: PanelContainer) -> Button:
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(120, 40)
	close.pressed.connect(func() -> void:
		popup.visible = false
		if Net.is_open():
			_online_popup.visible = true
		_update_blocker())
	return close

func _port_from_url(url: String) -> int:
	var u := url.strip_edges()
	if u == "":
		return DEFAULT_PORT
	var scheme_pos := u.find("://")
	if scheme_pos >= 0:
		u = u.substr(scheme_pos + 3)
	var slash := u.find("/")
	if slash >= 0:
		u = u.substr(0, slash)
	var colon := u.rfind(":")
	if colon >= 0:
		var p := int(u.substr(colon + 1))
		if p > 0 and p < 65536:
			return p
	return DEFAULT_PORT

func _find_free_port(start_port: int) -> int:
	for i in 10:
		var p := start_port + i
		if p >= 65535:
			break
		var tester := TCPServer.new()
		if tester.listen(p) == OK:
			tester.stop()
			return p
		tester.stop()
	return -1

func _local_lan_ip() -> String:
	for addr in IP.get_local_addresses():
		var a := String(addr)
		if a.find(":") >= 0:
			continue
		if a.begins_with("127.") or a.begins_with("169.254."):
			continue
		return a
	return "127.0.0.1"

func _build_server_args(port: int, token: String, sname: String,
		map_choice: String, round_s: int, bots: int,
		voting_enabled := true) -> PackedStringArray:
	var args := PackedStringArray()
	args.append("--headless")
	if OS.has_feature("editor") or not OS.has_feature("template"):
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://").trim_suffix("/"))
	args.append("--")
	args.append("--port=%d" % port)
	args.append("--discovery-port=%d" % DISCOVERY_PORT)
	args.append("--server-name=%s" % sname)
	args.append("--map=%s" % map_choice)
	args.append("--round-seconds=%d" % round_s)
	args.append("--bots=%d" % bots)
	args.append("--voting=%d" % (1 if voting_enabled else 0))
	args.append("--host-token=%s" % token)
	args.append("--parent-pid=%d" % OS.get_process_id())
	return args

func _start_hosting() -> void:
	if Net.hosting_pid > 0 or Net.is_open():
		_host_status.text = "Already hosting or connected"
		return
	var player_name := _host_player_name_edit.text.strip_edges()
	if player_name == "":
		player_name = GameFlow.player_name
	if player_name == "":
		player_name = "player"
	GameFlow.player_name = player_name
	if _name_edit != null:
		_name_edit.text = player_name
	_save_name(player_name)
	var sname := _host_name_edit.text.strip_edges()
	if sname == "":
		sname = "%s's game" % player_name
	var start_port := _port_from_url(_host_url_edit.text)
	var chosen := _find_free_port(start_port)
	if chosen <= 0:
		_host_status.text = "No free port in %d-%d" % [start_port, start_port + 9]
		_host_status.add_theme_color_override("font_color", Color(0.95, 0.4, 0.4))
		return
	var defs: Array = Maps.choices()
	var mi := _host_map_option.selected
	var map_choice := String(defs[mi].get("id", GameFlow.map_id)) \
		if mi >= 0 and mi < defs.size() else GameFlow.map_id
	var ti := _host_timer_option.selected
	var round_s: int = int(TIMER_CHOICES[ti]) if ti >= 0 \
		and ti < TIMER_CHOICES.size() else 600
	var token := "host_%d_%d" % [Time.get_ticks_usec(), randi()]
	var host_bots := int(_host_bots_spin.value) if _host_bots_spin != null else 0
	var host_voting := true
	if _host_voting_cb != null:
		host_voting = _host_voting_cb.button_pressed
	var args := _build_server_args(chosen, token, sname, map_choice, round_s,
		host_bots, host_voting)
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid <= 0:
		_host_status.text = "Could not start local server process"
		_host_status.add_theme_color_override("font_color", Color(0.95, 0.4, 0.4))
		return
	Net.hosting_pid = pid
	Net.hosting_port = chosen
	Net.host_token = token
	var lan_url := "ws://%s:%d" % [_local_lan_ip(), chosen]
	var local_url := "ws://127.0.0.1:%d" % chosen
	_host_url_edit.text = lan_url
	_url_edit.text = local_url
	_host_start_btn.disabled = true
	_host_stop_btn.visible = true
	_host_status.text = "Starting local server on port %d..." % chosen
	_host_status.add_theme_color_override("font_color", ACCENT)
	_status_label.text = "starting server on port %d..." % chosen
	GameFlow.server_url = local_url
	Net.local_name = player_name
	Net.local_head_style = GameFlow.head_style
	Net.local_body_style = GameFlow.body_style
	_joined_address = local_url
	_pending_recent_name = sname
	_host_connect_url = local_url
	_host_connect_pending = true
	_host_connect_retry_ms = 0
	_host_connect_deadline_ms = Time.get_ticks_msec() + 7000

func _stop_hosting() -> void:
	if Net.is_open():
		Net.request_host_stop()
		Net.close()
	elif Net.hosting_pid > 0:
		OS.kill(Net.hosting_pid)
		Net.hosting_pid = -1
		Net.hosting_port = 8001
		Net.host_token = ""
	_host_connect_pending = false
	if _host_popup != null:
		_host_status.text = "hosting stopped"
		_host_status.add_theme_color_override("font_color", DIM)
		_host_start_btn.disabled = false
		_host_stop_btn.visible = false
	_status_label.text = ""
	_refresh_online_state()

func _process(delta: float) -> void:
	if _vote_result_timer > 0.0:
		_vote_result_timer = maxf(0.0, _vote_result_timer - delta)
	if _vote_flash_timer > 0.0:
		_vote_flash_timer = maxf(0.0, _vote_flash_timer - delta)
		if _vote_flash_timer <= 0.0:
			_vote_flash_kind = ""
		_apply_vote_flash()
	if _online_popup != null:
		_update_vote_bar()
	# Retry connecting to our freshly spawned local server until it listens.
	if _host_connect_pending:
		if Net.is_open():
			_host_connect_pending = false
		elif Time.get_ticks_msec() >= _host_connect_deadline_ms:
			_host_connect_pending = false
			_status_label.text = "local server did not start"
			_host_status.text = "local server did not start"
			_host_status.add_theme_color_override("font_color", Color(0.95, 0.4, 0.4))
			if Net.hosting_pid > 0 and OS.is_process_running(Net.hosting_pid):
				OS.kill(Net.hosting_pid)
			Net.hosting_pid = -1
			Net.host_token = ""
			if _host_start_btn != null:
				_host_start_btn.disabled = false
				_host_stop_btn.visible = false
		elif Time.get_ticks_msec() >= _host_connect_retry_ms:
			_host_connect_retry_ms = Time.get_ticks_msec() + 250
			Net.connect_to_url(_host_connect_url)
	# Hosted process exited unexpectedly?
	if Net.hosting_pid > 0 and not _host_connect_pending \
			and not OS.is_process_running(Net.hosting_pid):
		Net.hosting_pid = -1
		Net.hosting_port = 8001
		Net.host_token = ""
		_status_label.text = "hosted server stopped"
		if _host_popup != null and _host_popup.visible:
			_host_status.text = "hosted server stopped"
			_host_start_btn.disabled = false
			_host_stop_btn.visible = false
	# LAN browser auto-refresh while the online popup is open and idle.
	if _online_popup != null and _online_popup.visible and not Net.is_open():
		_lan_scan_timer -= delta
		if _lan_scan_timer <= 0.0:
			_lan_scan_timer = 2.0
			if _lan_discovery != null:
				_lan_discovery.scan()
	# Existing "CHECK SERVER" websocket probe.
	if _probing:
		_probe_peer.poll()
		match _probe_peer.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				_probing = false
				_host_status.text = "server reachable — share the address above"
				_host_status.add_theme_color_override("font_color",
					Color(0.4, 0.9, 0.5))
			WebSocketPeer.STATE_CLOSED:
				_probing = false
				_host_status.text = "no server at that address"
				_host_status.add_theme_color_override("font_color",
					Color(0.95, 0.4, 0.4))
			_:
				pass

func _check_server() -> void:
	var url := _host_url_edit.text
	if not url.begins_with("ws://") and not url.begins_with("wss://"):
		url = "ws://" + url
	_host_url_edit.text = url
	_url_edit.text = url
	GameFlow.server_url = url
	_host_status.text = "checking..."
	_probing = true
	_probe_peer = WebSocketPeer.new()
	_probe_peer.connect_to_url(url)

func _copy_invite() -> void:
	DisplayServer.clipboard_set(
		"Join my Spectrum match: open the game, PLAY ONLINE, "
		+ "server " + _host_url_edit.text)
	_host_status.text = "invite copied to clipboard"
	_host_status.add_theme_color_override("font_color", ACCENT)

func _connect_to_server(url: String, token: String, display_name := "") -> void:
	GameFlow.server_url = url
	var player_name := _name_edit.text.strip_edges()
	if player_name == "":
		player_name = GameFlow.player_name
	if player_name == "":
		player_name = "player"
	GameFlow.player_name = player_name
	_save_name(player_name)
	Net.local_name = player_name
	Net.local_head_style = GameFlow.head_style
	Net.local_body_style = GameFlow.body_style
	Net.host_token = token
	_joined_address = url
	_pending_recent_name = display_name
	Net.connect_to_url(url)
	_status_label.text = "connecting..."

func _on_net_connected() -> void:
	_countdown_locked = false
	_host_connect_pending = false
	_clear_vote_ui_state()
	_status_label.text = "Connected to %s" % _joined_address
	Net.send_hello()
	if _joined_address != "":
		_remember_recent(_joined_address, _pending_recent_name)
	_refresh_online_state()

func _on_net_disconnected() -> void:
	_countdown_locked = false
	_host_connect_pending = false
	Net.vote_state = {}
	_clear_vote_ui_state()
	SplatOverlay.cancel()
	_status_label.text = "connection lost"
	_refresh_online_state()

func _on_net_failed() -> void:
	_countdown_locked = false
	SplatOverlay.cancel()
	if _host_connect_pending:
		return  # retried from _process until deadline
	_status_label.text = "connection failed — start the server (port %d) and press JOIN again" % DEFAULT_PORT
	_refresh_online_state()

func _join_address(address: String, display_name := "") -> void:
	_url_edit.text = address
	if _name_edit.text.strip_edges() == "":
		_name_edit.text = _load_name() if _load_name() != "" else GameFlow.player_name
	_connect_to_server(address, "", display_name)

func _on_net_message(msg: Dictionary) -> void:
	match String(msg.get("t", "")):
		Protocol.WELCOME:
			if bool(msg.get("spectator", false)):
				GameFlow.online = true
				GameFlow.spectator = true
				GameFlow.map_id = String(msg.get("map_id", GameFlow.map_id))
				_host_connect_pending = false
				_status_label.text = "joining as spectator..."
				get_tree().call_deferred("change_scene_to_file",
					"res://scenes/game.tscn")
				return
			if _host_popup != null and _host_popup.visible:
				_host_popup.visible = false
				_online_popup.visible = true
				_update_blocker()
		Protocol.LOBBY_STATE:
			_pending_recent_name = String(msg.get("server_name", _pending_recent_name))
			if _joined_address != "":
				_remember_recent(_joined_address, _pending_recent_name)
			_refresh_online_state()
		Protocol.COUNTDOWN:
			if bool(msg.get("results", false)):
				# Results-screen auto-ready countdown belongs to the game
				# scene HUD, not the lobby countdown overlay.
				pass
			else:
				var secs := int(msg.get("seconds", 0))
				_countdown_locked = secs > 0
				if secs > 0:
					SplatOverlay.show_countdown(secs)
				else:
					SplatOverlay.cancel()
				_status_label.text = ("match starting in %d..." % secs) \
					if secs > 0 else "start cancelled"
		Protocol.START:
			GameFlow.online = true
			# A host force-start may have demoted us to spectator for this
			# match; enter the game scene in spectator mode in that case.
			GameFlow.spectator = Net.is_spectator
			GameFlow.map_id = String(msg.get("map_id", GameFlow.map_id))
			_countdown_locked = false
			_status_label.text = "match starting..."
			if SplatOverlay.is_active():
				SplatOverlay.reveal_scene("res://scenes/game.tscn")
			else:
				get_tree().call_deferred("change_scene_to_file",
					"res://scenes/game.tscn")
		Protocol.VOTE_STATE:
			_on_vote_state(msg)
		Protocol.SHUT_DOWN:
			_countdown_locked = false
			_clear_vote_ui_state()
			SplatOverlay.cancel()
			_status_label.text = String(msg.get("reason", "server closed the match"))
		_:
			pass
	_refresh_online_state()

## 16x16 checkbox glyph: 2 px border box plus check strokes, drawn in
## `ink` so it reads on dark rows and on the inverted self-row.
func _box_icon(ink: Color, checked: bool) -> ImageTexture:
	var key := "%s_%s" % [ink.to_html(), checked]
	if _icon_cache.has(key):
		return _icon_cache[key]
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			if x < 2 or x >= 14 or y < 2 or y >= 14:
				img.set_pixel(x, y, ink)
	if checked:
		for t in 4:
			img.set_pixel(4 + t, 8 + t, ink)
			img.set_pixel(4 + t, 9 + t, ink)
		for t in 8:
			img.set_pixel(7 + t, 11 - t, ink)
			img.set_pixel(7 + t, 10 - t, ink)
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex

func _sync_lobby_settings() -> void:
	if _lobby_map_option == null:
		return
	_syncing_lobby_settings = true
	var st: Dictionary = Net.lobby_state
	var map_id := String(st.get("map_id", GameFlow.map_id))
	var defs: Array = Maps.choices()
	for i in defs.size():
		if String(defs[i].get("id", "")) == map_id:
			_lobby_map_option.select(i)
			break
	var rs := int(st.get("round_seconds", 600))
	for i in TIMER_CHOICES.size():
		if int(TIMER_CHOICES[i]) == rs:
			_lobby_timer_option.select(i)
			break
	var bots := clampi(int(st.get("bot_count", 0)), 0, 23)
	_lobby_bots_option.select(bots)
	var voting_on := bool(st.get("voting_enabled", true))
	_lobby_voting_cb.button_pressed = voting_on
	var host := Net.is_host
	_lobby_voting_cb.disabled = not host
	var vote_active := bool(Net.vote_state.get("active", false))
	var can_suggest := not host and Net.is_open() and not Net.is_spectator \
		and voting_on and not vote_active and not _countdown_locked
	var disable_controls := not host and not can_suggest
	_lobby_map_option.disabled = disable_controls
	_lobby_timer_option.disabled = disable_controls
	_lobby_bots_option.disabled = disable_controls
	if _lobby_reset_scores_btn != null:
		_lobby_reset_scores_btn.visible = host
		_lobby_reset_scores_btn.disabled = not host or _countdown_locked \
			or not Net.is_open() or Net.is_spectator
	var timer_txt := "Unlimited" if rs == 0 else "%d min" % int(rs / 60)
	var vote_txt := "ON" if voting_on else "OFF"
	var map_name := Maps.display_name(map_id)
	_lobby_settings_label.text = ("HOST SETTINGS — %s · %s · %s · VOTING %s" % [
		String(st.get("server_name", "Spectrum Server")), map_name, timer_txt,
		vote_txt]) if host else ("ROOM — %s · %s · %s · VOTING %s" % [
		String(st.get("server_name", "Spectrum Server")), map_name, timer_txt,
		vote_txt])
	_syncing_lobby_settings = false

func _ensure_reset_scores_confirm() -> ConfirmationDialog:
	if _reset_scores_confirm == null:
		_reset_scores_confirm = ConfirmationDialog.new()
		_reset_scores_confirm.name = "ResetScoresConfirm"
		_reset_scores_confirm.title = "Reset Scores?"
		_reset_scores_confirm.ok_button_text = "Reset Scores"
		_reset_scores_confirm.cancel_button_text = "Cancel"
		_reset_scores_confirm.dialog_text = \
			"Reset every player's match and total scores to zero?"
		_reset_scores_confirm.confirmed.connect(_confirm_reset_scores)
		add_child(_reset_scores_confirm)
	return _reset_scores_confirm

func _request_reset_scores() -> void:
	if not Net.is_open() or not Net.is_host or _countdown_locked:
		return
	_ensure_reset_scores_confirm().popup_centered()

func _confirm_reset_scores() -> void:
	if not Net.is_open() or not Net.is_host or _countdown_locked:
		return
	Net.send_reset_scores()
	_status_label.text = "All scores reset to zero"
	_status_label.add_theme_color_override("font_color", ACCENT)

func _lobby_settings_changed() -> void:
	if _syncing_lobby_settings or not Net.is_host:
		return
	var defs: Array = Maps.choices()
	var mi: int = _lobby_map_option.selected
	var map_id := String(defs[mi].get("id", GameFlow.map_id)) \
		if mi >= 0 and mi < defs.size() else GameFlow.map_id
	var ti: int = _lobby_timer_option.selected
	var round_s: int = int(TIMER_CHOICES[ti]) if ti >= 0 \
		and ti < TIMER_CHOICES.size() else 600
	var bots := 0
	if _lobby_bots_option != null:
		bots = clampi(_lobby_bots_option.selected, 0, 23)
	var voting := true
	if _lobby_voting_cb != null:
		voting = _lobby_voting_cb.button_pressed
	Net.send_host_settings(map_id, "color_war", round_s, bots, voting)

func _set_ready(ready: bool) -> void:
	if _countdown_locked:
		return
	Net.is_ready = ready
	# Optimistic local echo: the rebuild triggered right below reads our
	# roster row, which still holds the pre-click state until the server's
	# ROSTER echo arrives — without this the row snaps back and the click
	# reads as "nothing happened" (author report). The echo confirms or
	# corrects the optimistic value a moment later.
	for row in Net.roster:
		if int(row.get("ws", -2)) == Net.my_ws_id:
			row["ready"] = ready
	Net.send_ready()
	_refresh_online_state()

func _toggle_ready() -> void:
	_set_ready(not Net.is_ready)

func _leave() -> void:
	var hosting: bool = Net.is_client_hosting()
	if hosting:
		var others := 0
		for row in Net.roster:
			var ws := int(row.get("ws", -2))
			if ws >= 0 and ws != Net.my_ws_id:
				others += 1
		if others > 0:
			if _host_leave_confirm == null:
				_host_leave_confirm = ConfirmationDialog.new()
				_host_leave_confirm.title = "End Hosting Session?"
				_host_leave_confirm.ok_button_text = "End Session"
				_host_leave_confirm.cancel_button_text = "Cancel"
				_host_leave_confirm.confirmed.connect(func() -> void: _do_leave())
				add_child(_host_leave_confirm)
			_host_leave_confirm.dialog_text = "Returning to the main menu will end the hosting session — %d players are currently connected." % others
			_host_leave_confirm.popup_centered()
			return
	_do_leave()

func _do_leave() -> void:
	Net.vote_state = {}
	_clear_vote_ui_state()
	SplatOverlay.cancel()
	if Net.is_client_hosting():
		Net.request_host_stop()
	Net.close()
	_status_label.text = ""
	_refresh_online_state()

func _refresh_lobby() -> void:
	if not _online_popup.visible:
		return
	# The ready label only flips once the connection is open: a disabled
	# button reading UNREADY while offline reads as a bug.
	var is_host := Net.is_open() and Net.is_host
	_start_button.visible = is_host
	_start_button.disabled = not (is_host and not _countdown_locked \
		and _host_can_force_start())
	if Net.is_spectator:
		_ready_button.text = "SPECTATING"
		_ready_button.disabled = true
	else:
		_ready_button.text = "UNREADY" if (Net.is_open() and Net.is_ready) else "READY"
		_ready_button.disabled = not Net.is_open() or _countdown_locked
	# Roster: me first, then by id. Scrollable list, one checkbox per
	# player (checked = ready); only my own box is interactive.
	var rows: Array = Net.roster.duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_me := int(a.get("ws", -2)) == Net.my_ws_id
		var b_me := int(b.get("ws", -2)) == Net.my_ws_id
		if a_me != b_me:
			return a_me
		return int(a.get("id", 0)) < int(b.get("id", 0)))
	for child in _roster_list.get_children():
		child.queue_free()
	var palette := GameConfig.new()
	var ready_count := 0
	var active_count := 0
	for row in rows:
		if bool(row.get("spectator", false)):
			var srow := CheckBox.new()
			srow.text = "%s  (spectating)" % String(row.get("name", "?"))
			_style_settings_checkbox(srow)
			srow.disabled = true
			_roster_list.add_child(srow)
			continue
		active_count += 1
		if bool(row.get("ready", false)):
			ready_count += 1
		var cb := CheckBox.new()
		var who := String(row.get("name", "?"))
		if bool(row.get("host", false)):
			who += "  ★ HOST"
		cb.text = who
		cb.button_pressed = bool(row.get("ready", false))
		var mine := int(row.get("ws", -2)) == Net.my_ws_id
		cb.disabled = not mine
		var col := palette.palette_color(int(row.get("color", 0)))
		# The theme's unchecked box is near-invisible on disabled rows, so
		# ready state disappeared for waiting players. Draw our own glyph:
		# box always visible, checked when ready, in ink that contrasts
		# with the row (adaptive ink on the inverted self-row, a
		# lightened player colour elsewhere — dark swatches stay legible).
		var ink := ThemeKit.contrast_ink(col) if mine \
			else ThemeKit.readable(col)
		cb.add_theme_icon_override("checked", _box_icon(ink, true))
		cb.add_theme_icon_override("unchecked", _box_icon(ink, false))
		cb.add_theme_icon_override("checked_disabled", _box_icon(ink, true))
		cb.add_theme_icon_override("unchecked_disabled", _box_icon(ink, false))
		if mine:
			# Inverted row: black text on the player's colour background,
			# so "which row is me" reads at a glance.
			var sb := StyleBoxFlat.new()
			sb.bg_color = col
			sb.set_corner_radius_all(4)
			sb.set_content_margin_all(4)
			for st in ["normal", "hover", "pressed", "focus"]:
				cb.add_theme_stylebox_override(st, sb)
			for fc in ["font_color", "font_hover_color",
					"font_pressed_color", "font_focus_color",
					"font_disabled_color"]:
				cb.add_theme_color_override(fc, Color.BLACK)
		else:
			# Every other player keeps their starting colour as text:
			# disabled rows take font_disabled_color, so override that
			# too (the old bug: only the enabled self-row showed colour).
			for fc in ["font_color", "font_hover_color",
					"font_pressed_color", "font_focus_color",
					"font_disabled_color"]:
				cb.add_theme_color_override(fc, col)
		if mine:
			cb.toggled.connect(func(p: bool) -> void: _set_ready(p))
		_roster_list.add_child(cb)
	_ready_count.text = "%d/%d players ready" % [ready_count, active_count]
	_sync_lobby_settings()
