class_name PlayerModel
extends Node3D
## BB-8-style droid avatar: a rolling 1 m sphere body with a 0.3 m domed
## head that slides over the sphere around the body centre as the player
## aims. Eye (0.1 m below head top) and paintball gun (0.2 m below top)
## are fixed into the head, vertically aligned on the front.
##
## Used by the local player (third person), bots and remote proxies.

const BODY_RADIUS := 0.5
const HEAD_RADIUS := 0.3
const HEAD_TOP_Y := BODY_RADIUS * 2.0 + HEAD_RADIUS  # 1.3
const EYE_HEIGHT := HEAD_TOP_Y - 0.1                # 1.2
const GUN_HEIGHT := HEAD_TOP_Y - 0.2                # 1.1
const PITCH_LIMIT := 1.3962634  # 80 degrees
## Local to HeadPivot (which sits at the body centre).
const MUZZLE_LOCAL := Vector3(0.0, 0.6, -0.52)
const HEAD_SINK := 0.09  # skirt overlap into body sphere to hide seam too
## Exponential smoothing rate for third-person head convergence. Keeps the
## head from snapping when the crosshair target jumps from near to far.
const AIM_SMOOTH_RATE := 14.0
## Landing squash spring: underdamped so the droid squashes, rebounds slightly
## and settles back to full size.
const LAND_SQUASH_STIFFNESS := 140.0
const LAND_SQUASH_DAMPING := 9.0
## Hit recolour impact window (ADR-0018): colour crossfade + glow/flash/ring.
const HIT_IMPACT_SECONDS := 0.5

const EYE_BLACK := Color(0.03, 0.03, 0.04)
const EYE_TARGETING := Color(0.9, 0.05, 0.04)
const BASE_GREY := Color(0.79, 0.81, 0.84)

static var _pattern_shader: Shader = null
static var _impact_shader: Shader = null

var muzzle: Marker3D
var socket_back: Marker3D
var socket_head: Marker3D
var socket_hand: Marker3D
var socket_aura: Marker3D

var _body_mesh: MeshInstance3D
var _head_pivot: Node3D
var _head_dome: MeshInstance3D
var _head_skirt: MeshInstance3D
var _head_roots: Dictionary = {}
var _paint_head_roots: Dictionary = {}
var _head_selection := BotCustomization.DEFAULT_HEAD
var _body_selection := BotCustomization.DEFAULT_BODY
var _head_style := "dome"
var _body_style := "circles"
var _eye_mount: Node3D
var _gun_root: Node3D
var _gun_base_pos := Vector3.ZERO

var _body_mat: ShaderMaterial
var _head_mat: ShaderMaterial
var _trim_mat: StandardMaterial3D
var _accent_mat: StandardMaterial3D
var _eye_mat: StandardMaterial3D
var _flame_mat: StandardMaterial3D
var _icing_mat: StandardMaterial3D

var _aim_pitch := 0.0
var _aim_yaw_local := 0.0
var _aim_pitch_target := 0.0
var _aim_yaw_target := 0.0
var _aim_smoothing := false
var _land_squash := 0.0
var _land_squash_vel := 0.0
var _recoil := 0.0
var _hit_pulse := 0.0
var _color_from := Color(0.4, 0.6, 0.9)
var _color_to := Color(0.4, 0.6, 0.9)
var _color_mix := 1.0
var _color_anim_duration := HIT_IMPACT_SECONDS
var _impact_active := false
var _impact_progress := 1.0
var _impact_glow: MeshInstance3D
var _impact_glow_mat: ShaderMaterial
var _impact_ring: MeshInstance3D
var _impact_ring_mat: StandardMaterial3D
var _impact_light: OmniLight3D
var _move_speed := 0.0
var _on_floor := true
var _roll_basis := Basis.IDENTITY
var _last_anchor := Vector3.ZERO
var _anchor_valid := false
var _body_roll_enabled := true

## Vertical powerup visuals.
var _paint_mat: StandardMaterial3D
var _paint_body_root: Node3D
var _paint_head_root: Node3D
var _paint_active := false
var _magnetic_contact_active := false
var _magnetic_contact_normal := Vector3.UP

func _init() -> void:
	_head_style = BotCustomization.resolve_head(_head_selection, 0)
	_body_style = BotCustomization.resolve_body(_body_selection, 0)

func _ready() -> void:
	_build()
	_apply_head_visibility()
	_apply_skin()
	_last_anchor = _anchor_world()
	_anchor_valid = true

static func _shader() -> Shader:
	if _pattern_shader != null:
		return _pattern_shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;
uniform vec4 accent : source_color = vec4(0.5, 0.6, 0.9, 1.0);
uniform vec4 prev_accent : source_color = vec4(0.5, 0.6, 0.9, 1.0);
uniform vec4 base_color : source_color = vec4(0.79, 0.81, 0.84, 1.0);
uniform float head_mode = 0.0;
uniform float skin_mode = 0.0;
uniform float color_mix = 1.0;
uniform float impact_flash = 0.0;
varying vec3 obj_pos;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

