extends Control
## Main menu (offline flow): spectrum-lettered title, tagline, bot count,
## PLAY, and the version label. Menus keep the cursor free (ADR-0012).
## Online play arrives in the networking phase; its button is shown disabled.

const MIN_BOTS := 1
const MAX_BOTS := 31

var _bot_label: Label
var _version_label: Label
var _name_edit: LineEdit
var _url_edit: LineEdit
var _lobby: VBoxContainer
var _roster_box: VBoxContainer
var _status_label: Label
var _ready_button: Button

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
	add_child(center)

	# Title: one letter per palette color — the spectrum itself.
	var title := HBoxContainer.new()
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(title)
	for i in 8:
		var letter := Label.new()
		letter.text = "SPECTRUM"[i]
		letter.add_theme_font_size_override("font_size", 64)
		letter.add_theme_color_override("font_color",
			GameConfig.new().palette_color(i * 4))
		title.add_child(letter)

	var tagline := Label.new()
	tagline.text = "More fun than watching paint dry"
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.add_theme_font_size_override("font_size", 20)
	tagline.add_theme_color_override("font_color", Color(0.65, 0.67, 0.72))
	center.add_child(tagline)

	center.add_child(_spacer(24))

	# Bot count row.
	var bot_row := HBoxContainer.new()
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(bot_row)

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

	center.add_child(_spacer(12))

	var play := Button.new()
	play.text = "PLAY  (offline vs bots)"
	play.custom_minimum_size = Vector2(320, 52)
	play.add_theme_font_size_override("font_size", 22)
	play.pressed.connect(_play)
	center.add_child(play)

	# Online join (ADR-0014): name + server address, then the lobby panel.
	var join_row := HBoxContainer.new()
	join_row.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(join_row)

	_name_edit = LineEdit.new()
	_name_edit.text = GameFlow.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(140, 44)
	join_row.add_child(_name_edit)

	_url_edit = LineEdit.new()
	_url_edit.text = GameFlow.server_url
	_url_edit.custom_minimum_size = Vector2(230, 44)
	join_row.add_child(_url_edit)

	var join := Button.new()
	join.text = "JOIN"
	join.custom_minimum_size = Vector2(90, 44)
	join.pressed.connect(_join)
	join_row.add_child(join)

	var hint := Label.new()
	hint.text = "Start the dedicated server first (port 7899): spectrum_server.x86_64"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.5, 0.52, 0.58))
	center.add_child(hint)

	_lobby = VBoxContainer.new()
	_lobby.visible = false
	_lobby.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(_lobby)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 18)
	_lobby.add_child(_status_label)

	_roster_box = VBoxContainer.new()
	_lobby.add_child(_roster_box)

	var lobby_row := HBoxContainer.new()
	lobby_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby.add_child(lobby_row)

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

	# Version label (ADR-0012).
	_version_label = Label.new()
	var version := str(ProjectSettings.get_setting("application/config/version", "dev"))
	_version_label.text = "Spectrum v%s (dev build)" % version
	_version_label.add_theme_font_size_override("font_size", 13)
	_version_label.add_theme_color_override("font_color", Color(0.5, 0.52, 0.58))
	_version_label.position = Vector2(1280 - 240, 700)
	_version_label.size = Vector2(224, 20)
	_version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_version_label)

func _spacer(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	return c

func _change_bots(delta: int) -> void:
	GameFlow.bot_count = clampi(GameFlow.bot_count + delta, MIN_BOTS, MAX_BOTS)
	_update_bot_label()

func _update_bot_label() -> void:
	_bot_label.text = "BOTS:  %d" % GameFlow.bot_count

func _play() -> void:
	get_tree().change_scene_to_file("res://scenes/game.tscn")

# ------------------------------------------------------------ online ------

func _join() -> void:
	GameFlow.server_url = _url_edit.text
	GameFlow.player_name = _name_edit.text
	Net.local_name = GameFlow.player_name
	Net.connect_to_url(GameFlow.server_url)
	_lobby.visible = true
	_status_label.text = "connecting..."

func _on_net_connected() -> void:
	_status_label.text = "connected"
	Net.send_hello()
	_refresh_lobby()

func _on_net_disconnected() -> void:
	_status_label.text = "connection lost"
	_ready_button.disabled = true

func _on_net_failed() -> void:
	_status_label.text = "connection failed — start the server " \
		"(port 7899) and press JOIN again"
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
	_lobby.visible = false

func _refresh_lobby() -> void:
	if not _lobby.visible:
		return
	# The ready label only flips once the connection is open: a disabled
	# button reading "UNREADY" while offline reads as a bug.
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