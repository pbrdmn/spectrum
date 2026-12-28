class_name Protocol
## Compact binary protocol for Spectrum networking (v11).
##
## One WebSocket BINARY frame = [protocol_version: u8][opcode: u8][payload].
## All multi-byte values are little-endian. Strings are u16-length-prefixed
## UTF-8. Positions/angles use float32; colors are always palette indices.
##
## `unpack()` returns the same Dictionary shapes the rest of the game used
## with JSON (`{"t": "paint", ...}`), so call sites stay readable while the
## wire format stays small and cheap to encode.

const PROTOCOL_VERSION := 11

const HELLO := "hello"            # c->s  {name}
const WELCOME := "welcome"        # s->c  {id, roster}
const ROSTER := "roster"          # s->b  {players: [{id, ws, name, color, ready, bot, spawn}]}
const READY := "ready"            # c->s  {ready}
const START_REQUEST := "start_req"  # c->s  lobby button
const START := "start"            # s->b  {map_id, props}
const COUNTDOWN := "countdown"    # s->b  {seconds, results?} (-1 = cancelled)
const MATCH_OVER := "match_over"  # s->b  {standings, winner, auto_ready_seconds}
const RETURN := "return"          # c->s  results-screen READY / host LOBBY {ready}
const LOBBY := "lobby"            # s->c  server re-opened the lobby
const STATE := "state"            # s->b  {players: [{id, ws, color, pos, yaw, pitch, quat, target_id}]}
const INPUT := "input"            # c->s  {pos, yaw, pitch, fire, quat}
const PAINT := "paint"            # s->b  authoritative paint event
const BALL := "ball"              # s->b  cosmetic ball spawn
const PROP_HIT := "prop_hit"      # c->s  {id}
const PROP_PAINT := "prop_paint"  # s->b  {id, color}
const SHUT_DOWN := "shutdown"     # s->c  {reason}
const LOBBY_STATE := "lobby_state"    # s->b  {map_id, mode, round_seconds, bot_count, server_name}
const HOST_SETTINGS := "host_settings" # c->s host-only settings change
const HOST_STOP := "host_stop"        # c->s hosted client ending session
const POWERUPS := "powerups"          # s->b  {pickups:[...], effects:[...]}
const VOTE_START := "vote_start"      # c->s  {kind, map_id, value}
const VOTE_CAST := "vote_cast"        # c->s  {vote_id, yes}
const VOTE_STATE := "vote_state"      # s->b  {active, vote_id, kind, map_id, value, remaining, yes, no, eligible, result}
const STYLE := "style"                # c->s  {head, body} cosmetic update
const RESET_SCORES := "reset_scores"  # c->s  host-only zero all scores

const _TYPE_CODES := {
	HELLO: 1, WELCOME: 2, ROSTER: 3, READY: 4, START_REQUEST: 5,
	START: 6, COUNTDOWN: 7, MATCH_OVER: 8, RETURN: 9, LOBBY: 10,
	STATE: 11, INPUT: 12, PAINT: 13, BALL: 14, PROP_HIT: 15,
	PROP_PAINT: 16, SHUT_DOWN: 17, LOBBY_STATE: 18, HOST_SETTINGS: 19,
	HOST_STOP: 20, POWERUPS: 21, VOTE_START: 22, VOTE_CAST: 23,
	VOTE_STATE: 24, STYLE: 25, RESET_SCORES: 26,
}
const _CODE_TYPES := {
	1: HELLO, 2: WELCOME, 3: ROSTER, 4: READY, 5: START_REQUEST,
	6: START, 7: COUNTDOWN, 8: MATCH_OVER, 9: RETURN, 10: LOBBY,
	11: STATE, 12: INPUT, 13: PAINT, 14: BALL, 15: PROP_HIT,
	16: PROP_PAINT, 17: SHUT_DOWN, 18: LOBBY_STATE, 19: HOST_SETTINGS,
	20: HOST_STOP, 21: POWERUPS, 22: VOTE_START, 23: VOTE_CAST,
	24: VOTE_STATE, 25: STYLE, 26: RESET_SCORES,
}

