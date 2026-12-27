extends CanvasLayer
## Paintball-impact countdown overlay + slide-down scene reveal.
## Autoloaded so it survives the menu -> game scene swap. Each countdown
## number lands as a small paintball splat (slightly larger than the digit)
## and slides down the screen; the final splat stays over the loading game
## scene and slides down off screen.

const SPLAT_COLORS := [
	Color("#52b5ab"), Color("#f6c65e"), Color("#8056d4"),
	Color("#e687c5"), Color("#66aa5d"), Color("#589ffc"),
]
const SLIDE_SECONDS := 0.55
## Local paintball splat canvas: a bit larger than the countdown digit.
const SPLAT_SIZE := Vector2(340, 340)
const NUMBER_FONT_SIZE := 220
## Impact hold before each countdown splat begins sliding down the screen.
const SPLAT_HIT_HOLD := 0.10
const SPLAT_SLIDE_SECONDS := 0.95

var _slide: Control
var _input_blocker: Control
var _item: Control
var _splat: ColorRect
var _splat_mat: ShaderMaterial
var _number: Label
var _last_seconds := -1
var _active := false
var _revealing := false
var _tween: Tween
var _slide_tween: Tween
var _splat_slide_tween: Tween
var _splat_pop_tween: Tween
var _base_item_pos := Vector2.ZERO

const _SHADER_CODE := """
shader_type canvas_item;
uniform vec4 splat_color : source_color = vec4(0.32, 0.71, 0.67, 1.0);
uniform float seed = 0.0;

float hash1(float n) {
	return fract(sin(n * 12.9898 + seed * 4.17) * 43758.5453);
}

float blob(vec2 p, vec2 c, float r, float s) {
	vec2 d = p - c;
	float a = atan(d.y, d.x);
	float wob = 0.16 * sin(a * 5.0 + s * 4.7) + 0.07 * sin(a * 11.0 - s * 2.3);
	return 1.0 - smoothstep(r * (1.0 + wob) - 0.018, r * (1.0 + wob) + 0.018, length(d));
}

float droplet(vec2 p, float angle, float dist, float radius, float stretch) {
	vec2 c = vec2(cos(angle), sin(angle)) * dist;
	vec2 d = p - c;
	float ca = cos(angle);
	float sa = sin(angle);
	vec2 q = vec2(d.x * ca + d.y * sa, -d.x * sa + d.y * ca);
	// Elongate along the radial splash direction.
	float dd = length(vec2(q.x / stretch, q.y)) - radius;
	return 1.0 - smoothstep(-0.02, 0.02, dd);
}

void fragment() {
	// Square, centred coordinates: the splat is a compact impact, not a
	// full-screen wash.
	vec2 p = (UV - 0.5) * 2.0;
	float radius = length(p);
	float ang = atan(p.y, p.x);
	float wob = 0.060 * sin(ang * 5.0 + seed * 5.0)
		+ 0.032 * sin(ang * 9.0 - seed * 3.0)
		+ 0.018 * sin(ang * 15.0 + seed * 7.0);
	float main_radius = 0.60 + wob;
	float mask = 1.0 - smoothstep(main_radius - 0.018,
		main_radius + 0.018, radius);

	// Thick radial splash lobes from the paintball impact.
	for (int i = 0; i < 8; i++) {
		float fi = float(i);
		float h1 = hash1(fi + 1.0);
		float h2 = hash1(fi + 17.0);
		float a = fi * 0.785398 + seed * 0.9 + (h1 - 0.5) * 0.55;
		float dist = 0.64 + 0.16 * h2;
		float rad = 0.032 + 0.050 * h1;
		float stretch = 1.5 + 1.7 * h2;
		mask = max(mask, droplet(p, a, dist, rad, stretch));
	}

	// Smaller satellite droplets thrown outward around the rim.
	for (int i = 0; i < 14; i++) {
		float fi = float(i);
		float h1 = hash1(fi + 31.0);
		float h2 = hash1(fi + 47.0);
		float h3 = hash1(fi + 59.0);
		float a = fi * 2.399963 + seed * 1.7 + (h1 - 0.5) * 0.9;
		float dist = 0.72 + 0.20 * h2;
		float rad = 0.014 + 0.032 * h3;
		float stretch = 1.0 + 1.0 * h1;
		mask = max(mask, droplet(p, a, dist, rad, stretch));
	}

	// Extra tiny droplets for an energetic hit-spatter silhouette.
	mask = max(mask, blob(p, vec2(-0.77, -0.30 + 0.06 * seed), 0.045, seed));
	mask = max(mask, blob(p, vec2(0.76, -0.36 - 0.05 * seed), 0.050, seed + 1.7));
	mask = max(mask, blob(p, vec2(-0.70, 0.44), 0.038, seed + 3.1));
	mask = max(mask, blob(p, vec2(0.72, 0.38 - 0.04 * seed), 0.045, seed + 4.3));

	// Paint shading: uneven sheen, wet centre highlight and soft dark rim.
	float shade = 0.92 + 0.08 * sin(p.x * 13.0 + p.y * 9.0 + seed * 6.0);
	float rim = (1.0 - smoothstep(0.0, 0.075,
		abs(radius - main_radius + 0.02)));
	float wet = smoothstep(0.26, 0.0, radius) * 0.12;
	vec3 col = splat_color.rgb * (shade + wet) * (1.0 - 0.16 * rim);
	COLOR = vec4(col, clamp(mask, 0.0, 1.0));
}
"""

