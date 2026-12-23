extends Node
## Client-side LAN discovery: broadcasts a small UDP probe, collects server
## replies, and exposes a deduplicated server list for the menu browser.

signal servers_updated(servers: Array)

const PROBE := "SPECTRUM_DISCOVER_V2"
const MAGIC := "SPECTRUM_SERVER"
const SCAN_WINDOW_MS := 1200
const STALE_MS := 5000

var discovery_port := 8002
var _udp := PacketPeerUDP.new()
var _bound := false
var _servers: Dictionary = {}
var _scan_until_ms := 0
var _scanning := false

func start(port := 8002) -> void:
	discovery_port = port
	if _bound:
		return
	var err := _udp.bind(0)
	if err != OK:
		push_warning("LAN discovery client: cannot bind UDP socket")
		return
	_udp.set_broadcast_enabled(true)
	_bound = true

func scan() -> void:
	if not _bound:
		start(discovery_port)
	if not _bound:
		return
	var probe := PROBE.to_utf8_buffer()
	_udp.set_dest_address("255.255.255.255", discovery_port)
	_udp.put_packet(probe)
	_udp.set_dest_address("127.0.0.1", discovery_port)
	_udp.put_packet(probe)
	_scanning = true
	_scan_until_ms = Time.get_ticks_msec() + SCAN_WINDOW_MS

func servers() -> Array:
	_cleanup()
	var out: Array = []
	for k in _servers.keys():
		out.append((_servers[k] as Dictionary).duplicate())
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("name", "")) < String(b.get("name", "")))
	return out

func _cleanup() -> void:
	var now := Time.get_ticks_msec()
	var changed := false
	for k in _servers.keys().duplicate():
		if now - int(_servers[k].get("last_seen_ms", 0)) > STALE_MS:
			_servers.erase(k)
			changed = true
	if changed:
		servers_updated.emit(servers())

func _process(_delta: float) -> void:
	if not _bound:
		return
	var got_new := false
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		if pkt.size() > 1024:
			continue
		var parsed: Variant = JSON.parse_string(pkt.get_string_from_utf8())
		if not (parsed is Dictionary):
			continue
		var d: Dictionary = parsed
		if String(d.get("magic", "")) != MAGIC:
			continue
		if int(d.get("version", -1)) != Protocol.PROTOCOL_VERSION:
			continue
		var ip := _udp.get_packet_ip()
		var ws_port := int(d.get("ws_port", 0))
		if ws_port <= 0:
			continue
		var key := "%s:%d" % [ip, ws_port]
		_servers[key] = {
			"key": key,
			"name": String(d.get("name", "Spectrum Server")),
			"host": String(d.get("host", "")),
			"map_id": String(d.get("map_id", "")),
			"map_name": String(d.get("map_name", d.get("map_id", ""))),
			"mode": String(d.get("mode", "color_war")),
			"players": int(d.get("players", 0)),
			"max_players": int(d.get("max_players", 24)),
			"ws_port": ws_port,
			"ip": ip,
			"address": "ws://%s:%d" % [ip, ws_port],
			"in_match": bool(d.get("in_match", false)),
			"hosted": bool(d.get("hosted", false)),
			"last_seen_ms": Time.get_ticks_msec(),
		}
		got_new = true
	if got_new:
		servers_updated.emit(servers())
	if _scanning and Time.get_ticks_msec() >= _scan_until_ms:
		_scanning = false
		servers_updated.emit(servers())
	_cleanup()

func _exit_tree() -> void:
	if _bound:
		_udp.close()
		_bound = false
