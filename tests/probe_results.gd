extends Node
## Visual probe: force a 21-player match to game over and screenshot the
## results overlay (scrollable standings check). Not part of the suite.

func _ready() -> void:
	GameFlow.bot_count = 20
	var g = load("res://scenes/game.tscn").instantiate()
	g.spawn_bots = true
	add_child(g)
	await get_tree().create_timer(1.0).timeout
	for p in g.rules.players:
		p.color_index = 0  # force convergence -> game over -> results
	await get_tree().create_timer(0.5).timeout
	print("ROWS=", g.hud._results_rows.get_child_count(),
		" scroll_visible=", g.hud._results_overlay.visible)
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/results.png")
	get_tree().quit()