vec3 livery_color(vec3 p, vec3 base_c, vec3 accent_c) {
	float lon = atan(p.x, -p.z);
	vec3 dark = accent_c * 0.42;
	vec3 base_dark = base_c * 0.74;
	if (skin_mode < 1.5) {
		// Droid hangar checkerboard: four clean columns, four rows.
		vec2 uv = vec2(lon / (PI * 0.5) + 2.0, (p.y + 1.0) * 2.0);
		vec2 cell = floor(uv);
		float c = mod(cell.x + cell.y, 2.0);
		return mix(base_c, accent_c, c);
	} else if (skin_mode < 2.5) {
		// Podracer twin racing stripes over the crown, with dark pinstripes.
		float ax = abs(p.x);
		float stripe = 1.0 - smoothstep(0.105, 0.14, abs(ax - 0.32));
		float pinstripe = 1.0 - smoothstep(0.018, 0.034, abs(ax - 0.53));
		float border = 1.0 - smoothstep(0.0, 0.022, abs(abs(ax - 0.32) - 0.155));
		vec3 col = base_c;
		col = mix(col, base_dark, border * 0.85);
		col = mix(col, accent_c, max(stripe, pinstripe));
		return col;
	} else if (skin_mode < 3.5) {
		// Clone-trooper style blocky digital camo in three tones.
		vec2 uv = vec2(lon * 0.95, asin(clamp(p.y, -1.0, 1.0)) * 2.1);
		vec2 cell = floor(uv);
		float h = hash21(cell);
		vec3 col = base_c;
		if (h < 0.30) col = base_dark;
		else if (h < 0.58) col = accent_c;
		else if (h < 0.72) col = accent_c * 0.55;
		return col;
	} else if (skin_mode < 4.5) {
		// Bold rank-chevron V bands with dark separators.
		float v = p.y * 1.35 + abs(p.x) * 1.65 + 0.1;
		float f = fract(v);
		float stripe = smoothstep(0.00, 0.06, f) * (1.0 - smoothstep(0.42, 0.48, f));
		float edge = smoothstep(0.46, 0.50, f) * (1.0 - smoothstep(0.52, 0.56, f));
		vec3 col = base_c;
		col = mix(col, dark, edge * 0.65);
		col = mix(col, accent_c, stripe);
		return col;
	} else if (skin_mode < 5.5) {
		// Droid plating honeycomb with alternating dark cells.
		vec2 uv = vec2(lon * 1.35, p.y * 2.6);
		vec2 r = vec2(1.0, 1.7320508);
		vec2 h = r * 0.5;
		vec2 a = mod(uv, r) - h;
		vec2 b = mod(uv - h, r) - h;
		vec2 gv = dot(a, a) < dot(b, b) ? a : b;
		float d = max(abs(gv.x), abs(gv.y) + abs(gv.x) * 0.5);
		float lines = smoothstep(0.37, 0.43, d) * (1.0 - smoothstep(0.46, 0.50, d));
		float cell_fill = step(0.5, hash21(floor(uv)));
		vec3 col = base_c;
		col = mix(col, base_dark, cell_fill * 0.55);
		col = mix(col, accent_c, lines);
		return col;
	}
	// Paint splats with a second lobe, satellites and a dark outline.
	vec2 uv = vec2(lon * 1.15, p.y * 2.5);
	vec2 cell = floor(uv);
	vec2 f = fract(uv) - 0.5;
	float h1 = hash21(cell);
	float h2 = hash21(cell + 17.3);
	float h3 = hash21(cell + 31.7);
	vec2 c1 = vec2(h2 - 0.5, h3 - 0.5) * 0.45;
	float r1 = mix(0.20, 0.42, h1);
	float d1 = length(f - c1);
	float splat = 1.0 - smoothstep(r1 * 0.78, r1, d1);
	vec2 c2 = c1 + vec2(cos(h3 * 6.283) * 0.22, sin(h2 * 6.283) * 0.22);
	splat = max(splat, 1.0 - smoothstep(r1 * 0.35, r1 * 0.48,
		length(f - c2)));
	if (h3 > 0.55) {
		vec2 c3 = vec2(cos(h1 * 6.283), sin(h2 * 6.283)) * 0.36;
		splat = max(splat, 1.0 - smoothstep(0.045, 0.075,
			length(f - c3)));
	}
	float halo = (1.0 - smoothstep(r1 * 0.9, r1 * 1.10, d1)) * (1.0 - splat);
	vec3 col = base_c;
	col = mix(col, dark, halo * 0.5);
	col = mix(col, accent_c, splat);
	return col;
}

void vertex() {
	obj_pos = VERTEX;
}
void fragment() {
	vec3 p = normalize(obj_pos + vec3(0.0, 0.00001, 0.0));
	vec3 accent_now = mix(prev_accent.rgb, accent.rgb, clamp(color_mix, 0.0, 1.0));
	vec3 col = base_color.rgb;
	if (skin_mode < 0.5) {
		if (head_mode < 0.5) {
			// Body: broad equatorial belt, 4 big circular discs, bold segments.
			float lon = atan(p.x, p.z);
			float seg = step(0.5, fract((lon + PI) / (PI * 0.5)));
			col = mix(col, base_color.rgb * 0.92, seg * 0.55);
			float belt = 1.0 - smoothstep(0.085, 0.11, abs(p.y));
			col = mix(col, accent_now, belt);
			for (int i = 0; i < 4; i++) {
				float a = float(i) * 1.5707963 + 0.785398;
				vec3 cdir = normalize(vec3(cos(a), 0.45, sin(a)));
				float disc = smoothstep(0.86, 0.885, dot(p, cdir));
				col = mix(col, accent_now, disc);
			}
			float seam = smoothstep(0.13, 0.115, abs(p.y)) * smoothstep(0.09, 0.105, abs(p.y));
			col = mix(col, vec3(0.16, 0.17, 0.2), seam * 0.55);
		} else {
			// Head: four bold dome segments alternating grey/accent, grey cap.
			float ang = atan(p.x, p.z);
			float wedge = step(0.5, fract((ang + PI) / (PI * 0.5)));
			col = mix(col, accent_now, wedge);
			float cap = smoothstep(0.78, 0.83, p.y);
			col = mix(col, base_color.rgb, cap);
			float band = (1.0 - smoothstep(0.10, 0.16, p.y)) * smoothstep(0.01, 0.05, p.y);
			col = mix(col, accent_now * 0.88, band * 0.75);
		}
	} else {
		col = livery_color(p, base_color.rgb, accent_now);
	}
	col = mix(col, vec3(1.0, 0.97, 0.90), clamp(impact_flash, 0.0, 1.0) * 0.32);
	ALBEDO = col;
	ROUGHNESS = 0.38;
	SPECULAR = 0.5;
	EMISSION = accent_now * (0.05 + impact_flash * 1.25)
		+ vec3(1.0, 0.96, 0.88) * impact_flash * 0.55;
}
"""
	_pattern_shader = sh
	return _pattern_shader

static func _make_pattern_material(head_mode: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader()
	m.set_shader_parameter("head_mode", head_mode)
	m.set_shader_parameter("skin_mode", 0.0)
	m.set_shader_parameter("base_color", BASE_GREY)
	m.set_shader_parameter("accent", Color(0.4, 0.6, 0.9))
	m.set_shader_parameter("prev_accent", Color(0.4, 0.6, 0.9))
	m.set_shader_parameter("color_mix", 1.0)
	m.set_shader_parameter("impact_flash", 0.0)
	return m

static func _impact_glow_shader() -> Shader:
	if _impact_shader != null:
		return _impact_shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
uniform vec4 glow_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float strength = 0.0;
void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 1.55);
	ALBEDO = glow_color.rgb * (0.35 + rim * 1.2);
	ALPHA = clamp(rim * strength, 0.0, 1.0);
}
"""
	_impact_shader = sh
	return _impact_shader