const MAX_NAME_BYTES := 64
const MAX_MAP_ID_BYTES := 32
const MAX_MODE_BYTES := 32
const MAX_LOBBY_NAME_BYTES := 64
const MAX_ROWS := 64
const MAX_PROPS := 2048

class Reader:
	extends RefCounted
	var buf := StreamPeerBuffer.new()
	var ok := true
	func _init(data: PackedByteArray) -> void:
		buf.big_endian = false
		buf.data_array = data
	func left() -> int:
		return buf.get_available_bytes()
	func u8() -> int:
		if left() < 1:
			ok = false
			return 0
		return buf.get_u8()
	func u16() -> int:
		if left() < 2:
			ok = false
			return 0
		return buf.get_u16()
	func i16() -> int:
		var v := u16()
		return v - 65536 if v >= 32768 else v
	func u32() -> int:
		if left() < 4:
			ok = false
			return 0
		return buf.get_u32()
	func i32() -> int:
		if left() < 4:
			ok = false
			return 0
		return buf.get_32()
	func f32() -> float:
		if left() < 4:
			ok = false
			return 0.0
		return buf.get_float()
	func u8_bool() -> bool:
		return u8() != 0
	func string() -> String:
		var n := u16()
		if not ok or n > 4096 or left() < n:
			ok = false
			return ""
		if n == 0:
			return ""
		return buf.get_utf8_string(n)

# --------------------------------------------------------------- writing ----

static func _put_str(w: StreamPeerBuffer, s: String, max_bytes := 4096) -> void:
	var bytes := s.to_utf8_buffer()
	if bytes.size() > max_bytes:
		bytes = bytes.slice(0, max_bytes)
	w.put_u16(bytes.size())
	w.put_data(bytes)

static func _put_json_rows(w: StreamPeerBuffer, rows: Array) -> void:
	w.put_u16(mini(rows.size(), MAX_ROWS))
	for i in mini(rows.size(), MAX_ROWS):
		_put_roster_row(w, rows[i])

static func _put_roster_row(w: StreamPeerBuffer, row: Dictionary) -> void:
	w.put_u16(clampi(int(row.get("id", -1)), 0, 65535))
	w.put_u16(int(row.get("ws", -1)) & 0xFFFF)
	_put_str(w, String(row.get("name", "?")), MAX_NAME_BYTES)
	w.put_u8(clampi(int(row.get("color", 0)), 0, 255))
	w.put_u8(BotCustomization.head_choice_index(String(row.get("head",
		BotCustomization.DEFAULT_HEAD))))
	w.put_u8(BotCustomization.body_choice_index(String(row.get("body",
		BotCustomization.DEFAULT_BODY))))
	w.put_32(int(row.get("total_score", 0)))
	w.put_u8(1 if bool(row.get("ready", false)) else 0)
	w.put_u8(1 if bool(row.get("bot", false)) else 0)
	w.put_u8(1 if bool(row.get("host", false)) else 0)
	w.put_u8(1 if bool(row.get("spectator", false)) else 0)
	var sp: Array = row.get("spawn", [])
	var sx := float(sp[0]) if sp.size() >= 3 else 0.0
	var sy := float(sp[1]) if sp.size() >= 3 else 0.0
	var sz := float(sp[2]) if sp.size() >= 3 else 0.0
	w.put_float(sx)
	w.put_float(sy)
	w.put_float(sz)

static func _put_vec3(w: StreamPeerBuffer, a: Array, fallback := Vector3.ZERO) -> void:
	if a.size() >= 3:
		w.put_float(float(a[0]))
		w.put_float(float(a[1]))
		w.put_float(float(a[2]))
	else:
		w.put_float(fallback.x)
		w.put_float(fallback.y)
		w.put_float(fallback.z)

