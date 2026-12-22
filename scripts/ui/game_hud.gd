class_name GameHUD
extends CanvasLayer

const BuildInfo := preload("res://scripts/build_info.gd")
## The in-match HUD (Phase 1): scoreboard, color board, streak display with
## bonus flashes, powerup indicator, reticle, pause + results overlays, and
## the version label (ADR-0012).
##
## Built entirely in code (like the rest of the Phase 1 scene) and polled
## from the authoritative match state — no per-frame allocation churn: the
## lists rebuild at 5 Hz, everything else updates on change.

const PANEL_COLOR := Color(0.05, 0.06, 0.08, 0.55)
const TEXT_COLOR := Color(0.92, 0.93, 0.96)
const DIM_TEXT_COLOR := Color(0.65, 0.67, 0.72)
const ACCENT_COLOR := Color(0.55, 0.85, 1.0)

var _game: Node3D

var _score_panel: PanelContainer
## TAB hides the persistent info HUD (score / colours / version) for
## immersion; the reticle and gameplay feedback stay.
## Info HUD (score/colours/version) starts HIDDEN (author); TAB toggles.
var _hud_hidden := true
var _score_box: VBoxContainer
var _color_panel: PanelContainer
var _color_pie: PieChart
var _results_shown := false
var _streak_label: Label
var _bonus_label: Label
var _powerup_label: Label
var _reticle: Control
var _pause_overlay: Control
var _results_overlay: Control
var _results_scroll: ScrollContainer
var _results_box: VBoxContainer
var _version_label: Label

var _list_timer := 0.0
var _last_streak := -1
var _bonus_flash_timer := 0.0
var _last_powerup_text := ""
var _click_hint: Label
var _hint_timer := 10.0
var _reticle_parts: Array = []
var _last_reticle_color := Color.WHITE

func setup(game: Node3D) -> void:
	_game = game

func _ready() -> void:
	layer = 10
	_build_scoreboard()
	_build_colorboard()
	_build_center_hud()
	_build_reticle()
	_build_pause_overlay()
	_build_results_overlay()
	_build_version_label()
	_build_click_hint()

func _unhandled_input(event: InputEvent) -> void:
	# First click captures the mouse (web pointer lock needs a gesture) —
	# the hint has done its job.
	if event is InputEventMouseButton and event.pressed:
		_click_hint.visible = false
	# TAB toggles the persistent info HUD (immersion), author request.
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_TAB:
		_hud_hidden = not _hud_hidden
		_apply_hud_visibility()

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
	_bonus_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	_bonus_label.visible = false
	add_child(_bonus_label)
	_bonus_label.position = Vector2(0, 600)
	_bonus_label.size = Vector2(1280, 36)

	# Powerup indicator (bottom left).
	_powerup_label = Label.new()
	_powerup_label.add_theme_font_size_override("font_size", 18)
	_powerup_label.add_theme_color_override("font_color", TEXT_COLOR)
	_powerup_label.visible = false
	add_child(_powerup_label)
	_powerup_label.position = Vector2(16, 680)
	_powerup_label.size = Vector2(400, 28)

func _build_reticle() -> void:
	# Drop-compensating reticle (author sketch): a center dot on a wide
	# horizon, then narrower horizons stepping down a vertical stalk:
	#
	#   --- * ---
	#       |
	#    -- | --
	#       |
	#     - | -
	#       |
	#
	# Each horizon steps down by ~5-6 m of ballistic drop (equal spacing =
	# equal angular drop = equal distance steps), so putting the horizon
	# that matches the target's range on the target compensates for drop.
	_reticle = Control.new()
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reticle)
	var c := Vector2(1280, 720) / 2.0
	var thick := 2.0
	var step := 18.0
	# Vertical stalk: below the top horizon, through the lower horizons'
	# center gaps (the sketch shows the stalk between each dash pair).
	_reticle_part(c + Vector2(-thick / 2, 2), Vector2(thick, step * 2 + thick - 2))
	# Top horizon: two segments (3 dashes wide) with the dot in the gap.
	_reticle_part(c + Vector2(-12, -thick / 2), Vector2(8, thick))
	_reticle_part(c + Vector2(4, -thick / 2), Vector2(8, thick))
	# Middle horizon (2 dashes), gap for the stalk.
	_reticle_part(c + Vector2(-7, step - thick / 2), Vector2(5, thick))
	_reticle_part(c + Vector2(2, step - thick / 2), Vector2(5, thick))
	# Bottom horizon (1 dash), gap for the stalk.
	_reticle_part(c + Vector2(-4, step * 2 - thick / 2), Vector2(2, thick))
	_reticle_part(c + Vector2(2, step * 2 - thick / 2), Vector2(2, thick))
	# Center dot, proud of the top horizon's bar so it reads as a point.
	_reticle_part(c - Vector2(2, 2), Vector2(4, 4))