func _build() -> void:
	_body_mat = _make_pattern_material(0.0)
	_head_mat = _make_pattern_material(1.0)
	_trim_mat = StandardMaterial3D.new()
	_trim_mat.albedo_color = Color(0.19, 0.21, 0.25)
	_trim_mat.roughness = 0.65
	_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = Color(0.4, 0.6, 0.9)
	_accent_mat.roughness = 0.45
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = EYE_BLACK
	_eye_mat.roughness = 0.18
	_eye_mat.emission_enabled = true
	_eye_mat.emission = EYE_BLACK
	_flame_mat = StandardMaterial3D.new()
	_flame_mat.albedo_color = Color(1.0, 0.78, 0.22)
	_flame_mat.roughness = 0.4
	_flame_mat.emission_enabled = true
	_flame_mat.emission = Color(1.0, 0.55, 0.12)
	_flame_mat.emission_energy_multiplier = 2.4
	_icing_mat = StandardMaterial3D.new()
	_icing_mat.albedo_color = Color(0.96, 0.92, 0.85)
	_icing_mat.roughness = 0.55
	_icing_mat.metallic = 0.02
	_icing_mat.emission_enabled = true
	_icing_mat.emission = Color(0.96, 0.92, 0.85)
	_icing_mat.emission_energy_multiplier = 0.08

	# --- body sphere (1 m diameter), rolling independently of player yaw -----
	_body_mesh = MeshInstance3D.new()
	_body_mesh.name = "BodySphere"
	var body_mesh := SphereMesh.new()
	body_mesh.radius = BODY_RADIUS
	body_mesh.height = BODY_RADIUS * 2.0
	body_mesh.radial_segments = 32
	body_mesh.rings = 16
	_body_mesh.mesh = body_mesh
	_body_mesh.material_override = _body_mat
	_body_mesh.position = Vector3(0, BODY_RADIUS, 0)
	add_child(_body_mesh)

	# --- head pivot at body centre ------------------------------------------
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0, BODY_RADIUS, 0)
	add_child(_head_pivot)
	_build_heads()

	# Skirt/collar conceals the tangent seam as the head slides.
	_head_skirt = MeshInstance3D.new()
	_head_skirt.name = "HeadSkirt"
	var skirt_mesh := CylinderMesh.new()
	skirt_mesh.top_radius = 0.285
	skirt_mesh.bottom_radius = 0.22
	skirt_mesh.height = 0.16
	skirt_mesh.radial_segments = 20
	_head_skirt.mesh = skirt_mesh
	_head_skirt.material_override = _trim_mat
	_head_skirt.position = Vector3(0, BODY_RADIUS - 0.06, 0)
	_head_pivot.add_child(_head_skirt)

	# --- eye (0.1 m below head top) -----------------------------------------
	_eye_mount = Node3D.new()
	_eye_mount.name = "EyeMount"
	# Sit clearly proud of every head silhouette so no helmet, rim or
	# frosting ring can hide the eye.
	_eye_mount.position = Vector3(0, 0.7, -0.285)
	_head_pivot.add_child(_eye_mount)
	var bezel := MeshInstance3D.new()
	bezel.name = "EyeBezel"
	var bezel_mesh := CylinderMesh.new()
	bezel_mesh.top_radius = 0.075
	bezel_mesh.bottom_radius = 0.075
	bezel_mesh.height = 0.035
	bezel_mesh.radial_segments = 16
	bezel.mesh = bezel_mesh
	bezel.material_override = _trim_mat
	bezel.rotation.x = PI / 2.0
	bezel.position = Vector3(0, 0, 0.005)
	_eye_mount.add_child(bezel)
	var lens := MeshInstance3D.new()
	lens.name = "EyeLens"
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.055
	lens_mesh.height = 0.11
	lens_mesh.radial_segments = 16
	lens_mesh.rings = 8
	lens.mesh = lens_mesh
	lens.material_override = _eye_mat
	lens.position = Vector3(0, 0, -0.035)
	_eye_mount.add_child(lens)

	# --- gun (0.2 m below head top), fixed vertically under the eye ---------
	_gun_root = Node3D.new()
	_gun_root.name = "Gun"
	_gun_root.position = Vector3(0, 0.6, -0.32)
	_gun_base_pos = _gun_root.position
	_head_pivot.add_child(_gun_root)
	var housing := MeshInstance3D.new()
	housing.name = "GunHousing"
	var hbox := BoxMesh.new()
	hbox.size = Vector3(0.115, 0.125, 0.18)
	housing.mesh = hbox
	housing.material_override = _trim_mat
	housing.position = Vector3(0, 0, -0.04)
	_gun_root.add_child(housing)
	var band := MeshInstance3D.new()
	band.name = "GunBand"
	var bbox := BoxMesh.new()
	bbox.size = Vector3(0.122, 0.05, 0.06)
	band.mesh = bbox
	band.material_override = _accent_mat
	band.position = Vector3(0, 0, -0.08)
	_gun_root.add_child(band)
	var barrel := MeshInstance3D.new()
	barrel.name = "Barrel"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.043
	cyl.bottom_radius = 0.048
	cyl.height = 0.15
	cyl.radial_segments = 14
	barrel.mesh = cyl
	barrel.material_override = _trim_mat
	barrel.rotation.x = PI / 2.0
	barrel.position = Vector3(0, 0, -0.13)
	_gun_root.add_child(barrel)
	muzzle = Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 0, -0.20)
	_gun_root.add_child(muzzle)

	# --- cosmetic sockets ----------------------------------------------------
	socket_back = _socket("SocketBack", Vector3(0, 0.5, 0.48))
	socket_head = _socket("SocketHead", Vector3(0, HEAD_TOP_Y, 0))
	socket_hand = _socket("SocketHand", Vector3(0, GUN_HEIGHT, -0.38))
	socket_aura = _socket("SocketAura", Vector3(0, 0.5, 0))
	_build_impact_fx()
	_build_paint_coat()

## Build every head silhouette once and toggle visibility on selection.
## The default Dome keeps the original HeadDome node/geometry exact.
func _build_heads() -> void:
	_head_roots.clear()
	_head_dome = MeshInstance3D.new()
	_head_dome.name = "HeadDome"
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = HEAD_RADIUS
	dome_mesh.height = HEAD_RADIUS
	dome_mesh.is_hemisphere = true
	dome_mesh.radial_segments = 24
	dome_mesh.rings = 10
	_head_dome.mesh = dome_mesh
	_head_dome.material_override = _head_mat
	_head_dome.position = Vector3(0, BODY_RADIUS, 0)
	_head_pivot.add_child(_head_dome)
	_head_roots["dome"] = _head_dome
	for style in BotCustomization.HEAD_IDS:
		var id := String(style)
		if id == "dome":
			continue
		var root := Node3D.new()
		root.name = _style_node_name("Head", id)
		_head_pivot.add_child(root)
		_build_head_geometry(root, id, _head_mat, 1.0)
		_head_roots[id] = root

static func _style_node_name(prefix: String, id: String) -> String:
	var out := prefix
	for part in id.split("_"):
		if part.is_empty():
			continue
		out += part.substr(0, 1).to_upper() + part.substr(1)
	return out

