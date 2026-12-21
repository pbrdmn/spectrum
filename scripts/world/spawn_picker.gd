class_name SpawnPicker
## Fair spawn assignment (v0.8.0): player one takes a uniformly random
## candidate; every later player takes the candidate FURTHEST from all
## already-placed players (maximin, random tie-break). Pure logic so the
## property is unit-testable without a server (tests/test_arena.gd).

static func assign(count: int, candidates: Array, seed := -1) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed if seed >= 0 else Time.get_ticks_usec()
	var picks: Array = []
	for i in count:
		if candidates.is_empty():
			picks.append(Vector3.ZERO)
			continue
		if picks.is_empty():
			picks.append(candidates[rng.randi_range(0, candidates.size() - 1)])
			continue
		var best_d := -1.0
		var best: Vector3 = candidates[0]
		for c in candidates:
			var md := INF
			for u in picks:
				md = minf(md, c.distance_to(u))
			if md > best_d \
					or (is_equal_approx(md, best_d) and rng.randf() < 0.5):
				best_d = md
				best = c
		picks.append(best)
	return picks