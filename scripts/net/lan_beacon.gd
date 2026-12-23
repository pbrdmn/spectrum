extends Node
## UDP LAN discovery responder. Binds the discovery port and replies to
## `SPECTRUM_DISCOVER_V2` probes with the current server metadata as JSON.

const PROBE := "SPECTRUM_DISCOVER_V2"
const MAGIC := "SPECTRUM_SERVER"

var discovery_port := 8002
var info: Dictionary = {}
var _udp := PacketPeerUDP.new()
var _bound := false

func start(port: int) -> void:
	discovery_port = port
	if port <= 0:
		return
	var err := _udp.bind(port)
	if err == OK:
		_bound = true
	else:
		push_warning("LAN discovery: cannot bind UDP %d (another server here?)" % port)

func _physics_process(_delta: float) -> void:
	if not _bound:
		return
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var src_port := _udp.get_packet_port()
		if pkt.size() > 64 or pkt.get_string_from_utf8() != PROBE:
			continue
		var reply := info.duplicate()
		reply["magic"] = MAGIC
		reply["version"] = Protocol.PROTOCOL_VERSION
		_udp.set_dest_address(ip, src_port)
		_udp.put_packet(JSON.stringify(reply).to_utf8_buffer())

func _exit_tree() -> void:
	if _bound:
		_udp.close()
		_bound = false
