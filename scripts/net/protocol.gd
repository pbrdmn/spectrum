class_name Protocol
## JSON message helpers for the Spectrum WebSocket protocol (ADR-0014).
## One message = one WebSocket text frame holding a JSON object.
##
## Direction convention: c->s client to server, s->c server to client,
## s->bcast server to everyone.

const HELLO := "hello"            # c->s  {name}
const WELCOME := "welcome"        # s->c  {id, roster}
const ROSTER := "roster"          # s->b  {players: [{id, name, color, ready}]}
const READY := "ready"            # c->s  {ready}
const START_REQUEST := "start_req"  # c->s  lobby button: start if all ready
const START := "start"            # s->b  {}
const COUNTDOWN := "countdown"    # s->b  {seconds} (-1 = cancelled)
const MATCH_OVER := "match_over"  # s->b  {standings, winner} authoritative
const RETURN := "return"          # c->s  results-screen READY: back to lobby
const LOBBY := "lobby"            # s->b  server re-opened the lobby
const STATE := "state"            # s->b  {players: [{id, pos, yaw, pitch}]}
const INPUT := "input"            # c->s  {yaw, pitch, jump, fire}
const PAINT := "paint"            # s->b  {shooter, victim, old_color, new_color, points}
const BALL := "ball"              # s->b  {pos, dir, color, owner} cosmetic client-side sim
const PROP_HIT := "prop_hit"      # c->s  {id} local contact with a paintable prop
const PROP_PAINT := "prop_paint"  # s->b  {id, color} authoritative prop tint echo
const SHUT_DOWN := "shutdown"     # s->b  {}

static func pack(message: Dictionary) -> String:
	return JSON.stringify(message)

static func unpack(text: String) -> Dictionary:
	var parsed: Variant = JSON.new().parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}