extends Node
## v0.9.0 scale verification: N simulated WebSocket clients run a full
## match lifecycle against a dedicated server instance — join/ready/
## start, streamed inputs, state fan-out, and the authoritative prop-tint
## relay reaching EVERY mirror. Roster clamps at the palette size (24):
## extra connections must be bounced, not silently accepted.
##
## Run (one phase per process; SCALE_N selects the roster size):
##   SCALE_N=2  godot --headless res://tests/test_scale.tscn
##   SCALE_N=8  ...   SCALE_N=26 ...   (default 8)

const PORT := 7891
const CAP := 24

class SimClient:
	extends RefCounted
	var peer := WebSocketPeer.new()
	var log: Array = []
	var hello_sent := false
	var ready_sent := false
	var shut_down := false
	func start(url: String) -> void:
		peer.connect_to_url(url)
	func poll() -> void:
		peer.poll()
		# Drain BEFORE any state check: once the server's close frame
		# lands, the peer leaves OPEN and a state-gated reader would
		# never see the SHUT_DOWN farewell queued ahead of it.
		while peer.get_available_packet_count() > 0:
			var msg := Protocol.unpack(peer.get_packet())
			if not msg.is_empty():
				log.append(msg)
				if String(msg.get("t", "")) == Protocol.SHUT_DOWN:
					shut_down = true
	func send(msg: Dictionary) -> void:
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send(Protocol.pack(msg))
	func last_of(type_name: String) -> Dictionary:
		for i in range(log.size() - 1, -1, -1):
			if String(log[i].get("t", "")) == type_name:
				return log[i]
		return {}
	func count_of(type_name: String) -> int:
		var n := 0
		for msg in log:
			if String(msg.get("t", "")) == type_name:
				n += 1
		return n

var _server: Node3D
var _clients: Array = []
var _scale_n := 8
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false
var _phase := "connect"
var _started_at := -1
var _prop_probe_sent := false
var _all_ready_frame := -1

func _ready() -> void:
	_scale_n = OS.get_environment("SCALE_N").to_int() if \
		OS.get_environment("SCALE_N") != "" else 8
	print("SCALE phase: N=%d (cap %d)" % [_scale_n, CAP])
	_server = load("res://scenes/server.tscn").instantiate()
	_server.set("port", PORT)
	_server.set("countdown_seconds", 1)
	add_child(_server)
	for i in _scale_n:
		var c := SimClient.new()
		c.start("ws://127.0.0.1:%d" % PORT)
		_clients.append(c)

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	for c in _clients:
		c.poll()

	match _phase:
		"connect":
			for i in _clients.size():
				var c: SimClient = _clients[i]
				if not c.hello_sent:
					# Only mark SENT once the socket is actually open —
					# send_text on a connecting peer drops silently and
					# the client would never handshake (stagger keeps
					# 26 simultaneous connects from racing the listen).
					if c.peer.get_ready_state() == WebSocketPeer.STATE_OPEN \
							and _frame >= 5 + i * 6:
						c.send({"t": Protocol.HELLO, "name": "P%d" % i})
						c.hello_sent = true
				elif not c.ready_sent and not c.shut_down \
						and not c.last_of(Protocol.WELCOME).is_empty():
					c.send({"t": Protocol.READY, "ready": true})
					c.ready_sent = true
			if _all_handshaked():
				# Give the server's deferred READY handling a moment to land
				# before the start request (all-ready is now required).
				if _all_ready_frame < 0:
					_all_ready_frame = _frame
				elif _frame >= _all_ready_frame + 10:
					_clients[0].send({"t": Protocol.START_REQUEST})
					_phase = "start"
		"start":
			var c0: SimClient = _clients[0]
			if not c0.last_of(Protocol.START).is_empty():
				_started_at = _frame
				_phase = "stream"
			elif _frame > 600:
				_fail_out("match never started (stuck in start phase)")
		"stream":
			var idx := _frame - _started_at
			for i in _clients.size():
				var c: SimClient = _clients[i]
				if c.shut_down:
					continue
				var w := c.last_of(Protocol.WELCOME)
				var sp: Array = _spawn_for(i, w)
				c.send({"t": Protocol.INPUT,
					"pos": [sp[0], sp[1] + float(idx % 7) * 0.05, sp[2]],
					"yaw": float(idx) * 0.01, "fire": idx % 20 == 0})
			if idx == 30 and not _prop_probe_sent:
				# Client 0 strikes prop id 5; every mirror must echo it.
				_prop_probe_sent = true
				_clients[0].send({"t": Protocol.PROP_HIT, "id": 5})
			if idx >= 90:
				_assertions()
		_:
			pass

