extends Node
## Visual probe: menu layout shots (main / solo popup / online popup).
## Not part of the test suite.

func _ready() -> void:
	var menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(0.8).timeout
	var center = menu.get_child(1)
	var logo = center.get_child(0)
	var logo_box = center.get_child(0)
	var tex_rect = logo_box.get_child(0)
	print("DBG logo rect=", tex_rect.get_global_rect(),
		" box rect=", logo_box.get_global_rect(),
		" tex=", tex_rect.texture.get_size(),
		" stretch=", tex_rect.stretch_mode,
		" boxscale=", logo_box.scale, " logoscale=", tex_rect.scale)
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-main.png")
	menu._open_solo()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-solo.png")
	menu._open_online()
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/menu-online.png")
	get_tree().quit()