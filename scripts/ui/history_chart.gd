class_name HistoryChart
extends Control
## Stacked AREA chart of each colour's share of the players over the match
## (author request, results screen). Shares sum to 1, so the bands stack
## into one filled column per sample: each colour is a filled band between
## its cumulative share below and above. x = match progress, y = share.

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
	var colors := _colors_present()
	var n := history.size()
	# shares[t][ci]: colour ci's share of the players at sample t.
	var shares := []
	for t in n:
		var counts: Dictionary = history[t]
		var total := 0
		for v in counts.values():
			total += int(v)
		var row := []
		for ci in colors.size():
			var s := 0.0
			if total > 0:
				s = float(counts.get(colors[ci], 0)) / float(total)
			row.append(s)
		shares.append(row)
	# One filled band per colour, stacked bottom-up in colour order: the
	# band's bottom edge is the cumulative share of the colours below it
	# AT THAT SAMPLE (shares sum to 1, so the bands fill the column).
	#
	# Bands are drawn as per-segment quads, NOT one polygon per band: a
	# colour that is painted out mid-match makes its band pinch to zero
	# width, and the coincident top/bottom vertices at the pinch make
	# draw_colored_polygon's triangulator reject the whole polygon (the
	# band vanishes). Per-segment quads with duplicate points dropped and
	# degenerate segments skipped fill every band correctly.
	var h := size.y - MARGIN * 2.0
	for ci in colors.size():
		for t in n - 1:
			var below_a := 0.0
			var below_b := 0.0
			for j in ci:
				below_a += float(shares[t][j])
				below_b += float(shares[t + 1][j])
			var above_a: float = below_a + float(shares[t][ci])
			var above_b: float = below_b + float(shares[t + 1][ci])
			var xa := MARGIN + (size.x - MARGIN * 2.0) * float(t) / float(n - 1)
			var xb := MARGIN + (size.x - MARGIN * 2.0) \
				* float(t + 1) / float(n - 1)
			var pts := PackedVector2Array()
			pts.append(Vector2(xa, size.y - MARGIN - h * above_a))
			pts.append(Vector2(xb, size.y - MARGIN - h * above_b))
			pts.append(Vector2(xb, size.y - MARGIN - h * below_b))
			pts.append(Vector2(xa, size.y - MARGIN - h * below_a))
			# Drop duplicate consecutive points (pinch vertices); a band
			# with zero share across the segment collapses to < 3 points.
			var clean := PackedVector2Array()
			for p in pts:
				if clean.is_empty() or clean[clean.size() - 1] != p:
					clean.append(p)
			if clean.size() < 3:
				continue
			draw_colored_polygon(clean, palette_fn.call(colors[ci]))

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