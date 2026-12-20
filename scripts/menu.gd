extends Control
## Main menu: logo card, SOLO / PLAY ONLINE buttons, and two config
## popups — solo match (bot count) and online (name, server, lobby).
## Menus keep the cursor free (ADR-0012).

const MIN_BOTS := 1
const MAX_BOTS := 31

const ACCENT := Color(0.45, 0.75, 0.95)
const DIM := Color(0.5, 0.52, 0.58)

var _bot_label: Label
var _version_label: Label
var _name_edit: LineEdit
var _url_edit: LineEdit
var _roster_box: VBoxContainer
var _status_label: Label
var _ready_button: Button
var _solo_popup: PanelContainer
var _online_popup: PanelContainer

func _ready() -> void:
	# Menus release the cursor so buttons are clickable.
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_build_ui()
	Net.connected.connect(_on_net_connected)
	Net.disconnected.connect(_on_net_disconnected)
	Net.connection_failed.connect(_on_net_failed)
	Net.message.connect(_on_net_message)

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.055, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := VBoxContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center.grow_vertical = Control.GROW_DIRECTION_BOTH
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 18)
	add_child(center)

	# Logo card in a fixed-size wrapper: a bare TextureRect reports its
	# native texture size as the minimum (1344x756), which overrides
	# custom_minimum_size and stretches the card until the buttons fall
	# off screen (author report). The wrapper Control owns the layout size.
	var logo_box := Control.new()
	logo_box.custom_minimum_size = Vector2(640, 360)  # 1344x756 aspect
	logo_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	center.add_child(logo_box)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/spectrum_title.jpg")
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# TextureRect's minimum size is its native texture size and cannot be
	# shrunk (custom_minimum_size is ignored for it), so sizing the rect
	# down is impossible. Scale the node instead: 640/1344 == 360/756, so
	# the uniform scale fits the art exactly into the 640x360 wrapper and
	# the wrapper (a plain Control) keeps the VBox layout sane.
	logo.position = Vector2.ZERO
	logo.scale = Vector2(640.0 / 1344.0, 360.0 / 756.0)
	logo_box.add_child(logo)

	# Button row overlaid on the logo (author request), slanted to echo
	# the tagline banner. Positioned manually inside the fixed-size logo
	# wrapper: bottom-centre over the drip area, tilted about its middle.
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	row.rotation = deg_to_rad(-8)
	# Containers pivot at their top-left; center the pivot so the tilt
	# doesn't shift the row off-center (button mins: 200+16+240 x 52).
	row.pivot_offset = Vector2(228, 26)
	row.position = Vector2(92, 268)  # (640-456)/2, 360-52-40
	logo_box.add_child(row)

	var solo := Button.new()
	solo.text = "SOLO"
	solo.custom_minimum_size = Vector2(200, 52)
	solo.add_theme_font_size_override("font_size", 22)
	solo.pressed.connect(_open_solo)
	row.add_child(solo)

	var online := Button.new()
	online.text = "PLAY ONLINE"
	online.custom_minimum_size = Vector2(240, 52)
	online.add_theme_font_size_override("font_size", 22)
	online.pressed.connect(_open_online)
	row.add_child(online)

	# Version label (ADR-0012).
	_version_label = Label.new()
	var version := str(ProjectSettings.get_setting("application/config/version", "dev"))
	_version_label.text = "Spectrum v%s (dev build)" % version
	_version_label.add_theme_font_size_override("font_size", 13)
	_version_label.add_theme_color_override("font_color", DIM)
	_version_label.position = Vector2(1280 - 240, 700)
	_version_label.size = Vector2(224, 20)
	_version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_version_label)

	_solo_popup = _build_solo_popup()
	_online_popup = _build_online_popup()

# ---------------------------------------------------------------- popups ----

func _make_popup(title_text: String) -> PanelContainer:
	var popup := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.1, 0.12, 0.97)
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

func _build_solo_popup() -> PanelContainer:
	var popup := _make_popup("SOLO MATCH")
	var box := _popup_box(popup)

	var bot_row := HBoxContainer.new()
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(bot_row)

	var minus := Button.new()
	minus.text = "-"
	minus.custom_minimum_size = Vector2(44, 40)
	minus.pressed.connect(func() -> void: _change_bots(-1))
	bot_row.add_child(minus)

	_bot_label = Label.new()
	_bot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bot_label.custom_minimum_size = Vector2(180, 0)
	_bot_label.add_theme_font_size_override("font_size", 22)
	bot_row.add_child(_bot_label)

	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(44, 40)
	plus.pressed.connect(func() -> void: _change_bots(1))
	bot_row.add_child(plus)
	_update_bot_label()

	var play := Button.new()
	play.text = "PLAY"
	play.custom_minimum_size = Vector2(200, 48)
	play.add_theme_font_size_override("font_size", 20)
	play.pressed.connect(func() -> void:
		GameFlow.online = false
		get_tree().change_scene_to_file("res://scenes/game.tscn"))
	box.add_child(play)

	box.add_child(_close_button())
	return popup

