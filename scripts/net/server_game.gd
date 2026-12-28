extends Node3D

const BuildInfo := preload("res://scripts/build_info.gd")
const Maps := preload("res://scripts/world/map_registry.gd")
const BeaconScript := preload("res://scripts/net/lan_beacon.gd")

## Authoritative server: hosts the WebSocket server, runs the lobby
## (hello/ready/roster/host settings), simulates the match (map physics,
## paintballs, MatchRules hit resolution), and streams state to clients.
## Runs either as a dedicated server or as a headless child process spawned
## by a client's HOST GAME flow.

## Listen port; tests override before add_child. CLI `--port=` overrides.
var port := 8001
const DEFAULT_ROUND_SECONDS := 600

var config: GameConfig
var rules: MatchRules
var _server: WebSocketServer
var _beacon: Node
var _map_info: Dictionary = {}
var map_id := "discovery"
var _selected_map_id := "random"
var _last_played_map_id := ""
var _mode := "color_war"
var round_seconds := DEFAULT_ROUND_SECONDS
var bot_count := 0
var server_name := "Spectrum Server"
var discovery_port := 8002
var host_token := ""
var _parent_pid := 0
var _host_ws := -1
var _host_stop_at_ms := 0
var _parent_check_timer := 0.0

## ws id -> {name, state, ready, proxy, yaw, pitch, cooldown, ws, spectator, host}
var _clients := {}
var _lobby := true
var _start_colors := {}
var _spawn_assign := {}
var _prop_tints := {}
## Server-authoritative powerup pads (fixed map points, random type/spawn)
## and per-connection active effects.
var _pickups: Array = []
var _pickup_rng := RandomNumberGenerator.new()
var _powerups_dirty := false
var _last_bot_effect_sig := ""
## Latest server-known target per bot, keyed by bot PlayerState.id.
## Populated every state broadcast and mirrored in STATE rows so clients can
## render the lock-on eye; -1 means the bot currently has no target.
var _bot_targets: Dictionary = {}
const PICKUP_TOUCH_RADIUS := 1.0

var countdown_seconds := 3
var _countdown_end_ms := 0
var _countdown_last_sent := -1
var _match_over_logged := false
var _round_end_ms := 0

## Results auto-ready (ADR-0020): after a match the results screen shows
## this countdown, then the server returns every active player to the lobby
## ready so the next round keeps the games flowing. 0 disables.
var results_auto_ready_seconds := 30
var _results_auto_ready_end_ms := 0
var _results_auto_ready_sent := -1

## Lobby voting (ADR-0019): host-toggled, one active vote at a time.
var voting_enabled := true
var vote_seconds := 30
## Active vote {id, kind, map_id, value, initiator, end_ms, votes:{ws:bool}, last_sent_remaining}
## or {} when idle.
var _vote := {}
var _next_vote_id := 1

func _log(msg: String) -> void:
	var dt := Time.get_datetime_dict_from_system()
	print("%04d-%02d-%02d %02d:%02d:%02d [server] %s" % [
		dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second, msg])

func _parse_user_args() -> Dictionary:
	var out := {}
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := String(args[i])
		if a.begins_with("--"):
			var key := a.substr(2)
			var val := "true"
			var eq := key.find("=")
			if eq >= 0:
				val = key.substr(eq + 1)
				key = key.substr(0, eq)
			elif i + 1 < args.size() and not String(args[i + 1]).begins_with("--"):
				i += 1
				val = String(args[i])
			out[key] = val
		i += 1
	return out

func _ready() -> void:
	if GameFlow.server_booted:
		queue_free()
		return
	GameFlow.server_booted = true
	var args := _parse_user_args()
	if args.has("port"):
		port = int(args["port"])
	if args.has("discovery-port"):
		discovery_port = int(args["discovery-port"])
	if args.has("server-name"):
		server_name = String(args["server-name"])
	if args.has("host-token"):
		host_token = String(args["host-token"])
	if args.has("parent-pid"):
		_parent_pid = int(args["parent-pid"])
	if args.has("map"):
		_selected_map_id = String(args.map)
	else:
		var env_map := OS.get_environment("SPECTRUM_MAP")
		if env_map != "":
			_selected_map_id = env_map
	if args.has("round-seconds"):
		round_seconds = int(args["round-seconds"])
	if args.has("bots"):
		bot_count = int(args.bots)
	if args.has("mode"):
		_mode = String(args.mode)
	if args.has("countdown-seconds"):
		countdown_seconds = maxi(0, int(args["countdown-seconds"]))
	if args.has("voting"):
		var voting_arg := String(args["voting"]).to_lower()
		voting_enabled = not (voting_arg == "0" or voting_arg == "false" \
			or voting_arg == "off" or voting_arg == "no")
	if args.has("results-auto-ready-seconds"):
		results_auto_ready_seconds = maxi(0,
			int(args["results-auto-ready-seconds"]))

	config = GameConfig.new()
	rules = MatchRules.new(config)
	_pickup_rng.randomize()
	if not Maps.is_choice(_selected_map_id):
		_selected_map_id = Maps.RANDOM_ID
	var initial_map := _selected_map_id
	if initial_map == Maps.RANDOM_ID:
		initial_map = Maps.random_map()
	_map_info = ArenaMap.build(self, initial_map)
	map_id = String(_map_info.get("map_id", initial_map))
	# Keep `_selected_map_id` as the host's selection (including "random");
	# `map_id` is the concrete map currently loaded.
	_server = WebSocketServer.new()
	add_child(_server)
	_server.client_message.connect(_on_message)
	_server.client_disconnected.connect(_on_disconnected)
	if not _server.listen(port):
		printerr("server: cannot listen on port %d (is another server already running?)" % port)
		set_physics_process(false)
		get_tree().quit(1)
		return
	_beacon = BeaconScript.new()
	add_child(_beacon)
	_beacon.start(discovery_port)
	if bot_count > 0:
		_reconcile_bots()
	_update_beacon()
	_log("Spectrum %s v%s (dev build %s) listening on ws://0.0.0.0:%d" % [
		"hosted server" if host_token != "" else "dedicated server",
		ProjectSettings.get_setting("application/config/version", "dev"),
		BuildInfo.COMMIT, port])
	_log("map: %s (%s), round=%ds, mode=%s, voting=%s, discovery udp=%d" % [
		String(_map_info.get("name", map_id)), map_id, round_seconds, _mode,
		"on" if voting_enabled else "off", discovery_port])

func _parent_alive() -> bool:
	if _parent_pid <= 0:
		return true
	if OS.get_name() == "Windows":
		var out := []
		OS.execute("tasklist", ["/FI", "PID eq %d" % _parent_pid, "/NH"], out, true)
		return not out.is_empty() and str(out[0]).find(str(_parent_pid)) >= 0
	return OS.execute("kill", ["-0", str(_parent_pid)]) == 0

func _countdown_active() -> bool:
	return _countdown_end_ms > 0

func _update_beacon() -> void:
	if _beacon == null:
		return
	var beacon_map_id := _selected_map_id
	var beacon_map_name := "Random" if _selected_map_id == Maps.RANDOM_ID \
		else String(_map_info.get("name", _selected_map_id))
	if not _lobby:
		beacon_map_id = map_id
		beacon_map_name = String(_map_info.get("name", map_id))
	_beacon.info = {
		"name": server_name,
		"map_id": beacon_map_id,
		"map_name": beacon_map_name,
		"mode": _mode,
		"players": rules.players.size(),
		"max_players": config.max_players,
		"ws_port": port,
		"in_match": not _lobby,
		"hosted": host_token != "",
	}

