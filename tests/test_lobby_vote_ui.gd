extends Node
## Lobby voting UI integration: non-host suggestion confirmation (Y starts,
## N cancels), bottom vote bar, Y/N casting + changing, pass result flash,
## and host-disabled voting controls.

const PORT := 7888

class SimPeer:
	extends RefCounted
	var peer := WebSocketPeer.new()
	var log: Array = []
	func start(url: String) -> void:
		peer.connect_to_url(url)
	func poll() -> void:
		peer.poll()
		if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
			return
		while peer.get_available_packet_count() > 0:
			var msg := Protocol.unpack(peer.get_packet())
			if not msg.is_empty():
				log.append(msg)
	func send(msg: Dictionary) -> void:
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send(Protocol.pack(msg))
	func is_open() -> bool:
		return peer.get_ready_state() == WebSocketPeer.STATE_OPEN

var _server: Node3D
var _host := SimPeer.new()
var _guest := SimPeer.new()
var _menu: Control
var _passed := 0
var _failed := 0

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("_selected_map_id", "discovery")
	_server.set("countdown_seconds", 2)
	add_child(_server)
	await _run()
	_finish()

func _poll_peers() -> void:
	_host.poll()
	_guest.poll()

func _physics_process(_delta: float) -> void:
	_poll_peers()

