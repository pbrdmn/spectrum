extends Node
## Persistent player settings (autoload `GameSettings`): display/quality,
## audio buses, default crosshair, scores HUD visibility and camera view.
## Keyboard shortcuts in-game (V / X / TAB) write here so the settings screen
## and the next match stay in sync.

signal changed(key: String)

const CONFIG_PATH := "user://spectrum.cfg"
const CONFIG_SECTION := "settings"

const QUALITY_NAMES := ["Low", "Medium", "High", "Ultra"]
const QUALITY_PRESETS := [
	{"render_scale": 0.70, "msaa_mode": 0, "shadows": false,
		"ssao": false, "volumetric_fog": false, "glow": false,
		"shadow_atlas": 1024},
	{"render_scale": 0.85, "msaa_mode": 0, "shadows": true,
		"ssao": true, "volumetric_fog": false, "glow": true,
		"shadow_atlas": 2048},
	{"render_scale": 1.0, "msaa_mode": 1, "shadows": true,
		"ssao": true, "volumetric_fog": true, "glow": true,
		"shadow_atlas": 2048},
	{"render_scale": 1.0, "msaa_mode": 2, "shadows": true,
		"ssao": true, "volumetric_fog": true, "glow": true,
		"shadow_atlas": 4096},
]
const WINDOW_MODE_NAMES := ["Windowed", "Fullscreen", "Exclusive Fullscreen"]
const RESOLUTION_NAMES := ["Auto (Display)", "720p (1280x720)",
	"1080p (1920x1080)"]
const MSAA_NAMES := ["Off", "2x", "4x"]
const CROSSHAIR_NAMES := ["T Drop", "Plus", "Dot", "None"]

var config_path := CONFIG_PATH
var persist_enabled := true

var quality_preset := 2  # High
var window_mode := 0  # Windowed
var resolution_mode := 0  # 0 Auto (Display), 1 720p, 2 1080p
var vsync := true
var render_scale := 1.0
var msaa_mode := 1  # 2x
var shadows := true
var ssao := true
var volumetric_fog := true
var glow := true
var master_volume := 1.0
var music_volume := 1.0
var sfx_volume := 1.0
var crosshair_index := 0  # T drop
var scores_visible := true
var third_person := false
var _windowed_size := Vector2i(1280, 720)
var _windowed_pos := Vector2i(0, 0)
var _windowed_saved := false
var _was_fullscreen := false

func _ready() -> void:
	_ensure_buses()
	persist_enabled = DisplayServer.get_name() != "headless"
	reset_defaults(false)
	if persist_enabled:
		load_from_disk()
	apply_audio()
	apply_display()

func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")

func bus_volume_linear(bus_name: String) -> float:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return 1.0
	if AudioServer.is_bus_mute(idx):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(idx))

func apply_audio() -> void:
	_ensure_buses()
	_set_bus_volume("Master", master_volume)
	_set_bus_volume("Music", music_volume)
	_set_bus_volume("SFX", sfx_volume)

func _set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var v := clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, v <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.001)))

func is_fullscreen() -> bool:
	return window_mode != 0

## Pure resolution mapping (unit-testable headlessly): preset sizes, or the
## largest 16:9 window that fits the given usable display for Auto.
static func resolve_window_size(mode: int, display_usable: Vector2i) -> Vector2i:
	if mode == 1:
		return _fit_16x9(Vector2i(1280, 720), display_usable)
	if mode == 2:
		return _fit_16x9(Vector2i(1920, 1080), display_usable)
	if display_usable.x <= 0 or display_usable.y <= 0:
		return Vector2i(1280, 720)
	var w := display_usable.x
	var h := int(round(float(w) * 9.0 / 16.0))
	if h > display_usable.y:
		h = display_usable.y
		w = int(round(float(h) * 16.0 / 9.0))
	w = maxi(320, w - (w % 2))
	h = maxi(180, h - (h % 2))
	return Vector2i(w, h)

static func _fit_16x9(size: Vector2i, display_usable: Vector2i) -> Vector2i:
	if display_usable.x <= 0 or display_usable.y <= 0:
		return size
	var s := minf(1.0, minf(float(display_usable.x) / float(size.x),
		float(display_usable.y) / float(size.y)))
	if s >= 1.0:
		return size
	var w := maxi(320, int(round(float(size.x) * s)))
	var h := maxi(180, int(round(float(size.y) * s)))
	w -= w % 2
	h -= h % 2
	return Vector2i(maxi(320, w), maxi(180, h))

