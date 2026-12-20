extends Node
## Visual probe: the HUD reticle plus standalone pie/history charts with
## sample data. Not part of the test suite.

func _ready() -> void:
	var hud := GameHUD.new()
	add_child(hud)

	var pie := PieChart.new()
	pie.position = Vector2(400, 200)
	pie.size = Vector2(160, 160)
	pie.set_slices([
		[Color(1, 0.2, 0.2), 3.0],
		[Color(0.2, 0.8, 1), 2.0],
		[Color(0.4, 1, 0.3), 1.0],
	])
	add_child(pie)

	var hist := HistoryChart.new()
	hist.position = Vector2(600, 200)
	hist.size = Vector2(320, 160)
	var pal := [Color(1, 0.2, 0.2), Color(0.2, 0.8, 1)]
	hist.set_history([
		{0: 2, 1: 2},
		{0: 3, 1: 1},
		{0: 3, 1: 0},
		{0: 4, 1: 0},
	], func(ci: int) -> Color: return pal[ci])
	add_child(hist)

	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/reticle.png")
	get_tree().quit()