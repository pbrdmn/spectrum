extends Node
## Author item 5: balls must EXPLODE on player contact even when the hit
## is not a valid paint (same colour / self). Two same-coloured players
## stand on a clear arena chord; A fires at B. Expected: the ball dies on
## contact (gone from the group), NO paint event reaches B, and nobody's
## colour changes. Shield ricochet remains the designed exception.
##
## Flow is message-driven where timing matters: the countdown expires on
## real milliseconds while headless physics frames outrun them, so frame
## counts alone are unsafe around match start.
##
## Run:  godot --headless res://tests/test_explosion.tscn

const PORT := 7894
const FINISH_FRAME := 600

class SimClient:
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
			var msg := Protocol.unpack(
				peer.get_packet().get_string_from_utf8())
			if not msg.is_empty():
				log.append(msg)
	func send(msg: Dictionary) -> void:
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send_text(Protocol.pack(msg))
	func last_of(type_name: String) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			if String(log[i].get("t", "")) == type_name:
				return log[i]
		return {}

var _server: Node3D
var _a := SimClient.new()
var _b := SimClient.new()
var _c := SimClient.new()
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _a_id := -1
var _b_id := -1
var _started := false
var _placed := false
var _fire_at := -1
var _fired_frame := -1
var _checked := false
var _global_pos := Vector3.ZERO
var _target_pos := Vector3.ZERO

func _ready() -> void:
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("countdown_seconds", 1)
	add_child(_server)
	_a.start("ws://127.0.0.1:%d" % PORT)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	_a.poll()
	_b.poll()
	_c.poll()
	_started = not _a.last_of(Protocol.START).is_empty()

	if not _started:
		match _frame:
			20:
				_a.send({"t": Protocol.HELLO, "name": "Alice"})
			35:
				var wa := _a.last_of(Protocol.WELCOME)
				for row in wa.get("roster", []):
					if int(row.get("ws", -2)) == int(wa.get("id", -1)):
						_a_id = int(row.get("id", -1))
				_a.send({"t": Protocol.READY, "ready": true})
			28:
				_c.start("ws://127.0.0.1:%d" % PORT)
			40:
				_b.start("ws://127.0.0.1:%d" % PORT)
			45:
				_c.send({"t": Protocol.HELLO, "name": "Cy"})
			55:
				_b.send({"t": Protocol.HELLO, "name": "Bob"})
			60:
				_c.send({"t": Protocol.READY, "ready": true})
			70:
				var wb := _b.last_of(Protocol.WELCOME)
				for row in wb.get("roster", []):
					if int(row.get("ws", -2)) == int(wb.get("id", -1)):
						_b_id = int(row.get("id", -1))
				_b.send({"t": Protocol.READY, "ready": true})
			75:
				_a.send({"t": Protocol.START_REQUEST})
	else:
		if not _placed:
			# Match really started. Cy stands by with her own colour:
			# without a third colour present, two same-coloured players
			# would trip is_game_over() (one colour owns everyone) and the
			# match-end reset would undo the setup below. Cy never fires.
			_placed = true
			_fire_at = _frame + 6
			var rules = _server.get("rules")
			rules.reset_colors({_a_id: 0, _b_id: 0})
			# Clear chord between ring-B spokes (30/90 deg) at r30;
			# the mid-field arc at 75 deg starts well past the target.
			_global_pos = Vector3(30.0 * cos(deg_to_rad(45.0)), 0.2,
				30.0 * sin(deg_to_rad(45.0)))
			_target_pos = Vector3(30.0 * cos(deg_to_rad(60.0)), 0.2,
				30.0 * sin(deg_to_rad(60.0)))
			_a.send({"t": Protocol.INPUT,
				"pos": [_global_pos.x, _global_pos.y, _global_pos.z],
				"yaw": atan2(_global_pos.x - _target_pos.x,
					_global_pos.z - _target_pos.z)})
			_b.send({"t": Protocol.INPUT,
				"pos": [_target_pos.x, _target_pos.y, _target_pos.z],
				"yaw": atan2(_target_pos.x - _global_pos.x,
					_target_pos.z - _global_pos.z)})
		elif _fire_at > 0 and _frame >= _fire_at:
			_fire_at = -1
			_fired_frame = _frame
			_a.send({"t": Protocol.INPUT,
				"pos": [_global_pos.x, _global_pos.y, _global_pos.z],
				"yaw": atan2(_global_pos.x - _target_pos.x,
					_global_pos.z - _target_pos.z), "fire": true})
		elif not _checked and _fired_frame >= 0 \
				and _frame > _fired_frame + 40:
			_checked = true
			_assertions()
	if _frame >= FINISH_FRAME:
		_finish()

func _assertions() -> void:
	var painted := false
	for msg in _b.log:
		if String(msg.get("t", "")) == Protocol.PAINT:
			painted = true
	_check(not painted, "same-colour hit produces no paint event")
	var a_state = _server.rules.player_by_id(_a_id)
	var balls_ownership := 0
	for ball in get_tree().get_nodes_in_group("paintballs"):
		if ball.owner_state == a_state:
			balls_ownership += 1
	_check(balls_ownership == 0,
		"ball exploded on the player (still flying: %d)" % balls_ownership)
	var b_state = _server.rules.player_by_id(_b_id)
	_check(int(b_state.color_index) == 0 and int(a_state.score) == 0,
		"no colour change and no score on a same-colour hit")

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
		print("EXPLOSION: PASS (%d checks)" % _passed)
	else:
		printerr("EXPLOSION: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)