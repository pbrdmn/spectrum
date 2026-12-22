extends Node
## Visual probe for the v0.9.0 UI/palette pass: menu theme + in-match HUD
## with bot-filled scoreboard (player colours everywhere). Not part of
## the test suite.

func _ready() -> void:
	# 1. Menu: accent, backdrop, SOLO slab, popups absent at rest.
	var menu: Node = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(2.0).timeout
	get_viewport().get_texture().get_image().save_png(
		"/tmp/opencode/ui-menu.png")
	menu.queue_free()
	await get_tree().process_frame

	# 2. In-match: offline game with bots, info HUD forced visible.
	var game: Node = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	await get_tree().create_timer(4.0).timeout
	var hud = game.get_node_or_null("HUD")
	if hud != null:
		hud._hud_hidden = false
		hud._apply_hud_visibility()
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png(
		"/tmp/opencode/ui-game.png")
	print("DBG ui probe done")
	get_tree().quit()