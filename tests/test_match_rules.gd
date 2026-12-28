extends SceneTree
## Headless rules tests — pin ADR-0006 (core rules), ADR-0007 (powerup
## config), ADR-0008 (color system).
##
## Run:  godot --headless --path . --script res://tests/test_match_rules.gd
## Exit code 0 = all passed, 1 = failures.

const MatchRulesClass := preload("res://scripts/core/match_rules.gd")
const GameConfigClass := preload("res://scripts/config/game_config.gd")

var _passes := 0
var _failures := 0
var _current := ""

func _init() -> void:
	_run("_test_config_defaults", "_test_config_defaults")
	_run("_test_palette", "_test_palette")
	_run("_test_color_assignment", "_test_color_assignment")
	_run("_test_hit_resolution", "_test_hit_resolution")
	_run("_test_paint_protection", "_test_paint_protection")
	_run("_test_score_floor", "_test_score_floor")
	_run("_test_invalid_hits", "_test_invalid_hits")
	_run("_test_streak_bonus_table", "_test_streak_bonus_table")
	_run("_test_paint_flow_scores", "_test_paint_flow_scores")
	_run("_test_streak_reset_and_recycle", "_test_streak_reset_and_recycle")
	_run("_test_game_over", "_test_game_over")
	_run("_test_winner_and_standings", "_test_winner_and_standings")
	_run("_test_online_mirror", "_test_online_mirror")
	_run("_test_ids_never_reused", "_test_ids_never_reused")
	_run("_test_rematch_reset", "_test_rematch_reset")
	_run("_test_cumulative_scores", "_test_cumulative_scores")

	print("\n==== %d passed, %d failed ====" % [_passes, _failures])
	if _failures > 0:
		printerr("RULE TESTS FAILED")
	quit(1 if _failures > 0 else 0)

func _run(label: String, method: String) -> void:
	_current = label
	var failures_before := _failures
	var checks_before := _passes + _failures
	call(method)
	var ran_checks := (_passes + _failures) - checks_before
	if _failures != failures_before:
		print("  FAIL %s" % label)
	elif ran_checks == 0:
		# A test that recorded no checks was aborted by a runtime error.
		_failures += 1
		printerr("FAIL [%s]: test recorded no checks (aborted by runtime error)" % label)
	else:
		print("  ok  %s (%d checks)" % [label, ran_checks])

func _check(condition: bool, message: String) -> void:
	if condition:
		_passes += 1
	else:
		_failures += 1
		printerr("FAIL [%s]: %s" % [_current, message])

# --------------------------------------------------------------------------- #

func _test_config_defaults() -> void:
	var c := GameConfigClass.new()
	_check(c.points_on_paint == 10, "points_on_paint default is 10 (ADR-0006)")
	_check(c.streak_bonus_3 == 50, "streak bonus at 3 is +50 (ADR-0006)")
	_check(c.streak_bonus_5 == 100, "streak bonus at 5 is +100 (ADR-0006)")
	_check(c.streak_repeat_every == 10, "streak repeat every 10 (ADR-0006)")
	_check(c.streak_bonus_repeat == 500, "streak repeat bonus is +500 (ADR-0006)")
	_check(c.fire_cooldown == 1.0, "fire cooldown is 1s (ADR-0006 amendment)")
	_check(c.palette_size == 24, "palette size 24 (ADR-0015)")
	_check(c.max_players == 24, "max players 24 (ADR-0015)")
	_check(c.powerup_effect_duration == 10.0,
		"all powerups share a uniform 10s duration (ADR-0016)")
	_check(c.rapidfire_ball_count == 20,
		"rapid fire has a fixed 20-ball burst (ADR-0016)")
	_check(c.rapidfire_cooldown == 0.5 and c.rapidfire_exhausted_cooldown == 10.0,
		"rapid fire 0.5s cooldown + 10s exhausted (ADR-0007)")
	_check(c.powerup_respawn_delay == 5.0,
		"powerup respawn delay is 5s (ADR-0027)")
	_check(c.speed_boost_multiplier == 1.35,
		"speed boost multiplier is 1.35x (ADR-0016)")