func _active_client_ids() -> Array:
	var out := []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if not bool(c.get("spectator", false)) and c.get("state") != null:
			out.append(id)
	return out

func _active_client_count() -> int:
	return _active_client_ids().size()

func _physics_process(delta: float) -> void:
	_server._poll()
	if rules != null:
		rules.advance_time(delta)
	var now_ms := int(Time.get_ticks_msec())
	if _host_stop_at_ms > 0 and now_ms >= _host_stop_at_ms:
		_log("hosted server shutting down")
		get_tree().quit(0)
		return
	if _parent_pid > 0:
		_parent_check_timer -= delta
		if _parent_check_timer <= 0.0:
			_parent_check_timer = 1.0
			if not _parent_alive():
				_log("host process exited — stopping hosted server")
				get_tree().quit(0)
				return
	if _countdown_end_ms > 0:
		var now_f := float(Time.get_ticks_msec())
		var remaining := int(ceil((_countdown_end_ms - now_f) / 1000.0))
		if now_f >= float(_countdown_end_ms):
			_countdown_end_ms = 0
			_countdown_last_sent = -1
			if _can_start_ready_match():
				_start_match()
			else:
				_server.broadcast_binary(Protocol.pack({
					"t": Protocol.COUNTDOWN, "seconds": -1}))
				_log("countdown expired with fewer than 2 ready participants — cancelled")
		elif remaining != _countdown_last_sent:
			_countdown_last_sent = remaining
			_server.broadcast_binary(Protocol.pack({
				"t": Protocol.COUNTDOWN, "seconds": remaining}))
	_tick_vote(now_ms)
	_tick_results_auto_ready(now_ms)
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		c.cooldown = maxf(0.0, float(c.cooldown) - delta)
		_tick_client_effect(c, delta)
	if not _lobby and not _match_over_logged:
		_tick_powerups(delta)
		_tick_melee()
		var bot_sig := _bot_effect_sig()
		if bot_sig != _last_bot_effect_sig:
			_last_bot_effect_sig = bot_sig
			_powerups_dirty = true
	if _powerups_dirty:
		_powerups_dirty = false
		_broadcast_powerups()
	if not _match_over_logged:
		var now2 := int(Time.get_ticks_msec())
		var timer_done := _round_end_ms > 0 and now2 >= _round_end_ms
		var colour_done := rules.players.size() >= 2 and rules.is_game_over()
		if timer_done or colour_done:
			_end_match("timer" if timer_done and not colour_done else "colour")
	# One shared STATE frame per physics tick (60 Hz), fanned out once.
	# Stop streaming during results: `_end_match` restores next round's
	# starting colours, which must not repaint the finished match's bots
	# on clients (the results snapshot keeps the final colours).
	if not _lobby and not _match_over_logged:
		_broadcast_state()
	_update_beacon()

## Auto-ready every active player after the results countdown expires
## (ADR-0020): returns the lobby (promoting spectators) with everyone ready,
## which lets the normal all-ready auto-countdown start the next match.
func _tick_results_auto_ready(now_ms: int) -> void:
	if _results_auto_ready_end_ms <= 0 or _lobby:
		return
	if not _match_over_logged:
		_results_auto_ready_end_ms = 0
		return
	var remaining := maxi(0, int(ceil((_results_auto_ready_end_ms
		- float(now_ms)) / 1000.0)))
	if remaining <= 0:
		_results_auto_ready_end_ms = 0
		_results_auto_ready_sent = -1
		_auto_ready_from_results()
		return
	if remaining != _results_auto_ready_sent:
		_results_auto_ready_sent = remaining
		_broadcast_results_countdown(remaining)

func _broadcast_results_countdown(seconds: int) -> void:
	# Reuse COUNTDOWN with a flag so clients can show the results-screen
	# countdown without confusing it with the pre-match countdown overlay.
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.COUNTDOWN, "seconds": maxi(0, seconds),
		"results": true}))

func _auto_ready_from_results() -> void:
	if _lobby or not _match_over_logged:
		return
	_log("results countdown expired — auto-readying every active player")
	_lobby = true
	_match_over_logged = false
	_promote_spectators()
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if not bool(c.get("spectator", false)) and c.get("state") != null:
			c.ready = true
			_server.send_binary(int(id), Protocol.pack({"t": Protocol.LOBBY}))
	_send_lobby_state()
	_broadcast_roster()
	_broadcast_results_countdown(-1)
	_update_beacon()
	_maybe_auto_countdown()

func _end_match(reason: String) -> void:
	if _match_over_logged:
		return
	_match_over_logged = true
	_round_end_ms = 0
	var winner = rules.winner()
	_log("match over (%s): %s wins %s %s" % [
		reason,
		winner.display_name if winner != null else "?",
		String(_map_info.get("name", ArenaMap.MAP_NAME)),
		config.palette_color_name(winner.color_index if winner != null else 0)])
	# Fold this match's points into each player's cumulative session total
	# before snapshotting standings (reset_match_stats leaves total_score).
	rules.commit_match_scores()
	# Snapshot final colours/score/totals BEFORE restoring next round's
	# starting palette.
	var standings := []
	for p in rules.standings():
		standings.append({
			"id": p.id, "name": p.display_name,
			"color": p.color_index, "score": p.score,
			"total_score": p.total_score,
		})
	_results_auto_ready_end_ms = int(Time.get_ticks_msec()) \
		+ maxi(0, results_auto_ready_seconds) * 1000 \
		if results_auto_ready_seconds > 0 else 0
	_results_auto_ready_sent = -1
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.MATCH_OVER,
		"standings": standings,
		"winner": winner.id if winner != null else -1,
		"auto_ready_seconds": maxi(0, results_auto_ready_seconds),
	}))
	# Stop bots and clear in-flight shots while results/lobby are shown.
	_set_bots_active(false)
	_clear_paintballs()
	_clear_all_powerup_state()
	_broadcast_powerups()
	for cid in _clients.keys():
		if not bool(_clients[cid].get("spectator", false)):
			_clients[cid].ready = false
	rules.reset_colors(_start_colors)
	_broadcast_roster()
	_update_beacon()

# ---------------------------------------------------------------- lobby ----

func _on_message(id: int, payload: PackedByteArray) -> void:
	_handle_message.call_deferred(id, payload)

func _handle_message(id: int, payload: PackedByteArray) -> void:
	var msg := Protocol.unpack(payload)
	if msg.is_empty():
		return
	match String(msg.get("t", "")):
		Protocol.HELLO:
			_on_hello(id, msg)
		Protocol.READY:
			_on_ready(id, msg)
		Protocol.START_REQUEST:
			_on_start_request(id)
		Protocol.RETURN:
			_on_return(id, msg)
		Protocol.INPUT:
			_on_input(id, msg)
		Protocol.PROP_HIT:
			_on_prop_hit(id, msg)
		Protocol.HOST_SETTINGS:
			_on_host_settings(id, msg)
		Protocol.HOST_STOP:
			_on_host_stop(id)
		Protocol.VOTE_START:
			_on_vote_start(id, msg)
		Protocol.VOTE_CAST:
			_on_vote_cast(id, msg)
		Protocol.STYLE:
			_on_style(id, msg)
		Protocol.RESET_SCORES:
			_on_reset_scores(id)

