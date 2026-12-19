extends Control
## Main menu (offline flow): spectrum-lettered title, tagline, bot count,
## PLAY, and the version label. Menus keep the cursor free (ADR-0012).
## Online play arrives in the networking phase; its button is shown disabled.

const MIN_BOTS := 1
const MAX_BOTS := 31

var _bot_label: Label
var _version_label: Label

func _ready() -> void:
	# Menus release the cursor so buttons are clickable.
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_build_ui()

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

	var online := Button.new()
	online.text = "ONLINE  (coming soon)"
	online.custom_minimum_size = Vector2(320, 44)
	online.disabled = true
	center.add_child(online)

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