func _test_palette() -> void:
	var m := MatchRulesClass.new()
	var colors := m.palette()
	_check(colors.size() == 24, "palette has 24 colors")
	var unique := {}
	for col in colors:
		unique[col] = true
	_check(unique.size() == 24, "palette colors are unique")
	var names := {}
	for n in m.config.PALETTE_NAMES:
		names[n] = true
	_check(names.size() == 24 and names.has("apollo"),
		"palette names are unique and complete (ADR-0015)")
	# ADR-0015/0032 contract: every pair of swatches stays clearly distinct
	# (CIELAB dE >= 24) AND consecutive join-order indices contrast strongly
	# (>= 30) — checked in perceptual space, not RGB.
	var min_pair := 1e9
	for i in colors.size():
		for j in range(i + 1, colors.size()):
			min_pair = minf(min_pair, _delta_e(colors[i], colors[j]))
	_check(min_pair >= 24.0,
		"all pairs distinct in Lab (min dE %.1f)" % min_pair)
	var min_adj := 1e9
	for i in colors.size() - 1:
		min_adj = minf(min_adj, _delta_e(colors[i], colors[i + 1]))
	_check(min_adj >= 30.0,
		"join order contrasts neighbours (min adjacent dE %.1f)" % min_adj)
	# No washed-out or near-black swatches; every colour also has clear
	# contrast against the light-grey droid base.
	var min_l := 1e9
	var max_l := -1e9
	var min_base := 1e9
	var base_lab := _to_lab(Color(0.79, 0.81, 0.84))
	for col in colors:
		var lab := _to_lab(col)
		min_l = minf(min_l, lab.x)
		max_l = maxf(max_l, lab.x)
		var dl := lab - base_lab
		min_base = minf(min_base, sqrt(dl.x * dl.x + dl.y * dl.y + dl.z * dl.z))
	_check(min_l >= 22.0 and max_l <= 74.0,
		"swatches avoid pale/near-black extremes (L* %.1f-%.1f)" % [min_l, max_l])
	_check(min_base >= 30.0,
		"every swatch contrasts with the grey droid base (min dE %.1f)" % min_base)

## CIEDE-ish dE*76 in CIELAB from an sRGB Color (test-local; D65 white).
static func _delta_e(a: Color, b: Color) -> float:
	var la := _to_lab(a)
	var lb := _to_lab(b)
	return sqrt(pow(la.x - lb.x, 2) + pow(la.y - lb.y, 2)
		+ pow(la.z - lb.z, 2))

static func _to_lab(c: Color) -> Vector3:
	var rgb := PackedFloat32Array([c.r, c.g, c.b])
	var lin := PackedFloat32Array()
	for v in rgb:
		lin.append(v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4))
	var xyz := Vector3(
		lin[0] * 0.4124564 + lin[1] * 0.3575761 + lin[2] * 0.1804375,
		lin[0] * 0.2126729 + lin[1] * 0.7151522 + lin[2] * 0.0721750,
		lin[0] * 0.0193339 + lin[1] * 0.1191920 + lin[2] * 0.9503041)
	xyz = Vector3(xyz.x / 0.95047, xyz.y, xyz.z / 1.08883)
	var f := func(t: float) -> float:
		return pow(t, 1.0 / 3.0) if t > 0.008856 else 7.787 * t + 16.0 / 116.0
	var fy: float = f.call(xyz.y)
	return Vector3(116.0 * fy - 16.0,
		500.0 * (f.call(xyz.x) - fy), 200.0 * (fy - f.call(xyz.z)))

func _test_online_mirror() -> void:
	# Online clients mirror the server roster (ADR-0014): explicit colors,
	# taken/out-of-range rejected, and paint events applied to the mirror.
	var m := MatchRulesClass.new()
	var a := m.add_player_with_color("Alice", 5)
	_check(a != null and a.color_index == 5, "explicit color assignment")
	var dup := m.add_player_with_color("Bob", 5)
	_check(dup == null, "taken color rejected")
	var bad := m.add_player_with_color("Bob", 99)
	_check(bad == null, "out-of-range color rejected")
	var c := m.add_player_with_color("Bob", 6, true)
	_check(c != null and c.color_index == 6, "second explicit color")
	m.mirror_paint(a.id, c.id, 5, 10)
	_check(c.color_index == 5, "mirror_paint recolors the victim")
	_check(a.score == 10, "mirror_paint scores the shooter")
	# Full authoritative paint event: scores, streaks and paints all mirror
	# server truth, including the victim's penalty/reset.
	m.mirror_paint(a.id, c.id, 5, 10, 75, 0, 4, 0, 4)
	_check(a.score == 75 and a.streak == 4 and a.total_paints == 4,
		"authoritative shooter score/streak/paints mirrored")
	_check(c.score == 0 and c.streak == 0,
		"victim score floor and streak reset mirrored")

