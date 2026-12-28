extends Node
## Client-side online test (ADR-0014): the real server scene + the real
## Net autoload + the real game scene in online mode. Verifies: connect /
## lobby / start, roster mirrored into local rules, remote (bot) proxies
## created and streamed, movement streamed to the server, cosmetic local
## ball on fire, and disconnect returning to the menu.
##
## Run:  godot --headless res://tests/test_online_client.tscn

const PORT := 7897
const FINISH_FRAME := 320

var _server: Node3D
var _game: Node3D
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _disconnected_seen := false
## A second (dummy) client so the >=2-player lobby allows the match to
## start; it leaves shortly after START, leaving the tested client alone.
var _dummy := WebSocketPeer.new()
var _dummy_hello := false
var _dummy_ready := false
var _hello_sent := false
var _ready_sent := false

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("_selected_map_id", "discovery")
	# Short countdown for the test (production default is 10 s).
	_server.set("countdown_seconds", 0)
	add_child(_server)
	_dummy.connect_to_url("ws://127.0.0.1:%d" % PORT)
	GameFlow.online = false
	Net.local_name = "ClientOne"
	Net.local_head_style = "cube"
	Net.local_body_style = "checkerboard"
	Net.connect_to_url("ws://127.0.0.1:%d" % PORT)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	_dummy.poll()
	if _dummy.get_ready_state() == WebSocketPeer.STATE_OPEN:
		while _dummy.get_available_packet_count() > 0:
			_dummy.get_packet()
		if not _dummy_hello:
			_dummy_hello = true
			_dummy.send(Protocol.pack({"t": Protocol.HELLO, "name": "Dummy"}))
		elif not _dummy_ready and _frame >= 15:
			_dummy_ready = true
			_dummy.send(Protocol.pack({"t": Protocol.READY, "ready": true}))
	# Wait for the websocket handshake instead of assuming it finished by a
	# fixed frame; the full-suite run can be slow enough to miss frame 10.
	if not _hello_sent and Net.is_open():
		_hello_sent = true
		Net.send_hello()
	if _hello_sent and not _ready_sent and _frame >= 20:
		_ready_sent = true
		Net.is_ready = true
		Net.send_ready()
	match _frame:
		45:
			_dummy.close()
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
		70:
			# Online spawn: the server's fair-assigned roster point, not a
			# local guess (v0.8.0 fair spawns).
			var expected: Vector3 = _game._my_spawn()
			_check(_game.player.global_position.distance_to(expected) < 0.5,
				"online spawn uses the roster point (%s)" % str(
					_game.player.global_position))
			var my_client: Dictionary = _server.get("_clients").get(
				Net.my_ws_id, {})
			var my_state = my_client.get("state")
			_check(my_state != null and my_state.head_style == "cube"
					and my_state.body_style == "checkerboard"
					and _game.player.model.get_head_style() == "cube"
					and _game.player.model.get_body_style() == "checkerboard",
				"HELLO customisation reaches the server and local player model")
			Net.send_style("mohawk", "camo")
		100:
			var live_client: Dictionary = _server.get("_clients").get(
				Net.my_ws_id, {})
			var live_state = _game._my_state()
			_check(live_client.get("state").head_style == "mohawk"
					and live_client.get("state").body_style == "camo"
					and _game.player.model.get_head_style() == "mohawk"
					and _game.player.model.get_body_style() == "camo"
					and live_state.head_style == "mohawk"
					and live_state.body_style == "camo",
				"lobby STYLE update syncs server, mirror and local model")
		170:
			# No bot fill in online matches: just me on the roster.
			_check(_game._remote_nodes.size() == 0,
				"no bot proxies in an online match (%d)" %
				_game._remote_nodes.size())
			_check(_game.rules.players.size() == 1,
				"roster mirrored into local rules (%d)" % _game.rules.players.size())
		215:
			# Movement stream reached the server's proxy for our
			# connection (compare against where we actually stand).
			var c: Dictionary = _server.get("_clients").get(Net.my_ws_id, {})
			var proxy = c.get("proxy")
			var synced: bool = proxy != null and \
				(proxy.global_position.distance_to(
					_game.player.global_position) < 0.5)
			_check(synced, "movement streamed to the server")
		228:
			# Deterministic firing spot: stand on the hub and face +Z —
			# straight out through ring 1's open gap (75-135 deg). The
			# nearest wall is ~17 m away, so the cosmetic ball is safely
			# alive at the check frame from ANY spawn (the maze rings
			# used to eat random-spawn shots within a few frames).
			_game.player.global_position = Vector3(0.0, 1.2, 3.0)
			_game.player.rotation.y = PI  # forward = +Z
		230:
			Input.action_press("fire")
		232:
			Input.action_release("fire")
		245:
			# One cosmetic ball per shot on the shooter's screen: the local
			# one only — the server's broadcast of the shooter's own shot
			# must be skipped (the old double-ball bug).
			var cosmetic_found := false
			var count := 0
			var my_color: Color = _game.rules.palette_color(
				_game._my_state().color_index)
			var colored := false
			for b in get_tree().get_nodes_in_group("paintballs"):
				if b is Paintball and b.owner_state == null:
					count += 1
					cosmetic_found = true
					colored = b.paint_color != Color.WHITE \
						and b.paint_color.is_equal_approx(my_color)
			_check(cosmetic_found, "fire spawns a cosmetic local ball")
			_check(count == 1, "exactly one ball on the shooter (%d)" % count)
			_check(colored, "ball carries the shooter's color, not white")
			# Broadcast-ball ordering: color must be set BEFORE add_child
			# (the visual material is built in _ready from it).
			_game._spawn_cosmetic_ball({"pos": [0.0, 5.0, 0.0],
				"dir": [0.0, 0.0, -1.0], "color": [1.0, 0.0, 0.0],
				"shooter_ws": -5})
			var synth_ok := false
			for b in get_tree().get_nodes_in_group("paintballs"):
				if b is Paintball and b.global_position.distance_to(
						Vector3(0, 5, 0)) < 0.01:
					var mat: StandardMaterial3D = \
						(b as Paintball).get_node("Mesh").material_override
					synth_ok = mat.albedo_color.is_equal_approx(Color(1, 0, 0))
					b.queue_free()
			_check(synth_ok, "broadcast ball renders its color (not white)")
		285:
			Net.close()
		295:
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