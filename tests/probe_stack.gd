extends Node
## Visual probe: stacked-area chart with a multi-colour history (colours
## painted out mid-match) to reproduce band coverage holes.
## Not part of the test suite.

func _ready() -> void:
	var hist := HistoryChart.new()
	hist.position = Vector2(100, 100)
	hist.size = Vector2(600, 300)
	var pal := [
		Color(1, 0.1, 0.1),   # 0 red
		Color(0.6, 0.1, 0.9), # 1 purple
		Color(0.2, 0.9, 0.2), # 2 green
		Color(0.95, 0.2, 0.5),# 3 magenta
		Color(0.1, 0.6, 0.95),# 4 blue
		Color(0.9, 0.9, 0.1), # 5 yellow
	]
	var history := [
		{0: 1, 1: 1, 2: 1, 3: 1, 4: 1, 5: 1},
		{0: 2, 1: 1, 2: 1, 3: 1, 4: 1, 5: 1},
		{0: 3, 1: 2, 2: 1, 3: 0, 4: 0, 5: 0},
		{0: 4, 1: 2, 2: 0, 3: 0, 4: 0, 5: 0},
		{0: 5, 1: 1, 2: 0, 3: 0, 4: 0, 5: 0},
		{0: 6},
	]
	hist.set_history(history, func(ci: int) -> Color: return pal[ci])
	add_child(hist)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/stack.png")
	get_tree().quit()