func _test_ids_never_reused() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")
	var c := m.add_player("c")
	_check(a.id == 0 and b.id == 1 and c.id == 2, "initial join ids 0/1/2")
	m.remove_player(b)
	var d := m.add_player("d")
	_check(d != null and d.id == 3,
		"new joiner gets a fresh id, not the freed slot's id (%s)" % str(d.id if d != null else -1))
	_check(m.player_by_id(1) == null, "removed id is not resurrected")
	_check(m.player_by_id(3) == d, "new id resolves to the new player")
	var forced := m.add_player_with_color("e", 3, false, 7)
	_check(forced != null and forced.id == 7, "forced mirror id pins the id")
	var next := m.add_player("f")
	_check(next != null and next.id == 8,
		"normal allocation continues past forced ids (%s)" % str(next.id if next != null else -1))

func _test_rematch_reset() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")
	m.resolve_hit(a, b)
	a.score += 500
	a.streak = 7
	b.score = 0
	b.streak = 3
	m.reset_match_stats()
	_check(a.score == 0 and a.streak == 0 and a.total_paints == 0,
		"rematch reset clears shooter stats")
	_check(b.score == 0 and b.streak == 0 and b.total_paints == 0,
		"rematch reset clears victim stats")
	_check(a.color_index == 0 and b.color_index == 0,
		"rematch reset leaves colours untouched")
	_check(a.paint_locked_until == 0.0 and b.paint_locked_until == 0.0,
		"rematch reset clears the post-hit colour lock")

func _test_cumulative_scores() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")
	a.score = 300
	b.score = 50
	m.commit_match_scores()
	_check(a.total_score == 300 and b.total_score == 50,
		"match scores commit into cumulative totals")
	m.reset_match_stats()
	_check(a.score == 0 and b.score == 0
			and a.total_score == 300 and b.total_score == 50,
		"next match reset keeps cumulative totals")
	a.score = 250
	b.score = 100
	m.commit_match_scores()
	m.reset_match_stats()
	_check(a.total_score == 550 and b.total_score == 150,
		"consecutive matches accumulate totals")
	m.reset_all_scores()
	_check(a.total_score == 0 and b.total_score == 0
			and a.score == 0 and b.score == 0,
		"reset_all_scores zeroes match and cumulative scores")

func _test_color_assignment() -> void:
	var m := MatchRulesClass.new()
	var p1 := m.add_player("one")
	var p2 := m.add_player("two")
	var p3 := m.add_player("three")
	_check(p1 != null and p1.color_index == 0, "first player gets color 0")
	_check(p2 != null and p2.color_index == 1, "second player gets color 1")
	_check(p3 != null and p3.color_index == 2, "third player gets color 2 (lowest free)")
	_check(p1.id == 0 and p2.id == 1 and p3.id == 2, "ids follow join order")
	m.remove_player(p2)
	_check(not m.color_in_use(1), "removing a player frees their color")
	var p4 := m.add_player("four")
	_check(p4.color_index == 1, "freed color is reused as lowest free")
	_check(m.players.size() == 3, "player registry size correct after removal")

	# Room-full rejection.
	var small := GameConfigClass.new()
	small.palette_size = 4
	small.max_players = 2
	var m2 := MatchRulesClass.new(small)
	_check(m2.add_player("a") != null, "small room: first player added")
	_check(m2.add_player("b") != null, "small room: second player added")
	_check(m2.add_player("c") == null, "small room: third player rejected (room full)")

	# Palette exhaustion rejection.
	var exhausted := GameConfigClass.new()
	exhausted.palette_size = 2
	exhausted.max_players = 5
	var m3 := MatchRulesClass.new(exhausted)
	m3.add_player("a")
	m3.add_player("b")
	_check(m3.add_player("c") == null, "player rejected when palette is exhausted")

func _test_hit_resolution() -> void:
	var m := MatchRulesClass.new()
	var shooter := m.add_player("shooter")   # color 0
	var victim := m.add_player("victim")     # color 1
	victim.score = 25
	var r := m.resolve_hit(shooter, victim)
	_check(r.valid, "different-color hit is valid")
	_check(shooter.score == 10, "shooter gains +10 (streak 1, no bonus)")
	_check(victim.score == 25 and int(r.victim_lost) == 0,
		"victim keeps all points when painted (25 stays 25, victim_lost 0)")
	_check(victim.color_index == shooter.color_index, "victim takes shooter's color")
	_check(shooter.streak == 1, "shooter streak increments")
	_check(victim.streak == 0, "victim streak resets to 0")
	_check(shooter.total_paints == 1, "shooter total_paints incremented")
	_check(r.old_color == 1 and r.new_color == 0, "result reports the color change")

