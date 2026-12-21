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