func _build_head_geometry(root: Node3D, style: String, mat: Material,
		grow: float) -> void:
	var p := "Paint" if grow > 1.001 else ""
	var is_paint := mat == _paint_mat
	var trim_mat: Material = _paint_mat if is_paint else _trim_mat
	var accent_mat: Material = _paint_mat if is_paint else _accent_mat
	var icing_mat: Material = _paint_mat if is_paint else _icing_mat
	var flame_mat: Material = _paint_mat if is_paint else _flame_mat
	match style:
		"cube":
			# GNK power-droid silhouette: rounded utilitarian box with top
			# hatch and side sensor pucks.
			_add_head_mesh(root, p + "Cube", _superellipsoid_mesh(
				Vector3(0.62, 0.44, 0.52) * grow, 0.38), mat,
				Vector3(0, 0.72, 0))
			_add_head_mesh(root, p + "CubeTop", _superellipsoid_mesh(
				Vector3(0.38, 0.07, 0.32) * grow, 0.35), trim_mat,
				Vector3(0, 0.94, 0.02))
			for side in [-1.0, 1.0]:
				_add_head_mesh(root, p + "CubeEar%d" % int(side + 1.0),
					_cylinder_mesh(0.105 * grow, 0.105 * grow, 0.055 * grow),
					trim_mat, Vector3(0.31 * side, 0.72, 0.0),
					Vector3(0, 0, PI * 0.5))
				_add_head_mesh(root, p + "CubeEarHub%d" % int(side + 1.0),
					_cylinder_mesh(0.058 * grow, 0.058 * grow, 0.065 * grow),
					accent_mat, Vector3(0.315 * side, 0.72, 0.0),
					Vector3(0, 0, PI * 0.5))
		"mohawk":
			# B1 battle-droid / commando inspired swept crest on a low skull.
			_add_head_mesh(root, p + "MohawkBase", _superellipsoid_mesh(
				Vector3(0.56, 0.24, 0.50) * grow, 0.55), mat,
				Vector3(0, 0.62, 0.0))
			_add_head_mesh(root, p + "MohawkFin", _superellipsoid_mesh(
				Vector3(0.11, 0.38, 0.52) * grow, 0.48), mat,
				Vector3(0, 0.84, 0.02))
			_add_head_mesh(root, p + "MohawkFinStripe", _box_mesh(
				Vector3(0.118, 0.028, 0.34) * grow), trim_mat,
				Vector3(0, 0.86, 0.02))
		"plate":
			# Astromech flat-topped dome inspiration: stacked cushion and
			# broad plate with a dark trim ring between them.
			_add_head_mesh(root, p + "PlateBase", _superellipsoid_mesh(
				Vector3(0.60, 0.24, 0.58) * grow, 0.42), mat,
				Vector3(0, 0.61, 0))
			var plate_ring := TorusMesh.new()
			plate_ring.inner_radius = 0.235 * grow
			plate_ring.outer_radius = 0.300 * grow
			plate_ring.rings = 32
			plate_ring.ring_segments = 10
			_add_head_mesh(root, p + "PlateRing", plate_ring, trim_mat,
				Vector3(0, 0.72, 0))
			_add_head_mesh(root, p + "PlateTop", _superellipsoid_mesh(
				Vector3(0.66, 0.10, 0.50) * grow, 0.30), mat,
				Vector3(0, 0.765, 0.02))
			_add_head_mesh(root, p + "PlateHatch", _superellipsoid_mesh(
				Vector3(0.30, 0.05, 0.22) * grow, 0.35), trim_mat,
				Vector3(0, 0.82, 0.02))
		"wedge":
			# MSE mouse-droid inspiration: sloped angular shell with a
			# recessed top panel.
			_add_head_mesh(root, p + "Wedge", _tapered_box_mesh(
				Vector2(0.60, 0.54) * grow, Vector2(0.48, 0.36) * grow,
				0.42 * grow, Vector2(0.0, 0.08 * grow)), mat,
				Vector3(0, 0.72, 0))
			_add_head_mesh(root, p + "WedgeTop", _tapered_box_mesh(
				Vector2(0.30, 0.20) * grow, Vector2(0.24, 0.14) * grow,
				0.035 * grow), trim_mat, Vector3(0, 0.945, 0.12))
			for side in [-1.0, 1.0]:
				_add_head_mesh(root, p + "WedgeVent%d" % int(side + 1.0),
					_box_mesh(Vector3(0.035, 0.10, 0.18) * grow), trim_mat,
					Vector3(0.285 * side, 0.63, 0.01))
		"canopy":
			# R2/BB astromech canopy: low glossy dome with a dark rim ring.
			_add_head_mesh(root, p + "CanopyDome", _superellipsoid_mesh(
				Vector3(0.70, 0.40, 0.52) * grow, 0.68), mat,
				Vector3(0, 0.72, 0.02))
			var canopy_rim := TorusMesh.new()
			canopy_rim.inner_radius = 0.235 * grow
			canopy_rim.outer_radius = 0.300 * grow
			canopy_rim.rings = 32
			canopy_rim.ring_segments = 10
			_add_head_mesh(root, p + "CanopyRim", canopy_rim, trim_mat,
				Vector3(0, 0.635, 0.02))
			_add_head_mesh(root, p + "CanopyCrest", _superellipsoid_mesh(
				Vector3(0.34, 0.05, 0.26) * grow, 0.40), trim_mat,
				Vector3(0, 0.92, 0.02))
		"antenna":
			# Viper probe-droid inspiration: compact sensor head with
			# tapered mast, beacon and collar ring.
			_add_head_mesh(root, p + "AntennaBase", _superellipsoid_mesh(
				Vector3(0.54, 0.36, 0.52) * grow, 0.56), mat,
				Vector3(0, 0.63, 0.0))
			_add_head_mesh(root, p + "AntennaCollar", _cylinder_mesh(
				0.19 * grow, 0.21 * grow, 0.05 * grow), trim_mat,
				Vector3(0, 0.815, 0.02))
			_add_head_mesh(root, p + "AntennaStalk", _cylinder_mesh(
				0.018 * grow, 0.030 * grow, 0.22 * grow), trim_mat,
				Vector3(0.11, 0.94, 0.05))
			_add_head_mesh(root, p + "AntennaTip", _superellipsoid_mesh(
				Vector3(0.12, 0.13, 0.12) * grow, 0.85), accent_mat,
				Vector3(0.11, 1.08, 0.05))
			for side in [-1.0, 1.0]:
				_add_head_mesh(root, p + "AntennaSensor%d" % int(side + 1.0),
					_sphere_mesh(0.045 * grow), accent_mat,
					Vector3(0.18 * side, 0.66, -0.20))
		"crown":
			# Ornate royal-droid circlet: rounded cap, flared band, hollow
			# crown opening, tapered crenellations and jewel studs all around.
			_add_head_mesh(root, p + "CrownBase", _superellipsoid_mesh(
				Vector3(0.56, 0.28, 0.54) * grow, 0.52), mat,
				Vector3(0, 0.62, 0))
			_add_head_mesh(root, p + "CrownBand", _cylinder_mesh(
				0.295 * grow, 0.275 * grow, 0.13 * grow), mat,
				Vector3(0, 0.76, 0))
			_add_head_mesh(root, p + "CrownOpening", _cylinder_mesh(
				0.235 * grow, 0.235 * grow, 0.035 * grow), trim_mat,
				Vector3(0, 0.825, 0))
			for i in 8:
				var a := TAU * float(i) / 8.0
				var tooth := _tapered_box_mesh(
					Vector2(0.12, 0.065) * grow,
					Vector2(0.065, 0.045) * grow, 0.16 * grow)
				_add_head_mesh(root, p + "CrownTooth%d" % i, tooth, mat,
					Vector3(cos(a) * 0.265, 0.885, sin(a) * 0.265),
					Vector3(0, PI * 0.5 - a, 0))
				_add_head_mesh(root, p + "CrownJewel%d" % i,
					_sphere_mesh(0.026 * grow), accent_mat,
					Vector3(cos(a) * 0.305, 0.765, sin(a) * 0.305))
		"birthday_cake":
			# Convention-inspired frosted cake with icing drip scallops,
			# sprinkles and five candles with wicks and glowing flames.
			_add_head_mesh(root, p + "CakeBottom", _cylinder_mesh(
				0.31 * grow, 0.30 * grow, 0.20 * grow), mat,
				Vector3(0, 0.60, 0))
			var bottom_icing := TorusMesh.new()
			bottom_icing.inner_radius = 0.270 * grow
			bottom_icing.outer_radius = 0.320 * grow
			bottom_icing.rings = 36
			bottom_icing.ring_segments = 8
			_add_head_mesh(root, p + "CakeBottomIcing", bottom_icing,
				icing_mat, Vector3(0, 0.695, 0))
			for i in 10:
				var a := TAU * float(i) / 10.0
				_add_head_mesh(root, p + "CakeDrip%d" % i,
					_sphere_mesh(0.028 * grow), icing_mat,
					Vector3(cos(a) * 0.305, 0.665 - 0.018 * float(i % 2),
						sin(a) * 0.305), Vector3.ZERO,
					Vector3(1.0, 1.8, 1.0))
			_add_head_mesh(root, p + "CakeTop", _cylinder_mesh(
				0.225 * grow, 0.215 * grow, 0.16 * grow), mat,
				Vector3(0, 0.74, 0))
			var top_icing := TorusMesh.new()
			top_icing.inner_radius = 0.195 * grow
			top_icing.outer_radius = 0.250 * grow
			top_icing.rings = 32
			top_icing.ring_segments = 8
			_add_head_mesh(root, p + "CakeTopIcing", top_icing,
				icing_mat, Vector3(0, 0.82, 0))
			_add_head_mesh(root, p + "CakeTopCap", _cylinder_mesh(
				0.205 * grow, 0.212 * grow, 0.025 * grow), icing_mat,
				Vector3(0, 0.83, 0))
			for i in 5:
				var a := TAU * float(i) / 5.0 + 0.30
				var cx := cos(a) * 0.125
				var cz := sin(a) * 0.125
				_add_head_mesh(root, p + "CakeCandle%d" % i, _cylinder_mesh(
					0.022 * grow, 0.026 * grow, 0.12 * grow), accent_mat,
					Vector3(cx, 0.905, cz))
				_add_head_mesh(root, p + "CakeWick%d" % i, _cylinder_mesh(
					0.006 * grow, 0.006 * grow, 0.025 * grow), trim_mat,
					Vector3(cx, 0.978, cz))
				var flame := _sphere_mesh(0.034 * grow)
				_add_head_mesh(root, p + "CakeFlame%d" % i, flame,
					flame_mat, Vector3(cx, 1.025, cz), Vector3.ZERO,
					Vector3(1.0, 1.35, 1.0))