func _test_paint_protection() -> void:
	# ADR-0018: a painted player cannot be repainted again for 0.5 s.
	var m := MatchRulesClass.new()
	_check(m.config.paint_lock_seconds == 0.5,
		"paint lock cooldown defaults to 0.5 s")
	var a := m.add_player("a")   # color 0
	var b := m.add_player("b")   # color 1
	var c := m.add_player("c")   # color 2
	var r := m.resolve_hit(a, b)
	_check(r.valid and b.paint_locked_until >= 0.5 - 0.0001,
		"valid hit starts a 0.5 s colour lock")
	_check(absf(float(r.get("lock_seconds", -1.0)) - 0.5) < 0.0001,
		"hit result reports the 0.5 s lock window")
	var locked_color := b.color_index
	var shooter_score := c.score
	m.advance_time(0.2)
	var blocked := m.resolve_hit(c, b)
	_check(not blocked.valid and blocked.protected,
		"hit during the lock window is blocked")
	_check(b.color_index == locked_color and c.score == shooter_score,
		"blocked hit changes neither colour nor score")
	var same := m.resolve_hit(a, b)
	_check(not same.valid and not same.protected,
		"same-colour hit still fails normally, not as a protection block")
	m.advance_time(0.29)
	var still := m.resolve_hit(c, b)
	_check(not still.valid and still.protected,
		"still protected at 0.49 s")
	m.advance_time(0.02)
	var after := m.resolve_hit(c, b)
	_check(after.valid and b.color_index == c.color_index,
		"hit is allowed again once 0.5 s lock expires")

func _test_score_floor() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")
	b.score = 3
	var r := m.resolve_hit(a, b)
	_check(r.valid, "hit valid")
	_check(b.score == 3, "victim score is unchanged by being painted (3 stays 3)")
	_check(a.score == 10, "shooter still gains +10")

func _test_invalid_hits() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")

	# Same-color hit: no effect at all.
	b.color_index = a.color_index
	var a_score := a.score
	var b_score := b.score
	var a_streak := a.streak
	var r := m.resolve_hit(a, b)
	_check(not r.valid, "same-color hit is invalid")
	_check(a.score == a_score and b.score == b_score, "same-color hit changes no scores")
	_check(a.streak == a_streak, "same-color hit changes no streak")

	# Self-hit (e.g. ricochet back at the shooter): no effect.
	r = m.resolve_hit(a, a)
	_check(not r.valid, "self-hit is invalid")

	# Hits involving strangers: no effect.
	var stranger := MatchRulesClass.new().add_player("x")
	r = m.resolve_hit(a, stranger)
	_check(not r.valid, "hit with a player outside the match is invalid")
	r = m.resolve_hit(null, b)
	_check(not r.valid, "null shooter is invalid")

func _test_streak_bonus_table() -> void:
	var m := MatchRulesClass.new()
	_check(m.streak_bonus_for(0) == 0, "no bonus at 0")
	_check(m.streak_bonus_for(1) == 0, "no bonus at 1")
	_check(m.streak_bonus_for(2) == 0, "no bonus at 2")
	_check(m.streak_bonus_for(3) == 50, "+50 at streak 3")
	_check(m.streak_bonus_for(4) == 0, "no bonus at 4")
	_check(m.streak_bonus_for(5) == 100, "+100 at streak 5")
	_check(m.streak_bonus_for(6) == 0, "no bonus at 6")
	_check(m.streak_bonus_for(9) == 0, "no bonus at 9")
	_check(m.streak_bonus_for(10) == 500, "+500 at streak 10")
	_check(m.streak_bonus_for(11) == 0, "no bonus at 11")
	_check(m.streak_bonus_for(13) == 0, "no bonus at 13 (3/5 are first-cycle only)")
	_check(m.streak_bonus_for(19) == 0, "no bonus at 19")
	_check(m.streak_bonus_for(20) == 500, "+500 at streak 20 (repeats every 10)")
	_check(m.streak_bonus_for(30) == 500, "+500 at streak 30")

