extends Node3D

const BuildInfo := preload("res://scripts/build_info.gd")

## Dedicated authoritative server (ADR-0014): hosts the WebSocket server,
## runs the lobby (hello/ready/roster), simulates the match (map physics,
## paintballs, MatchRules hit resolution), fills with bots, and streams
## state to clients. Clients own their own movement and stream it here.

## Listen port; tests override before add_child (a real server may own
## the default port on a shared machine).
var port := 7899
const STATE_HZ := 20.0

var config: GameConfig
var rules: MatchRules
var _server: WebSocketServer
var _map_info: Dictionary = {}
## ws id -> {name, state, ready, proxy, yaw, pitch, cooldown}
var _clients := {}
var _lobby := true
var _state_timer := 0.0
## Starting colour per player state id: restored on return-to-lobby and
## at match start so every round begins with join-order colours
## (author: players must revert to their starting colour).
var _start_colors := {}

## Spawn assignment per state id for the running/last match (v0.8.0).
var _spawn_assign := {}

## Authoritative prop tints this match: prop table id -> palette index.
## Reset at match start; rebroadcast on every validated PROP_HIT so all
## clients converge (and late-join mirrors catch up via START).
var _prop_tints := {}

## Start requests received this lobby (ws id -> true): the first press
## arms the countdown, repeats never restart it, and once EVERY player
## has pressed the countdown is skipped (author spec).
var _start_presses := {}

## Countdown before a requested match starts (seconds; tests shorten it).
var countdown_seconds := 10
var _countdown_end_ms := 0
var _countdown_last_sent := -1
var _match_over_logged := false

func _log(msg: String) -> void:
	var dt := Time.get_datetime_dict_from_system()
	print("%04d-%02d-%02d %02d:%02d:%02d [server] %s" % [
		dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second, msg])

func _ready() -> void:
	if GameFlow.server_booted:
		# A failed scene load can leave a second server node behind; the
		# first one owns the port, this one stands down.
		queue_free()
		return
	GameFlow.server_booted = true
	config = GameConfig.new()
	rules = MatchRules.new(config)
	_map_info = ArenaMap.build(self)
	_server = WebSocketServer.new()
	add_child(_server)
	_server.client_message.connect(_on_message)
	_server.client_disconnected.connect(_on_disconnected)
	if not _server.listen(port):
		printerr("server: cannot listen on port ", port)
		get_tree().quit(1)
	_log("Spectrum dedicated server v%s (dev build %s) listening on ws://0.0.0.0:%d" % [
		ProjectSettings.get_setting("application/config/version", "dev"),
		BuildInfo.COMMIT, port])

func _physics_process(delta: float) -> void:
	_server._poll()
	if _countdown_end_ms > 0:
		var now_ms := float(Time.get_ticks_msec())
		var remaining := int(ceil((_countdown_end_ms - now_ms) / 1000.0))
		if now_ms >= float(_countdown_end_ms):
			_countdown_end_ms = 0
			if _lobby and _all_ready():
				_start_match()
		elif remaining != _countdown_last_sent:
			_countdown_last_sent = remaining
			_server.broadcast(Protocol.pack({
				"t": Protocol.COUNTDOWN, "seconds": remaining}))
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		c.cooldown = maxf(0.0, float(c.cooldown) - delta)
	if not _match_over_logged and rules.players.size() >= 2 \
			and rules.is_game_over():
		_match_over_logged = true
		var winner = rules.winner()
		_log("match over: %s painted %s %s" % [
			winner.display_name if winner != null else "?",
			ArenaMap.MAP_NAME,
			config.palette_color_name(winner.color_index \
				if winner != null else 0)])
		# Round over: everyone is un-ready again (each presses READY on
		# their results screen to return) and colours revert to join
		# order for the next round.
		for cid in _clients.keys():
			_clients[cid].ready = false
		rules.reset_colors(_start_colors)
		_broadcast_roster()
		# Authoritative end-of-match: clients show results from this
		# instead of waiting for their local mirror to converge (which
		# can lag or diverge — author: "server said over, nothing
		# happened").
		var standings := []
		for p in rules.standings():
			standings.append({
				"id": p.id, "name": p.display_name,
				"color": p.color_index, "score": p.score,
			})
		_server.broadcast(Protocol.pack({
			"t": Protocol.MATCH_OVER,
			"standings": standings,
			"winner": winner.id if winner != null else -1,
		}))
	_state_timer -= delta
	if _state_timer <= 0.0:
		_state_timer = 1.0 / STATE_HZ
		_broadcast_state()

# ---------------------------------------------------------------- lobby ----