func _box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m

func _sphere_mesh(radius: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m

func _cylinder_mesh(top_r: float, bottom_r: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = 28
	m.rings = 1
	return m

## Smooth superellipsoid: an exponent near 1 is a sphere, near 0.3 is a
## rounded box. Used for shaped droid heads instead of sharp primitives.
func _superellipsoid_mesh(size: Vector3, exponent := 0.42,
		rings := 14, segments := 28) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: Array = []
	var uvs: Array = []
	for i in rings + 1:
		var v := -PI * 0.5 + PI * float(i) / float(rings)
		var cv := cos(v)
		var sv := sin(v)
		for j in segments + 1:
			var u := -PI + TAU * float(j) / float(segments)
			var cu := cos(u)
			var su := sin(u)
			var cvp := signf(cv) * pow(absf(cv), exponent) \
				if absf(cv) > 0.00001 else 0.0
			var svp := signf(sv) * pow(absf(sv), exponent) \
				if absf(sv) > 0.00001 else 0.0
			var cup := signf(cu) * pow(absf(cu), exponent) \
				if absf(cu) > 0.00001 else 0.0
			var sup := signf(su) * pow(absf(su), exponent) \
				if absf(su) > 0.00001 else 0.0
			var pos := Vector3(cvp * cup * size.x * 0.5,
				svp * size.y * 0.5, cvp * sup * size.z * 0.5)
			verts.append(pos)
			uvs.append(Vector2(float(j) / float(segments),
				float(i) / float(rings)))
	for vi in verts.size():
		st.set_uv(uvs[vi])
		st.add_vertex(verts[vi])
	var stride := segments + 1
	for i in rings:
		for j in segments:
			var a := i * stride + j
			var b := a + 1
			var c := a + stride
			var d := c + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(b)
			st.add_index(d)
			st.add_index(c)
	st.generate_normals()
	return st.commit()

## Rectangular frustum mesh: bottom/top sizes are (x, z); height along Y.
func _tapered_box_mesh(bottom_size: Vector2, top_size: Vector2,
		height: float, top_offset := Vector2.ZERO) -> ArrayMesh:
	var hx0 := bottom_size.x * 0.5
	var hz0 := bottom_size.y * 0.5
	var hx1 := top_size.x * 0.5
	var hz1 := top_size.y * 0.5
	var hy := height * 0.5
	var b0 := Vector3(-hx0, -hy, -hz0)
	var b1 := Vector3(hx0, -hy, -hz0)
	var b2 := Vector3(hx0, -hy, hz0)
	var b3 := Vector3(-hx0, -hy, hz0)
	var t0 := Vector3(-hx1 + top_offset.x, hy, -hz1 + top_offset.y)
	var t1 := Vector3(hx1 + top_offset.x, hy, -hz1 + top_offset.y)
	var t2 := Vector3(hx1 + top_offset.x, hy, hz1 + top_offset.y)
	var t3 := Vector3(-hx1 + top_offset.x, hy, hz1 + top_offset.y)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Faces are added clockwise when viewed from outside (Godot front face).
	_add_quad(st, t0, t1, t2, t3)  # top
	_add_quad(st, b3, b2, b1, b0)  # bottom
	_add_quad(st, b0, b1, t1, t0)  # front (-Z)
	_add_quad(st, b1, b2, t2, t1)  # right (+X)
	_add_quad(st, b2, b3, t3, t2)  # back (+Z)
	_add_quad(st, b3, b0, t0, t3)  # left (-X)
	st.generate_normals()
	return st.commit()

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3) -> void:
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)

