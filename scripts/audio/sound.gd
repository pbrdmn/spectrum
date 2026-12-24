extends Node
## Tiny sound bank autoload (`Sound`): pooled 2D SFX, positional 3D SFX, and
## a looping game ambient bed. Generated starter WAVs live in assets/audio.
## Headless/server runs skip playback entirely.

const SFX := {
	"fire": "res://assets/audio/fire.wav",
	"splat": "res://assets/audio/splat.wav",
	"hit": "res://assets/audio/hit.wav",
	"jump": "res://assets/audio/jump.wav",
	"land": "res://assets/audio/land.wav",
	"hurt": "res://assets/audio/hurt.wav",
	"pickup": "res://assets/audio/pickup.wav",
	"ui": "res://assets/audio/ui.wav",
	"round_start": "res://assets/audio/round_start.wav",
}
const AMBIENT_PATH := "res://assets/audio/ambient.wav"

var _cache := {}
var _players: Array = []
var _next := 0
var _ambient: AudioStreamPlayer = null
var _headless := false

func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	if _headless:
		return
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = _bus_or_master("SFX")
		add_child(p)
		_players.append(p)

func _stream(sfx_name: String) -> AudioStream:
	if _cache.has(sfx_name):
		return _cache[sfx_name]
	var path := String(SFX.get(sfx_name, ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	var s: AudioStream = load(path)
	_cache[sfx_name] = s
	return s

func play(sfx_name: String, volume_db := -6.0, pitch := 1.0) -> void:
	if _headless or _players.is_empty():
		return
	var s := _stream(sfx_name)
	if s == null:
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()

func _bus_or_master(bus_name: String) -> String:
	return bus_name if AudioServer.get_bus_index(bus_name) >= 0 else "Master"

func play_at(sfx_name: String, pos: Vector3, volume_db := -4.0,
		pitch := 1.0, unit_size := 8.0) -> void:
	if _headless:
		return
	var s := _stream(sfx_name)
	if s == null:
		return
	var scene := get_tree().current_scene
	if scene == null:
		play(sfx_name, volume_db, pitch)
		return
	var p := AudioStreamPlayer3D.new()
	p.bus = _bus_or_master("SFX")
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.unit_size = unit_size
	p.max_distance = 48.0
	scene.add_child(p)
	if p.is_inside_tree():
		p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()

func start_ambient(volume_db := -25.0) -> void:
	if _headless:
		return
	if _ambient == null:
		_ambient = AudioStreamPlayer.new()
		_ambient.bus = _bus_or_master("Music")
		add_child(_ambient)
	if _ambient.stream == null:
		if not ResourceLoader.exists(AMBIENT_PATH):
			return
		var s: AudioStream = load(AMBIENT_PATH)
		if s is AudioStreamWAV:
			var wav := s as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * wav.mix_rate)
		_ambient.stream = s
	_ambient.volume_db = volume_db
	if not _ambient.playing:
		_ambient.play()

func stop_ambient() -> void:
	if _ambient != null and _ambient.playing:
		_ambient.stop()

func _exit_tree() -> void:
	stop_ambient()