func _ready() -> void:
	layer = 200
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_slide = Control.new()
	_slide.name = "CountdownSlide"
	_slide.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_slide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_slide)

	_item = Control.new()
	_item.name = "CountdownItem"
	_item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slide.add_child(_item)

	_splat = ColorRect.new()
	_splat.name = "Splat"
	_splat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_splat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = _SHADER_CODE
	_splat_mat = ShaderMaterial.new()
	_splat_mat.shader = sh
	_splat.material = _splat_mat
	_item.add_child(_splat)

	_number = Label.new()
	_number.name = "Count"
	_number.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_number.add_theme_font_size_override("font_size", NUMBER_FONT_SIZE)
	_number.add_theme_constant_override("outline_size", 20)
	_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_item.add_child(_number)
	# Full-screen invisible modal layer: while the 3-2-1 countdown is on
	# screen, clicks and key presses must not reach the menu buttons behind
	# the splat overlay.
	_input_blocker = Control.new()
	_input_blocker.name = "CountdownInputBlocker"
	_input_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_input_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_blocker.visible = false
	add_child(_input_blocker)
	_layout_item()
	if not get_viewport().size_changed.is_connected(_layout_item):
		get_viewport().size_changed.connect(_layout_item)

func _input(event: InputEvent) -> void:
	if not _active or _revealing or _input_blocker == null \
			or not _input_blocker.visible:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch \
			or event is InputEventKey or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()

func _set_input_blocked(blocked: bool) -> void:
	if _input_blocker != null:
		_input_blocker.visible = blocked

func _layout_item() -> void:
	if _item == null:
		return
	var vp := get_viewport().get_visible_rect().size
	_item.size = SPLAT_SIZE
	_item.pivot_offset = SPLAT_SIZE * 0.5
	_base_item_pos = (vp - SPLAT_SIZE) * 0.5
	_item.position = _base_item_pos

func is_active() -> bool:
	return _active

func get_count_text() -> String:
	return _number.text if _number != null else ""

func show_countdown(seconds: int) -> void:
	if seconds <= 0:
		return
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = null
	_active = true
	_revealing = false
	visible = true
	_set_input_blocked(true)
	_slide.position = Vector2.ZERO
	_number.visible = true
	if seconds != _last_seconds:
		_last_seconds = seconds
		_apply_look(seconds)
		_pop_number()
		_pop_splat()
		_start_splat_slide()

