class_name GameHUD
extends CanvasLayer

const BuildInfo := preload("res://scripts/build_info.gd")
## The in-match HUD (Phase 1): scoreboard, color board, streak display with
## bonus flashes, powerup indicator, reticle, results overlay, and
## the version label (ADR-0012).
##
## Built entirely in code (like the rest of the Phase 1 scene) and polled
## from the authoritative match state — no per-frame allocation churn: the
## lists rebuild at 5 Hz, everything else updates on change.

const PANEL_COLOR := ThemeKit.PANEL_SOFT
const TEXT_COLOR := ThemeKit.TEXT
const DIM_TEXT_COLOR := ThemeKit.TEXT_DIM
const ACCENT_COLOR := ThemeKit.ACCENT
const HITMARKER_TIME := 0.16
const CROSSHAIR_MODES := ["t", "plus", "dot", "none"]
const CROSSHAIR_NAMES := ["T", "PLUS", "DOT", "NONE"]

class Hitmarker:
	extends Control
	var color := Color.WHITE
	func _draw() -> void:
		var c := Vector2(18, 18)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 5.0, c + d * 11.0, color, 2.0, true)
		draw_circle(c, 1.4, color)

## Selectable centre-screen crosshair: drop-compensating T, classic plus,
## single dot, or none. Drawn with a subtle dark halo so it reads on bright
## surfaces and painted walls.
class Reticle:
	extends Control
	var mode := "t"
	var color := Color.WHITE
	const HALO := Color(0.0, 0.0, 0.0, 0.42)

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _stroke(a: Vector2, b: Vector2, width := 2.0) -> void:
		draw_line(a, b, HALO, width + 2.4, true)
		draw_line(a, b, color, width, true)

	func _dot(c: Vector2, radius: float, halo_radius: float) -> void:
		draw_circle(c, halo_radius, HALO)
		draw_circle(c, radius, color)

	func _draw() -> void:
		if mode == "none":
			return
		var c := size * 0.5
		match mode:
			"dot":
				_dot(c, 2.6, 4.8)
			"plus":
				_stroke(c + Vector2(-11, 0), c + Vector2(11, 0), 2.4)
				_stroke(c + Vector2(0, -11), c + Vector2(0, 11), 2.4)
			_:
				# Refined T drop reticle: horizon wings + centre point, a clean
				# vertical stalk and two narrower ballistic-drop bars.
				_stroke(c + Vector2(-19, 0), c + Vector2(-6, 0), 2.2)
				_stroke(c + Vector2(6, 0), c + Vector2(19, 0), 2.2)
				_stroke(c + Vector2(0, 3), c + Vector2(0, 36), 2.0)
				_stroke(c + Vector2(-11, 18), c + Vector2(-3.4, 18), 2.0)
				_stroke(c + Vector2(3.4, 18), c + Vector2(11, 18), 2.0)
				_stroke(c + Vector2(-6.5, 36), c + Vector2(-2.6, 36), 1.8)
				_stroke(c + Vector2(2.6, 36), c + Vector2(6.5, 36), 1.8)
				_dot(c, 2.2, 4.2)

var _game: Node3D

var _score_panel: PanelContainer
## TAB toggles the persistent info HUD (score / colours / version) and
## updates the saved GameSettings.scores_visible value.
var _hud_hidden := false
var _spectating := false
var _score_box: VBoxContainer
var _color_panel: PanelContainer
var _color_pie: PieChart
var _results_shown := false
var _streak_label: Label
var _bonus_label: Label
var _powerup_label: Label
var _reticle: Reticle
var _results_overlay: Control
var _results_scroll: ScrollContainer
var _results_box: VBoxContainer
var _results_rows: VBoxContainer
var _results_lobby_btn: Button
var _results_again_btn: Button
var _results_title: Label
var _results_winner: Label
var _results_auto_ready_label: Label
var _results_auto_ready_time := 0
var _results_auto_ready_remaining := 0.0
var _results_auto_ready_armed := false
var _results_chart_holder: Control
var _version_label: Label

var _list_timer := 0.0
var _last_streak := -1
var _bonus_flash_timer := 0.0
const STREAK_FLASH_SECONDS := 2.2
var _streak_flash_timer := 0.0
var _last_powerup_text := ""
var _click_hint: Label
var _hint_timer := 10.0
var _last_reticle_color := Color.WHITE
var _crosshair_label: Label
var _crosshair_toast_timer := 0.0
var _score_sig := ""
var _color_sig := ""
var _timer_label: Label
var _host_leave_dialog: ConfirmationDialog
var _hitmarker: Hitmarker
var _hitmarker_timer := 0.0
var _damage_flash: ColorRect
var _damage_material: ShaderMaterial
var _damage_alpha := 0.0