func _claim_host(id: int, token: String) -> void:
	if _host_ws >= 0 and _clients.has(_host_ws) and not _clients[_host_ws].get("spectator", false):
		return
	if host_token != "":
		if token == host_token:
			_host_ws = id
	else:
		_host_ws = id

func _send_lobby_state(id := -1) -> void:
	var msg := {
		"t": Protocol.LOBBY_STATE, "map_id": _selected_map_id,
		"mode": _mode, "round_seconds": round_seconds,
		"bot_count": bot_count, "server_name": server_name,
		"voting_enabled": voting_enabled,
	}
	if id >= 0:
		_server.send_binary(id, Protocol.pack(msg))
	else:
		_server.broadcast_binary(Protocol.pack(msg))

func _new_proxy(id: int, state: PlayerState) -> RemotePlayer:
	var spawns: Array = _map_info.get("spawns", [])
	var proxy := RemotePlayer.new()
	proxy.name = "Remote%d" % id
	if not spawns.is_empty():
		proxy.position = spawns[state.id % spawns.size()]
	add_child(proxy)
	proxy.player_state = state
	proxy.ws_id = id
	proxy.painted.connect(_on_painted.bind(proxy))
	return proxy

func _on_hello(id: int, msg: Dictionary) -> void:
	if _clients.has(id):
		return
	var display_name := String(msg.get("name", "player")).strip_edges()
	if display_name.is_empty():
		display_name = "player"
	var head_style := BotCustomization.normalize_head(
		String(msg.get("head", BotCustomization.DEFAULT_HEAD)))
	var body_style := BotCustomization.normalize_body(
		String(msg.get("body", BotCustomization.DEFAULT_BODY)))
	var token := String(msg.get("host_token", ""))
	if not _lobby:
		# Spectator for the remainder of the current round.
		if _clients.size() >= config.max_players + 8:
			_server.send_binary(id, Protocol.pack({
				"t": Protocol.SHUT_DOWN, "reason": "server full"}))
			_server.close_client(id)
			return
		_clients[id] = {
			"name": display_name, "state": null, "ready": false,
			"head": head_style, "body": body_style,
			"proxy": null, "yaw": 0.0, "pitch": 0.0, "cooldown": 0.0,
			"aim_target": Vector3.ZERO, "aim_yaw": 0.0, "aim_pitch": 0.0,
			"effect": null, "ws": id, "spectator": true,
			"host": (_host_ws == id),
		}
		_claim_host(id, token)
		_clients[id].host = (_host_ws == id)
		_log("%s joined as spectator (ws %d)" % [display_name, id])
		_server.send_binary(id, Protocol.pack({
			"t": Protocol.WELCOME, "id": id, "map_id": map_id,
			"roster": _roster(), "host": _host_ws == id,
			"spectator": true, "in_match": true}))
		_send_lobby_state(id)
		_send_vote_state(id)
		_server.send_binary(id, Protocol.pack(_powerups_snapshot()))
		_broadcast_roster()
		_update_beacon()
		return
	if rules.players.size() >= config.max_players:
		# Humans take priority over lobby bots when the room is full.
		_remove_one_bot()
	var state: PlayerState = rules.add_player(display_name)
	if state == null:
		_server.send_binary(id, Protocol.pack({
			"t": Protocol.SHUT_DOWN, "reason": "room full"}))
		_server.close_client(id)
		return
	state.head_style = head_style
	state.body_style = body_style
	var proxy := _new_proxy(id, state)
	var locked_ready := _countdown_active()
	_clients[id] = {
		"name": display_name,
		"state": state,
		"head": head_style, "body": body_style,
		"ready": locked_ready,
		"proxy": proxy,
		"yaw": 0.0,
		"pitch": 0.0,
		"cooldown": 0.0,
		"aim_target": Vector3.ZERO,
		"aim_yaw": 0.0,
		"aim_pitch": 0.0,
		"effect": null,
		"ws": id,
		"spectator": false,
		"host": false,
	}
	_claim_host(id, token)
	_clients[id].host = (_host_ws == id)
	_start_colors[state.id] = state.color_index
	_log("%s joined (ws %d, color %s%s)" % [display_name, id,
		config.palette_color_name(state.color_index),
		", host" if _host_ws == id else ""])
	_server.send_binary(id, Protocol.pack({
		"t": Protocol.WELCOME, "id": id, "map_id": _selected_map_id,
		"roster": _roster(), "host": _host_ws == id,
		"spectator": false, "in_match": false}))
	_send_lobby_state(id)
	_send_vote_state(id)
	if locked_ready:
		_server.send_binary(id, Protocol.pack({
			"t": Protocol.COUNTDOWN,
			"seconds": int(ceil((_countdown_end_ms
				- Time.get_ticks_msec()) / 1000.0))}))
	_broadcast_roster()
	_update_beacon()
	if not _vote.is_empty() and _lobby:
		# A new active player changes the eligible-voter count.
		_broadcast_vote_state()

func _on_style(id: int, msg: Dictionary) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	var head_style := BotCustomization.normalize_head(
		String(msg.get("head", BotCustomization.DEFAULT_HEAD)))
	var body_style := BotCustomization.normalize_body(
		String(msg.get("body", BotCustomization.DEFAULT_BODY)))
	c["head"] = head_style
	c["body"] = body_style
	if c.get("state") != null:
		c.state.head_style = head_style
		c.state.body_style = body_style
	_broadcast_roster()

## Host-only lobby control: reset both current-match and cumulative scores
## for every player (humans and bots) to zero.
func _on_reset_scores(id: int) -> void:
	if id != _host_ws:
		_log("non-host ws %d tried to reset scores — ignored" % id)
		return
	if not _lobby or _countdown_active():
		_log("host tried to reset scores outside the lobby — ignored")
		return
	rules.reset_all_scores()
	_log("host reset all scores to zero")
	_broadcast_roster()

func _on_ready(id: int, msg: Dictionary) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)) or c.get("state") == null:
		return
	if not _lobby:
		return
	var want := bool(msg.get("ready", false))
	if _countdown_active():
		if not want:
			_log("%s (ws %d) tried to unready during countdown — locked" % [
				String(c.name), id])
			_broadcast_roster()
		return
	c.ready = want
	_log("%s (ws %d) %s" % [String(c.name), id,
		"is READY" if c.ready else "is no longer ready"])
	_broadcast_roster()
	_maybe_auto_countdown()

func _on_start_request(id: int) -> void:
	# Only the host/server can force-start. Normal lobbies auto-countdown
	# when everyone is ready; a host force-start makes the host ready and
	# moves every other unready active player to spectators for this match.
	if not _lobby or _countdown_active() or not _clients.has(id):
		return
	if id != _host_ws:
		return
	var host_c: Dictionary = _clients[id]
	if bool(host_c.get("spectator", false)) or host_c.get("state") == null:
		return
	host_c.ready = true
	var active := _active_client_ids()
	var ready_ids := []
	var unready_ids := []
	for cid in active:
		if bool(_clients[cid].ready):
			ready_ids.append(int(cid))
		else:
			unready_ids.append(int(cid))
	var ready_participants := ready_ids.size() + _live_bot_nodes().size()
	if ready_participants < 2:
		_log("%s wants to start, but needs at least 2 ready players (including bots)" %
			String(host_c.get("name", "?")))
		_broadcast_roster()
		return
	for cid in unready_ids:
		_demote_lobby_client_to_spectator(int(cid))
	_log("host force-start: %d ready players + %d bots start, %d unready moved to spectators" % [
		ready_ids.size(), _live_bot_nodes().size(), unready_ids.size()])
	_broadcast_roster()
	_update_beacon()
	_arm_countdown()

