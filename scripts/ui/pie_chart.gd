class_name PieChart
extends Control
## Filled pie chart of the colour distribution (author request): one slice
## per colour, angle proportional to its share of the whole. Redraws on
## set_slices; draws an empty disc when there is nothing to show.

var slices: Array = []  # [Color, float weight], in draw order
var empty_color := Color(0.3, 0.31, 0.34, 0.9)

func set_slices(new_slices: Array) -> void:
	slices = new_slices
	queue_redraw()

func _draw() -> void:
	var c := size / 2.0
	var r := minf(size.x, size.y) * 0.5 - 1.0
	var total := 0.0
	for s in slices:
		total += float(s[1])
	if total <= 0.0:
		var disc := PackedVector2Array()
		for k in 48:
			disc.append(c + Vector2.RIGHT.rotated(TAU * float(k) / 48.0) * r)
		draw_colored_polygon(disc, empty_color)
		return
	var angle := -PI * 0.5  # start at 12 o'clock
	for s in slices:
		var span := TAU * float(s[1]) / total
		if span <= 0.0:
			continue
		var pts := PackedVector2Array()
		pts.append(c)
		var steps := maxi(2, int(span / TAU * 48.0))
		for k in steps + 1:
			pts.append(c + Vector2.RIGHT.rotated(
				angle + span * float(k) / float(steps)) * r)
		draw_colored_polygon(pts, s[0])
		angle += span