func setup(game: Node3D) -> void:
	_game = game

func _ready() -> void:
	layer = 10
	_spectating = GameFlow.online and GameFlow.spectator
	_hud_hidden = not GameSettings.scores_visible
	_build_scoreboard()
	_build_colorboard()
	_build_center_hud()
	_build_reticle()
	_build_feedback()
	_build_results_overlay()
	_build_version_label()
	_build_click_hint()
	_apply_hud_visibility()
	if not GameSettings.changed.is_connected(_on_setting_changed):
		GameSettings.changed.connect(_on_setting_changed)

func _unhandled_input(event: InputEvent) -> void:
	if GameFlow.settings_open:
		return
	# First click captures the mouse (web pointer lock needs a gesture) —
	# the hint has done its job.
	if event is InputEventMouseButton and event.pressed:
		_click_hint.visible = false
	# TAB toggles the persistent info HUD and syncs the saved setting.
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_TAB:
		if not _results_shown:
			_hud_hidden = not _hud_hidden
			_apply_hud_visibility()
			GameSettings.set_scores_visible(not _hud_hidden)
	# X cycles crosshair style: T drop -> plus -> dot -> none.
	if event.is_action_pressed("crosshair_toggle") \
			and not (event is InputEventKey and event.echo):
		_cycle_crosshair()

# ------------------------------------------------------------------ builder --

func _panel(anchor_preset: int, pos: Vector2, margin: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.anchor_right = 0.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = PANEL_COLOR
	bg.corner_radius_top_left = 6
	bg.corner_radius_top_right = 6
	bg.corner_radius_bottom_left = 6
	bg.corner_radius_bottom_right = 6
	bg.content_margin_left = 10
	bg.content_margin_right = 10
	bg.content_margin_top = 8
	bg.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", bg)
	add_child(p)
	return p

func _build_scoreboard() -> void:
	_score_panel = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = PANEL_COLOR
	bg.corner_radius_top_left = 6
	bg.corner_radius_top_right = 6
	bg.corner_radius_bottom_left = 6
	bg.corner_radius_bottom_right = 6
	bg.content_margin_left = 10
	bg.content_margin_right = 12
	bg.content_margin_top = 8
	bg.content_margin_bottom = 8
	_score_panel.add_theme_stylebox_override("panel", bg)
	_score_panel.position = Vector2(16, 16)
	add_child(_score_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Box"
	_score_panel.add_child(vbox)

	var title := Label.new()
	title.text = "SCORE"
	title.add_theme_color_override("font_color", ACCENT_COLOR)
	title.add_theme_font_size_override("font_size", 16)
	vbox.add_child(title)

	_score_box = VBoxContainer.new()
	vbox.add_child(_score_box)

func _build_colorboard() -> void:
	_color_panel = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = PANEL_COLOR
	bg.corner_radius_top_left = 6
	bg.corner_radius_top_right = 6
	bg.corner_radius_bottom_left = 6
	bg.corner_radius_bottom_right = 6
	bg.content_margin_left = 10
	bg.content_margin_right = 12
	bg.content_margin_top = 8
	bg.content_margin_bottom = 8
	_color_panel.add_theme_stylebox_override("panel", bg)
	_color_panel.position = Vector2(1280 - 170, 16)  # top-right (1280 base)
	add_child(_color_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "Box"
	_color_panel.add_child(vbox)

	var title := Label.new()
	title.text = "COLORS"
	title.add_theme_color_override("font_color", ACCENT_COLOR)
	title.add_theme_font_size_override("font_size", 16)
	vbox.add_child(title)

	# Live pie chart of the colour distribution (author request): slices
	# grow/shrink as players get painted into other colours.
	_color_pie = PieChart.new()
	_color_pie.custom_minimum_size = Vector2(146, 146)
	_color_pie.size = Vector2(146, 146)
	vbox.add_child(_color_pie)

func _build_center_hud() -> void:
	# Streak (bottom center, above the reticle zone).
	_streak_label = Label.new()
	_streak_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_streak_label.add_theme_font_size_override("font_size", 22)
	_streak_label.add_theme_color_override("font_color", ACCENT_COLOR)
	_streak_label.visible = false
	add_child(_streak_label)
	_streak_label.position = Vector2(0, 640)
	_streak_label.size = Vector2(1280, 32)

	# Bonus flash (above the streak).
	_bonus_label = Label.new()
	_bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bonus_label.add_theme_font_size_override("font_size", 26)
	_bonus_label.add_theme_color_override("font_color", Color("#f6c65e"))
	_bonus_label.visible = false
	add_child(_bonus_label)
	_bonus_label.position = Vector2(0, 600)
	_bonus_label.size = Vector2(1280, 36)

	# Brief crosshair-change notice (X cycles styles).
	_crosshair_label = Label.new()
	_crosshair_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair_label.add_theme_font_size_override("font_size", 16)
	_crosshair_label.add_theme_color_override("font_color", TEXT_COLOR)
	_crosshair_label.position = Vector2(0, 408)
	_crosshair_label.size = Vector2(1280, 24)
	_crosshair_label.visible = false
	_crosshair_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair_label)

	# Round timer (top centre).
	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 22)
	_timer_label.add_theme_color_override("font_color", TEXT_COLOR)
	_timer_label.position = Vector2(0, 16)
	_timer_label.size = Vector2(1280, 30)
	_timer_label.visible = false
	add_child(_timer_label)

	# Powerup indicator (bottom left).
	_powerup_label = Label.new()
	_powerup_label.add_theme_font_size_override("font_size", 18)
	_powerup_label.add_theme_color_override("font_color", TEXT_COLOR)
	_powerup_label.visible = false
	add_child(_powerup_label)
	_powerup_label.position = Vector2(16, 680)
	_powerup_label.size = Vector2(400, 28)

func _build_reticle() -> void:
	_reticle = Reticle.new()
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reticle)
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_apply_crosshair_mode(false)