func _demote_lobby_client_to_spectator(sid: int) -> void:
	var c: Dictionary = _clients.get(sid, {})
	if c.is_empty() or bool(c.get("spectator", false)) or c.get("state") == null:
		return
	var st: PlayerState = c.state
	var proxy: RemotePlayer = c.get("proxy")
	if proxy != null and is_instance_valid(proxy):
		proxy.queue_free()
	rules.remove_player(st)
	_start_colors.erase(st.id)
	_spawn_assign.erase(st.id)
	c.state = null
	c.proxy = null
	c.ready = false
	c.spectator = true
	c.effect = null
	# If they were still on the previous results screen, bounce them back to
	# the menu lobby as a spectator (lobby-menu clients ignore this message).
	_server.send_binary(sid, Protocol.pack({"t": Protocol.LOBBY}))
	_log("%s was not ready — moved to spectators" % String(c.get("name", "?")))

## Ready participants = ready active humans + lobby bots (bots are always
## ready). A match needs at least two participants.
func _ready_participants() -> int:
	var n := _live_bot_nodes().size()
	for id in _active_client_ids():
		if bool(_clients[id].ready):
			n += 1
	return n

func _can_start_ready_match() -> bool:
	return _active_client_count() >= 1 and _all_ready() \
		and _ready_participants() >= 2

func _maybe_auto_countdown() -> bool:
	if not _lobby or _countdown_active():
		return false
	if not _can_start_ready_match():
		return false
	return _arm_countdown()

func _arm_countdown() -> bool:
	if not _lobby or _countdown_active():
		return true
	if not _can_start_ready_match():
		return false
	if not _vote.is_empty():
		_close_vote("cancelled")
	_countdown_end_ms = int(Time.get_ticks_msec()) + countdown_seconds * 1000
	_countdown_last_sent = -1
	_log("all ready (%d players including bots) — countdown: %ds" % [
		_ready_participants(), countdown_seconds])
	_broadcast_countdown()
	_countdown_last_sent = countdown_seconds
	return true

func _broadcast_countdown() -> void:
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.COUNTDOWN, "seconds": countdown_seconds}))

func _on_host_settings(id: int, msg: Dictionary) -> void:
	if id != _host_ws or not _lobby or _countdown_active():
		return
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)):
		return
	var new_map := _selected_map_id
	var want_map := String(msg.get("map_id", _selected_map_id))
	if Maps.is_choice(want_map):
		new_map = want_map
	var new_mode := _mode
	var want_mode := String(msg.get("mode", _mode))
	if want_mode == "color_war":
		new_mode = want_mode
	var new_round := round_seconds
	var want_round := int(msg.get("round_seconds", round_seconds))
	if want_round == 0 or (want_round >= 60 and want_round <= 3600):
		new_round = want_round
	var new_bots := clampi(int(msg.get("bot_count", bot_count)), 0,
		config.max_players - 1)
	var new_voting := bool(msg.get("voting_enabled", voting_enabled))
	var changed := new_map != _selected_map_id or new_mode != _mode \
		or new_round != round_seconds or new_bots != bot_count \
		or new_voting != voting_enabled
	if changed and not _vote.is_empty():
		_close_vote("cancelled")
	_selected_map_id = new_map
	_mode = new_mode
	round_seconds = new_round
	bot_count = new_bots
	voting_enabled = new_voting
	_log("host settings: map=%s mode=%s round=%ds bots=%d voting=%s" % [
		_selected_map_id, _mode, round_seconds, bot_count,
		"on" if voting_enabled else "off"])
	if _reconcile_bots():
		_broadcast_roster()
	_send_lobby_state()
	_update_beacon()
	_maybe_auto_countdown()

# ---------------------------------------------------------------- voting ---

func _tick_vote(now_ms: int) -> void:
	if _vote.is_empty():
		return
	if not _lobby or not voting_enabled or _countdown_active():
		_close_vote("cancelled")
		return
	var end_ms := int(_vote.get("end_ms", 0))
	if now_ms >= end_ms:
		_close_vote("failed")
		return
	var remaining := maxi(0, int(ceil((end_ms - now_ms) / 1000.0)))
	if remaining != int(_vote.get("last_sent_remaining", -1)):
		_vote.last_sent_remaining = remaining
		_broadcast_vote_state()

func _vote_tally(v: Dictionary) -> Dictionary:
	var eligible := _active_client_ids()
	var yes := 0
	var no := 0
	var votes: Dictionary = v.get("votes", {})
	for cid in eligible:
		if votes.has(cid):
			if bool(votes[cid]):
				yes += 1
			else:
				no += 1
	return {"yes": yes, "no": no, "eligible": eligible.size()}

func _vote_message(active: bool, v: Dictionary, result: String) -> Dictionary:
	var tally := _vote_tally(v)
	var remaining := 0
	if active and int(v.get("end_ms", 0)) > 0:
		remaining = maxi(0, int(ceil((int(v.get("end_ms", 0))
			- Time.get_ticks_msec()) / 1000.0)))
	return {
		"t": Protocol.VOTE_STATE, "active": active,
		"vote_id": int(v.get("id", 0)),
		"kind": String(v.get("kind", "")),
		"map_id": String(v.get("map_id", "")),
		"value": int(v.get("value", 0)),
		"remaining": remaining,
		"yes": int(tally.yes), "no": int(tally.no),
		"eligible": int(tally.eligible),
		"result": result,
	}

func _send_vote_state(id := -1) -> void:
	var msg: Dictionary
	if _vote.is_empty():
		msg = {"t": Protocol.VOTE_STATE, "active": false, "vote_id": 0,
			"kind": "", "map_id": "", "value": 0, "remaining": 0,
			"yes": 0, "no": 0, "eligible": _active_client_count(),
			"result": ""}
	else:
		msg = _vote_message(true, _vote, "")
	if id >= 0:
		_server.send_binary(id, Protocol.pack(msg))
	else:
		_server.broadcast_binary(Protocol.pack(msg))

func _broadcast_vote_state() -> void:
	if _vote.is_empty():
		_send_vote_state()
		return
	_server.broadcast_binary(Protocol.pack(_vote_message(true, _vote, "")))

func _on_vote_start(id: int, msg: Dictionary) -> void:
	if not _lobby or _countdown_active() or not voting_enabled:
		return
	if id == _host_ws:
		return  # hosts change settings directly; only guests suggest votes
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)) \
			or c.get("state") == null:
		return
	if not _vote.is_empty():
		return
	var kind := String(msg.get("kind", ""))
	var map_id := String(msg.get("map_id", ""))
	var value := int(msg.get("value", 0))
	match kind:
		"map":
			if not Maps.is_choice(map_id) or map_id == _selected_map_id:
				return
		"round":
			if not (value == 0 or (value >= 60 and value <= 3600)) \
					or value == round_seconds:
				return
		"bots":
			if value < 0 or value > config.max_players - 1 \
					or value == bot_count:
				return
		_:
			return
	var vid := _next_vote_id
	_next_vote_id = (_next_vote_id % 65535) + 1
	var now_ms := Time.get_ticks_msec()
	_vote = {
		"id": vid, "kind": kind, "map_id": map_id, "value": value,
		"initiator": id,
		"end_ms": now_ms + maxi(0, vote_seconds) * 1000,
		"votes": {id: true},
		"last_sent_remaining": -1,
	}
	_log("vote #%d opened by %s: %s %s %d" % [vid,
		String(c.get("name", "?")), kind, map_id, value])
	if not _check_vote_resolution():
		_broadcast_vote_state()