func _on_message(id: int, payload: PackedByteArray) -> void:
	# Deferred on purpose: handling the message (and its replies) inside
	# the WebSocketServer's poll/dispatch path made the first post-
	# handshake writes never reach the client in exported builds; writes
	# from the physics tick get through fine, so queue handling to idle.
	_handle_message.call_deferred(id, payload.get_string_from_utf8())

func _handle_message(id: int, text: String) -> void:
	var msg := Protocol.unpack(text)
	match String(msg.get("t", "")):
		Protocol.HELLO:
			_on_hello(id, msg)
		Protocol.READY:
			_on_ready(id, msg)
		Protocol.START_REQUEST:
			_on_start_request(id)
		Protocol.RETURN:
			_on_return(id)
		Protocol.INPUT:
			_on_input(id, msg)
		Protocol.PROP_HIT:
			_on_prop_hit(id, msg)

func _on_hello(id: int, msg: Dictionary) -> void:
	if _clients.has(id):
		return
	if not _lobby:
		# Late joiners get bounced (no mid-match joins in v1).
		_server.send_text(id, Protocol.pack({"t": Protocol.SHUT_DOWN}))
		_server.close_client(id)
		return
	var display_name := String(msg.get("name", "player"))
	var state: PlayerState = rules.add_player(display_name)
	if state == null:
		_server.send_text(id, Protocol.pack({"t": Protocol.SHUT_DOWN}))
		_server.close_client(id)
		return
	var spawns: Array = _map_info.get("spawns", [])
	var proxy := RemotePlayer.new()
	proxy.name = "Remote%d" % id
	if not spawns.is_empty():
		proxy.position = spawns[state.id % spawns.size()]
	add_child(proxy)
	proxy.player_state = state
	proxy.ws_id = id
	proxy.painted.connect(_on_painted.bind(proxy))
	_clients[id] = {
		"name": display_name,
		"state": state,
		"ready": false,
		"proxy": proxy,
		"yaw": 0.0,
		"pitch": 0.0,
		"cooldown": 0.0,
		"ws": id,
	}
	_start_colors[state.id] = state.color_index
	_log("%s joined (ws %d, color %s)" % [display_name, id,
		config.palette_color_name(state.color_index)])
	_server.send_text(id, Protocol.pack({
		"t": Protocol.WELCOME, "id": id, "roster": _roster()}))
	_broadcast_roster()

func _on_ready(id: int, msg: Dictionary) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	c.ready = bool(msg.get("ready", false))
	_log("%s (ws %d) %s" % [String(c.name), id,
		"is READY" if c.ready else "is no longer ready"])
	_broadcast_roster()
	if not c.ready:
		_cancel_countdown(String(c.name) + " is no longer ready")

## Start-request vote: the first press arms the countdown; presses from
## the same or other players never restart a running countdown; once
## every connected player has pressed, the countdown is skipped and the
## match starts at once. Never auto-starts without a press (author
## insistence, refined).
func _on_start_request(id: int) -> void:
	if not _lobby:
		return
	_start_presses[id] = true
	var c: Dictionary = _clients.get(id, {})
	_log("%s wants to start (%d/%d pressed)" % [String(c.get("name", "?")),
		_start_presses.size(), _clients.size()])
	if _start_presses.size() >= _clients.size():
		_log("all %d players pressed START — skipping countdown" % _clients.size())
		_start_presses = {}
		_start_match()
		return
	if _countdown_end_ms == 0:
		_countdown_end_ms = int(Time.get_ticks_msec()) \
			+ countdown_seconds * 1000
		_countdown_last_sent = -1
		_log("countdown: %ds before match start" % countdown_seconds)
		_broadcast_countdown()

func _broadcast_countdown() -> void:
	_server.broadcast(Protocol.pack({
		"t": Protocol.COUNTDOWN, "seconds": countdown_seconds}))

## Someone un-readying or leaving during the countdown cancels it.
func _cancel_countdown(reason: String) -> void:
	if _countdown_end_ms == 0:
		return
	_countdown_end_ms = 0
	_log("countdown cancelled: %s" % reason)
	_server.broadcast(Protocol.pack({"t": Protocol.COUNTDOWN, "seconds": -1}))

## Results-screen READY: this player is ready again and the server
## re-opens the lobby so the next round (same map for now) can start.
## Broadcasts LOBBY so clients still on the results screen come too.
func _on_return(id: int) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	c.ready = true
	_log("%s (ws %d) pressed READY — returning to lobby" % [String(c.name), id])
	if not _lobby:
		_lobby = true
		_start_presses = {}
	# Unicast: only THIS player returns; everyone else stays on the
	# results screen until they press READY themselves (author). Sent on
	# every return, not just the first — later returns happen while the
	# server is already back in the lobby.
	_server.send_text(id, Protocol.pack({"t": Protocol.LOBBY}))
	_broadcast_roster()

