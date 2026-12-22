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
## Latest roster rows: [{id, ws, name, color, ready, bot}].
var roster: Array = []
## Our ready flag in the lobby ("ready" collides with Node.ready).
var is_ready := false
var local_name := "player"

func connect_to_url(url: String) -> void:
	_attempted = true
	# A fresh connection starts un-ready: carrying a stale READY across
	# reconnects would ready us before we see the new lobby.
	is_ready = false
	peer.connect_to_url(url)

func is_open() -> bool:
	return peer.get_ready_state() == WebSocketPeer.STATE_OPEN

func send(msg: Dictionary) -> void:
	if is_open():
		peer.send_text(Protocol.pack(msg))

func send_hello() -> void:
	send({"t": Protocol.HELLO, "name": local_name})

func send_ready() -> void:
	send({"t": Protocol.READY, "ready": is_ready})

func send_start_request() -> void:
	send({"t": Protocol.START_REQUEST})

func send_input(pos: Vector3, yaw: float, pitch: float, fire: bool) -> void:
	send({"t": Protocol.INPUT, "pos": [pos.x, pos.y, pos.z],
		"yaw": yaw, "pitch": pitch, "fire": fire})

func close() -> void:
	_attempted = false
	peer.close()

func _process(_delta: float) -> void:
	peer.poll()
	# Drain BEFORE any state check: once the server's close frame lands
	# the peer leaves OPEN, and a state-gated reader would never deliver
	# the SHUT_DOWN farewell queued ahead of it (bounce UX depends on it).
	while peer.get_available_packet_count() > 0:
		var msg := Protocol.unpack(peer.get_packet().get_string_from_utf8())
		if msg.is_empty():
			continue
		match String(msg.get("t", "")):
			Protocol.WELCOME:
				my_ws_id = int(msg.get("id", -1))
				roster = msg.get("roster", [])
				is_ready = false
			Protocol.ROSTER:
				roster = msg.get("players", [])
		message.emit(msg)
	if not is_open():
		if _connected:
			_connected = false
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