func _add_head_mesh(parent: Node3D, node_name: String, mesh: Mesh,
		mat: Material, pos: Vector3, rot := Vector3.ZERO,
		scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _apply_head_visibility() -> void:
	for style in _head_roots.keys():
		var node: Node3D = _head_roots[style]
		node.visible = String(style) == _head_style
	if _paint_head_root != null:
		_paint_head_root.visible = _paint_active
		for style in _paint_head_roots.keys():
			var root: Node3D = _paint_head_roots[style]
			root.visible = String(style) == _head_style

func _apply_skin() -> void:
	var mode := float(BotCustomization.body_index(_body_style))
	if _body_mat != null:
		_body_mat.set_shader_parameter("skin_mode", mode)
	if _head_mat != null:
		_head_mat.set_shader_parameter("skin_mode", mode)

func set_customization(head_style: String, body_style: String,
		seed_value: int = 0) -> void:
	_head_selection = BotCustomization.normalize_head(head_style)
	_body_selection = BotCustomization.normalize_body(body_style)
	_head_style = BotCustomization.resolve_head(_head_selection, seed_value)
	_body_style = BotCustomization.resolve_body(_body_selection, seed_value)
	if not _head_roots.is_empty():
		_apply_head_visibility()
	if _body_mat != null:
		_apply_skin()

## Concrete resolved style used for rendering (random selections resolve here).
func get_head_style() -> String:
	return _head_style

func get_body_style() -> String:
	return _body_style

func get_head_selection() -> String:
	return _head_selection

func get_body_selection() -> String:
	return _body_selection

func _build_impact_fx() -> void:
	# Expanding fresnel glow shell around the droid.
	_impact_glow = MeshInstance3D.new()
	_impact_glow.name = "HitGlow"
	var glow_mesh := SphereMesh.new()
	glow_mesh.radius = 0.62
	glow_mesh.height = 1.24
	glow_mesh.radial_segments = 24
	glow_mesh.rings = 12
	_impact_glow.mesh = glow_mesh
	_impact_glow.position = Vector3(0, 0.65, 0)
	_impact_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_impact_glow_mat = ShaderMaterial.new()
	_impact_glow_mat.shader = _impact_glow_shader()
	_impact_glow_mat.set_shader_parameter("glow_color", Color.WHITE)
	_impact_glow_mat.set_shader_parameter("strength", 0.0)
	_impact_glow.material_override = _impact_glow_mat
	_impact_glow.visible = false
	add_child(_impact_glow)
	# Expanding additive waist ring.
	_impact_ring = MeshInstance3D.new()
	_impact_ring.name = "HitRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.60
	torus.outer_radius = 0.73
	torus.rings = 28
	torus.ring_segments = 8
	_impact_ring.mesh = torus
	_impact_ring.position = Vector3(0, 0.65, 0)
	_impact_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_impact_ring_mat = StandardMaterial3D.new()
	_impact_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_impact_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_impact_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_impact_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_impact_ring_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.0)
	_impact_ring_mat.emission_enabled = true
	_impact_ring.material_override = _impact_ring_mat
	_impact_ring.visible = false
	add_child(_impact_ring)
	# Short-lived coloured impact light.
	_impact_light = OmniLight3D.new()
	_impact_light.name = "HitLight"
	_impact_light.position = Vector3(0, 0.95, 0)
	_impact_light.omni_range = 5.5
	_impact_light.light_energy = 0.0
	_impact_light.shadow_enabled = false
	_impact_light.visible = false
	add_child(_impact_light)

func _build_paint_coat() -> void:
	_paint_mat = StandardMaterial3D.new()
	_paint_mat.albedo_color = Color(0.4, 0.6, 0.9)
	_paint_mat.roughness = 0.22
	_paint_mat.metallic = 0.05
	_paint_mat.emission_enabled = true
	_paint_mat.emission = Color(0.4, 0.6, 0.9)
	_paint_mat.emission_energy_multiplier = 0.22
	# Body: glossy full-coverage shell plus raised irregular splat blobs.
	_paint_body_root = Node3D.new()
	_paint_body_root.name = "KamikazePaint"
	_body_mesh.add_child(_paint_body_root)
	var shell := MeshInstance3D.new()
	shell.name = "BodyPaintShell"
	var shell_mesh := SphereMesh.new()
	shell_mesh.radius = BODY_RADIUS + 0.014
	shell_mesh.height = (BODY_RADIUS + 0.014) * 2.0
	shell_mesh.radial_segments = 24
	shell_mesh.rings = 12
	shell.mesh = shell_mesh
	shell.material_override = _paint_mat
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_paint_body_root.add_child(shell)
	var rng := RandomNumberGenerator.new()
	rng.seed = 200103
	for i in 22:
		var y := lerpf(-1.0, 1.0, (float(i) + 0.5) / 22.0 * 2.0 - 1.0)
		y = clampf(y, -0.96, 0.96)
		var a := float(i) * 2.399963 + rng.randf_range(-0.2, 0.2)
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var dir := Vector3(cos(a) * r, y, sin(a) * r).normalized()
		_add_paint_blob(_paint_body_root, dir * (BODY_RADIUS - 0.012), dir,
			rng.randf_range(0.11, 0.19), "BodyBlob%d" % i)
	# Head paint overlays: one matching shell per selectable head style.
	_paint_head_root = Node3D.new()
	_paint_head_root.name = "KamikazeHeadPaint"
	_head_pivot.add_child(_paint_head_root)
	_paint_head_roots.clear()
	for style in BotCustomization.HEAD_IDS:
		var id := String(style)
		var root := Node3D.new()
		root.name = _style_node_name("PaintHead", id)
		_paint_head_root.add_child(root)
		if id == "dome":
			var head_shell := MeshInstance3D.new()
			head_shell.name = "HeadPaintShell"
			var hmesh := SphereMesh.new()
			hmesh.radius = HEAD_RADIUS + 0.004
			hmesh.height = (HEAD_RADIUS + 0.004) * 2.0
			hmesh.radial_segments = 20
			hmesh.rings = 10
			head_shell.mesh = hmesh
			head_shell.material_override = _paint_mat
			head_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			head_shell.position = Vector3(0, BODY_RADIUS, 0)
			root.add_child(head_shell)
			for i in 8:
				var a := TAU * float(i) / 8.0 + 0.25
				var y := 0.35 + 0.45 * (0.5 + 0.5 * sin(float(i) * 1.7))
				var r := sqrt(maxf(0.0, 1.0 - y * y))
				var dir := Vector3(cos(a) * r, y, sin(a) * r).normalized()
				_add_paint_blob(root,
					Vector3(0, BODY_RADIUS, 0) + dir * (HEAD_RADIUS - 0.01),
					dir, 0.09 + 0.025 * float(i % 3), "HeadBlob%d" % i)
		else:
			_build_head_geometry(root, id, _paint_mat, 1.045)
		root.visible = false
		_paint_head_roots[id] = root
	_paint_body_root.visible = false
	_paint_head_root.visible = false