func _build_online_popup() -> PanelContainer:
	var popup := _make_popup("PLAY ONLINE")
	var box := _popup_box(popup)

	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(name_row)
	var name_prompt := Label.new()
	name_prompt.text = "NAME"
	name_prompt.add_theme_color_override("font_color", DIM)
	name_row.add_child(name_prompt)
	_name_edit = LineEdit.new()
	_name_edit.text = GameFlow.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(160, 40)
	name_row.add_child(_name_edit)

	var url_row := HBoxContainer.new()
	url_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(url_row)
	var url_prompt := Label.new()
	url_prompt.text = "SERVER"
	url_prompt.add_theme_color_override("font_color", DIM)
	url_row.add_child(url_prompt)
	_url_edit = LineEdit.new()
	_url_edit.text = GameFlow.server_url
	_url_edit.custom_minimum_size = Vector2(260, 40)
	url_row.add_child(_url_edit)

	var join := Button.new()
	join.text = "JOIN"
	join.custom_minimum_size = Vector2(200, 48)
	join.add_theme_font_size_override("font_size", 20)
	join.pressed.connect(_join)
	box.add_child(join)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 16)
	box.add_child(_status_label)

	_roster_box = VBoxContainer.new()
	box.add_child(_roster_box)

	var lobby_row := HBoxContainer.new()
	lobby_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(lobby_row)
	_ready_button = Button.new()
	_ready_button.text = "READY"
	_ready_button.custom_minimum_size = Vector2(140, 44)
	_ready_button.pressed.connect(_toggle_ready)
	lobby_row.add_child(_ready_button)
	var leave := Button.new()
	leave.text = "LEAVE"
	leave.custom_minimum_size = Vector2(120, 44)
	leave.pressed.connect(_leave)
	lobby_row.add_child(leave)

	box.add_child(_close_button())
	return popup

func _close_button() -> Button:
	var close := Button.new()
	close.text = "CLOSE"
	close.custom_minimum_size = Vector2(120, 40)
	close.pressed.connect(func() -> void:
		_solo_popup.visible = false
		_online_popup.visible = false)
	return close

func _open_solo() -> void:
	_online_popup.visible = false
	_solo_popup.visible = true

func _open_online() -> void:
	_solo_popup.visible = false
	_online_popup.visible = true

# ------------------------------------------------------------ online ------

func _join() -> void:
	GameFlow.server_url = _url_edit.text
	GameFlow.player_name = _name_edit.text
	Net.local_name = GameFlow.player_name
	Net.connect_to_url(GameFlow.server_url)
	_status_label.text = "connecting..."

func _on_net_connected() -> void:
	_status_label.text = "connected"
	Net.send_hello()
	_refresh_lobby()

func _on_net_disconnected() -> void:
	_status_label.text = "connection lost"
	_ready_button.disabled = true

func _on_net_failed() -> void:
	_status_label.text = "connection failed — start the server (port 7899) and press JOIN again"
	_ready_button.disabled = true

func _on_net_message(msg: Dictionary) -> void:
	match String(msg.get("t", "")):
		Protocol.START:
			GameFlow.online = true
			_status_label.text = "match starting..."
			get_tree().change_scene_to_file("res://scenes/game.tscn")
		Protocol.SHUT_DOWN:
			_status_label.text = "server closed the match"
		_:
			pass
	_refresh_lobby()

func _toggle_ready() -> void:
	Net.is_ready = not Net.is_ready
	Net.send_ready()
	_refresh_lobby()

func _leave() -> void:
	Net.close()
	_status_label.text = ""

func _refresh_lobby() -> void:
	if not _online_popup.visible:
		return
	# The ready label only flips once the connection is open: a disabled
	# button reading UNREADY while offline reads as a bug.
	_ready_button.text = "UNREADY" if (Net.is_open() and Net.is_ready) else "READY"
	_ready_button.disabled = not Net.is_open()
	for child in _roster_box.get_children():
		child.queue_free()
	var palette := GameConfig.new()
	for row in Net.roster:
		var label := Label.new()
		var mark := "> " if int(row.get("ws", -2)) == Net.my_ws_id else ""
		label.text = "%s%s — %s" % [mark, String(row.get("name", "?")),
			"READY" if bool(row.get("ready", false)) else "waiting"]
		label.add_theme_color_override("font_color",
			palette.palette_color(int(row.get("color", 0))))
		_roster_box.add_child(label)

# --------------------------------------------------------------- solo ------

func _change_bots(delta: int) -> void:
	GameFlow.bot_count = clampi(GameFlow.bot_count + delta, MIN_BOTS, MAX_BOTS)
	_update_bot_label()

func _update_bot_label() -> void:
	_bot_label.text = "BOTS:  %d" % GameFlow.bot_count