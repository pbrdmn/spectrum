extends CanvasLayer
## Full-screen paint-splat countdown overlay + slide-down scene reveal.
## Autoloaded so it survives the menu -> game scene swap: the last splat
## stays over the loading game scene, then slides down off screen.

const SPLAT_COLORS := [
	Color("#52b5ab"), Color("#f6c65e"), Color("#8056d4"),
	Color("#e687c5"), Color("#66aa5d"), Color("#589ffc"),
]
const SLIDE_SECONDS := 0.55

var _slide: Control
var _splat: ColorRect
var _splat_mat: ShaderMaterial
var _number: Label
var _last_seconds := -1
var _active := false
var _revealing := false
var _tween: Tween
var _slide_tween: Tween

const _SHADER_CODE := """
shader_type canvas_item;
uniform vec4 splat_color : source_color = vec4(0.32, 0.71, 0.67, 1.0);
uniform float seed = 0.0;

float blob(vec2 p, vec2 c, float r, float s) {
	vec2 d = p - c;
	float a = atan(d.y, d.x);
	float wob = 0.16 * sin(a * 5.0 + s * 4.7) + 0.07 * sin(a * 11.0 - s * 2.3);
	return 1.0 - smoothstep(r * (1.0 + wob) - 0.02, r * (1.0 + wob) + 0.02, length(d));
}

void fragment() {
	vec2 p = vec2((UV.x - 0.5) * 1.55, UV.y - 0.5);
	float ang = atan(p.y, p.x);
	float wob = 0.045 * sin(ang * 4.0 + seed * 5.0)
		+ 0.025 * sin(ang * 9.0 - seed * 3.0);
	float radius = 0.83 + wob;
	float mask = 1.0 - smoothstep(radius - 0.012, radius + 0.012, length(p));
	// Satellite paint blobs and edge drips around the main splat.
	mask = max(mask, blob(p, vec2(-0.73, -0.38 + 0.06 * seed), 0.10, seed));
	mask = max(mask, blob(p, vec2(0.70, -0.36 - 0.05 * seed), 0.11, seed + 1.7));
	mask = max(mask, blob(p, vec2(-0.68, 0.36), 0.12, seed + 3.1));
	mask = max(mask, blob(p, vec2(0.69, 0.37 - 0.04 * seed), 0.10, seed + 4.3));
	mask = max(mask, blob(p, vec2(-0.79, 0.02), 0.07, seed + 5.9));
	mask = max(mask, blob(p, vec2(0.79, -0.03), 0.08, seed + 7.2));
	mask = max(mask, blob(p, vec2(-0.35, 0.47), 0.11, seed + 8.4));
	mask = max(mask, blob(p, vec2(0.32, 0.48), 0.12, seed + 9.6));
	// Paint shading: broad uneven sheen + soft dark rim on the edge.
	float shade = 0.90 + 0.10 * sin(p.x * 17.0 + p.y * 11.0 + seed * 6.0);
	float rim = 1.0 - smoothstep(0.0, 0.06, abs(length(p) - radius + 0.03));
	vec3 col = splat_color.rgb * shade * (1.0 - 0.18 * rim);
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

	_splat = ColorRect.new()
	_splat.name = "Splat"
	_splat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_splat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = _SHADER_CODE
	_splat_mat = ShaderMaterial.new()
	_splat_mat.shader = sh
	_splat.material = _splat_mat
	_slide.add_child(_splat)

	_number = Label.new()
	_number.name = "Count"
	_number.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_number.add_theme_font_size_override("font_size", 260)
	_number.add_theme_constant_override("outline_size", 24)
	_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slide.add_child(_number)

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
	_slide.position = Vector2.ZERO
	_number.visible = true
	if seconds != _last_seconds:
		_last_seconds = seconds
		_apply_look(seconds)
		_pop_number()

func cancel() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	_slide_tween = null
	_active = false
	_revealing = false
	_last_seconds = -1
	visible = false
	if _slide != null:
		_slide.position = Vector2.ZERO
	if _number != null:
		_number.visible = true

func reveal_scene(scene_path: String) -> void:
	if not _active:
		get_tree().call_deferred("change_scene_to_file", scene_path)
		return
	_revealing = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_number.visible = false
	get_tree().call_deferred("change_scene_to_file", scene_path)
	await get_tree().process_frame
	await get_tree().process_frame
	_slide_down(SLIDE_SECONDS)

func _slide_down(duration := SLIDE_SECONDS) -> void:
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()
	var height := get_viewport().get_visible_rect().size.y
	_slide_tween = create_tween()
	_slide_tween.tween_property(_slide, "position:y", height + 12.0, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_slide_tween.tween_callback(_finish_reveal)

func _finish_reveal() -> void:
	_active = false
	_revealing = false
	_last_seconds = -1
	visible = false
	_slide.position = Vector2.ZERO
	_number.visible = true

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
	_number.pivot_offset = get_viewport().get_visible_rect().size * 0.5
	_number.scale = Vector2(1.4, 1.4)
	_number.modulate.a = 1.0
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_number, "scale", Vector2.ONE, 0.24) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
