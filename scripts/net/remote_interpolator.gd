extends RefCounted
## Snapshot interpolation for remote player/bot streamed positions.
## Server STATE snapshots arrive at ~60 Hz; render samples at now-delay,
## lerping position/yaw/pitch with capped extrapolation and teleport snaps.

var samples: Array = []  # [{t: float ms, pos: Vector3, yaw: float, pitch: float}]
var delay_ms := 50.0
var max_extrapolation_ms := 70.0
var max_buffer := 8
var teleport_distance := 8.0

func push(pos: Vector3, yaw: float, pitch: float, now_ms: float,
		rot := Quaternion.IDENTITY) -> void:
	if not samples.is_empty():
		var last_pos: Vector3 = samples[samples.size() - 1].pos
		if last_pos.distance_to(pos) > teleport_distance:
			samples.clear()
	samples.append({"t": now_ms, "pos": pos, "yaw": yaw, "pitch": pitch,
		"rot": rot})
	while samples.size() > max_buffer:
		samples.pop_front()
	while samples.size() > 2 and now_ms - float(samples[0].t) > 350.0:
		samples.pop_front()

func empty() -> bool:
	return samples.is_empty()

func sample(now_ms: float) -> Dictionary:
	var n := samples.size()
	if n == 0:
		return {}
	if n == 1:
		return samples[0].duplicate()
	var render_t := now_ms - delay_ms
	var first: Dictionary = samples[0]
	var last: Dictionary = samples[n - 1]
	if render_t <= float(first.t):
		return first.duplicate()
	if render_t >= float(last.t):
		# Extrapolate briefly from the last two snapshots, then hold.
		var prev: Dictionary = samples[n - 2]
		var span := maxf(1.0, float(last.t) - float(prev.t))
		var ahead := minf(render_t - float(last.t), max_extrapolation_ms)
		var vel: Vector3 = (last.pos - prev.pos) / span
		var p: Vector3 = (last.pos as Vector3) + vel * ahead
		# Never extrapolate through a teleport-sized jump.
		if (last.pos as Vector3).distance_to(prev.pos) > teleport_distance:
			p = last.pos
		return {
			"t": float(last.t) + ahead, "pos": p,
			"yaw": last.yaw, "pitch": last.pitch,
			"rot": last.get("rot", Quaternion.IDENTITY),
		}
	for i in range(n - 1):
		var a: Dictionary = samples[i]
		var b: Dictionary = samples[i + 1]
		if render_t >= float(a.t) and render_t <= float(b.t):
			var span := maxf(1.0, float(b.t) - float(a.t))
			var f := clampf((render_t - float(a.t)) / span, 0.0, 1.0)
			var ra: Quaternion = a.get("rot", Quaternion.IDENTITY)
			var rb: Quaternion = b.get("rot", Quaternion.IDENTITY)
			return {
				"t": render_t,
				"pos": (a.pos as Vector3).lerp(b.pos as Vector3, f),
				"yaw": lerp_angle(float(a.yaw), float(b.yaw), f),
				"pitch": lerpf(float(a.pitch), float(b.pitch), f),
				"rot": ra.slerp(rb, f),
			}
	return last.duplicate()

func reset() -> void:
	samples.clear()