static func pack(message: Dictionary) -> PackedByteArray:
	var t := String(message.get("t", ""))
	if not _TYPE_CODES.has(t):
		return PackedByteArray()
	var w := StreamPeerBuffer.new()
	w.big_endian = false
	w.put_u8(PROTOCOL_VERSION)
	w.put_u8(int(_TYPE_CODES[t]))
	match t:
		HELLO:
			_put_str(w, String(message.get("name", "player")), MAX_NAME_BYTES)
			_put_str(w, String(message.get("host_token", "")), MAX_NAME_BYTES)
			w.put_u8(BotCustomization.head_choice_index(String(message.get("head",
				BotCustomization.DEFAULT_HEAD))))
			w.put_u8(BotCustomization.body_choice_index(String(message.get("body",
				BotCustomization.DEFAULT_BODY))))
		STYLE:
			w.put_u8(BotCustomization.head_choice_index(String(message.get("head",
				BotCustomization.DEFAULT_HEAD))))
			w.put_u8(BotCustomization.body_choice_index(String(message.get("body",
				BotCustomization.DEFAULT_BODY))))
		RESET_SCORES:
			pass
		WELCOME:
			w.put_u16(int(message.get("id", -1)) & 0xFFFF)
			_put_str(w, String(message.get("map_id", "")), MAX_MAP_ID_BYTES)
			_put_json_rows(w, message.get("roster", []))
			w.put_u8(1 if bool(message.get("host", false)) else 0)
			w.put_u8(1 if bool(message.get("spectator", false)) else 0)
			w.put_u8(1 if bool(message.get("in_match", false)) else 0)
		ROSTER:
			_put_json_rows(w, message.get("players", []))
		READY:
			w.put_u8(1 if bool(message.get("ready", false)) else 0)
		START_REQUEST, LOBBY, HOST_STOP:
			pass
		RETURN:
			w.put_u8(1 if bool(message.get("ready", true)) else 0)
		LOBBY_STATE:
			_put_str(w, String(message.get("map_id", "")), MAX_MAP_ID_BYTES)
			_put_str(w, String(message.get("mode", "color_war")), MAX_MODE_BYTES)
			w.put_16(int(message.get("round_seconds", 600)))
			w.put_u8(clampi(int(message.get("bot_count", 0)), 0, 255))
			_put_str(w, String(message.get("server_name", "Spectrum Server")),
				MAX_LOBBY_NAME_BYTES)
			w.put_u8(1 if bool(message.get("voting_enabled", true)) else 0)
		HOST_SETTINGS:
			_put_str(w, String(message.get("map_id", "")), MAX_MAP_ID_BYTES)
			_put_str(w, String(message.get("mode", "color_war")), MAX_MODE_BYTES)
			w.put_16(int(message.get("round_seconds", 600)))
			w.put_u8(clampi(int(message.get("bot_count", 0)), 0, 255))
			w.put_u8(1 if bool(message.get("voting_enabled", true)) else 0)
		START:
			_put_str(w, String(message.get("map_id", "")), MAX_MAP_ID_BYTES)
			var props: Array = message.get("props", [])
			w.put_u16(mini(props.size(), MAX_PROPS))
			for i in mini(props.size(), MAX_PROPS):
				var pr: Dictionary = props[i]
				w.put_u16(clampi(int(pr.get("id", 0)), 0, 65535))
				w.put_u8(clampi(int(pr.get("color", 0)), 0, 255))
		COUNTDOWN:
			w.put_16(int(message.get("seconds", 0)))
			w.put_u8(1 if bool(message.get("results", false)) else 0)
		MATCH_OVER:
			w.put_16(int(message.get("winner", -1)))
			w.put_16(int(message.get("auto_ready_seconds", 0)))
			var standings: Array = message.get("standings", [])
			var n := mini(standings.size(), MAX_ROWS)
			w.put_u8(n)
			for i in n:
				var row: Dictionary = standings[i]
				w.put_u16(clampi(int(row.get("id", 0)), 0, 65535))
				_put_str(w, String(row.get("name", "?")), MAX_NAME_BYTES)
				w.put_u8(clampi(int(row.get("color", 0)), 0, 255))
				w.put_32(int(row.get("score", 0)))
				w.put_32(int(row.get("total_score", 0)))
		STATE:
			var players: Array = message.get("players", [])
			var pn := mini(players.size(), MAX_ROWS)
			w.put_u8(pn)
			for i in pn:
				var row: Dictionary = players[i]
				w.put_u16(clampi(int(row.get("id", -1)), 0, 65535))
				w.put_u16(int(row.get("ws", -1)) & 0xFFFF)
				w.put_u8(clampi(int(row.get("color", 0)), 0, 255))
				_put_vec3(w, row.get("pos", []))
				w.put_float(float(row.get("yaw", 0.0)))
				w.put_float(float(row.get("pitch", 0.0)))
				var rq: Array = row.get("quat", [0.0, 0.0, 0.0, 1.0])
				for qi in 4:
					w.put_float(float(rq[qi]) if rq.size() > qi else
						(1.0 if qi == 3 else 0.0))
				w.put_16(int(row.get("target_id", -1)) & 0xFFFF)
			w.put_16(int(message.get("remaining", -1)))
		INPUT:
			_put_vec3(w, message.get("pos", []))
			_put_vec3(w, message.get("aim", []))
			w.put_float(float(message.get("yaw", 0.0)))
			w.put_float(float(message.get("pitch", 0.0)))
			w.put_u8(1 if bool(message.get("fire", false)) else 0)
			var iq: Array = message.get("quat", [0.0, 0.0, 0.0, 1.0])
			for qi in 4:
				w.put_float(float(iq[qi]) if iq.size() > qi else
					(1.0 if qi == 3 else 0.0))
		PAINT:
			w.put_16(int(message.get("shooter", -1)))
			w.put_u16(clampi(int(message.get("shooter_id", 0)), 0, 65535))
			w.put_16(int(message.get("victim", -1)))
			w.put_u16(clampi(int(message.get("victim_id", 0)), 0, 65535))
			w.put_u8(int(message.get("old_color", -1)) & 0xFF)
			w.put_u8(int(message.get("new_color", -1)) & 0xFF)
			w.put_16(int(message.get("points", 0)))
			w.put_16(int(message.get("bonus", 0)))
			w.put_16(int(message.get("victim_lost", 0)))
			w.put_32(int(message.get("shooter_score", 0)))
			w.put_32(int(message.get("victim_score", 0)))
			w.put_16(int(message.get("shooter_streak", 0)))
			w.put_16(int(message.get("victim_streak", 0)))
			w.put_16(int(message.get("shooter_paints", 0)))
		BALL:
			_put_vec3(w, message.get("pos", []))
			_put_vec3(w, message.get("dir", []), Vector3(0, 0, -1))
			w.put_u8(clampi(int(message.get("color", 0)), 0, 255))
			w.put_u16(clampi(int(message.get("owner", 0)), 0, 65535))
			w.put_16(int(message.get("shooter_ws", -1)))
		PROP_HIT:
			w.put_u16(clampi(int(message.get("id", -1)), 0, 65535))
		PROP_PAINT:
			w.put_u16(clampi(int(message.get("id", -1)), 0, 65535))
			w.put_u8(clampi(int(message.get("color", 0)), 0, 255))
		POWERUPS:
			var pickups: Array = message.get("pickups", [])
			var pc := mini(pickups.size(), 64)
			w.put_u8(pc)
			for i in pc:
				var pr: Dictionary = pickups[i]
				w.put_u8(clampi(int(pr.get("index", 0)), 0, 255))
				w.put_u8(clampi(int(pr.get("type", 0)), 0, 255))
				w.put_u8(1 if bool(pr.get("active", false)) else 0)
			var effects: Array = message.get("effects", [])
			var ec := mini(effects.size(), 64)
			w.put_u8(ec)
			for i in ec:
				var er: Dictionary = effects[i]
				w.put_u16(clampi(int(er.get("id", 0)), 0, 65535))
				w.put_16(int(er.get("ws", -1)))
				w.put_u8(clampi(int(er.get("type", 0)), 0, 255))
				w.put_float(float(er.get("duration", 0.0)))
				w.put_u16(clampi(int(er.get("shots", 0)), 0, 65535))
				w.put_u8(1 if bool(er.get("exhausted", false)) else 0)
		VOTE_START:
			_put_str(w, String(message.get("kind", "")), 16)
			_put_str(w, String(message.get("map_id", "")), MAX_MAP_ID_BYTES)
			w.put_32(int(message.get("value", 0)))
		VOTE_CAST:
			w.put_u16(clampi(int(message.get("vote_id", 0)), 0, 65535))
			w.put_u8(1 if bool(message.get("yes", false)) else 0)
		VOTE_STATE:
			w.put_u8(1 if bool(message.get("active", false)) else 0)
			w.put_u16(clampi(int(message.get("vote_id", 0)), 0, 65535))
			_put_str(w, String(message.get("kind", "")), 16)
			_put_str(w, String(message.get("map_id", "")), MAX_MAP_ID_BYTES)
			w.put_32(int(message.get("value", 0)))
			w.put_16(int(message.get("remaining", 0)))
			w.put_u8(clampi(int(message.get("yes", 0)), 0, 255))
			w.put_u8(clampi(int(message.get("no", 0)), 0, 255))
			w.put_u8(clampi(int(message.get("eligible", 0)), 0, 255))
			_put_str(w, String(message.get("result", "")), 16)
		SHUT_DOWN:
			_put_str(w, String(message.get("reason", "")), MAX_NAME_BYTES)
	return w.data_array