func _all_ready() -> bool:
	if _clients.is_empty():
		return false
	for id in _clients.keys():
		if not _clients[id].ready:
			return false
	return true

func _start_match() -> void:
	_lobby = false
	_match_over_logged = false
	_start_presses = {}
	_prop_tints = {}
	rules.reset_colors(_start_colors)
	# No bot fill in online matches (author: bots in a player match were
	# unexpected). Bot practice lives in SOLO, offline. The bot-paint
	# hook stays for servers that do spawn bots (tests do).
	register_bot_paints()
	# Fair spawns (v0.8.0): first joiner random, every later player the
	# spot furthest from everyone already placed (SpawnPicker). Proxies
	# and bots move now; clients read their own row's spawn off the
	# roster broadcast below.
	var candidates: Array = _map_info.get("spawns", [])
	var picks := SpawnPicker.assign(rules.players.size(), candidates)
	for i in rules.players.size():
		var st = rules.players[i]
		_spawn_assign[st.id] = picks[i]
		for cid in _clients.keys():
			if _clients[cid].state == st:
				_clients[cid].proxy.global_position = picks[i] + Vector3(0, 0.1, 0)
	for node in get_tree().get_nodes_in_group("players"):
		if node.player_state != null \
				and _spawn_assign.has(node.player_state.id):
			node.global_position = _spawn_assign[node.player_state.id] \
				+ Vector3(0, 0.1, 0)
	# Clients mirror the roster at scene start — rebroadcast AFTER the bot
	# fill so their mirror includes the bots.
	_log("%d players are painting %s" % [rules.players.size(),
		ArenaMap.MAP_NAME])
	_broadcast_roster()
	# Prop tints ride START so a mirror built from this payload is whole.
	var prop_rows := []
	for pid in _prop_tints:
		prop_rows.append({"id": pid, "color": _prop_tints[pid]})
	_server.broadcast(Protocol.pack({"t": Protocol.START,
		"props": prop_rows}))

func _roster() -> Array:
	var rows := []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		var sp: Vector3 = _spawn_assign.get(c.state.id, Vector3.ZERO)
		rows.append({
			"id": c.state.id, "ws": id, "name": c.name,
			"color": c.state.color_index, "ready": c.ready, "bot": false,
			"spawn": [sp.x, sp.y, sp.z],
		})
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			var bs = node.player_state
			var bsp: Vector3 = _spawn_assign.get(bs.id, Vector3.ZERO)
			rows.append({
				"id": bs.id, "ws": -1, "name": bs.display_name,
				"color": bs.color_index, "ready": true, "bot": true,
				"spawn": [bsp.x, bsp.y, bsp.z],
			})
	return rows

func _broadcast_roster() -> void:
	_server.broadcast(Protocol.pack({"t": Protocol.ROSTER, "players": _roster()}))

# ----------------------------------------------------------------- match ----

func _on_input(id: int, msg: Dictionary) -> void:
	# Input messages stream at 20 Hz per client: too frequent to log.
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	var proxy: RemotePlayer = c.proxy
	var p: Array = msg.get("pos", [])
	if p.size() == 3:
		proxy.global_position = Vector3(float(p[0]), float(p[1]), float(p[2]))
	c.yaw = float(msg.get("yaw", 0.0))
	c.pitch = float(msg.get("pitch", 0.0))
	if bool(msg.get("fire", false)) and float(c.cooldown) <= 0.0:
		c.cooldown = config.fire_cooldown
		_fire_ball(c, id)

## A client's cosmetic ball struck a paintable prop: validate against the
## prop table, stamp the SENDER's authoritative palette colour (never the
## client-claimed one), record it, and echo to every mirror.
func _on_prop_hit(id: int, msg: Dictionary) -> void:
	if _lobby:
		return  # lobby contact paints nothing
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	var pid := int(msg.get("id", -1))
	var props: Array = _map_info.get("props", [])
	if pid < 0 or pid >= props.size():
		return
	var color: int = int(c.state.color_index)
	_prop_tints[pid] = color
	_server.broadcast(Protocol.pack({"t": Protocol.PROP_PAINT,
		"id": pid, "color": color}))