func _on_vote_cast(id: int, msg: Dictionary) -> void:
	if _vote.is_empty() or not _lobby or not voting_enabled:
		return
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)) \
			or c.get("state") == null:
		return
	if int(msg.get("vote_id", -1)) != int(_vote.get("id", 0)):
		return
	var yes := bool(msg.get("yes", false))
	var votes: Dictionary = _vote.get("votes", {})
	if votes.has(id) and bool(votes[id]) == yes:
		return
	votes[id] = yes
	_log("%s (ws %d) voted %s on vote #%d" % [
		String(c.get("name", "?")), id, "YES" if yes else "NO",
		int(_vote.get("id", 0))])
	if not _check_vote_resolution():
		_broadcast_vote_state()

## Returns true when the vote resolved (passed/failed/cancelled).
func _check_vote_resolution() -> bool:
	if _vote.is_empty():
		return true
	var tally := _vote_tally(_vote)
	var eligible := int(tally.eligible)
	if eligible <= 0:
		_close_vote("cancelled")
		return true
	var needed := int(ceil(float(eligible) * 0.5))
	if int(tally.yes) >= needed:
		_close_vote("passed")
		return true
	if int(tally.no) >= needed:
		_close_vote("failed")
		return true
	return false

func _close_vote(result: String) -> void:
	if _vote.is_empty():
		return
	var v: Dictionary = _vote
	_vote = {}
	var tally := _vote_tally(v)
	var msg := _vote_message(false, v, result)
	_log("vote #%d %s (%d yes / %d no / %d eligible)" % [
		int(v.get("id", 0)), result, int(tally.yes), int(tally.no),
		int(tally.eligible)])
	_server.broadcast_binary(Protocol.pack(msg))
	if result == "passed":
		_apply_voted_setting(v)

func _apply_voted_setting(v: Dictionary) -> void:
	var kind := String(v.get("kind", ""))
	var map_id := String(v.get("map_id", ""))
	var value := int(v.get("value", 0))
	match kind:
		"map":
			if Maps.is_choice(map_id):
				_selected_map_id = map_id
		"round":
			if value == 0 or (value >= 60 and value <= 3600):
				round_seconds = value
		"bots":
			bot_count = clampi(value, 0, config.max_players - 1)
			if _reconcile_bots():
				_broadcast_roster()
	_log("vote applied: map=%s round=%ds bots=%d" % [
		_selected_map_id, round_seconds, bot_count])
	_send_lobby_state()
	_update_beacon()
	_maybe_auto_countdown()

func _on_host_stop(id: int) -> void:
	if id != _host_ws:
		return
	_log("host requested session shutdown")
	_begin_host_shutdown("The host ended the session.")

func _begin_host_shutdown(reason: String) -> void:
	if _host_stop_at_ms > 0:
		return
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.SHUT_DOWN, "reason": reason}))
	# Give the farewell frame time to reach every client before this process
	# exits (process exit closes the sockets cleanly enough for LAN clients).
	_host_stop_at_ms = int(Time.get_ticks_msec()) + 500

func _promote_spectators() -> void:
	if _clients.is_empty():
		return
	var promoted := []
	for sid in _clients.keys():
		var c: Dictionary = _clients[sid]
		if not bool(c.get("spectator", false)):
			continue
		if rules.players.size() >= config.max_players:
			if not _remove_one_bot():
				break
		var state: PlayerState = rules.add_player(String(c.name))
		if state == null:
			continue
		state.head_style = BotCustomization.normalize_head(
			String(c.get("head", BotCustomization.DEFAULT_HEAD)))
		state.body_style = BotCustomization.normalize_body(
			String(c.get("body", BotCustomization.DEFAULT_BODY)))
		var proxy := _new_proxy(int(sid), state)
		c.state = state
		c.proxy = proxy
		c.spectator = false
		c.ready = false
		_start_colors[state.id] = state.color_index
		promoted.append(int(sid))
		_log("%s promoted from spectator to player" % String(c.name))
	for sid in promoted:
		_server.send_binary(sid, Protocol.pack({"t": Protocol.LOBBY}))
	# Spectators that cannot fit into the next round are released cleanly.
	for sid in _clients.keys().duplicate():
		var sc: Dictionary = _clients[sid]
		if bool(sc.get("spectator", false)):
			_server.send_binary(int(sid), Protocol.pack({
				"t": Protocol.SHUT_DOWN, "reason": "room full"}))
			_server.close_client(int(sid))
	if not promoted.is_empty():
		_broadcast_roster()
		_update_beacon()

func _on_return(id: int, msg := {}) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)) or c.get("state") == null:
		return
	if _countdown_active():
		return
	# The host may open the lobby without becoming ready (so they can change
	# map / bots / rules before the next countdown). Everyone else pressing
	# READY returns ready; non-host lobby-only requests are treated as READY.
	var want_ready := bool(msg.get("ready", true))
	if not want_ready and id != _host_ws:
		want_ready = true
	c.ready = want_ready
	if c.ready:
		_log("%s (ws %d) pressed READY — returning to lobby" % [String(c.name), id])
	else:
		_log("%s (ws %d) opened the lobby (not ready)" % [String(c.name), id])
	if not _lobby:
		_lobby = true
		_results_auto_ready_end_ms = 0
		_results_auto_ready_sent = -1
		_promote_spectators()
	_server.send_binary(id, Protocol.pack({"t": Protocol.LOBBY}))
	_send_lobby_state()
	_broadcast_roster()
	_update_beacon()
	_maybe_auto_countdown()

func _all_ready() -> bool:
	var ids := _active_client_ids()
	if ids.is_empty():
		return false
	for id in ids:
		if not _clients[id].ready:
			return false
	return true

func _live_bot_nodes() -> Array:
	var out := []
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			out.append(node)
	return out

func _remove_bot_node(node: Node) -> void:
	var bs = node.player_state
	if bs != null:
		rules.remove_player(bs)
		_start_colors.erase(bs.id)
		_spawn_assign.erase(bs.id)
		_bot_targets.erase(bs.id)
	node.remove_from_group("players")
	node.remove_from_group("player_targets")
	node.queue_free()

func _remove_one_bot() -> bool:
	var bots := _live_bot_nodes()
	if bots.is_empty():
		return false
	_remove_bot_node(bots[bots.size() - 1])
	return true

func _clear_bots() -> void:
	for node in _live_bot_nodes():
		_remove_bot_node(node)

func _set_bots_active(active: bool) -> void:
	for node in _live_bot_nodes():
		node.set_physics_process(active)

func _clear_paintballs() -> void:
	for node in get_tree().get_nodes_in_group("paintballs"):
		if node is Paintball:
			node.queue_free()

func _effective_bot_target() -> int:
	return clampi(bot_count, 0, maxi(0, config.max_players - _active_client_count()))

## Keep live bots and MatchRules exactly in sync with the lobby bot count.
## Reuses existing bots (stable ids/colors) when the count already matches.
func _reconcile_bots() -> bool:
	var desired := _effective_bot_target()
	var current := _live_bot_nodes().size()
	if current == desired:
		return false
	_clear_bots()
	if desired > 0:
		BotLoader.spawn_bots(self, rules, config, desired,
			_map_info.get("spawns", []), _map_info.get("nav_nodes", []),
			_map_info.get("nav_edges", []))
	register_bot_paints()
	_set_bots_active(not _lobby)
	_log("bots reconciled to %d (requested %d)" % [desired, bot_count])
	return true