func _cycle_crosshair() -> void:
	if _spectating:
		return
	GameSettings.cycle_crosshair()
	_apply_crosshair_mode(true)

func _apply_crosshair_mode(show_toast: bool) -> void:
	if _reticle == null:
		return
	var idx := clampi(GameSettings.crosshair_index, 0, CROSSHAIR_MODES.size() - 1)
	var mode: String = CROSSHAIR_MODES[idx]
	_reticle.mode = mode
	_reticle.visible = mode != "none" and not _spectating
	_reticle.queue_redraw()
	if _spectating:
		if _crosshair_label != null:
			_crosshair_label.visible = false
		_crosshair_toast_timer = 0.0
	elif show_toast and _crosshair_label != null:
		_crosshair_label.text = "CROSSHAIR: %s" % CROSSHAIR_NAMES[idx]
		_crosshair_label.visible = true
		_crosshair_label.modulate.a = 1.0
		_crosshair_toast_timer = 1.4

func set_spectating(value: bool) -> void:
	_spectating = value
	if _spectating:
		if _hitmarker != null:
			_hitmarker.visible = false
		_hitmarker_timer = 0.0
	_apply_crosshair_mode(false)

func _on_setting_changed(key: String) -> void:
	if key == "crosshair":
		_apply_crosshair_mode(false)
	elif key == "scores":
		_hud_hidden = not GameSettings.scores_visible
		_apply_hud_visibility()