func _add_paint_blob(parent: Node3D, pos: Vector3, dir: Vector3,
		radius: float, blob_name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = blob_name
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	mi.mesh = sphere
	mi.material_override = _paint_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.basis = Basis(Quaternion(Vector3.UP, dir)) \
		* Basis.from_scale(Vector3(1.08, 0.36, 1.08))
	mi.position = pos
	parent.add_child(mi)

func set_kamikaze(active: bool) -> void:
	_paint_active = active
	if _paint_body_root != null:
		_paint_body_root.visible = active
	if _paint_head_root != null:
		_paint_head_root.visible = active
		for style in _paint_head_roots.keys():
			var root: Node3D = _paint_head_roots[style]
			root.visible = active and String(style) == _head_style
	if active:
		_update_paint_color()

## Magnet-ball visual: tilt the displayed droid so its ball body sits on the
## contact plane while the player root/collider/camera remain world-upright.
## The model rotates about its body centre, preserving the sphere's position.
func set_magnetic_contact(active: bool, normal: Vector3, root_basis: Basis) -> void:
	var local_normal := Vector3.UP
	if active:
		local_normal = (root_basis.orthonormalized().inverse() * normal).normalized()
	if active == _magnetic_contact_active \
			and local_normal.is_equal_approx(_magnetic_contact_normal):
		return
	_magnetic_contact_active = active
	_magnetic_contact_normal = local_normal
	if not active:
		transform = Transform3D.IDENTITY
		return
	var b := Basis(Quaternion(Vector3.UP, local_normal))
	var center := Vector3(0, BODY_RADIUS, 0)
	transform = Transform3D(b, center - b * center)

func _update_paint_color() -> void:
	if _paint_mat == null:
		return
	var shown := _color_from.lerp(_color_to, clampf(_color_mix, 0.0, 1.0))
	_paint_mat.albedo_color = shown
	_paint_mat.emission = shown
	_paint_mat.emission_energy_multiplier = 0.22

func _socket(socket_name: String, at: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = socket_name
	m.position = at
	add_child(m)
	return m

## World-space helper shared with the server: where the muzzle sits for a
## player at `pos` with `yaw` and `pitch` (radians, + = up).
static func muzzle_world(pos: Vector3, yaw: float, pitch: float) -> Vector3:
	var p := clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	var local := Basis(Vector3.RIGHT, p) * MUZZLE_LOCAL \
		+ Vector3(0, BODY_RADIUS, 0)
	return pos + Basis(Vector3.UP, yaw) * local

static func aim_direction(yaw: float, pitch: float) -> Vector3:
	var p := clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, p) * Vector3(0, 0, -1)

func _anchor_world() -> Vector3:
	var parent := get_parent()
	if parent is Node3D:
		return (parent as Node3D).global_transform * Vector3(0, BODY_RADIUS, 0)
	return global_transform * Vector3(0, BODY_RADIUS, 0)

func _process(delta: float) -> void:
	# Rolling without slipping: displacement / radius around the axis
	# perpendicular to travel. Runs at render rate so interpolated remote
	# proxies roll smoothly instead of at network tick cadence.
	_recoil = move_toward(_recoil, 0.0, delta * 5.5)
	_hit_pulse = move_toward(_hit_pulse, 0.0, delta * 6.0)
	_advance_hit_impact(delta)
	var land_step := minf(delta, 0.033)
	_land_squash_vel += (-LAND_SQUASH_STIFFNESS * _land_squash \
		- LAND_SQUASH_DAMPING * _land_squash_vel) * land_step
	_land_squash += _land_squash_vel * land_step
	if absf(_land_squash) < 0.0005 and absf(_land_squash_vel) < 0.005:
		_land_squash = 0.0
		_land_squash_vel = 0.0
	var squash := clampf(_land_squash, -0.18, 0.08)
	var hit_scale := 1.0
	if _impact_active:
		hit_scale = 1.0 + sin(clampf(_impact_progress, 0.0, 1.0) * PI) * 0.10
	scale = Vector3(1.0 - squash * 0.55, 1.0 + squash, 1.0 - squash * 0.55) \
		* hit_scale
	var anchor := _anchor_world()
	if _anchor_valid and _body_roll_enabled:
		var parent_up := global_transform.basis.y.normalized()
		var d := anchor - _last_anchor
		d -= parent_up * d.dot(parent_up)
		var dist := d.length()
		# Roll with surface-relative travel even while airborne: a jump keeps
		# the ball's spin/momentum instead of freezing it in mid-air.
		if dist > 0.0001 and dist < 2.0:
			var axis := parent_up.cross(d / dist)
			if axis.length_squared() > 0.0001:
				axis = axis.normalized()
				_roll_basis = Basis(axis, dist / BODY_RADIUS) * _roll_basis
	_last_anchor = anchor
	_anchor_valid = true
	# Keep the body local transform compensated for the model's world basis
	# (including magnetic surface tilt and player-root yaw) so the sphere's
	# world-space roll never inherits camera/head turning.
	if _body_mesh != null:
		var model_basis := global_transform.basis.orthonormalized()
		_body_mesh.transform = Transform3D(model_basis.inverse() * _roll_basis,
			Vector3(0, BODY_RADIUS, 0))
	if _aim_smoothing:
		var k := 1.0 - exp(-AIM_SMOOTH_RATE * delta)
		_aim_pitch = lerpf(_aim_pitch, _aim_pitch_target, k)
		_aim_yaw_local = lerp_angle(_aim_yaw_local, _aim_yaw_target, k)
	if _head_pivot != null:
		_apply_head_basis()
		var pulse := _hit_pulse * _hit_pulse
		_head_pivot.scale = Vector3(1.0 + pulse * 0.07, 1.0 - pulse * 0.10,
			1.0 + pulse * 0.07)
	if _gun_root != null:
		_gun_root.position = _gun_base_pos + Vector3(0, 0, _recoil * 0.055)

func play_recoil(amount := 1.0) -> void:
	_recoil = minf(1.6, _recoil + amount)

func play_hit_pulse() -> void:
	_hit_pulse = 1.0

## Squash-and-rebound on landing, scaled by fall speed.
func play_land(fall_speed: float) -> void:
	_land_squash_vel -= clampf(fall_speed * 0.25, 0.45, 2.1)

func set_motion(velocity: Vector3, on_floor: bool) -> void:
	_move_speed = Vector2(velocity.x, velocity.z).length()
	_on_floor = on_floor

## Aim pitch (radians, + = up). Head rotates around the body centre; the
## eye/gun are rigidly attached to it.
func _apply_head_basis() -> void:
	if _head_pivot == null:
		return
	var p := clampf(_aim_pitch, -PITCH_LIMIT, PITCH_LIMIT)
	_head_pivot.basis = Basis(Vector3.UP, _aim_yaw_local) \
		* Basis(Vector3.RIGHT, p)

func set_aim_pitch(pitch: float) -> void:
	_aim_pitch = clampf(pitch, -PITCH_LIMIT, PITCH_LIMIT)
	_aim_yaw_local = 0.0
	_aim_pitch_target = _aim_pitch
	_aim_yaw_target = 0.0
	_aim_smoothing = false
	_apply_head_basis()

## Point the head (eye + gun) at a world-space target from the body centre.
## Uses a local yaw offset relative to the player root (movement/camera yaw).
## With `smooth` the head eases toward the target (third person) so near/far
## ray hits don't snap the head; without it, aim updates immediately.
func set_aim_target_world(world_target: Vector3, smooth := false) -> void:
	var centre := _anchor_world()
	var d := world_target - centre
	if d.length_squared() < 0.0001:
		return
	# Aim in the model's own frame. This includes magnetic surface tilt so
	# the head and gun still converge on the world-space crosshair point.
	d = global_transform.basis.orthonormalized().inverse() * d
	_aim_yaw_target = wrapf(atan2(-d.x, -d.z), -PI, PI)
	var flat := sqrt(d.x * d.x + d.z * d.z)
	_aim_pitch_target = clampf(atan2(d.y, flat), -PITCH_LIMIT, PITCH_LIMIT)
	if smooth:
		_aim_smoothing = true
	else:
		_aim_pitch = _aim_pitch_target
		_aim_yaw_local = _aim_yaw_target
		_aim_smoothing = false
		_apply_head_basis()

func set_color(color: Color) -> void:
	# Immediate colour set (initial spawn, resets, tests). Hit recolours go
	# through play_hit_impact() for the animated version.
	_color_from = color
	_color_to = color
	_color_mix = 1.0
	_impact_active = false
	_impact_progress = 1.0
	_apply_accent(0.0)
	_hide_impact_fx()

## Animated recolour on a valid hit (ADR-0018): crossfades old -> new over
## 0.5 s with a bright flash/glow, expanding ring/light and paint droplets.
func play_hit_impact(old_color: Color, new_color: Color,
		duration := HIT_IMPACT_SECONDS) -> void:
	_color_from = old_color
	_color_to = new_color
	_color_mix = 0.0
	_color_anim_duration = maxf(0.05, duration)
	_impact_active = true
	_impact_progress = 0.0
	_hit_pulse = 1.0
	_apply_accent(1.0)
	if _impact_glow != null:
		_impact_glow.visible = true
		_impact_glow.scale = Vector3.ONE
		if _impact_glow_mat != null:
			_impact_glow_mat.set_shader_parameter("glow_color", new_color)
			_impact_glow_mat.set_shader_parameter("strength", 1.35)
	if _impact_ring != null:
		_impact_ring.visible = true
		_impact_ring.scale = Vector3.ONE
		_impact_ring.rotation = Vector3.ZERO
		if _impact_ring_mat != null:
			_impact_ring_mat.albedo_color = Color(new_color.r, new_color.g,
				new_color.b, 0.9)
			_impact_ring_mat.emission = new_color
			_impact_ring_mat.emission_energy_multiplier = 2.2
	if _impact_light != null:
		_impact_light.visible = true
		_impact_light.light_color = new_color
		_impact_light.light_energy = 2.8
	if is_inside_tree():
		var parent := get_tree().current_scene
		if parent == null:
			parent = get_parent()
		if parent != null:
			Splat.spawn_hit_burst(parent,
				global_position + Vector3(0, 0.65, 0), new_color)
			Splat.spawn_burst(parent,
				global_position + Vector3(0, 0.7, 0), Vector3.UP, new_color)

func _advance_hit_impact(delta: float) -> void:
	if not _impact_active:
		return
	_impact_progress = minf(1.0, _impact_progress
		+ delta / maxf(0.001, _color_anim_duration))
	var p := _impact_progress
	var flash := pow(1.0 - p, 1.6)
	# Colour sweeps in over the first ~80% so it visibly changes across the
	# whole 0.5 s lock window while the glow/flash lingers.
	var c := clampf(p / 0.8, 0.0, 1.0)
	_color_mix = c * c * (3.0 - 2.0 * c)
	_apply_accent(flash)
	if _impact_glow != null:
		_impact_glow.scale = Vector3.ONE * (1.0 + p * 0.55)
		if _impact_glow_mat != null:
			_impact_glow_mat.set_shader_parameter("strength", flash * 1.35)
	if _impact_ring != null:
		var rs := 1.0 + p * 1.9
		_impact_ring.scale = Vector3(rs, 1.0 + p * 0.25, rs)
		_impact_ring.rotation.y = p * 2.2
		if _impact_ring_mat != null:
			_impact_ring_mat.albedo_color = Color(_color_to.r, _color_to.g,
				_color_to.b, flash * 0.9)
			_impact_ring_mat.emission_energy_multiplier = 0.5 + flash * 2.2
	if _impact_light != null:
		_impact_light.light_energy = flash * 2.8
	if p >= 1.0:
		_impact_active = false
		_color_mix = 1.0
		_apply_accent(0.0)
		_hide_impact_fx()

func _hide_impact_fx() -> void:
	if _impact_glow != null:
		_impact_glow.visible = false
	if _impact_ring != null:
		_impact_ring.visible = false
	if _impact_light != null:
		_impact_light.visible = false
		_impact_light.light_energy = 0.0

func _apply_accent(flash: float) -> void:
	# Shader uniforms drive the body/head pattern; `accent` stays the target
	# colour while prev_accent/color_mix carry the animation.
	if _body_mat != null:
		_body_mat.set_shader_parameter("prev_accent", _color_from)
		_body_mat.set_shader_parameter("accent", _color_to)
		_body_mat.set_shader_parameter("color_mix", _color_mix)
		_body_mat.set_shader_parameter("impact_flash", flash)
	if _head_mat != null:
		_head_mat.set_shader_parameter("prev_accent", _color_from)
		_head_mat.set_shader_parameter("accent", _color_to)
		_head_mat.set_shader_parameter("color_mix", _color_mix)
		_head_mat.set_shader_parameter("impact_flash", flash)
	if _accent_mat != null:
		var shown := _color_from.lerp(_color_to, clampf(_color_mix, 0.0, 1.0))
		_accent_mat.albedo_color = shown.lerp(Color.WHITE, flash * 0.35)
		_accent_mat.emission_enabled = true
		_accent_mat.emission = shown * (0.18 + flash * 1.25) \
			+ Color(1.0, 0.96, 0.88) * flash * 0.55
	if _paint_active:
		_update_paint_color()

func set_eye_targeting(targeting: bool) -> void:
	if _eye_mat == null:
		return
	var color := EYE_TARGETING if targeting else EYE_BLACK
	_eye_mat.albedo_color = color
	_eye_mat.emission = color * 0.5

func is_eye_red() -> bool:
	return _eye_mat != null and _eye_mat.albedo_color.r > 0.5

## Kept for bot API compatibility: the head already aims at the target via
## yaw/pitch; the eye is fixed to the head.
func aim_eye(_world_position: Vector3) -> void:
	pass

func reset_eye() -> void:
	pass

func set_eye_visible(visible: bool) -> void:
	if _eye_mount != null:
		_eye_mount.visible = visible

func get_roll_basis() -> Basis:
	return _roll_basis

func get_head_pivot() -> Node3D:
	return _head_pivot

func get_aim_pitch() -> float:
	return _aim_pitch

func get_aim_yaw_local() -> float:
	return _aim_yaw_local

func get_aim_pitch_goal() -> float:
	return _aim_pitch_target

func get_body_radius() -> float:
	return BODY_RADIUS

func get_head_radius() -> float:
	return HEAD_RADIUS
