class_name ClientConnection
extends Node
## WebSocket client (ADR-0014), autoloaded as `Net`: owns the lobby match
## connection across scenes (menu connects, game scene keeps using it).

signal connected
signal disconnected
## Emitted once when a connect attempt dies without ever opening (server
## down / unreachable): the menu shows why JOIN appeared to hang.
signal connection_failed
signal message(msg: Dictionary)

var peer := WebSocketPeer.new()
var _connected := false
var _attempted := false
## Our server-assigned ws id (from WELCOME); -1 before welcome.
var my_ws_id := -1
## Latest roster rows: [{id, ws, name, color, ready, bot, host, spectator}].
var roster: Array = []
## Our ready flag in the lobby ("ready" collides with Node.ready).
var is_ready := false
var local_name := "player"
var local_head_style := BotCustomization.DEFAULT_HEAD
var local_body_style := BotCustomization.DEFAULT_BODY
## Server-provided privileges / role.
var is_host := false
var is_spectator := false
## Latest LOBBY_STATE settings.
var lobby_state: Dictionary = {}
## Latest POWERUPS snapshot (cached for scenes that mount after it arrived).
var powerups: Dictionary = {}
## Latest VOTE_STATE snapshot (active lobby vote or recent result).
var vote_state: Dictionary = {}
## Hosting session state (persists across menu/game scene transitions).
var host_token := ""
var hosting_pid := -1
var hosting_port := 8001

func _ready() -> void:
	if local_name == "player":
		local_name = GameFlow.default_player_name()

func connect_to_url(url: String) -> void:
	_attempted = true
	# A fresh connection starts un-ready: carrying a stale READY across
	# reconnects would ready us before we see the new lobby.
	is_ready = false
	is_host = false
	is_spectator = false
	lobby_state = {}
	powerups = {}
	vote_state = {}
	peer.connect_to_url(url)

func is_open() -> bool:
	return peer.get_ready_state() == WebSocketPeer.STATE_OPEN

func _own_ready() -> bool:
	for row in roster:
		if int(row.get("ws", -2)) == my_ws_id:
			return bool(row.get("ready", false))
	return false

func send(msg: Dictionary) -> void:
	if is_open():
		var bytes := Protocol.pack(msg)
		if not bytes.is_empty():
			peer.send(bytes)

func send_hello() -> void:
	send({"t": Protocol.HELLO, "name": local_name,
		"head": local_head_style, "body": local_body_style,
		"host_token": host_token})

func send_style(head_style: String, body_style: String) -> void:
	send({"t": Protocol.STYLE, "head": head_style, "body": body_style})

func send_reset_scores() -> void:
	send({"t": Protocol.RESET_SCORES})

func send_ready() -> void:
	send({"t": Protocol.READY, "ready": is_ready})

func send_start_request() -> void:
	send({"t": Protocol.START_REQUEST})

func send_return(ready := true) -> void:
	send({"t": Protocol.RETURN, "ready": ready})

func send_input(pos: Vector3, yaw: float, pitch: float, fire: bool,
		aim_target := Vector3.ZERO, rot := Quaternion.IDENTITY) -> void:
	send({"t": Protocol.INPUT, "pos": [pos.x, pos.y, pos.z],
		"aim": [aim_target.x, aim_target.y, aim_target.z],
		"yaw": yaw, "pitch": pitch, "fire": fire,
		"quat": [rot.x, rot.y, rot.z, rot.w]})

func send_host_settings(map_id: String, mode: String, round_seconds: int,
		bot_count: int, voting_enabled := true) -> void:
	send({"t": Protocol.HOST_SETTINGS, "map_id": map_id, "mode": mode,
		"round_seconds": round_seconds, "bot_count": bot_count,
		"voting_enabled": voting_enabled})

func send_vote_start(kind: String, map_id: String, value: int) -> void:
	send({"t": Protocol.VOTE_START, "kind": kind, "map_id": map_id,
		"value": value})

func send_vote_cast(vote_id: int, yes: bool) -> void:
	send({"t": Protocol.VOTE_CAST, "vote_id": vote_id, "yes": yes})

func is_client_hosting() -> bool:
	return hosting_pid > 0 or host_token != ""

func request_host_stop() -> void:
	if is_open():
		send({"t": Protocol.HOST_STOP})
	elif hosting_pid > 0:
		OS.kill(hosting_pid)
	hosting_pid = -1
	hosting_port = 8001
	host_token = ""

func _own_row() -> Dictionary:
	for row in roster:
		if int(row.get("ws", -2)) == my_ws_id:
			return row
	return {}

func close() -> void:
	_attempted = false
	peer.close()

func _process(_delta: float) -> void:
	peer.poll()
	# Drain BEFORE any state check: once the server's close frame lands
	# the peer leaves OPEN, and a state-gated reader would never deliver
	# the SHUT_DOWN farewell queued ahead of it (bounce UX depends on it).
	while peer.get_available_packet_count() > 0:
		var msg := Protocol.unpack(peer.get_packet())
		if msg.is_empty():
			continue
		match String(msg.get("t", "")):
			Protocol.WELCOME:
				my_ws_id = int(msg.get("id", -1))
				roster = msg.get("roster", [])
				is_ready = _own_ready()
				is_host = bool(msg.get("host", false))
				is_spectator = bool(msg.get("spectator", false))
			Protocol.ROSTER:
				roster = msg.get("players", [])
				is_ready = _own_ready()
				var own := _own_row()
				if not own.is_empty():
					is_host = bool(own.get("host", is_host))
					is_spectator = bool(own.get("spectator", is_spectator))
			Protocol.LOBBY_STATE:
				lobby_state = msg.duplicate()
			Protocol.POWERUPS:
				powerups = msg.duplicate(true)
			Protocol.VOTE_STATE:
				vote_state = msg.duplicate(true)
		message.emit(msg)
	if not is_open():
		if _connected:
			_connected = false
			_attempted = false
			is_host = false
			disconnected.emit()
		elif _attempted and peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			# Attempt died without ever opening: report it instead of
			# sitting on "connecting..." forever.
			_attempted = false
			connection_failed.emit()
		return
	if not _connected:
		_connected = true
		connected.emit()