func _reticle_part(pos: Vector2, size: Vector2) -> void:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.8)
	r.position = pos
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.add_child(r)
	_reticle_parts.append(r)

func _build_pause_overlay() -> void:
	_pause_overlay = _make_fullscreen_overlay()
	var label := Label.new()
	label.text = "PAUSED\n\nEsc to resume"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 40)
	label.add_theme_color_override("font_color", TEXT_COLOR)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(label)
	_pause_overlay.visible = false

func _build_results_overlay() -> void:
	_results_overlay = _make_fullscreen_overlay()
	# Scrollable results (author report: 21 players' standings pushed the
	# chart and buttons off screen). The scroll container fills the
	# overlay; a centered HBox keeps the narrow content column centered
	# while the VBox inside it takes its natural (possibly tall) height.
	_results_scroll = ScrollContainer.new()
	_results_scroll.name = "Scroll"
	_results_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_results_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_results_overlay.add_child(_results_scroll)
	var center := HBoxContainer.new()
	center.name = "Center"
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	# ScrollContainer does not stretch its child when horizontal scroll is
	# disabled, so the centering row needs an explicit full width or the
	# column sits hard left.
	center.custom_minimum_size = Vector2(1280, 0)
	_results_scroll.add_child(center)
	_results_box = VBoxContainer.new()
	center.add_child(_results_box)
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
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(overlay)
	return overlay

func _build_click_hint() -> void:
	# Web builds need a click for pointer lock; show the hint until the
	# first click (or 10 s).
	_click_hint = Label.new()
	_click_hint.text = "CLICK TO CAPTURE MOUSE   ·   ESC TO PAUSE"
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
	var show := not _hud_hidden
	_score_panel.visible = show
	_color_panel.visible = show
	_version_label.visible = show

# ------------------------------------------------------------------ updates --

func _process(delta: float) -> void:
	if _game == null or _game.get("rules") == null:
		return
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
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_click_hint.visible = false
	_update_reticle_color()

func _update_reticle_color() -> void:
	# The reticle carries the local player's color — your own color is
	# always visible, even in first person.
	var player: Player = _game.player
	if player == null or player.player_state == null:
		return
	var color: Color = _game.rules.palette_color(player.player_state.color_index)
	color = color.lerp(Color.WHITE, 0.35)  # lighten so it reads on bright walls
	if color != _last_reticle_color:
		_last_reticle_color = color
		for part in _reticle_parts:
			(part as ColorRect).color = color

func _update_scoreboard() -> void:
	var rules: MatchRules = _game.rules
	for child in _score_box.get_children():
		child.queue_free()
	var standings: Array = rules.standings()
	for p in standings:
		# Lobby-list styling: every name reads in its owner's colour;
		# the local player's row is a filled band in their colour with
		# dark text (the swatch and the tofu "→" prefix are gone).
		var col := rules.palette_color(p.color_index)
		var is_local: bool = _game.player != null and p == _game.player.player_state
		var ink := Color(0.05, 0.08, 0.1)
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
			ink if is_local else col)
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
		return
	var player: Player = _game.player
	if player == null or player.player_state == null:
		return
	var state = player.player_state
	var streak: int = state.streak
	if streak != _last_streak:
		if _last_streak >= 0 and streak > _last_streak and streak > 0:
			var bonus: int = _game.rules.streak_bonus_for(streak)
			if bonus > 0:
				_bonus_label.text = "STREAK BONUS  +%d" % bonus
				_bonus_label.visible = true
				_bonus_flash_timer = 2.0
		_last_streak = streak
	if streak > 0:
		_streak_label.text = "STREAK ×%d" % streak
		_streak_label.visible = true
	else:
		_streak_label.visible = false