func _display_usable_size() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return Vector2i(0, 0)
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	if usable.size.x > 0 and usable.size.y > 0:
		return usable.size
	return DisplayServer.screen_get_size(screen)

func apply_display() -> void:
	if DisplayServer.get_name() != "headless":
		var fullscreen := is_fullscreen()
		if fullscreen:
			if not _was_fullscreen:
				_windowed_pos = DisplayServer.window_get_position()
				_windowed_saved = true
			var mode := DisplayServer.WINDOW_MODE_FULLSCREEN
			if window_mode == 2:
				mode = DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
			DisplayServer.window_set_mode(mode)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var usable := _display_usable_size()
			var target := resolve_window_size(resolution_mode, usable)
			_windowed_size = target
			DisplayServer.window_set_size(target)
			var screen := DisplayServer.window_get_current_screen()
			var screen_rect := DisplayServer.screen_get_usable_rect(screen)
			if screen_rect.size.x > 0 and screen_rect.size.y > 0:
				var pos := screen_rect.position \
					+ (screen_rect.size - target) / 2
				DisplayServer.window_set_position(pos)
			elif _windowed_saved:
				DisplayServer.window_set_position(_windowed_pos)
		_was_fullscreen = fullscreen
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	var vp := get_viewport()
	if vp == null:
		return
	vp.scaling_3d_scale = clampf(render_scale, 0.5, 1.0)
	var msaa_vals := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X,
		Viewport.MSAA_4X]
	vp.msaa_3d = msaa_vals[clampi(msaa_mode, 0, msaa_vals.size() - 1)]
	vp.positional_shadow_atlas_size = shadow_atlas_size()

func shadow_atlas_size() -> int:
	var q := clampi(quality_preset, 0, QUALITY_PRESETS.size() - 1)
	return int(QUALITY_PRESETS[q].shadow_atlas)

func shadows_enabled() -> bool:
	return shadows

func ssao_enabled() -> bool:
	return ssao

func volumetric_fog_enabled() -> bool:
	return volumetric_fog

func glow_enabled() -> bool:
	return glow

func reset_defaults(emit := true) -> void:
	quality_preset = 2
	window_mode = 0
	resolution_mode = 0
	vsync = true
	render_scale = 1.0
	msaa_mode = 1
	shadows = true
	ssao = true
	volumetric_fog = true
	glow = true
	master_volume = 1.0
	music_volume = 1.0
	sfx_volume = 1.0
	crosshair_index = 0
	scores_visible = true
	third_person = false
	if emit:
		apply_audio()
		apply_display()
		save()
		changed.emit("all")

