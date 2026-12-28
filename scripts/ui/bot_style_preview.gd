class_name BotStylePreview
extends Control
## Draggable high-resolution 3D droid preview for the Bot Style popup.
## Left-drag orbits a camera around the model; the model itself stays
## front-facing so the eye/gun orientation matches the in-game rig.
## The SubViewport renders at a supersampled resolution with MSAA + FXAA
## and is downscaled onto a linear-filtered TextureRect for crisp edges.

const PREVIEW_SIZE := Vector2i(420, 300)
const MIN_SUPERSAMPLE := 2.0
const MAX_SUPERSAMPLE := 4.0
const DEFAULT_YAW := PI - 0.55
const DEFAULT_PITCH := 0.18
const PITCH_MIN := -0.15
const PITCH_MAX := 1.05
const CAMERA_DISTANCE := 3.35
const CAMERA_TARGET := Vector3(0.0, 0.78, 0.0)

var _viewport: SubViewport
var _display: TextureRect
var _camera: Camera3D
var _model: PlayerModel
var _head_selection := BotCustomization.DEFAULT_HEAD
var _body_selection := BotCustomization.DEFAULT_BODY
var _head_style := "dome"
var _body_style := "circles"
var _style_seed := 0
var _color := Color(0.4, 0.6, 0.9)
var _yaw := DEFAULT_YAW
var _pitch := DEFAULT_PITCH
var _dragging := false
var _built := false
var _press_pos := Vector2.ZERO

func _init() -> void:
	_head_style = BotCustomization.resolve_head(_head_selection, 0)
	_body_style = BotCustomization.resolve_body(_body_selection, 0)

func _ready() -> void:
	_build()
	if not resized.is_connected(_update_resolution):
		resized.connect(_update_resolution)
	if not get_viewport().size_changed.is_connected(_update_resolution):
		get_viewport().size_changed.connect(_update_resolution)

func _target_viewport_size() -> Vector2i:
	var scale := MIN_SUPERSAMPLE
	if is_inside_tree():
		var logical := get_viewport().get_visible_rect().size
		var physical := Vector2(DisplayServer.window_get_size())
		if logical.x > 0.0 and physical.x > 0.0:
			scale = maxf(scale, physical.x / logical.x)
	scale = clampf(scale, MIN_SUPERSAMPLE, MAX_SUPERSAMPLE)
	return Vector2i(roundi(PREVIEW_SIZE.x * scale),
		roundi(PREVIEW_SIZE.y * scale))

func _update_resolution() -> void:
	if _viewport == null:
		return
	var target := _target_viewport_size()
	if _viewport.size != target:
		_viewport.size = target

func _build() -> void:
	if _built:
		return
	_built = true
	custom_minimum_size = Vector2(PREVIEW_SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_viewport = SubViewport.new()
	_viewport.name = "Viewport"
	_viewport.size = _target_viewport_size()
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	add_child(_viewport)

	_display = TextureRect.new()
	_display.name = "Display"
	_display.texture = _viewport.get_texture()
	_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_display.stretch_mode = TextureRect.STRETCH_SCALE
	_display.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_display)
	_display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.048, 0.082)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.68, 0.88)
	env.ambient_light_energy = 0.58
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-40.0), deg_to_rad(-32.0), 0.0)
	key.light_energy = 1.55
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 6.0
	_viewport.add_child(key)
	var fill := OmniLight3D.new()
	fill.position = Vector3(-1.5, 1.55, -1.75)
	fill.light_color = Color(0.62, 0.78, 1.0)
	fill.light_energy = 1.15
	fill.omni_range = 5.5
	fill.shadow_enabled = false
	_viewport.add_child(fill)
	var rim := OmniLight3D.new()
	rim.position = Vector3(1.55, 1.65, 1.55)
	rim.light_color = Color(1.0, 0.84, 0.68)
	rim.light_energy = 0.9
	rim.omni_range = 5.5
	rim.shadow_enabled = false
	_viewport.add_child(rim)

	var ground := MeshInstance3D.new()
	ground.name = "PreviewFloor"
	var disc := CylinderMesh.new()
	disc.top_radius = 0.68
	disc.bottom_radius = 0.72
	disc.height = 0.035
	disc.radial_segments = 48
	ground.mesh = disc
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.10, 0.13, 0.20)
	floor_mat.roughness = 0.85
	floor_mat.metallic = 0.05
	ground.material_override = floor_mat
	ground.position = Vector3(0, -0.02, 0)
	_viewport.add_child(ground)

	_model = PlayerModel.new()
	_model.name = "PreviewModel"
	_viewport.add_child(_model)
	_apply_style()

	_camera = Camera3D.new()
	_camera.name = "PreviewCamera"
	_camera.fov = 30.0
	_camera.current = true
	_viewport.add_child(_camera)
	_update_camera()

func set_style(head_style: String, body_style: String,
		color: Color = Color(0.4, 0.6, 0.9), seed_value: int = 0) -> void:
	_head_selection = BotCustomization.normalize_head(head_style)
	_body_selection = BotCustomization.normalize_body(body_style)
	_style_seed = seed_value
	_head_style = BotCustomization.resolve_head(_head_selection, seed_value)
	_body_style = BotCustomization.resolve_body(_body_selection, seed_value)
	_color = color
	if not _built:
		_build()
	_apply_style()

func set_preview_color(color: Color) -> void:
	_color = color
	if _model != null:
		_model.set_color(color)

func _apply_style() -> void:
	if _model == null:
		return
	_model.set_customization(_head_selection, _body_selection, _style_seed)
	_model.set_color(_color)

func get_preview_model() -> PlayerModel:
	if not _built:
		_build()
	return _model

func get_head_selection() -> String:
	return _head_selection

func get_body_selection() -> String:
	return _body_selection

func camera_yaw() -> float:
	return _yaw

func camera_pitch() -> float:
	return _pitch

func reset_view() -> void:
	_yaw = DEFAULT_YAW
	_pitch = DEFAULT_PITCH
	_update_camera()

func _orbit(dx: float, dy: float) -> void:
	_yaw = wrapf(_yaw - dx * 0.012, -PI, PI)
	_pitch = clampf(_pitch - dy * 0.008, PITCH_MIN, PITCH_MAX)
	_update_camera()

func _update_camera() -> void:
	if _camera == null:
		return
	var cos_p := cos(_pitch)
	var offset := Vector3(sin(_yaw) * cos_p, sin(_pitch),
		cos(_yaw) * cos_p) * CAMERA_DISTANCE
	_camera.position = CAMERA_TARGET + offset
	_camera.look_at(CAMERA_TARGET, Vector3.UP)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed and mb.double_click:
				reset_view()
			if mb.pressed:
				_press_pos = mb.position
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_orbit(mm.relative.x, mm.relative.y)
		accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_dragging = st.pressed
		if st.pressed:
			_press_pos = st.position
		accept_event()
	elif event is InputEventScreenDrag and _dragging:
		var sd := event as InputEventScreenDrag
		_orbit(sd.relative.x, sd.relative.y)
		accept_event()
