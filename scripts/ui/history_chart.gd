class_name HistoryChart
extends Control
## Multi-line chart of each colour's share of the players over the match
## (author request, results screen). One polyline per colour present in the
## history; x = match progress, y = share of players (0 at the bottom).

const MARGIN := 6.0

var history: Array = []  # Array of Dictionaries {color_index: player_count}
var palette_fn := Callable()

func set_history(new_history: Array, pal: Callable) -> void:
	history = new_history
	palette_fn = pal
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.25))
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.3), false, 1.0)
	if history.size() < 2 or not palette_fn.is_valid():
		return
	for color_index in _colors_present():
		var pts := PackedVector2Array()
		for t in history.size():
			var counts: Dictionary = history[t]
			var total := 0
			for v in counts.values():
				total += int(v)
			var share := 0.0
			if total > 0:
				share = float(counts.get(color_index, 0)) / float(total)
			var x := MARGIN + (size.x - MARGIN * 2.0) \
				* float(t) / float(history.size() - 1)
			var y := size.y - MARGIN - (size.y - MARGIN * 2.0) * share
			pts.append(Vector2(x, y))
		draw_polyline(pts, palette_fn.call(color_index), 2.5)

## Colour indices with at least one player at some point, sorted.
func _colors_present() -> Array:
	var seen := {}
	for sample in history:
		var counts: Dictionary = sample
		for color_index in counts.keys():
			if int(counts[color_index]) > 0:
				seen[color_index] = true
	var out: Array = seen.keys()
	out.sort()
	return out