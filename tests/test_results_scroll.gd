extends Node
## Game-over results layout: long player score lists scroll inside the
## result column while title/chart/buttons stay on screen.

var _game: Node3D
var _hud: GameHUD
var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	_hud = _game.hud
	await _run()
	_finish()

func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	await _wait_frames(3)
	# Build a full 24-player standings list.
	var players: Array = [ _game.player.player_state ]
	for i in 23:
		var st: PlayerState = _game.rules.add_player("Player %d" % (i + 2))
		players.append(st)
	players.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		return (23 - a.id) > (23 - b.id))
	for i in players.size():
		players[i].score = (players.size() - i) * 25
	var standings: Array = players.duplicate()
	standings.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		return a.score > b.score)
	for i in standings.size():
		standings[i].total_score = i * 1000
	var winner: PlayerState = standings[0]
	_hud.show_results(standings, winner, _game.player.player_state,
		[_game.rules.color_counts()])
	await _wait_frames(4)
	_check(_hud._results_title.text == "MATCH OVER!",
		"results heading says MATCH OVER! (not GAME OVER!)")
	var header: Node = _hud._results_scroll.get_parent().get_node_or_null(
		"ScoreHeader")
	var header_texts: Array = []
	if header != null:
		for child in header.get_children():
			if child is Label:
				header_texts.append((child as Label).text)
		header_texts.sort()
	_check(header_texts.has("PLAYER") and header_texts.has("MATCH SCORE")
			and header_texts.has("TOTAL SCORE"),
		"results table has PLAYER / MATCH SCORE / TOTAL SCORE headers")
	_check(_hud._results_rows.get_child_count() == 24,
		"results list contains all 24 player rows (%d)" %
		_hud._results_rows.get_child_count())
	var scroll: ScrollContainer = _hud._results_scroll
	var bar := scroll.get_v_scroll_bar()
	_check(bar.max_value > bar.page + 1.0,
		"score list overflows and enables scrolling (max %.0f > page %.0f)" % [
			bar.max_value, bar.page])
	_check(_hud._results_overlay.visible, "results overlay shown")
	# Title, winner, chart and buttons stay inside the 1280x720 viewport.
	var buttons: Control = _hud._results_box.get_node_or_null("Buttons")
	var chart_holder: Control = _hud._results_chart_holder
	_check(_hud._results_title.is_visible_in_tree()
			and _hud._results_winner.is_visible_in_tree(),
		"title and winner remain visible")
	_check(buttons != null and buttons.is_visible_in_tree() \
			and buttons.get_global_rect().end.y <= 720.0,
		"action buttons remain on screen (y=%.0f)" %
		(buttons.get_global_rect().end.y if buttons != null else -1.0))
	_check(chart_holder != null and chart_holder.is_visible_in_tree() \
			and chart_holder.get_global_rect().end.y <= 720.0,
		"colour chart stays on screen (y=%.0f)" %
		(chart_holder.get_global_rect().end.y if chart_holder != null else -1.0))
	# Scrolling to the final row moves the scroll offset and reveals it.
	var last_row: Control = _hud._results_rows.get_child(23)
	scroll.ensure_control_visible(last_row)
	await _wait_frames(2)
	var scroll_rect := scroll.get_global_rect()
	_check(scroll.scroll_vertical > 0,
		"score list scrolls down (scroll_vertical=%d)" % scroll.scroll_vertical)
	_check(last_row.get_global_rect().end.y <= scroll_rect.end.y + 2.0,
		"last player row becomes visible after scrolling")
	# Scrollbar sits clear of the score digits (not painted over them).
	var row_children := _hud._results_rows.get_child(0).get_children()
	var match_lbl: Label = row_children[0].get_parent().get_node("MatchScore")
	var total_lbl: Label = row_children[0].get_parent().get_node("TotalScore")
	var gutter: Control = row_children[row_children.size() - 1]
	_check(match_lbl.text == "+600" and total_lbl.text == "0",
		"row formats Match Score as +X and Total Score with separators (%s / %s)"
			% [match_lbl.text, total_lbl.text])
	var row1: Node = _hud._results_rows.get_child(1)
	_check((row1.get_node("MatchScore") as Label).text == "+575"
			and (row1.get_node("TotalScore") as Label).text == "1,000",
		"second row shows +575 match and 1,000 total")
	var row11: Node = _hud._results_rows.get_child(11)
	_check((row11.get_node("TotalScore") as Label).text == "11,000",
		"large totals get thousands separators (%s)" %
			(row11.get_node("TotalScore") as Label).text)
	_check(total_lbl.get_global_rect().end.x <= bar.get_global_rect().position.x,
		"total score digits end before the scrollbar starts (%.0f <= %.0f)" % [
			total_lbl.get_global_rect().end.x, bar.get_global_rect().position.x])
	_check(gutter.get_global_rect().position.x >= total_lbl.get_global_rect().end.x,
		"rows reserve a right gutter clear of the scrollbar")
	var track_style := bar.get_theme_stylebox("scroll") as StyleBoxFlat
	var grab_style := bar.get_theme_stylebox("grabber") as StyleBoxFlat
	_check(track_style != null and grab_style != null \
			and track_style.bg_color != grab_style.bg_color \
			and grab_style.bg_color.is_equal_approx(ThemeKit.ACCENT),
		"scrollbar track/grabber use distinct custom styles")
	# Results screen hides the live HUD panels behind the overlay.
	_check(not _hud._score_panel.visible and not _hud._color_panel.visible,
		"live score/colour panels hide under results")
	# A short list resets scroll and fits without overflowing.
	_hud.show_results(standings.slice(0, 5), winner,
		_game.player.player_state, [_game.rules.color_counts()])
	await _wait_frames(3)
	bar = scroll.get_v_scroll_bar()
	_check(_hud._results_rows.get_child_count() == 5,
		"re-showing results rebuilds rows (%d)" %
		_hud._results_rows.get_child_count())
	_check(scroll.scroll_vertical == 0,
		"short results list resets scroll offset")
	_check(bar.max_value <= bar.page + 2.0,
		"short results list does not overflow")
	# Host-only LOBBY button appears on online results.
	var old_online := GameFlow.online
	var old_host := Net.is_host
	GameFlow.online = true
	Net.is_host = true
	_hud.show_results(standings.slice(0, 5), winner,
		_game.player.player_state, [_game.rules.color_counts()])
	await _wait_frames(2)
	_check(_hud._results_lobby_btn.visible \
			and _hud._results_lobby_btn.text == "LOBBY" \
			and _hud._results_again_btn.text == "READY",
		"online host gets LOBBY + READY buttons on results")
	_hud.show_results(standings.slice(0, 5), winner,
		_game.player.player_state, [_game.rules.color_counts()], 30)
	await _wait_frames(2)
	_check(_hud._results_auto_ready_label.visible \
			and _hud._results_auto_ready_label.text.contains("AUTO-READY IN 30"),
		"online results show a 30 s auto-ready countdown (%s)" \
			% _hud._results_auto_ready_label.text)
	var buttons_now: Control = _hud._results_box.get_node_or_null("Buttons")
	_check(buttons_now != null and buttons_now.get_global_rect().end.y <= 720.0,
		"auto-ready label keeps action buttons on screen")
	_hud._tick_results_auto_ready(1.1)
	_check(_hud._results_auto_ready_label.text.contains("29"),
		"auto-ready countdown ticks down (%s)" % _hud._results_auto_ready_label.text)
	_hud.set_results_auto_ready_seconds(-1)
	Net.is_host = false
	_hud.show_results(standings.slice(0, 5), winner,
		_game.player.player_state, [_game.rules.color_counts()])
	await _wait_frames(2)
	_check(not _hud._results_lobby_btn.visible,
		"non-host results has no LOBBY button")
	GameFlow.online = old_online
	Net.is_host = old_host

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("RESULTS SCROLL: PASS (%d checks)" % _passed)
	else:
		printerr("RESULTS SCROLL: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