func load_from_disk() -> void:
	var cf := ConfigFile.new()
	if cf.load(config_path) != OK:
		return
	quality_preset = clampi(int(cf.get_value(CONFIG_SECTION, "quality_preset", quality_preset)), 0, 3)
	window_mode = clampi(int(cf.get_value(CONFIG_SECTION, "window_mode", window_mode)), 0, 2)
	resolution_mode = clampi(int(cf.get_value(CONFIG_SECTION, "resolution_mode", resolution_mode)), 0, 2)
	vsync = bool(cf.get_value(CONFIG_SECTION, "vsync", vsync))
	render_scale = clampf(float(cf.get_value(CONFIG_SECTION, "render_scale", render_scale)), 0.5, 1.0)
	msaa_mode = clampi(int(cf.get_value(CONFIG_SECTION, "msaa_mode", msaa_mode)), 0, 2)
	shadows = bool(cf.get_value(CONFIG_SECTION, "shadows", shadows))
	ssao = bool(cf.get_value(CONFIG_SECTION, "ssao", ssao))
	volumetric_fog = bool(cf.get_value(CONFIG_SECTION, "volumetric_fog", volumetric_fog))
	glow = bool(cf.get_value(CONFIG_SECTION, "glow", glow))
	master_volume = clampf(float(cf.get_value(CONFIG_SECTION, "master_volume", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cf.get_value(CONFIG_SECTION, "music_volume", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cf.get_value(CONFIG_SECTION, "sfx_volume", sfx_volume)), 0.0, 1.0)
	crosshair_index = clampi(int(cf.get_value(CONFIG_SECTION, "crosshair_index", crosshair_index)), 0, 3)
	scores_visible = bool(cf.get_value(CONFIG_SECTION, "scores_visible", scores_visible))
	third_person = bool(cf.get_value(CONFIG_SECTION, "third_person", third_person))

func save() -> void:
	if not persist_enabled:
		return
	var cf := ConfigFile.new()
	cf.load(config_path)
	cf.set_value(CONFIG_SECTION, "quality_preset", quality_preset)
	cf.set_value(CONFIG_SECTION, "window_mode", window_mode)
	cf.set_value(CONFIG_SECTION, "resolution_mode", resolution_mode)
	cf.set_value(CONFIG_SECTION, "vsync", vsync)
	cf.set_value(CONFIG_SECTION, "render_scale", render_scale)
	cf.set_value(CONFIG_SECTION, "msaa_mode", msaa_mode)
	cf.set_value(CONFIG_SECTION, "shadows", shadows)
	cf.set_value(CONFIG_SECTION, "ssao", ssao)
	cf.set_value(CONFIG_SECTION, "volumetric_fog", volumetric_fog)
	cf.set_value(CONFIG_SECTION, "glow", glow)
	cf.set_value(CONFIG_SECTION, "master_volume", master_volume)
	cf.set_value(CONFIG_SECTION, "music_volume", music_volume)
	cf.set_value(CONFIG_SECTION, "sfx_volume", sfx_volume)
	cf.set_value(CONFIG_SECTION, "crosshair_index", crosshair_index)
	cf.set_value(CONFIG_SECTION, "scores_visible", scores_visible)
	cf.set_value(CONFIG_SECTION, "third_person", third_person)
	cf.save(config_path)

func _emit(key: String) -> void:
	save()
	changed.emit(key)

func set_quality_preset(index: int) -> void:
	quality_preset = clampi(index, 0, QUALITY_PRESETS.size() - 1)
	var p: Dictionary = QUALITY_PRESETS[quality_preset]
	render_scale = float(p.render_scale)
	msaa_mode = int(p.msaa_mode)
	shadows = bool(p.shadows)
	ssao = bool(p.ssao)
	volumetric_fog = bool(p.volumetric_fog)
	glow = bool(p.glow)
	apply_display()
	_emit("quality")

func set_window_mode(index: int) -> void:
	window_mode = clampi(index, 0, WINDOW_MODE_NAMES.size() - 1)
	apply_display()
	_emit("window_mode")

func set_fullscreen(enabled: bool) -> void:
	if enabled:
		if window_mode == 0:
			set_window_mode(1)
	elif window_mode != 0:
		set_window_mode(0)

func set_resolution_mode(index: int) -> void:
	resolution_mode = clampi(index, 0, RESOLUTION_NAMES.size() - 1)
	apply_display()
	_emit("resolution")

func set_vsync(value: bool) -> void:
	vsync = value
	apply_display()
	_emit("vsync")

func set_render_scale(value: float) -> void:
	render_scale = clampf(value, 0.5, 1.0)
	apply_display()
	_emit("render_scale")

func set_msaa_mode(index: int) -> void:
	msaa_mode = clampi(index, 0, 2)
	apply_display()
	_emit("msaa_mode")

func set_shadows_enabled(value: bool) -> void:
	shadows = value
	_emit("shadows")

func set_ssao_enabled(value: bool) -> void:
	ssao = value
	_emit("ssao")

func set_volumetric_fog_enabled(value: bool) -> void:
	volumetric_fog = value
	_emit("volumetric_fog")

func set_glow_enabled(value: bool) -> void:
	glow = value
	_emit("glow")

func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	apply_audio()
	_emit("master_volume")

func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	apply_audio()
	_emit("music_volume")

func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)
	apply_audio()
	_emit("sfx_volume")

func set_crosshair_index(index: int) -> void:
	crosshair_index = posmod(index, CROSSHAIR_NAMES.size())
	_emit("crosshair")

func cycle_crosshair() -> void:
	set_crosshair_index(crosshair_index + 1)

func set_scores_visible(value: bool) -> void:
	scores_visible = value
	_emit("scores")

func toggle_scores() -> void:
	set_scores_visible(not scores_visible)

func set_third_person(value: bool) -> void:
	third_person = value
	_emit("third_person")

func toggle_third_person() -> void:
	set_third_person(not third_person)
