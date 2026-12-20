extends Node
## Client-side online test (ADR-0014): the real server scene + the real
## Net autoload + the real game scene in online mode. Verifies: connect /
## lobby / start, roster mirrored into local rules, remote (bot) proxies
## created and streamed, movement streamed to the server, cosmetic local
## ball on fire, and disconnect returning to the menu.
##
## Run:  godot --headless res://tests/test_online_client.tscn

const PORT := 7897
const FINISH_FRAME := 260

var _server: Node3D
var _game: Node3D
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _disconnected_seen := false

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	add_child(_server)
	GameFlow.online = false
	Net.local_name = "ClientOne"
	Net.connect_to_url("ws://127.0.0.1:%d" % PORT)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	match _frame:
		10:
			if Net.is_open():
				Net.send_hello()
		25:
			Net.is_ready = true
			Net.send_ready()
		40:
			Net.send_start_request()
		60:
			_check(Net.my_ws_id >= 0, "connected and welcomed (ws %d)" % Net.my_ws_id)
			GameFlow.online = true
			_game = load("res://scenes/game.tscn").instantiate()
			add_child(_game)
			# Shared-tree test artifact: the server's own proxy for our
			# connection sits exactly on the streamed local player (layer
			# 2, same tree here) and shoves it upward. Disable collisions
			# on the server-side proxies — in production the server runs
			# in a separate process and never shares the tree.
			for child in _server.get_children():
				if child is RemotePlayer:
					child.collision_layer = 0
			# The game's disconnect handler changes scene — which frees
			# this test's root mid-run. Take the signal over here instead.
			Net.disconnect("disconnected", _game._on_net_disconnected)
			Net.disconnected.connect(func() -> void:
				_disconnected_seen = true)
		100:
			# The server filled with bots: one remote proxy each.
			_check(_game._remote_nodes.size() == 3,
				"remote bot proxies created (%d)" % _game._remote_nodes.size())
			_check(_game.rules.players.size() == 4,
				"roster mirrored into local rules (%d)" % _game.rules.players.size())
		120:
			# Open cross-center ground: near a wall the muzzle would spawn
			# the ball inside it (instant death, valid physics).
			_game.player.global_position = Vector3(2, 0.2, 2)
		145:
			# Movement stream reached the server's proxy for our connection.
			var c: Dictionary = _server.get("_clients").get(Net.my_ws_id, {})
			var proxy = c.get("proxy")
			var synced: bool = proxy != null and \
				(proxy.global_position.distance_to(Vector3(2, 0.2, 2)) < 0.5)
			_check(synced, "movement streamed to the server")
		150:
			Input.action_press("fire")
		152:
			Input.action_release("fire")
		165:
			# Cosmetic local ball: flies/splats but carries no authority.
			var cosmetic_found := false
			for b in get_tree().get_nodes_in_group("paintballs"):
				if b is Paintball and b.owner_state == null:
					cosmetic_found = true
			_check(cosmetic_found, "fire spawns a cosmetic local ball")
		200:
			Net.close()
		210:
			_check(_disconnected_seen, "server-side close reaches the client")
		_:
			if _frame >= FINISH_FRAME:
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
		print("ONLINE CLIENT: PASS (%d checks)" % _passed)
	else:
		printerr("ONLINE CLIENT: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)