## Start (or restart) the per-number slide down the screen after impact.
func _start_splat_slide() -> void:
	if _splat_slide_tween != null and _splat_slide_tween.is_valid():
		_splat_slide_tween.kill()
	_splat_slide_tween = null
	_layout_item()
	var target_y := get_viewport().get_visible_rect().size.y + 24.0
	_splat_slide_tween = create_tween()
	if SPLAT_HIT_HOLD > 0.0:
		_splat_slide_tween.tween_interval(SPLAT_HIT_HOLD)
	_splat_slide_tween.tween_property(_item, "position:y", target_y,
		SPLAT_SLIDE_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

func cancel() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = null
	if _splat_slide_tween != null and _splat_slide_tween.is_valid():
		_splat_slide_tween.kill()
	_splat_slide_tween = null
	if _splat_pop_tween != null and _splat_pop_tween.is_valid():
		_splat_pop_tween.kill()
	_splat_pop_tween = null
	_active = false
	_revealing = false
	_set_input_blocked(false)
	_last_seconds = -1
	visible = false
	if _slide != null:
		_slide.position = Vector2.ZERO
	_layout_item()
	if _splat != null:
		_splat.scale = Vector2.ONE
	if _number != null:
		_number.visible = true
		_number.scale = Vector2.ONE

func reveal_scene(scene_path: String) -> void:
	if not _active:
		get_tree().call_deferred("change_scene_to_file", scene_path)
		return
	_revealing = true
	_set_input_blocked(false)
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_number.visible = false
	get_tree().call_deferred("change_scene_to_file", scene_path)
	await get_tree().process_frame
	await get_tree().process_frame
	_slide_down(SLIDE_SECONDS)

func _slide_down(duration := SLIDE_SECONDS) -> void:
	_set_input_blocked(false)
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	if _splat_slide_tween != null and _splat_slide_tween.is_valid():
		_splat_slide_tween.kill()
	_splat_slide_tween = null
	var height := get_viewport().get_visible_rect().size.y
	_slide_tween = create_tween()
	_slide_tween.tween_property(_slide, "position:y", height + 12.0, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_slide_tween.tween_callback(_finish_reveal)

func _finish_reveal() -> void:
	_active = false
	_revealing = false
	_set_input_blocked(false)
	_last_seconds = -1
	visible = false
	_slide.position = Vector2.ZERO
	_layout_item()
	if _splat != null:
		_splat.scale = Vector2.ONE
	if _number != null:
		_number.visible = true
		_number.scale = Vector2.ONE

func _apply_look(seconds: int) -> void:
	var idx := (seconds - 1) % SPLAT_COLORS.size()
	var base: Color = SPLAT_COLORS[clampi(idx, 0, SPLAT_COLORS.size() - 1)]
	_splat_mat.set_shader_parameter("splat_color", base)
	_splat_mat.set_shader_parameter("seed", float(seconds) * 1.37 + 0.4)
	var ink := Color(0.035, 0.05, 0.08) if base.get_luminance() > 0.55 \
		else Color(0.98, 0.985, 1.0)
	_number.text = str(seconds)
	_number.add_theme_color_override("font_color", ink)
	var outline := Color(1, 1, 1, 0.92) if base.get_luminance() > 0.55 \
		else Color(0.03, 0.04, 0.06, 0.92)
	_number.add_theme_color_override("font_outline_color", outline)

func _pop_number() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_number.pivot_offset = SPLAT_SIZE * 0.5
	_number.scale = Vector2(1.35, 1.35)
	_number.modulate.a = 1.0
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_number, "scale", Vector2.ONE, 0.24) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _pop_splat() -> void:
	if _splat_pop_tween != null and _splat_pop_tween.is_valid():
		_splat_pop_tween.kill()
	_splat.pivot_offset = SPLAT_SIZE * 0.5
	_splat.scale = Vector2(0.72, 0.72)
	_splat_pop_tween = create_tween()
	_splat_pop_tween.tween_property(_splat, "scale", Vector2.ONE, 0.20) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
