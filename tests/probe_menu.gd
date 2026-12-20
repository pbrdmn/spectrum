extends Node
## Visual probe: menu layout shots (main / solo popup / online popup).
## Not part of the test suite.

func _ready() -> void:
	var menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-main.png")
	menu._open_solo()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-solo.png")
	menu._open_online()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-online.png")
	get_tree().quit()