func _eliminated(c: SimClient) -> bool:
	if c.shut_down:
		return true
	return c.peer.get_ready_state() == WebSocketPeer.STATE_CLOSED \
		and c.last_of(Protocol.WELCOME).is_empty()

func _all_handshaked() -> bool:
	# Who gets bounced depends on connection ARRIVAL order, not client
	# index: classify by what each client actually saw. A client with a
	# WELCOME must ready up; one without must be eliminated.
	var accepted := 0
	for c in _clients:
		var cc: SimClient = c
		if not cc.last_of(Protocol.WELCOME).is_empty():
			accepted += 1
			if not cc.ready_sent:
				return false
		elif not _eliminated(cc):
			return false
	return accepted == mini(_scale_n, CAP)

func _spawn_for(i: int, w: Dictionary) -> Array:
	for row in w.get("roster", []):
		if int(row.get("ws", -2)) == int(w.get("id", -1)):
			var s: Array = row.get("spawn", [0.0, 0.2, 0.0])
			if s.size() == 3:
				return s
	return [0.0, 0.2, 0.0]

func _assertions() -> void:
	# 1. Roster cap: exactly CAP players when over-subscribed; extras bounced.
	var accepted := 0
	var bounced := 0
	for c in _clients:
		var cc: SimClient = c
		if not cc.last_of(Protocol.WELCOME).is_empty():
			accepted += 1
		elif _eliminated(cc):
			bounced += 1
	_check(accepted == mini(_scale_n, CAP),
		"roster accepted %d (expected %d)" % [accepted, mini(_scale_n, CAP)])
	if _scale_n > CAP:
		_check(bounced == _scale_n - CAP,
			"%d over-cap clients bounced" % bounced)
	# 2. Unique fair spawns across the roster (the broadcast ROSTER that
	#    precedes START carries every row; WELCOME predates the others).
	var roster_msg: Dictionary = _clients[0].last_of(Protocol.ROSTER)
	if roster_msg.is_empty():
		roster_msg = _clients[0].last_of(Protocol.WELCOME)
	var seen := {}
	var dup := false
	for row in roster_msg.get("roster", roster_msg.get("players", [])):
		var key := str(row.get("spawn", []))
		if seen.has(key):
			dup = true
		seen[key] = true
	_check(not dup and seen.size() == mini(_scale_n, CAP),
		"every player holds a unique spawn (%d rows)" % seen.size())
	# 3. State fan-out: streamed positions reached every live client.
	var states_ok := true
	for i in _clients.size():
		var c: SimClient = _clients[i]
		if not _eliminated(c) and c.count_of(Protocol.STATE) < 2:
			states_ok = false
	_check(states_ok, "state broadcasts reached every live client")
	# 4. Prop relay: client 0 struck prop 5 with its OWN colour; every
	#    other live client saw the authoritative echo.
	var my_color := -1
	var w0: Dictionary = _clients[0].last_of(Protocol.WELCOME)
	for row in w0.get("roster", []):
		if int(row.get("ws", -2)) == int(w0.get("id", -1)):
			my_color = int(row.get("color", -1))
	var relay_ok := my_color >= 0
	for i in range(1, _clients.size()):
		var c: SimClient = _clients[i]
		if _eliminated(c):
			continue
		var ev := c.last_of(Protocol.PROP_PAINT)
		if int(ev.get("id", -1)) != 5 \
				or int(ev.get("color", -1)) != my_color:
			relay_ok = false
	_check(relay_ok,
		"PROP_PAINT echoed to all mirrors with the shooter's colour")
	_finish()

func _fail_out(reason: String) -> void:
	_failed += 1
	printerr("  FAIL %s" % reason)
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
		print("SCALE: PASS (%d checks, N=%d)" % [_passed, _scale_n])
	else:
		printerr("SCALE: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)