func _test_paint_flow_scores() -> void:
	var m := MatchRulesClass.new()
	var shooter := m.add_player("shooter")
	var v1 := m.add_player("v1")
	var v2 := m.add_player("v2")
	var v3 := m.add_player("v3")
	m.resolve_hit(shooter, v1)   # streak 1: +10  -> 10
	m.resolve_hit(shooter, v2)   # streak 2: +10  -> 20
	m.resolve_hit(shooter, v3)   # streak 3: +10+50 -> 80
	_check(shooter.score == 80, "3-paint streak totals 10+10+(10+50) = 80")
	_check(shooter.streak == 3, "streak is 3")
	_check(shooter.total_paints == 3, "3 total paints")
	_check(v1.color_index == 0 and v2.color_index == 0 and v3.color_index == 0,
		"all victims joined the shooter's color")

func _test_streak_reset_and_recycle() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")   # color 0
	var b := m.add_player("b")   # color 1
	var c := m.add_player("c")   # color 2
	var d := m.add_player("d")   # color 3
	var e := m.add_player("e")   # color 4

	# First run: a paints b and c (streak 2). a.score = 20.
	m.resolve_hit(a, b)          # b -> 0; a streak 1, score 10
	m.resolve_hit(a, c)          # c -> 0; a streak 2, score 20
	_check(a.streak == 2, "streak 2 after two paints")
	_check(a.score == 20, "a scored 20 after two paints")

	# d paints a (d:3 vs a:0 — valid). a's streak resets, points stay.
	m.resolve_hit(d, a)          # a -> 3; a streak 0, score 20; d +10
	_check(a.streak == 0, "getting painted resets the streak")
	_check(a.score == 20, "getting painted keeps a's points (20 stays 20)")
	_check(d.score == 10 and d.streak == 1, "d gains +10 and streak 1 for painting a")

	# a starts a NEW streak run: e, b, c are all different from a's color 3.
	# Step 4: a paints e (streak 1, +10 -> 20)
	m.resolve_hit(a, e)          # e -> 3
	_check(a.streak == 1, "new run: streak 1")
	# b and c were painted at t=0 (ADR-0018 0.5 s lock): let it expire.
	m.advance_time(0.5)
	# Step 5: a paints b (streak 2, +10 -> 30)
	m.resolve_hit(a, b)          # b -> 3
	_check(a.streak == 2, "new run: streak 2")
	# Step 6: a paints c (streak 3, +10+50 -> 90) — 3-bonus recurs in the new run
	m.resolve_hit(a, c)          # c -> 3
	_check(a.streak == 3, "new run reaches streak 3")
	_check(a.score == 100, "new run: 10+10+10+50 on top of prior 20 = 100 (3-bonus recurs per run)")

	# Everyone is now color 3.
	_check(m.is_game_over(), "everyone is color 3 -> game over")
	_check(m.winner() == a, "a (100 pts) wins")

func _test_game_over() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")
	_check(not m.is_game_over(), "two colors: match not over")
	m.resolve_hit(a, b)
	_check(m.is_game_over(), "all one color: game over")

	var m2 := MatchRulesClass.new()
	m2.add_player("solo")
	_check(m2.is_game_over(), "single remaining player: game over")

	var m3 := MatchRulesClass.new()
	_check(m3.is_game_over(), "no players: game over")

func _test_winner_and_standings() -> void:
	var m := MatchRulesClass.new()
	var a := m.add_player("a")
	var b := m.add_player("b")
	var c := m.add_player("c")
	_check(m.winner() == null or m.winner() == a, "with equal scores the earliest join wins by default")

	a.score = 100
	b.score = 50
	c.score = 100
	# a and c tie on score (both streak 0) -> lowest id wins.
	_check(m.winner() == a, "score tie broken by streak (equal), then earliest join")

	c.streak = 7
	_check(m.winner() == c, "score tie broken by highest streak (c: 7 > a: 0)")

	b.streak = 9
	# b: 50pts/9 streak, a: 100/0, c: 100/7 -> c wins on score.
	_check(m.winner() == c, "highest score wins overall")

	var standings := m.standings()
	_check(standings.size() == 3, "standings has all players")
	_check(standings[0] == c, "standings[0] = c (100 pts, streak 7)")
	_check(standings[1] == a, "standings[1] = a (100 pts, streak 0)")
	_check(standings[2] == b, "standings[2] = b (50 pts)")

	var empty := MatchRulesClass.new()
	_check(empty.winner() == null, "winner is null with no players")