func _build_feedback() -> void:
	_damage_flash = ColorRect.new()
	_damage_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_flash.color = Color.WHITE
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 paint_color : source_color = vec4(1.0, 0.12, 0.08, 1.0);
uniform float strength = 0.0;
void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv * vec2(1.0, 0.78));
	float ang = atan(uv.y, uv.x);
	float wob = 0.055 * sin(ang * 5.0) + 0.035 * sin(ang * 11.0 + 1.7);
	float edge = smoothstep(0.27 + wob, 0.72 + wob, d);
	float drops = smoothstep(0.86, 0.97, abs(sin(ang * 9.0 + sin(ang * 3.0) * 1.4)))
		* smoothstep(0.34, 0.58, d);
	float alpha = clamp((edge * 0.95 + drops * 0.45 + 0.18) * strength, 0.0, 0.88);
	vec3 col = mix(paint_color.rgb, vec3(1.0), 0.16);
	COLOR = vec4(col, alpha);
}
"""
	_damage_material = ShaderMaterial.new()
	_damage_material.shader = sh
	_damage_material.set_shader_parameter("paint_color", Color(1.0, 0.12, 0.08))
	_damage_material.set_shader_parameter("strength", 0.0)
	_damage_flash.material = _damage_material
	add_child(_damage_flash)
	_hitmarker = Hitmarker.new()
	_hitmarker.position = Vector2(640 - 18, 360 - 18)
	_hitmarker.size = Vector2(36, 36)
	_hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hitmarker.visible = false
	add_child(_hitmarker)

func show_hitmarker(bonus := false) -> void:
	if _hitmarker == null or _spectating:
		return
	_hitmarker.color = Color(1.0, 0.78, 0.3) if bonus else Color(1, 1, 1)
	_hitmarker.visible = true
	_hitmarker.modulate.a = 1.0
	_hitmarker.queue_redraw()
	_hitmarker_timer = HITMARKER_TIME

## Full-screen paint-coloured hit splash (ADR-0018): edge-heavy splat
## vignette with droplets, lasting the 0.5 s colour-lock window.
func show_damage_flash(color := Color(1.0, 0.12, 0.08)) -> void:
	_damage_alpha = maxf(_damage_alpha, 1.0)
	if _damage_material != null:
		_damage_material.set_shader_parameter("paint_color", color)
		_damage_material.set_shader_parameter("strength", _damage_alpha)

func _update_feedback(delta: float) -> void:
	if _hitmarker_timer > 0.0:
		_hitmarker_timer -= delta
		if _hitmarker != null:
			_hitmarker.modulate.a = clampf(_hitmarker_timer / HITMARKER_TIME, 0.0, 1.0)
			if _hitmarker_timer <= 0.0:
				_hitmarker.visible = false
	if _damage_alpha > 0.0:
		_damage_alpha = maxf(0.0, _damage_alpha - delta / 0.55)
		if _damage_material != null:
			_damage_material.set_shader_parameter("strength", _damage_alpha)

## Rounded flat stylebox for scrollbar track/grabber states.
func _scrollbar_box(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(6)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.02, 0.05, 0.09, 0.9)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb

func _build_results_overlay() -> void:
	_results_overlay = _make_fullscreen_overlay()
	# Persistent fixed-height column: title, winner, scrollable scoreboard,
	# chart and action buttons. Only the score rows scroll, so long standings
	# (up to 24 players) never push the chart or buttons off screen.
	var margin := MarginContainer.new()
	margin.name = "ResultsMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_results_overlay.add_child(margin)

	_results_box = VBoxContainer.new()
	_results_box.name = "ResultsColumn"
	_results_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results_box.add_theme_constant_override("separation", 6)
	margin.add_child(_results_box)

	_results_title = Label.new()
	_results_title.name = "Title"
	_results_title.text = "MATCH OVER!"
	_results_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_title.add_theme_font_size_override("font_size", 52)
	_results_title.add_theme_color_override("font_color", ACCENT_COLOR)
	_results_box.add_child(_results_title)

	_results_winner = Label.new()
	_results_winner.name = "Winner"
	_results_winner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_winner.add_theme_font_size_override("font_size", 30)
	_results_winner.add_theme_color_override("font_color", TEXT_COLOR)
	_results_box.add_child(_results_winner)

	_results_auto_ready_label = Label.new()
	_results_auto_ready_label.name = "AutoReadyCountdown"
	_results_auto_ready_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_auto_ready_label.add_theme_font_size_override("font_size", 16)
	_results_auto_ready_label.add_theme_color_override("font_color", ACCENT_COLOR)
	_results_auto_ready_label.visible = false
	_results_box.add_child(_results_auto_ready_label)

	# Scrollable player scores panel with fixed MATCH / TOTAL column headers.
	var panel := PanelContainer.new()
	panel.name = "ScorePanel"
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(600, 120)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.025, 0.04, 0.065, 0.78)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 12
	sb.content_margin_right = 16
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)
	_results_box.add_child(panel)

	var panel_box := VBoxContainer.new()
	panel_box.name = "ScorePanelBox"
	panel_box.add_theme_constant_override("separation", 2)
	panel.add_child(panel_box)

	var header := HBoxContainer.new()
	header.name = "ScoreHeader"
	header.custom_minimum_size = Vector2(0, 20)
	header.add_theme_constant_override("separation", 8)
	panel_box.add_child(header)
	var swatch_hdr := Control.new()
	swatch_hdr.custom_minimum_size = Vector2(16, 0)
	header.add_child(swatch_hdr)
	var rank_hdr := Control.new()
	rank_hdr.custom_minimum_size = Vector2(32, 0)
	header.add_child(rank_hdr)
	var player_hdr := Label.new()
	player_hdr.name = "PlayerHeader"
	player_hdr.text = "PLAYER"
	player_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_hdr.add_theme_font_size_override("font_size", 12)
	player_hdr.add_theme_color_override("font_color", ACCENT_COLOR)
	header.add_child(player_hdr)
	var match_hdr := Label.new()
	match_hdr.name = "MatchScoreHeader"
	match_hdr.text = "MATCH SCORE"
	match_hdr.custom_minimum_size = Vector2(96, 0)
	match_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	match_hdr.add_theme_font_size_override("font_size", 12)
	match_hdr.add_theme_color_override("font_color", ACCENT_COLOR)
	header.add_child(match_hdr)
	var total_hdr := Label.new()
	total_hdr.name = "TotalScoreHeader"
	total_hdr.text = "TOTAL SCORE"
	total_hdr.custom_minimum_size = Vector2(104, 0)
	total_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	total_hdr.add_theme_font_size_override("font_size", 12)
	total_hdr.add_theme_color_override("font_color", ACCENT_COLOR)
	header.add_child(total_hdr)
	var gutter_hdr := Control.new()
	gutter_hdr.custom_minimum_size = Vector2(12, 0)
	header.add_child(gutter_hdr)

	_results_scroll = ScrollContainer.new()
	_results_scroll.name = "ScoreScroll"
	_results_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_results_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_results_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results_scroll.follow_focus = true
	_results_scroll.focus_mode = Control.FOCUS_ALL
	panel_box.add_child(_results_scroll)

	_results_rows = VBoxContainer.new()
	_results_rows.name = "ScoreRows"
	_results_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_rows.custom_minimum_size = Vector2(0, 0)
	_results_rows.add_theme_constant_override("separation", 2)
	_results_scroll.add_child(_results_rows)

	# Visible scrollbar beside the rows, not over them. Godot sizes the bar
	# from its styleboxes' minimum width, so give every state a 12 px min plus
	# the 2 px border on each side (total 16 px); the scroll rows reserve the
	# same width on the right so scores never touch the bar.
	var scrollbar := _results_scroll.get_v_scroll_bar()
	scrollbar.add_theme_stylebox_override("scroll",
		_scrollbar_box(Color(0.20, 0.28, 0.38, 0.88)))
	scrollbar.add_theme_stylebox_override("scroll_focus",
		_scrollbar_box(Color(0.20, 0.28, 0.38, 0.88)))
	scrollbar.add_theme_stylebox_override("grabber",
		_scrollbar_box(ACCENT_COLOR))
	scrollbar.add_theme_stylebox_override("grabber_highlight",
		_scrollbar_box(Color(0.68, 0.95, 1.0, 1.0)))
	scrollbar.add_theme_stylebox_override("grabber_pressed",
		_scrollbar_box(Color(0.44, 0.82, 0.94, 1.0)))

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4)
	_results_box.add_child(spacer)

	# Line chart of each colour's share over the match (author request).
	var chart_title := Label.new()
	chart_title.text = "COLOUR SHARE OVER THE MATCH"
	chart_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chart_title.add_theme_color_override("font_color", ACCENT_COLOR)
	chart_title.add_theme_font_size_override("font_size", 14)
	_results_box.add_child(chart_title)

	_results_chart_holder = Control.new()
	_results_chart_holder.name = "ChartHolder"
	_results_chart_holder.custom_minimum_size = Vector2(420, 138)
	_results_chart_holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_results_box.add_child(_results_chart_holder)

	var buttons := HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_results_box.add_child(buttons)

	_results_lobby_btn = Button.new()
	_results_lobby_btn.text = "LOBBY"
	_results_lobby_btn.custom_minimum_size = Vector2(150, 42)
	_results_lobby_btn.visible = false
	_results_lobby_btn.pressed.connect(func() -> void:
		# Host-only: return to the lobby without readying, so map/bots/rules
		# can be changed before starting the next countdown.
		Net.send_return(false)
		_game.leave_to_menu(false))
	buttons.add_child(_results_lobby_btn)

	_results_again_btn = Button.new()
	_results_again_btn.text = "READY" if GameFlow.online else "PLAY AGAIN"
	_results_again_btn.custom_minimum_size = Vector2(180, 42)
	_results_again_btn.pressed.connect(func() -> void:
		if GameFlow.online:
			Net.send_return(true)
			_game.leave_to_menu(false)
		else:
			get_tree().call_deferred("change_scene_to_file",
				"res://scenes/game.tscn"))
	buttons.add_child(_results_again_btn)

	var to_menu := Button.new()
	to_menu.text = "MAIN MENU"
	to_menu.custom_minimum_size = Vector2(180, 42)
	to_menu.pressed.connect(func() -> void:
		_request_main_menu())
	buttons.add_child(to_menu)

	_results_overlay.visible = false

func _make_fullscreen_overlay() -> Control:
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	add_child(overlay)
	return overlay

func _build_click_hint() -> void:
	# Web builds need a click for pointer lock; show the hint until the
	# first click (or 10 s).
	_click_hint = Label.new()
	_click_hint.text = "CLICK TO CAPTURE MOUSE   ·   V: CAMERA VIEW   ·   X: CROSSHAIR"
	_click_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_click_hint.add_theme_font_size_override("font_size", 20)
	_click_hint.add_theme_color_override("font_color", TEXT_COLOR)
	_click_hint.position = Vector2(0, 80)
	_click_hint.size = Vector2(1280, 30)
	_click_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_click_hint)

func _build_version_label() -> void:
	_version_label = Label.new()
	var version := str(ProjectSettings.get_setting("application/config/version", "dev"))
	_version_label.text = "Spectrum v%s (dev build %s%s)" % [version,
		BuildInfo.COMMIT, "-dirty" if BuildInfo.DIRTY else ""]
	_version_label.add_theme_font_size_override("font_size", 13)
	_version_label.add_theme_color_override("font_color", DIM_TEXT_COLOR)
	# Wide enough for the commit stamp at font 13 (was clipping).
	_version_label.position = Vector2(1280 - 420, 700)
	_version_label.size = Vector2(404, 20)
	_version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_version_label)

## TAB toggle: the persistent info panels only. Reticle, streak/bonus
## feedback and the overlays stay visible.
func _apply_hud_visibility() -> void:
	var show := not _hud_hidden and not _results_shown
	_score_panel.visible = show
	_color_panel.visible = show
	_version_label.visible = show

# ------------------------------------------------------------------ updates --

func _process(delta: float) -> void:
	if _game == null or _game.get("rules") == null:
		return
	_tick_results_auto_ready(delta)
	_list_timer -= delta
	if _list_timer <= 0.0:
		_list_timer = 0.2
		_update_scoreboard()
		_update_colorboard()
	_update_streak()
	_update_powerup()
	if _bonus_flash_timer > 0.0:
		_bonus_flash_timer -= delta
		if _bonus_flash_timer <= 0.0:
			_bonus_label.visible = false
	if _streak_flash_timer > 0.0:
		_streak_flash_timer -= delta
		if _streak_flash_timer <= 0.0:
			_streak_label.visible = false
	if _crosshair_toast_timer > 0.0:
		_crosshair_toast_timer -= delta
		if _crosshair_toast_timer <= 0.0:
			_crosshair_label.visible = false
		else:
			_crosshair_label.modulate.a = clampf(_crosshair_toast_timer / 0.4, 0.0, 1.0)
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_click_hint.visible = false
	_update_reticle_color()
	_update_timer()
	_update_feedback(delta)

func _update_timer() -> void:
	if _timer_label == null:
		return
	var remaining := -1
	if _game != null and not _results_shown:
		remaining = int(_game.get("time_remaining"))
	if remaining >= 0 and not _results_shown:
		_timer_label.text = "%d:%02d" % [int(remaining / 60), remaining % 60]
		_timer_label.visible = true
	else:
		_timer_label.visible = false

func _update_reticle_color() -> void:
	# The reticle carries the local player's color — your own color is
	# always visible, even in first person.
	var player: Player = _game.player
	if player == null or player.player_state == null:
		return
	var color: Color = ThemeKit.readable(
		_game.rules.palette_color(player.player_state.color_index))
	if color != _last_reticle_color:
		_last_reticle_color = color
		if _reticle != null:
			_reticle.color = color
			_reticle.queue_redraw()

func _update_scoreboard() -> void:
	var rules: MatchRules = _game.rules
	var standings: Array = rules.standings()
	var sig_parts := []
	for p in standings:
		sig_parts.append("%d|%s|%d|%d" % [p.id, p.display_name,
			p.color_index, p.score])
	var sig := ";".join(sig_parts)
	if sig == _score_sig:
		return
	_score_sig = sig
	for child in _score_box.get_children():
		child.queue_free()
	for p in standings:
		# Lobby-list styling: every name reads in its owner's colour;
		# the local player's row is a filled band in their colour with
		# dark text (the swatch and the tofu "→" prefix are gone).
		var col := rules.palette_color(p.color_index)
		var is_local: bool = _game.player != null and p == _game.player.player_state
		var ink := ThemeKit.contrast_ink(col)
		var row := PanelContainer.new()
		if is_local:
			var sb := StyleBoxFlat.new()
			sb.bg_color = col
			sb.set_corner_radius_all(4)
			sb.set_content_margin_all(4)
			row.add_theme_stylebox_override("panel", sb)
		row.custom_minimum_size = Vector2(180, 0)
		_score_box.add_child(row)

		var inner := HBoxContainer.new()
		row.add_child(inner)

		var name_label := Label.new()
		name_label.text = String(p.display_name)
		name_label.add_theme_color_override("font_color",
			ink if is_local else ThemeKit.readable(col))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner.add_child(name_label)

		var score_label := Label.new()
		score_label.text = str(p.score)
		score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		score_label.add_theme_color_override("font_color",
			ink if is_local else TEXT_COLOR)
		inner.add_child(score_label)

func _update_colorboard() -> void:
	var rules: MatchRules = _game.rules
	var counts: Dictionary = rules.color_counts()
	var sig_parts := []
	for ci in counts.keys():
		if int(counts[ci]) > 0:
			sig_parts.append("%d:%d" % [int(ci), int(counts[ci])])
	var sig := ",".join(sig_parts)
	if sig == _color_sig:
		return
	_color_sig = sig
	# Only colors with players, biggest slice first.
	var entries: Array = []
	for color_index in counts.keys():
		if counts[color_index] > 0:
			entries.append([rules.palette_color(int(color_index)),
				float(counts[color_index])])
	entries.sort_custom(func(a: Array, b: Array) -> bool:
		return a[1] > b[1])
	_color_pie.set_slices(entries)

func _update_streak() -> void:
	if _results_shown:
		_streak_label.visible = false
		_bonus_label.visible = false
		_streak_flash_timer = 0.0
		return
	var player: Player = _game.player
	if player == null or player.player_state == null:
		return
	var state = player.player_state
	var streak: int = state.streak
	if streak != _last_streak:
		if streak > _last_streak and streak > 0:
			# Transient notification only: flash on each new streak increment,
			# then let it clear so it never sits permanently on the HUD.
			_streak_label.text = "STREAK ×%d" % streak
			_streak_label.visible = true
			_streak_flash_timer = STREAK_FLASH_SECONDS
			var bonus: int = _game.rules.streak_bonus_for(streak)
			if bonus > 0:
				_bonus_label.text = "STREAK BONUS  +%d" % bonus
				_bonus_label.visible = true
				_bonus_flash_timer = 2.0
		elif streak <= 0:
			_streak_label.visible = false
			_streak_flash_timer = 0.0
		_last_streak = streak

func _update_powerup() -> void:
	var player: Player = _game.player
	if player == null or player.thrower == null or _results_shown:
		if _powerup_label != null:
			_powerup_label.visible = false
		return
	var effect: PowerUpEffect = player.thrower.active_effect
	if effect == null or not effect.is_active():
		_powerup_label.visible = false
		return
	var text := ""
	if effect.is_rapid():
		if effect.exhausted:
			text = "RAPID FIRE — EXHAUSTED"
		else:
			text = "RAPID FIRE  %d balls" % effect.shots_remaining
	else:
		var label := PowerUpEffect.display_name(effect.type)
		if effect.is_kamikaze():
			label += " — MELEE"
		text = "%s  %.1fs" % [label, effect.duration_remaining]
	if text != _last_powerup_text:
		_powerup_label.text = text
		_last_powerup_text = text
	_powerup_label.visible = true

# ------------------------------------------------------------------ overlays --

func _format_number_with_commas(value: int) -> String:
	var negative := value < 0
	var digits := str(absi(value))
	var grouped := ""
	while digits.length() > 3:
		grouped = "," + digits.substr(digits.length() - 3) + grouped
		digits = digits.substr(0, digits.length() - 3)
	grouped = digits + grouped
	return ("-" if negative else "") + grouped

func _format_match_score(value: int) -> String:
	if value < 0:
		return "-" + _format_number_with_commas(absi(value))
	return "+" + _format_number_with_commas(maxi(0, value))

func _format_total_score(value: int) -> String:
	return _format_number_with_commas(value)

func show_results(standings: Array, winner, local_state,
		history: Array = [], online_auto_ready_seconds := 0) -> void:
	set_results_auto_ready_seconds(maxi(0, online_auto_ready_seconds)
		if GameFlow.online else 0)
	# Results buttons need a free cursor on every path (offline + online).
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	# Transient HUD labels must not draw over the dimmed results overlay.
	# _results_shown makes the hide stick: _update_streak runs every frame
	# and would otherwise re-show the streak label right after game over.
	_results_shown = true
	_streak_label.visible = false
	_bonus_label.visible = false
	_streak_flash_timer = 0.0
	_bonus_flash_timer = 0.0
	_crosshair_toast_timer = 0.0
	if _crosshair_label != null:
		_crosshair_label.visible = false
	if _hitmarker != null:
		_hitmarker.visible = false
	if _powerup_label != null:
		_powerup_label.visible = false
	if _click_hint != null:
		_click_hint.visible = false
	if _timer_label != null:
		_timer_label.visible = false
	_apply_hud_visibility()
	_damage_alpha = 0.0
	if _damage_material != null:
		_damage_material.set_shader_parameter("strength", 0.0)

	_results_title.text = "MATCH OVER!"
	if winner != null and local_state != null and winner == local_state:
		_results_winner.text = "YOU WIN!"
	else:
		_results_winner.text = "%s WINS" % (winner.display_name if winner != null else "?")

	# Rebuild the scrollable score rows.
	for child in _results_rows.get_children():
		child.queue_free()
	for i in standings.size():
		var p = standings[i]
		# Row fills the scroll content width but stops short of the scrollbar
		# (content is ~440 px wide with 12 px scrollbar) so scores never
		# collide with the bar.
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 26)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 8)
		_results_rows.add_child(row)

		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(16, 16)
		swatch.color = _game.rules.palette_color(p.color_index)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)

		var rank := Label.new()
		rank.text = "%d." % (i + 1)
		rank.custom_minimum_size = Vector2(32, 0)
		rank.add_theme_color_override("font_color", DIM_TEXT_COLOR)
		row.add_child(rank)

		var name_label := Label.new()
		var is_local: bool = local_state != null and p == local_state
		name_label.text = p.display_name
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_color_override("font_color",
			ACCENT_COLOR if is_local else TEXT_COLOR)
		row.add_child(name_label)

		var score_label := Label.new()
		score_label.name = "MatchScore"
		score_label.text = _format_match_score(p.score)
		score_label.custom_minimum_size = Vector2(96, 0)
		score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		score_label.add_theme_color_override("font_color", TEXT_COLOR)
		row.add_child(score_label)
		var total_label := Label.new()
		total_label.name = "TotalScore"
		total_label.text = _format_total_score(p.total_score)
		total_label.custom_minimum_size = Vector2(104, 0)
		total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		total_label.add_theme_color_override("font_color", ACCENT_COLOR)
		row.add_child(total_label)
		# Right gutter: clearance from the vertical scrollbar.
		var gutter := Control.new()
		gutter.custom_minimum_size = Vector2(12, 0)
		row.add_child(gutter)

	# Rebuild the colour-share chart in its fixed holder.
	for child in _results_chart_holder.get_children():
		child.queue_free()
	var chart := HistoryChart.new()
	chart.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chart.set_history(history, _game.rules.palette_color)
	_results_chart_holder.add_child(chart)

	_results_again_btn.text = "READY" if GameFlow.online else "PLAY AGAIN"
	_results_lobby_btn.visible = GameFlow.online and Net.is_host
	_results_scroll.scroll_vertical = 0
	_results_overlay.visible = true
	# Allow wheel/keyboard scrolling immediately over the score list.
	_results_scroll.call_deferred("grab_focus")

## Results-screen auto-ready countdown (ADR-0020): ticks locally on the
## client for a smooth 30 -> 0 display; the server remains authoritative and
## returns the lobby when its own deadline expires.
func _tick_results_auto_ready(delta: float) -> void:
	if not _results_auto_ready_armed:
		return
	_results_auto_ready_remaining = maxf(0.0,
		_results_auto_ready_remaining - delta)
	var secs := int(ceil(_results_auto_ready_remaining))
	if secs != _results_auto_ready_time:
		_results_auto_ready_time = secs
		_results_auto_ready_label.text = ("AUTO-READY IN %d..." % secs) \
			if secs > 0 else "AUTO-READY NOW..."

func set_results_auto_ready_seconds(seconds: int) -> void:
	if seconds < 0:
		_results_auto_ready_armed = false
		_results_auto_ready_label.visible = false
		_results_auto_ready_time = 0
		_results_auto_ready_remaining = 0.0
		return
	if seconds == 0:
		_results_auto_ready_armed = false
		_results_auto_ready_time = 0
		_results_auto_ready_remaining = 0.0
		_results_auto_ready_label.visible = false
		return
	_results_auto_ready_armed = true
	_results_auto_ready_time = seconds
	_results_auto_ready_remaining = float(seconds)
	_results_auto_ready_label.visible = true
	_results_auto_ready_label.text = "AUTO-READY IN %d..." % _results_auto_ready_time

func _request_main_menu() -> void:
	# A hosting client owns the session: warn before ending it for everyone.
	var hosting: bool = Net.is_client_hosting()
	var others := 0
	if hosting:
		for row in Net.roster:
			var ws := int(row.get("ws", -2))
			if ws >= 0 and ws != Net.my_ws_id:
				others += 1
	if hosting and others > 0:
		if _host_leave_dialog == null:
			_host_leave_dialog = ConfirmationDialog.new()
			_host_leave_dialog.title = "End Hosting Session?"
			_host_leave_dialog.ok_button_text = "End Session"
			_host_leave_dialog.cancel_button_text = "Cancel"
			_host_leave_dialog.confirmed.connect(func() -> void:
				_game.leave_to_menu(true))
			add_child(_host_leave_dialog)
		_host_leave_dialog.dialog_text = "Returning to the main menu will end the hosting session — %d players are currently connected." % others
		_host_leave_dialog.popup_centered()
	else:
		_game.leave_to_menu(true)