func _ensure_selected_map() -> void:
	var target := _selected_map_id
	if target == Maps.RANDOM_ID:
		target = Maps.random_map(_last_played_map_id)
	if String(_map_info.get("map_id", "")) == target:
		map_id = target
		return
	var old_root = _map_info.get("root")
	if old_root != null and is_instance_valid(old_root):
		old_root.queue_free()
		remove_child(old_root)
	_spawn_assign = {}
	_prop_tints = {}
	_map_info = ArenaMap.build(self, target)
	map_id = String(_map_info.get("map_id", target))
	_log("map switched to %s (%s)" % [String(_map_info.get("name", map_id)), map_id])

func _start_match() -> void:
	if not _vote.is_empty():
		_close_vote("cancelled")
	_lobby = false
	_match_over_logged = false
	_results_auto_ready_end_ms = 0
	_results_auto_ready_sent = -1
	_prop_tints = {}
	_countdown_end_ms = 0
	_countdown_last_sent = -1
	_ensure_selected_map()
	_last_played_map_id = map_id
	_reconcile_bots()
	register_bot_paints()
	for node in _live_bot_nodes():
		if node.has_method("reset_for_match"):
			node.reset_for_match()
	_set_bots_active(true)
	rules.reset_colors(_start_colors)
	rules.reset_match_stats()
	_reset_powerups()
	var candidates: Array = _map_info.get("spawns", [])
	var picks := SpawnPicker.assign(rules.players.size(), candidates)
	for i in rules.players.size():
		var st = rules.players[i]
		_spawn_assign[st.id] = picks[i]
		for cid in _clients.keys():
			var cc: Dictionary = _clients[cid]
			if not bool(cc.get("spectator", false)) and cc.get("proxy") != null \
					and cc.state == st:
				cc.proxy.global_position = picks[i] + Vector3(0, 0.1, 0)
	for node in get_tree().get_nodes_in_group("players"):
		if node.player_state != null \
				and _spawn_assign.has(node.player_state.id):
			node.global_position = _spawn_assign[node.player_state.id] \
				+ Vector3(0, 0.1, 0)
	_round_end_ms = int(Time.get_ticks_msec()) + round_seconds * 1000 \
		if round_seconds > 0 else 0
	_log("%d players are painting %s (%ds round)" % [rules.players.size(),
		String(_map_info.get("name", ArenaMap.MAP_NAME)), round_seconds])
	_broadcast_roster()
	var prop_rows := []
	for pid in _prop_tints:
		prop_rows.append({"id": pid, "color": _prop_tints[pid]})
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.START, "map_id": map_id, "props": prop_rows}))
	_broadcast_powerups()
	_update_beacon()

func _roster() -> Array:
	var rows := []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if bool(c.get("spectator", false)) or c.get("state") == null:
			rows.append({
				"id": 1000 + int(id), "ws": int(id), "name": String(c.name),
				"color": 0,
				"head": BotCustomization.normalize_head(
					String(c.get("head", BotCustomization.DEFAULT_HEAD))),
				"body": BotCustomization.normalize_body(
					String(c.get("body", BotCustomization.DEFAULT_BODY))),
				"total_score": 0,
				"ready": false, "bot": false,
				"host": false, "spectator": true,
				"spawn": [0.0, 0.2, 0.0],
			})
			continue
		var sp: Vector3 = _spawn_assign.get(c.state.id, Vector3.ZERO)
		rows.append({
			"id": c.state.id, "ws": int(id), "name": String(c.name),
			"color": c.state.color_index,
			"head": c.state.head_style, "body": c.state.body_style,
			"total_score": c.state.total_score,
			"ready": c.ready, "bot": false,
			"host": int(id) == _host_ws, "spectator": false,
			"spawn": [sp.x, sp.y, sp.z],
		})
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			var bs = node.player_state
			if bs == null:
				continue
			var bsp: Vector3 = _spawn_assign.get(bs.id, Vector3.ZERO)
			rows.append({
				"id": bs.id, "ws": -1, "name": bs.display_name,
				"color": bs.color_index,
				"head": bs.head_style, "body": bs.body_style,
				"total_score": bs.total_score,
				"ready": true, "bot": true,
				"host": false, "spectator": false,
				"spawn": [bsp.x, bsp.y, bsp.z],
			})
	return rows

func _broadcast_roster() -> void:
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.ROSTER, "players": _roster()}))

# ----------------------------------------------------------------- match ----

func _on_input(id: int, msg: Dictionary) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)) or c.get("proxy") == null:
		return
	var proxy: RemotePlayer = c.proxy
	var p: Array = msg.get("pos", [])
	if p.size() == 3:
		proxy.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	var qarr: Array = msg.get("quat", [])
	if qarr.size() == 4:
		var q := Quaternion(float(qarr[0]), float(qarr[1]),
			float(qarr[2]), float(qarr[3]))
		if q.length_squared() > 0.001:
			c.quat = q.normalized()
			proxy.global_transform = Transform3D(Basis(c.quat),
				proxy.global_position)
	c.yaw = float(msg.get("yaw", 0.0))
	c.pitch = float(msg.get("pitch", 0.0))
	var aim: Array = msg.get("aim", [])
	if aim.size() == 3:
		c.aim_target = Vector3(float(aim[0]), float(aim[1]), float(aim[2]))
	else:
		c.aim_target = Vector3.ZERO
	_update_client_aim(c)
	if _lobby:
		return
	if bool(msg.get("fire", false)) and float(c.cooldown) <= 0.0:
		_fire_client(c, id)
		if _powerups_dirty:
			_powerups_dirty = false
			_broadcast_powerups()

func _update_client_aim(c: Dictionary) -> void:
	if c.get("proxy") == null:
		return
	var target: Vector3 = c.get("aim_target", Vector3.ZERO)
	if target.length_squared() > 0.0001:
		var centre: Vector3 = c.proxy.global_position \
			+ Vector3(0, PlayerModel.BODY_RADIUS, 0)
		var d := target - centre
		if d.length_squared() > 0.0001:
			c.aim_yaw = atan2(-d.x, -d.z)
			var flat := sqrt(d.x * d.x + d.z * d.z)
			c.aim_pitch = clampf(atan2(d.y, flat),
				-PlayerModel.PITCH_LIMIT, PlayerModel.PITCH_LIMIT)
			return
	c.aim_yaw = float(c.yaw)
	c.aim_pitch = clampf(float(c.pitch), -PlayerModel.PITCH_LIMIT,
		PlayerModel.PITCH_LIMIT)

func _on_prop_hit(id: int, msg: Dictionary) -> void:
	if _lobby:
		return
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty() or bool(c.get("spectator", false)) or c.get("state") == null:
		return
	var pid := int(msg.get("id", -1))
	var props: Array = _map_info.get("props", [])
	if pid < 0 or pid >= props.size():
		return
	var color: int = int(c.state.color_index)
	_prop_tints[pid] = color
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.PROP_PAINT, "id": pid, "color": color}))