# --------------------------------------------------------------- reading ----

static func _read_roster_row(r: Reader) -> Dictionary:
	var id := r.u16()
	var ws := r.i16()
	var name := r.string()
	var color := r.u8()
	var head := BotCustomization.head_choice_at(r.u8())
	var body := BotCustomization.body_choice_at(r.u8())
	var total_score := r.i32()
	var ready := r.u8_bool()
	var bot := r.u8_bool()
	var host := r.u8_bool()
	var spectator := r.u8_bool()
	return {
		"id": id, "ws": ws, "name": name, "color": color,
		"head": head, "body": body, "total_score": total_score,
		"ready": ready, "bot": bot, "host": host,
		"spectator": spectator,
		"spawn": [r.f32(), r.f32(), r.f32()],
	}

static func _read_rows(r: Reader) -> Array:
	var n := r.u16()
	if n > MAX_ROWS:
		r.ok = false
		return []
	var rows := []
	for i in n:
		rows.append(_read_roster_row(r))
		if not r.ok:
			return []
	return rows

static func unpack(data: PackedByteArray) -> Dictionary:
	if data.size() < 2:
		return {}
	var r := Reader.new(data)
	var version := r.u8()
	if version != PROTOCOL_VERSION:
		return {}
	var code := r.u8()
	if not _CODE_TYPES.has(code):
		return {}
	var t: String = _CODE_TYPES[code]
	var msg := {"t": t}
	match t:
		HELLO:
			msg["name"] = r.string()
			msg["host_token"] = r.string()
			msg["head"] = BotCustomization.head_choice_at(r.u8())
			msg["body"] = BotCustomization.body_choice_at(r.u8())
		STYLE:
			msg["head"] = BotCustomization.head_choice_at(r.u8())
			msg["body"] = BotCustomization.body_choice_at(r.u8())
		RESET_SCORES:
			pass
		WELCOME:
			msg["id"] = r.i16()
			msg["map_id"] = r.string()
			msg["roster"] = _read_rows(r)
			msg["host"] = r.u8_bool()
			msg["spectator"] = r.u8_bool()
			msg["in_match"] = r.u8_bool()
		ROSTER:
			msg["players"] = _read_rows(r)
		READY:
			msg["ready"] = r.u8_bool()
		START_REQUEST, LOBBY, HOST_STOP:
			pass
		RETURN:
			msg["ready"] = r.u8_bool()
		LOBBY_STATE:
			msg["map_id"] = r.string()
			msg["mode"] = r.string()
			msg["round_seconds"] = r.i16()
			msg["bot_count"] = r.u8()
			msg["server_name"] = r.string()
			msg["voting_enabled"] = r.u8_bool()
		HOST_SETTINGS:
			msg["map_id"] = r.string()
			msg["mode"] = r.string()
			msg["round_seconds"] = r.i16()
			msg["bot_count"] = r.u8()
			msg["voting_enabled"] = r.u8_bool()
		START:
			msg["map_id"] = r.string()
			var n := r.u16()
			if n > MAX_PROPS:
				r.ok = false
				n = 0
			var props := []
			for i in n:
				props.append({"id": r.u16(), "color": r.u8()})
			msg["props"] = props
		COUNTDOWN:
			msg["seconds"] = r.i16()
			msg["results"] = r.u8_bool()
		MATCH_OVER:
			msg["winner"] = r.i16()
			msg["auto_ready_seconds"] = r.i16()
			var n := r.u8()
			var standings := []
			for i in n:
				standings.append({
					"id": r.u16(), "name": r.string(),
					"color": r.u8(), "score": r.i32(),
					"total_score": r.i32(),
				})
			msg["standings"] = standings
		STATE:
			var n := r.u8()
			var players := []
			for i in n:
				var id := r.u16()
				var ws := r.i16()
				var color := r.u8()
				var pos := [r.f32(), r.f32(), r.f32()]
				var yaw := r.f32()
				var pitch := r.f32()
				var quat := [r.f32(), r.f32(), r.f32(), r.f32()]
				var target_id := r.i16()
				players.append({
					"id": id, "ws": ws, "color": color,
					"pos": pos, "yaw": yaw, "pitch": pitch, "quat": quat,
					"target_id": target_id,
				})
			msg["players"] = players
			msg["remaining"] = r.i16()
		INPUT:
			var px := r.f32()
			var py := r.f32()
			var pz := r.f32()
			msg["pos"] = [px, py, pz]
			var ax := r.f32()
			var ay := r.f32()
			var az := r.f32()
			msg["aim"] = [ax, ay, az]
			msg["yaw"] = r.f32()
			msg["pitch"] = r.f32()
			msg["fire"] = r.u8_bool()
			msg["quat"] = [r.f32(), r.f32(), r.f32(), r.f32()]
		PAINT:
			msg["shooter"] = r.i16()
			msg["shooter_id"] = r.u16()
			msg["victim"] = r.i16()
			msg["victim_id"] = r.u16()
			var oc := r.u8()
			msg["old_color"] = oc - 256 if oc >= 128 else oc
			var nc := r.u8()
			msg["new_color"] = nc - 256 if nc >= 128 else nc
			msg["points"] = r.i16()
			msg["bonus"] = r.i16()
			msg["victim_lost"] = r.i16()
			msg["shooter_score"] = r.i32()
			msg["victim_score"] = r.i32()
			msg["shooter_streak"] = r.i16()
			msg["victim_streak"] = r.i16()
			msg["shooter_paints"] = r.i16()
		BALL:
			msg["pos"] = [r.f32(), r.f32(), r.f32()]
			msg["dir"] = [r.f32(), r.f32(), r.f32()]
			msg["color"] = r.u8()
			msg["owner"] = r.u16()
			msg["shooter_ws"] = r.i16()
		PROP_HIT:
			msg["id"] = r.u16()
		PROP_PAINT:
			msg["id"] = r.u16()
			msg["color"] = r.u8()
		POWERUPS:
			var pn := r.u8()
			var pickups := []
			for i in pn:
				pickups.append({
					"index": r.u8(), "type": r.u8(), "active": r.u8_bool(),
				})
			msg["pickups"] = pickups
			var en := r.u8()
			var effects := []
			for i in en:
				effects.append({
					"id": r.u16(), "ws": r.i16(), "type": r.u8(),
					"duration": r.f32(), "shots": r.u16(),
					"exhausted": r.u8_bool(),
				})
			msg["effects"] = effects
		VOTE_START:
			msg["kind"] = r.string()
			msg["map_id"] = r.string()
			msg["value"] = r.i32()
		VOTE_CAST:
			msg["vote_id"] = r.u16()
			msg["yes"] = r.u8_bool()
		VOTE_STATE:
			msg["active"] = r.u8_bool()
			msg["vote_id"] = r.u16()
			msg["kind"] = r.string()
			msg["map_id"] = r.string()
			msg["value"] = r.i32()
			msg["remaining"] = r.i16()
			msg["yes"] = r.u8()
			msg["no"] = r.u8()
			msg["eligible"] = r.u8()
			msg["result"] = r.string()
		SHUT_DOWN:
			msg["reason"] = r.string()
	if not r.ok or r.left() != 0:
		return {}
	return msg
