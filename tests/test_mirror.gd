extends Node
## Mirror id stability (author report: duplicate "P2" rows on the results
## screen). The client mirror pins state ids to the server roster ids, so
## roster churn (leave + join with a new server id) must never duplicate
## players.
##
## Run:  godot --headless res://tests/test_mirror.tscn

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	GameFlow.online = true
	Net.my_ws_id = 1
	Net.roster = [
		{"id": 0, "ws": 1, "name": "A", "color": 0, "ready": false, "bot": false},
		{"id": 1, "ws": 2, "name": "B", "color": 1, "ready": false, "bot": false},
		{"id": 2, "ws": 3, "name": "C", "color": 2, "ready": false, "bot": false},
	]
	var game = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	# Churn: C leaves, D joins with a fresh server id.
	Net.roster = [
		{"id": 0, "ws": 1, "name": "A", "color": 0, "ready": false, "bot": false},
		{"id": 1, "ws": 2, "name": "B", "color": 1, "ready": false, "bot": false},
		{"id": 3, "ws": 4, "name": "D", "color": 3, "ready": false, "bot": false},
	]
	game._sync_roster()
	var seen := {}
	var dup := false
	for p in game.rules.players:
		if seen.has(p.id):
			dup = true
		seen[p.id] = true
	_check(not dup, "no duplicate mirror ids after roster churn")
	_check(game.rules.players.size() == 3,
		"mirror size tracks roster (%d)" % game.rules.players.size())
	_check(game.rules.player_by_id(3) != null, "new joiner mirrored under server id")
	_check(game.rules.player_by_id(2) == null, "leaver removed from mirror")
	# Online MATCH_OVER: local state must match the fresh standings object by
	# id so "YOU WIN!" and the local-row highlight work.
	game._on_match_over({
		"standings": [
			{"id": 0, "name": "A", "color": 0, "score": 40},
			{"id": 1, "name": "B", "color": 0, "score": 10},
		],
		"winner": 0,
	})
	_check(game.rules.player_by_id(1).color_index == 0,
		"MATCH_OVER applies final authoritative colours to the mirror")
	var won_label := false
	for child in game.hud._results_box.get_children():
		if child is Label and String(child.text) == "YOU WIN!":
			won_label = true
	_check(won_label, "authoritative MATCH_OVER recognises the local winner")
	# The post-match ROSTER restores next-round colours; it must not repaint
	# the results screen or its colour chart.
	game._sync_roster()
	_check(game.rules.player_by_id(1).color_index == 0,
		"post-result roster reset does not clobber final results colours")
	_finish()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  ok  %s" % message)
	else:
		_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("MIRROR: PASS (%d checks)" % _passed)
	else:
		printerr("MIRROR: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)