func _update_powerup() -> void:
	var player: Player = _game.player
	if player == null or player.thrower == null:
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
		text = "%s  %.1fs" % [effect.type.to_upper(), effect.duration_remaining]
	if text != _last_powerup_text:
		_powerup_label.text = text
		_last_powerup_text = text
	_powerup_label.visible = true

# ------------------------------------------------------------------ overlays --

func show_pause(paused: bool) -> void:
	_pause_overlay.visible = paused

func show_results(standings: Array, winner, local_state, history: Array = []) -> void:
	for child in _results_box.get_children():
		child.queue_free()
	# Transient HUD labels must not draw over the dimmed results overlay.
	# _results_shown makes the hide stick: _update_streak runs every frame
	# and would otherwise re-show the streak label right after game over.
	_results_shown = true
	_streak_label.visible = false
	_bonus_label.visible = false

	var title := Label.new()
	title.text = "GAME OVER!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", ACCENT_COLOR)
	_results_box.add_child(title)

	var winner_label := Label.new()
	if winner != null and local_state != null and winner == local_state:
		winner_label.text = "YOU WIN!"
	else:
		winner_label.text = "%s WINS" % (winner.display_name if winner != null else "?")
	winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	winner_label.add_theme_font_size_override("font_size", 30)
	winner_label.add_theme_color_override("font_color", TEXT_COLOR)
	_results_box.add_child(winner_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	_results_box.add_child(spacer)

	for i in standings.size():
		var p = standings[i]
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(320, 0)
		_results_box.add_child(row)

		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(16, 16)
		swatch.color = _game.rules.palette_color(p.color_index)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)

		var rank := Label.new()
		rank.text = "%d." % (i + 1)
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
		score_label.text = str(p.score)
		score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		score_label.add_theme_color_override("font_color", TEXT_COLOR)
		row.add_child(score_label)

	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, 16)
	_results_box.add_child(spacer2)

	# Line chart of each colour's share over the match (author request).
	var chart_title := Label.new()
	chart_title.text = "COLOUR SHARE OVER THE MATCH"
	chart_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chart_title.add_theme_color_override("font_color", ACCENT_COLOR)
	chart_title.add_theme_font_size_override("font_size", 14)
	_results_box.add_child(chart_title)

	var chart := HistoryChart.new()
	chart.custom_minimum_size = Vector2(420, 170)
	chart.set_history(history, _game.rules.palette_color)
	_results_box.add_child(chart)

	var spacer3 := Control.new()
	spacer3.custom_minimum_size = Vector2(0, 12)
	_results_box.add_child(spacer3)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_results_box.add_child(buttons)

	var again := Button.new()
	# Online: READY returns everyone to the lobby for the next round
	# (server re-opens the lobby and broadcasts LOBBY to clients still on
	# this screen). Offline keeps the plain reload.
	again.text = "READY" if GameFlow.online else "PLAY AGAIN"
	again.custom_minimum_size = Vector2(180, 44)
	again.pressed.connect(func() -> void:
		get_tree().paused = false
		if GameFlow.online:
			GameFlow.online = false
			Net.send({"t": Protocol.RETURN})
			get_tree().change_scene_to_file("res://scenes/menu.tscn")
		else:
			get_tree().reload_current_scene())
	buttons.add_child(again)

	var to_menu := Button.new()
	to_menu.text = "MAIN MENU"
	to_menu.custom_minimum_size = Vector2(180, 44)
	to_menu.pressed.connect(func() -> void:
		get_tree().paused = false
		# Leave online mode: the menu's PLAY button must not start an
		# online game without a connection.
		GameFlow.online = false
		get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	buttons.add_child(to_menu)

	_results_overlay.visible = true