func _fire_client(c: Dictionary, shooter_ws: int) -> void:
	var proxy: RemotePlayer = c.proxy
	var aim_yaw := float(c.get("aim_yaw", c.yaw))
	var aim_pitch := float(c.get("aim_pitch", c.pitch))
	var origin := PlayerModel.muzzle_world(proxy.global_position,
		aim_yaw, aim_pitch)
	var dir := PlayerModel.aim_direction(aim_yaw, aim_pitch)
	var target: Vector3 = c.get("aim_target", Vector3.ZERO)
	if target.length_squared() > 0.0001:
		var to_target := target - origin
		if to_target.length_squared() > 0.0001:
			dir = to_target.normalized()
	var eff: PowerUpEffect = c.get("effect")
	var ptype := ""
	if eff != null and eff.is_active():
		ptype = eff.type
	if ptype == PowerUpEffect.TYPE_RAPID \
			and (eff == null or eff.shots_remaining <= 0):
		ptype = ""
	if ptype == PowerUpEffect.TYPE_KAMIKAZE:
		return
	match ptype:
		PowerUpEffect.TYPE_CLUSTER:
			var half_spread := config.cluster_spread_degrees * 0.5
			for offset_deg in [-half_spread, 0.0, half_spread]:
				var d := dir.rotated(Vector3.UP, deg_to_rad(offset_deg))
				_spawn_client_ball(c, shooter_ws, origin, d)
			c.cooldown = config.fire_cooldown
		PowerUpEffect.TYPE_RAPID:
			_spawn_client_ball(c, shooter_ws, origin, dir)
			eff.shots_remaining -= 1
			if eff.shots_remaining <= 0:
				eff.exhausted = true
				c.cooldown = config.rapidfire_exhausted_cooldown
			else:
				c.cooldown = config.rapidfire_cooldown
			_powerups_dirty = true
		_:
			_spawn_client_ball(c, shooter_ws, origin, dir)
			c.cooldown = config.fire_cooldown

func _spawn_client_ball(c: Dictionary, shooter_ws: int, origin: Vector3,
		dir: Vector3) -> void:
	var ball := Paintball.new()
	ball.authoritative_only = true
	add_child(ball)
	ball.global_position = origin
	ball.owner_state = c.state
	ball.ignore_state = c.state
	ball.rules = rules
	ball.launch(dir, config.player_throw_force, 0.0)
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.BALL,
		"pos": [origin.x, origin.y, origin.z],
		"dir": [dir.x, dir.y, dir.z],
		"color": int(c.state.color_index),
		"owner": c.state.id,
		"shooter_ws": shooter_ws,
	}))

# ------------------------------------------------------- powerups (server) ---

func _random_powerup_type() -> String:
	var pool: Array = _map_info.get("powerup_pool", PowerUpEffect.ALL_TYPES)
	if pool.is_empty():
		pool = PowerUpEffect.ALL_TYPES
	return String(pool[_pickup_rng.randi_range(0, pool.size() - 1)])

func _bot_effect_sig() -> String:
	var sig := ""
	for node in get_tree().get_nodes_in_group("players"):
		if not (node is Bot) or node.player_state == null or node.thrower == null:
			continue
		var eff: PowerUpEffect = node.thrower.active_effect
		sig += "%d:%s;" % [node.player_state.id,
			eff.type if eff != null and eff.is_active() else "-"]
	return sig

func _clear_all_powerup_state() -> void:
	_pickups = []
	_last_bot_effect_sig = ""
	_powerups_dirty = false
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		c.effect = null
		if c.get("proxy") != null:
			(c.proxy as RemotePlayer).shielded = false
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot and node.thrower != null:
			node.thrower.clear_effect()

func _reset_powerups() -> void:
	_clear_all_powerup_state()
	var points: Array = _map_info.get("powerup_points", [])
	for i in points.size():
		_pickups.append({
			"index": i, "pos": points[i], "type": _random_powerup_type(),
			"active": true, "respawn_timer": 0.0,
		})

func _tick_client_effect(c: Dictionary, delta: float) -> void:
	var eff: PowerUpEffect = c.get("effect")
	if eff == null:
		return
	if eff.is_rapid():
		if eff.exhausted and float(c.cooldown) <= 0.0:
			c.effect = null
			_set_proxy_shield(c)
			_powerups_dirty = true
	else:
		eff.tick_duration(delta)
		if not eff.is_active():
			c.effect = null
			_set_proxy_shield(c)
			_powerups_dirty = true

func _set_proxy_shield(c: Dictionary) -> void:
	if c.get("proxy") == null:
		return
	var eff: PowerUpEffect = c.get("effect")
	(c.proxy as RemotePlayer).shielded = eff != null \
		and eff.is_shield() and eff.is_active()

func _touches_pickup(player_pos: Vector3, pad: Vector3) -> bool:
	var dx := player_pos.x - pad.x
	var dz := player_pos.z - pad.z
	return dx * dx + dz * dz <= PICKUP_TOUCH_RADIUS * PICKUP_TOUCH_RADIUS \
		and absf(player_pos.y - pad.y) <= 2.0

func _pickup_collector(pad: Vector3) -> Dictionary:
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if bool(c.get("spectator", false)) or c.get("proxy") == null:
			continue
		if _touches_pickup((c.proxy as RemotePlayer).global_position, pad):
			return {"client": c, "ws": int(id)}
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot and node.player_state != null \
				and node.is_physics_processing():
			if _touches_pickup(node.global_position, pad):
				return {"bot": node}
	return {}

func _apply_picked_powerup(collector: Dictionary, ptype: String) -> void:
	var effect := PowerUpEffect.create(ptype, config)
	if collector.has("client"):
		var c: Dictionary = collector.client
		c.effect = effect
		_set_proxy_shield(c)
		_log("%s picked up %s" % [String(c.get("name", "?")), ptype])
	elif collector.has("bot"):
		var bot = collector.bot
		bot.apply_powerup(effect)
		var bname := "Bot"
		if bot.player_state != null:
			bname = bot.player_state.display_name
		_log("%s picked up %s" % [bname, ptype])

func _tick_powerups(delta: float) -> void:
	for p in _pickups:
		if bool(p.active):
			var collector := _pickup_collector(p.pos)
			if not collector.is_empty():
				p.active = false
				p.respawn_timer = config.powerup_respawn_delay
				_apply_picked_powerup(collector, String(p.type))
				_powerups_dirty = true
		else:
			p.respawn_timer = float(p.respawn_timer) - delta
			if float(p.respawn_timer) <= 0.0:
				p.active = true
				p.respawn_timer = 0.0
				p.type = _random_powerup_type()
				_powerups_dirty = true

func _powerups_snapshot() -> Dictionary:
	var pickup_rows := []
	for p in _pickups:
		pickup_rows.append({
			"index": int(p.index),
			"type": PowerUpEffect.type_index(String(p.type)),
			"active": bool(p.active),
		})
	var effect_rows := []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if bool(c.get("spectator", false)) or c.get("state") == null:
			continue
		var eff: PowerUpEffect = c.get("effect")
		if eff == null:
			continue
		effect_rows.append({
			"id": c.state.id, "ws": int(id),
			"type": PowerUpEffect.type_index(eff.type),
			"duration": eff.duration_remaining,
			"shots": eff.shots_remaining,
			"exhausted": eff.exhausted,
		})
	for node in get_tree().get_nodes_in_group("players"):
		if not (node is Bot) or node.player_state == null \
				or node.thrower == null:
			continue
		var beff: PowerUpEffect = node.thrower.active_effect
		if beff == null or not beff.is_active():
			continue
		effect_rows.append({
			"id": node.player_state.id, "ws": -1,
			"type": PowerUpEffect.type_index(beff.type),
			"duration": beff.duration_remaining,
			"shots": beff.shots_remaining,
			"exhausted": beff.exhausted,
		})
	return {"t": Protocol.POWERUPS, "pickups": pickup_rows,
		"effects": effect_rows}

