extends Node
## Visual probe: menu layout shots (main / host / join / settings).
## Not part of the test suite.

func _ready() -> void:
	var menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-main.png")
	menu._open_host_setup()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-host.png")
	menu._open_join()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-join.png")
	menu._open_settings()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-settings.png")
	get_tree().quit()