func _fire_ball(c: Dictionary, shooter_ws: int) -> void:
	var proxy: RemotePlayer = c.proxy
	var origin := proxy.global_position + Vector3(0, 1.0, 0)
	var yaw := float(c.yaw)
	var pitch := float(c.pitch)
	# Yaw about Y then pitch about X, Godot forward = -Z convention.
	var dir := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	# Muzzle offset: spawning inside the shooter's own capsule would make
	# the ball's HitArea overlap the shooter immediately and kill it on
	# the first frame (self-overlap dies like any other player overlap).
	var horiz := Vector3(dir.x, 0.0, dir.z)
	if horiz.length_squared() > 0.0001:
		origin += horiz.normalized() * 0.6
	var ball := Paintball.new()
	# add_child first: global_position is invalid outside the tree.
	add_child(ball)
	ball.global_position = origin
	ball.owner_state = c.state
	ball.rules = rules
	ball.launch(dir, config.player_throw_force, 0.0)
	var color := rules.palette_color(c.state.color_index)
	_server.broadcast(Protocol.pack({
		"t": Protocol.BALL,
		"pos": [origin.x, origin.y, origin.z],
		"dir": [dir.x, dir.y, dir.z],
		"color": [color.r, color.g, color.b],
		"owner": c.state.id,
		"shooter_ws": shooter_ws,
	}))

func _on_painted(result: Dictionary, victim_proxy: RemotePlayer) -> void:
	_broadcast_paint(result, victim_proxy.ws_id, victim_proxy.player_state)

## Connect bot paint signals (match start, and after any late bot spawn).
func register_bot_paints() -> void:
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			var bs = node.player_state
			if not _start_colors.has(bs.id):
				_start_colors[bs.id] = bs.color_index
			var cb := _on_painted_bot.bind(node)
			if not node.painted.is_connected(cb):
				node.painted.connect(cb)

## Bots resolve hits server-side too; without this their paints were
## mutated but never broadcast, so clients never saw bots get hit.
func _on_painted_bot(result: Dictionary, bot: Node) -> void:
	_broadcast_paint(result, -1, bot.player_state)

func _broadcast_paint(result: Dictionary, victim_ws: int,
		victim_state: PlayerState) -> void:
	# Rules already mutated both player states; tell everyone what happened.
	var shooter_state: PlayerState = result.get("shooter_state")
	var shooter_ws := -1
	for id in _clients.keys():
		if _clients[id].state == shooter_state:
			shooter_ws = id
	_server.broadcast(Protocol.pack({
		"t": Protocol.PAINT,
		"shooter": shooter_ws,
		"victim": victim_ws,
		"victim_id": victim_state.id,
		"old_color": int(result.get("old_color", -1)),
		"new_color": int(result.get("new_color", -1)),
		"points": int(result.get("shooter_points", 0)),
	}))
	var shooter_name := String(shooter_state.display_name) \
		if shooter_state != null else "?"
	var victim_name := String(victim_state.display_name)
	# "{shooter} painted {victim} {colour} (+points)"
	_log("%s painted %s %s (+%d)" % [shooter_name, victim_name,
		config.palette_color_name(int(result.get("new_color", -1))),
		int(result.get("shooter_points", 0))])
	_broadcast_roster()

func _broadcast_state() -> void:
	var players := []
	for id in _clients.keys():
		var c: Dictionary = _clients[id]
		var p: RemotePlayer = c.proxy
		players.append({
			"id": c.state.id, "ws": id, "name": c.name,
			"color": c.state.color_index,
			"pos": [p.global_position.x, p.global_position.y, p.global_position.z],
			"yaw": float(c.yaw), "pitch": float(c.pitch),
		})
	for node in get_tree().get_nodes_in_group("players"):
		if node is Bot:
			var bs = node.player_state
			players.append({
				"id": bs.id, "ws": -1, "name": bs.display_name,
				"color": bs.color_index,
				"pos": [node.global_position.x, node.global_position.y,
					node.global_position.z],
				"yaw": node.rotation.y, "pitch": 0.0,
			})
	_server.broadcast(Protocol.pack({"t": Protocol.STATE, "players": players}))

# ----------------------------------------------------------- disconnects ---

func _on_disconnected(id: int) -> void:
	var c: Dictionary = _clients.get(id, {})
	if c.is_empty():
		return
	_clients.erase(id)
	var state: PlayerState = c.state
	var proxy: RemotePlayer = c.proxy
	if proxy != null and is_instance_valid(proxy):
		proxy.queue_free()
	rules.remove_player(state)  # frees the color (ADR-0008)
	_start_presses.erase(id)
	_log("%s (ws %d) left" % [String(c.name), id])
	_broadcast_roster()
	_cancel_countdown(String(c.name) + " left")