func _wait_until(cond: Callable, timeout_s := 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		_poll_peers()
		if cond.call():
			return true
		await get_tree().process_frame
	_poll_peers()
	return cond.call()

func _wait_frames(n: int) -> void:
	for i in n:
		_poll_peers()
		await get_tree().process_frame

func _connect_peer(p: SimPeer, who: String) -> bool:
	p.start("ws://127.0.0.1:%d" % PORT)
	if not await _wait_until(func() -> bool: return p.is_open(), 3.0):
		return false
	p.send({"t": Protocol.HELLO, "name": who})
	return await _wait_until(func() -> bool:
		return _server.get("_clients").has(_peer_ws(who)), 3.0)

func _peer_ws(who: String) -> int:
	for id in _server.get("_clients").keys():
		if String(_server.get("_clients")[id].get("name", "")) == who:
			return int(id)
	return -1

func _key(key: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = true
	return ev

func _map_index(map_id: String) -> int:
	var defs: Array = load("res://scripts/world/map_registry.gd").choices()
	for i in defs.size():
		if String(defs[i].get("id", "")) == map_id:
			return i
	return -1

func _run() -> void:
	await get_tree().process_frame
	_check(await _connect_peer(_host, "Host"), "host dummy connected")
	_check(await _connect_peer(_guest, "Guest"), "guest dummy connected")
	await _wait_frames(2)

	Net.local_name = "Voter"
	Net.connect_to_url("ws://127.0.0.1:%d" % PORT)
	_check(await _wait_until(func() -> bool: return Net.is_open(), 3.0),
		"menu client connected")
	Net.send_hello()
	_check(await _wait_until(func() -> bool:
		return Net.my_ws_id >= 0 and Net.roster.size() >= 3, 3.0),
		"menu client welcomed into 3-player lobby")
	_check(not Net.is_host, "menu client is a non-host guest")

	_menu = load("res://scenes/menu.tscn").instantiate()
	add_child(_menu)
	await _wait_frames(3)
	_check(_menu._online_popup.visible and _menu._lobby_map_option != null
			and _menu._lobby_bots_option != null and _menu._lobby_voting_cb != null,
		"lobby builds map/round/bots controls + voting toggle")
	_check(not _menu._lobby_map_option.disabled
			and not _menu._lobby_timer_option.disabled
			and not _menu._lobby_bots_option.disabled
			and _menu._lobby_voting_cb.disabled,
		"guest suggestion controls enabled; host-only voting toggle disabled")
	_check(_menu._vote_bar != null
			and _menu._vote_bar.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and not _menu._vote_bar.visible,
		"bottom vote bar exists, ignores mouse and starts hidden")

	var podbay_idx := _map_index("podbay")
	var habitat_idx := _map_index("habitat")
	var discovery_idx := _map_index("discovery")

	# Selecting a map opens a local confirmation; N creates no vote.
	_menu._lobby_map_option.select(podbay_idx)
	_menu._lobby_map_option.item_selected.emit(podbay_idx)
	await _wait_frames(1)
	_check(String(_menu._pending_vote.get("kind", "")) == "map"
			and String(_menu._pending_vote.get("map_id", "")) == "podbay",
		"selecting a map opens a vote confirmation")
	_check(_menu._vote_bar.visible
			and _menu._vote_label.text.contains("Vote to change map to")
			and _menu._vote_label.text.contains("Y = start vote"),
		"confirmation bar asks Vote to change map with Y/N hints")
	_check(_menu._lobby_map_option.selected == discovery_idx
			and not bool(Net.vote_state.get("active", false))
			and _server.get("_vote").is_empty(),
		"selection reverts visually and creates no server vote yet")
	_menu._unhandled_input(_key(KEY_N))
	await _wait_frames(2)
	_check(_menu._pending_vote.is_empty() and not _menu._vote_bar.visible
			and _server.get("_vote").is_empty(),
		"initiator N at confirmation cancels without creating a vote")

	# Y confirms: creates active vote with initiator YES; with 3 players
	# needed is 2, so it stays open.
	_menu._lobby_map_option.select(podbay_idx)
	_menu._lobby_map_option.item_selected.emit(podbay_idx)
	_menu._unhandled_input(_key(KEY_Y))
	_check(await _wait_until(func() -> bool:
		return bool(Net.vote_state.get("active", false)), 3.0),
		"initiator Y creates the active vote")
	await _wait_frames(1)
	_check(int(Net.vote_state.get("yes", 0)) == 1
			and int(Net.vote_state.get("no", 0)) == 0
			and _menu._lobby_map_option.disabled,
		"initiator Y counts as YES and locks suggestions while voting")
	_check(_menu._vote_bar.visible
			and _menu._vote_label.text.contains("Y YES 1")
			and _menu._vote_label.text.contains("2/3 YES needed"),
		"bottom bar shows live tally and 50% threshold")

	# Cast N -> change to NO, then Y -> change back to YES.
	_menu._unhandled_input(_key(KEY_N))
	_check(await _wait_until(func() -> bool:
		return (int(Net.vote_state.get("no", 0)) == 1
			and int(Net.vote_state.get("yes", 0)) == 0), 3.0),
		"N key casts a NO ballot")
	await _wait_frames(1)
	_check(_menu._vote_bar.visible and _menu._vote_label.text.contains("N NO 1"),
		"vote bar updates after NO vote")
	_menu._unhandled_input(_key(KEY_Y))
	_check(await _wait_until(func() -> bool:
		return (int(Net.vote_state.get("yes", 0)) == 1
			and int(Net.vote_state.get("no", 0)) == 0), 3.0),
		"Y key changes the vote back to YES")
	_check(bool(Net.vote_state.get("active", false)),
		"vote remains open at 1/3 YES")

	# A second guest YES reaches 2/3 -> pass, apply map, flash the item.
	var vid := int(Net.vote_state.get("vote_id", 0))
	_guest.send({"t": Protocol.VOTE_CAST, "vote_id": vid, "yes": true})
	_check(await _wait_until(func() -> bool:
		return (not bool(Net.vote_state.get("active", true))
			and String(Net.vote_state.get("result", "")) == "passed"), 3.0),
		"second YES passes the map vote")
	_check(await _wait_until(func() -> bool:
		return String(Net.lobby_state.get("map_id", "")) == "podbay", 3.0),
		"passed map vote updates the lobby map")
	await _wait_frames(1)
	_check(_menu._vote_flash_kind == "map" and _menu._vote_flash_timer > 0.0
			and _menu._lobby_map_option.modulate != Color.WHITE,
		"passed vote flashes the changed Map control")
	_check(_menu._vote_bar.visible
			and _menu._vote_label.text.contains("VOTE PASSED"),
		"bottom bar briefly announces the pass result")
	_menu._process(1.2)
	_check(_menu._vote_flash_kind == "" and _menu._vote_flash_timer <= 0.0
			and _menu._lobby_map_option.modulate == Color.WHITE,
		"colour flash clears after its short pulse")
	_check(not _menu._lobby_map_option.disabled,
		"suggestions unlock again after the vote resolves")

	# Host disables voting: UI reflects OFF and refuses suggestions.
	_host.send({"t": Protocol.HOST_SETTINGS, "map_id": "podbay",
		"mode": "color_war", "round_seconds": 600, "bot_count": 0,
		"voting_enabled": false})
	_check(await _wait_until(func() -> bool:
		return not bool(Net.lobby_state.get("voting_enabled", true)), 3.0),
		"host voting-off setting reaches the menu")
	await _wait_frames(2)
	_check(not _menu._lobby_voting_cb.button_pressed
			and _menu._lobby_settings_label.text.contains("VOTING OFF")
			and _menu._lobby_map_option.disabled
			and _menu._lobby_timer_option.disabled
			and _menu._lobby_bots_option.disabled,
		"disabled voting shows VOTING OFF and disables suggestion controls")
	_menu._process(3.0)
	_menu._on_lobby_map_selected(habitat_idx)
	await _wait_frames(1)
	_check(_menu._pending_vote.is_empty() and not _menu._vote_bar.visible
			and _server.get("_vote").is_empty(),
		"disabled voting rejects guest suggestions in the UI")
	Net.close()
	await _wait_frames(2)

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _failed == 0 and _passed > 0:
		print("LOBBY VOTE UI: PASS (%d checks)" % _passed)
	else:
		printerr("LOBBY VOTE UI: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