func _broadcast_powerups() -> void:
	if _server == null:
		return
	_server.broadcast_binary(Protocol.pack(_powerups_snapshot()))

## Kamikaze melee: server-authoritative proximity bumps for clients and bots.
## A successful hit reuses MatchRules.resolve_hit and the normal PAINT flow.
func _tick_melee() -> void:
	var actors: Array = []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if bool(c.get("spectator", false)) or c.get("state") == null \
				or c.get("proxy") == null:
			continue
		actors.append({
			"state": c.state, "pos": (c.proxy as RemotePlayer).global_position,
			"effect": c.get("effect"), "ws": int(id), "bot": null,
		})
	for node in get_tree().get_nodes_in_group("players"):
		if not (node is Bot) or node.player_state == null or node.thrower == null:
			continue
		actors.append({
			"state": node.player_state, "pos": node.global_position,
			"effect": node.thrower.active_effect, "ws": -1, "bot": node,
		})
	for attacker in actors:
		var effect: PowerUpEffect = attacker.get("effect")
		if effect == null or not effect.is_active() \
				or effect.type != PowerUpEffect.TYPE_KAMIKAZE:
			continue
		var a_state: PlayerState = attacker.state
		for victim in actors:
			if victim == attacker:
				continue
			var v_state: PlayerState = victim.state
			if v_state == null or v_state.color_index == a_state.color_index:
				continue
			if (attacker.pos as Vector3).distance_to(victim.pos) \
					> config.kamikaze_bump_radius:
				continue
			var result: Dictionary = rules.resolve_hit(a_state, v_state)
			if not bool(result.get("valid", false)):
				continue
			result["shooter_state"] = a_state
			if victim.get("bot") != null:
				victim.bot.on_painted(result)
			else:
				_broadcast_paint(result, int(victim.ws), v_state)

func _on_painted(result: Dictionary, victim_proxy: RemotePlayer) -> void:
	_broadcast_paint(result, victim_proxy.ws_id, victim_proxy.player_state)

func register_bot_paints() -> void:
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			var bs = node.player_state
			if bs == null:
				continue
			if not _start_colors.has(bs.id):
				_start_colors[bs.id] = bs.color_index
			var cb := _on_painted_bot.bind(node)
			if not node.painted.is_connected(cb):
				node.painted.connect(cb)

func _on_painted_bot(result: Dictionary, bot: Node) -> void:
	_broadcast_paint(result, -1, bot.player_state)

func _broadcast_paint(result: Dictionary, victim_ws: int,
		victim_state: PlayerState) -> void:
	var shooter_state: PlayerState = result.get("shooter_state")
	var shooter_ws := -1
	for id in _clients.keys():
		var cc: Dictionary = _clients[id]
		if not bool(cc.get("spectator", false)) and cc.get("state") == shooter_state:
			shooter_ws = id
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.PAINT,
		"shooter": shooter_ws,
		"shooter_id": shooter_state.id if shooter_state != null else 0,
		"victim": victim_ws,
		"victim_id": victim_state.id,
		"old_color": int(result.get("old_color", -1)),
		"new_color": int(result.get("new_color", -1)),
		"points": int(result.get("shooter_points", 0)),
		"bonus": int(result.get("shooter_bonus", 0)),
		"victim_lost": int(result.get("victim_lost", 0)),
		"shooter_score": shooter_state.score if shooter_state != null else 0,
		"victim_score": victim_state.score,
		"shooter_streak": shooter_state.streak if shooter_state != null else 0,
		"victim_streak": victim_state.streak,
		"shooter_paints": shooter_state.total_paints if shooter_state != null else 0,
	}))
	var shooter_name := String(shooter_state.display_name) \
		if shooter_state != null else "?"
	var victim_name := String(victim_state.display_name)
	var total_pts := int(result.get("shooter_points", 0)) \
		+ int(result.get("shooter_bonus", 0))
	_log("%s painted %s %s (+%d)" % [shooter_name, victim_name,
		config.palette_color_name(int(result.get("new_color", -1))),
		total_pts])

func _broadcast_state() -> void:
	var players := []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		if bool(c.get("spectator", false)) or c.get("state") == null \
				or c.get("proxy") == null:
			continue
		var p: RemotePlayer = c.proxy
		var cq: Quaternion = c.get("quat", Quaternion.IDENTITY)
		players.append({
			"id": c.state.id, "ws": int(id),
			"color": c.state.color_index,
			"pos": [p.global_position.x, p.global_position.y, p.global_position.z],
			"yaw": float(c.get("aim_yaw", c.yaw)),
			"pitch": float(c.get("aim_pitch", c.pitch)),
			"quat": [cq.x, cq.y, cq.z, cq.w],
			"target_id": -1,
		})
	_bot_targets = {}
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			var bs = node.player_state
			if bs == null:
				continue
			var target_id := int(node.get_target_id())
			_bot_targets[bs.id] = target_id
			var bq: Quaternion = node.global_transform.basis.get_rotation_quaternion()
			players.append({
				"id": bs.id, "ws": -1, "color": bs.color_index,
				"pos": [node.global_position.x, node.global_position.y,
					node.global_position.z],
				"yaw": node.rotation.y,
				"pitch": node.model.get_aim_pitch() if node.model != null else 0.0,
				"quat": [bq.x, bq.y, bq.z, bq.w],
				"target_id": target_id,
			})
	var remaining := -1
	if _round_end_ms > 0:
		remaining = maxi(0, int(ceil((_round_end_ms
			- Time.get_ticks_msec()) / 1000.0)))
	_server.broadcast_binary(Protocol.pack({
		"t": Protocol.STATE, "players": players, "remaining": remaining}))

# ----------------------------------------------------------- disconnects ---

func _on_disconnected(id: int) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	_clients.erase(id)
	var was_host := id == _host_ws
	if id == _host_ws:
		_host_ws = -1
	if not bool(c.get("spectator", false)) and c.get("state") != null:
		var state: PlayerState = c.state
		var proxy: RemotePlayer = c.proxy
		if proxy != null and is_instance_valid(proxy):
			proxy.queue_free()
		rules.remove_player(state)
		_start_colors.erase(state.id)
	_log("%s (ws %d) left%s" % [String(c.name), id,
		" as spectator" if bool(c.get("spectator", false)) else ""])
	if was_host and host_token != "":
		_begin_host_shutdown("The host ended the session.")
		return
	if was_host:
		# Dedicated server: promote the next active client to host.
		for nid in _active_client_ids():
			_host_ws = int(nid)
			_clients[nid].host = true
			_log("%s promoted to host (ws %d)" % [
				String(_clients[nid].name), int(nid)])
			break
	if not _vote.is_empty():
		var votes: Dictionary = _vote.get("votes", {})
		votes.erase(id)
		if _lobby and voting_enabled and not _countdown_active():
			if not _check_vote_resolution():
				_broadcast_vote_state()
		else:
			_close_vote("cancelled")
	if _lobby and _reconcile_bots():
		_send_lobby_state()
	if not _lobby:
		_broadcast_powerups()
	_broadcast_roster()
	_update_beacon()
	_maybe_auto_countdown()
