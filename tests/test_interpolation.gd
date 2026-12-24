extends Node
## Remote snapshot interpolation + authoritative-only server paintball checks.

const RemoteInterpolatorClass := preload("res://scripts/net/remote_interpolator.gd")

var _passed := 0
var _failed := 0

func _ready() -> void:
	_test_interp()
	_test_authoritative_ball()
	if _failed == 0 and _passed > 0:
		print("INTERPOLATION: PASS (%d checks)" % _passed)
	else:
		printerr("INTERPOLATION: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)

func _test_interp() -> void:
	var it = RemoteInterpolatorClass.new()
	it.delay_ms = 50.0
	it.max_extrapolation_ms = 70.0
	it.push(Vector3.ZERO, 0.0, 0.0, 1000.0)
	it.push(Vector3(1, 0, 0), 0.0, 0.0, 1016.7)
	it.push(Vector3(2, 0, 0), 0.0, 0.0, 1033.4)
	var exact: Dictionary = it.sample(1066.7)  # render time 1016.7
	_check(absf((exact.pos as Vector3).x - 1.0) < 0.02,
		"sample lands exactly on buffered snapshot")
	var mid: Dictionary = it.sample(1075.05)  # render 1025.05 -> 1.5
	_check(absf((mid.pos as Vector3).x - 1.5) < 0.03,
		"interpolates smoothly between snapshots (%.2f)" % (mid.pos as Vector3).x)
	# Yaw shortest-arc interpolation
	var yaw_it = RemoteInterpolatorClass.new()
	yaw_it.delay_ms = 50.0
	yaw_it.push(Vector3.ZERO, 3.0, 0.0, 1000.0)
	yaw_it.push(Vector3.ZERO, -3.0, 0.0, 1020.0)
	var ys: Dictionary = yaw_it.sample(1070.0)  # halfway
	_check(absf(absf(float(ys.yaw)) - PI) < 0.25,
		"yaw interpolates across the ±π wrap (%.2f)" % float(ys.yaw))
	# Capped extrapolation beyond latest snapshot
	var ext: Dictionary = it.sample(1200.0)  # render 1150 >> last
	var ext2: Dictionary = it.sample(1400.0)
	_check(absf((ext.pos as Vector3).x - (ext2.pos as Vector3).x) < 0.001,
		"extrapolation caps and holds after max window")
	_check((ext.pos as Vector3).x > 6.0 and (ext.pos as Vector3).x < 6.4,
		"extrapolation advances by last velocity for the capped window (%.2f)" % (ext.pos as Vector3).x)
	# Teleport snap
	var tp = RemoteInterpolatorClass.new()
	tp.push(Vector3.ZERO, 0.0, 0.0, 1000.0)
	tp.push(Vector3(1, 0, 0), 0.0, 0.0, 1016.0)
	tp.push(Vector3(50, 0, 0), 0.0, 0.0, 1032.0)
	_check(tp.samples.size() == 1, "teleport jump resets the interpolation buffer")
	var ts: Dictionary = tp.sample(1032.0 + 50.0)
	_check((ts.pos as Vector3).x == 50.0, "teleport lands immediately")

func _test_authoritative_ball() -> void:
	var server_ball := Paintball.new()
	server_ball.authoritative_only = true
	add_child(server_ball)
	_check(server_ball.get_node_or_null("Collision") != null
			and server_ball.get_node_or_null("HitArea") != null,
		"server ball keeps collision + hit detection")
	_check(server_ball.get_node_or_null("Mesh") == null
			and server_ball.get_node_or_null("Trail") == null,
		"server ball skips visual mesh and has no trail")
	server_ball.queue_free()
	var client_ball := Paintball.new()
	add_child(client_ball)
	_check(client_ball.get_node_or_null("Mesh") != null
			and client_ball.get_node_or_null("Collision") != null
			and client_ball.get_node_or_null("Trail") == null,
		"client ball builds visuals/collision with no trail")
	client_ball.queue_free()

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)
