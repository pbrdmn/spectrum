extends Node
## BB-8 droid rig checks: dimensions, head-on-body-centre pivot, ±80° tilt,
## rigid eye/gun alignment, muzzle outside body, no self-shot aim, rolling
## sphere with world-space friction, pattern accent colours, eye tell, V toggle.

var _game: Node3D
var _player: Player
var _model: PlayerModel
var _roller: Node3D
var _roll_model: PlayerModel
var _roll_start := Vector3.ZERO
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	_game.spawn_bots = false
	_game.spawn_powerups = false
	add_child(_game)
	_player = _game.get_node("Player")
	_model = _player.model
	# Isolated rolling rig under a non-zero parent yaw.
	_roller = Node3D.new()
	_roller.name = "Roller"
	_roller.position = Vector3(60, 0, 60)
	_roller.rotation.y = 0.7
	add_child(_roller)
	_roll_model = PlayerModel.new()
	_roller.add_child(_roll_model)
	_roll_start = _roller.position

func _physics_process(delta: float) -> void:
	if _finished:
		return
	_frame += 1
	if _frame > 6 and _frame <= 15:
		_roller.position.x += 3.0 * delta
	match _frame:
		6:
			_geometry_checks()
			_aim_checks()
			_start_roll_measure()
			_color_and_toggle_checks()
		16:
			_roll_checks()
			_finish()
		_:
			pass
	if _frame > 60:
		_finish()

var _start_x := 0.0

func _start_roll_measure() -> void:
	_start_x = _roller.position.x
	# Ensure the parent yaw does not leak into the world-space roll.
	_roller.rotation.y = PI / 2.0

func _geometry_checks() -> void:
	var body_mesh := _model.get_node_or_null("BodySphere") as MeshInstance3D
	_check(body_mesh != null and body_mesh.mesh is SphereMesh,
		"body is a sphere mesh")
	if body_mesh != null:
		var bm := body_mesh.mesh as SphereMesh
		_check(absf(bm.radius - 0.5) < 0.001 and absf(bm.height - 1.0) < 0.001,
			"body sphere is 1 m diameter")
		var body_center: Vector3 = body_mesh.global_position
		_check(absf(body_center.y - (_player.global_position.y + 0.5)) < 0.01,
			"body sphere rests with its centre 0.5 m above feet")
		_check(body_mesh.global_transform.basis.orthonormalized().determinant() > 0.9,
			"body sphere transform stays valid")
	var head := _model.get_node_or_null("HeadPivot") as Node3D
	_check(head != null, "head pivot exists")
	if head == null:
		return
	_check(head.position.distance_to(Vector3(0, 0.5, 0)) < 0.001,
		"head pivot sits at body centre")
	var dome := _model.get_node_or_null("HeadPivot/HeadDome") as MeshInstance3D
	_check(dome != null and dome.mesh is SphereMesh
			and (dome.mesh as SphereMesh).is_hemisphere
			and absf((dome.mesh as SphereMesh).radius - 0.3) < 0.001,
		"head is a 0.3 m dome hemisphere")
	var eye := _model.get_node_or_null("HeadPivot/EyeMount") as Node3D
	var muzzle := _model.muzzle
	_check(eye != null and muzzle != null, "eye and muzzle exist")
	if eye == null or muzzle == null:
		return
	var top_y: float = _player.global_position.y + 1.3
	if dome != null:
		var dome_top: float = dome.global_position.y + dome.mesh.get_aabb().end.y
		_check(absf(dome_top - top_y) < 0.005,
			"dome top sits at 1.3 m (%0.3f)" % (top_y - _player.global_position.y))
	var eye_y: float = eye.global_position.y
	var gun_y: float = PlayerModel.muzzle_world(_player.global_position, 0.0, 0.0).y
	_check(absf((top_y - eye_y) - 0.1) < 0.015,
		"eye is 0.1 m below head top (%.3f)" % (top_y - eye_y))
	_check(absf((top_y - gun_y) - 0.2) < 0.02,
		"gun is 0.2 m below head top (%.3f)" % (top_y - gun_y))
	_check(absf(eye.global_position.x - muzzle.global_position.x) < 0.001,
		"eye and gun are vertically aligned")

func _aim_checks() -> void:
	var head := _model._head_pivot
	for pitch_deg in [-80.0, 0.0, 80.0]:
		var p := deg_to_rad(pitch_deg)
		_model.set_aim_pitch(p)
		var centre: Vector3 = _player.global_position + Vector3(0, 0.5, 0)
		var muzzle_pos: Vector3 = _model.muzzle.global_position
		var dist := muzzle_pos.distance_to(centre)
		_check(dist > PlayerModel.BODY_RADIUS + 0.12,
			"muzzle stays outside body sphere at %+.0f° (%.2f m)" % [pitch_deg, dist])
		var expect := PlayerModel.muzzle_world(_player.global_position,
			_player.rotation.y, p)
		_check(expect.distance_to(muzzle_pos) < 0.02,
			"shared muzzle helper matches rig at %+.0f°" % pitch_deg)
		_check(absf(head.rotation.x - clampf(p, -PlayerModel.PITCH_LIMIT,
				PlayerModel.PITCH_LIMIT)) < 0.001,
			"head tilt matches aim pitch at %+.0f°" % pitch_deg)
	# Eye stays rigidly fixed to the head while it pivots around body centre.
	_model.set_aim_pitch(deg_to_rad(-60.0))
	var eye := _model.get_node("HeadPivot/EyeMount") as Node3D
	var d1 := eye.global_position.distance_to(_player.global_position + Vector3(0, 0.5, 0))
	_model.set_aim_pitch(deg_to_rad(60.0))
	var d2 := eye.global_position.distance_to(_player.global_position + Vector3(0, 0.5, 0))
	_check(absf(d1 - d2) < 0.001, "eye slides on a constant-radius arc around body centre")
	# Self-shot aim ray excludes the local body when looking steeply down.
	_model.set_aim_pitch(-PlayerModel.PITCH_LIMIT)
	_player._camera_pivot.rotation.x = -PlayerModel.PITCH_LIMIT
	var aim := _player.thrower._aim_direction()
	var centre: Vector3 = _player.global_position + Vector3(0, 0.5, 0)
	var mpos: Vector3 = _model.muzzle.global_position
	var to_c := centre - mpos
	var along := clampf(to_c.dot(aim), 0.0, 1000.0)
	var closest := (mpos + aim * along).distance_to(centre)
	_check(closest > PlayerModel.BODY_RADIUS + 0.05,
		"steep-down shot line clears own body sphere (closest %.2f)" % closest)
	_player._camera_pivot.rotation.x = 0.0
	_model.set_aim_pitch(0.0)

func _roll_checks() -> void:
	var moved := _roller.position.x - _start_x
	_check(moved > 0.3, "roller travelled for the rolling test (%.2f m)" % moved)
	var expected_angle := moved / PlayerModel.BODY_RADIUS
	var q := _roll_model.get_roll_basis().get_rotation_quaternion()
	var angle := absf(q.get_angle())
	var axis := q.get_axis()
	_check(absf(angle - expected_angle) < 0.08,
		"roll angle = distance / radius (%.3f vs %.3f)" % [angle, expected_angle])
	_check(absf(axis.dot(Vector3(0, 0, -1))) > 0.99,
		"rolling +X rotates around world -Z (axis %s)" % str(axis))
	var body := _roll_model.get_node("BodySphere") as MeshInstance3D
	var gb := body.global_transform.basis.orthonormalized()
	var gq := gb.get_rotation_quaternion()
	_check(absf(absf(gq.get_angle()) - expected_angle) < 0.08,
		"body mesh rolls in world space despite parent yaw (%.3f)" % gq.get_angle())

func _color_and_toggle_checks() -> void:
	var accent := Color(0.9, 0.2, 0.1)
	_model.set_color(accent)
	var body_mat: ShaderMaterial = _model._body_mat
	var head_mat: ShaderMaterial = _model._head_mat
	_check((body_mat.get_shader_parameter("accent") as Color).is_equal_approx(accent)
			and (head_mat.get_shader_parameter("accent") as Color).is_equal_approx(accent),
		"pattern accent follows player colour on body and head")
	_check((body_mat.get_shader_parameter("base_color") as Color).is_equal_approx(
			PlayerModel.BASE_GREY),
		"pattern base stays light grey")
	var before := _player.is_third_person()
	_player._toggle_camera()
	_check(_player.model.visible == (not before) and _model._eye_mount.visible == (not before),
		"V camera toggle shows/hides the full droid")
	_player._toggle_camera()
	_model.set_eye_targeting(true)
	_check(_model.is_eye_red(), "bot lock-on eye turns red")
	_model.set_eye_targeting(false)
	_check(not _model.is_eye_red(), "eye returns to rest colour")

	# ADR-0018 hit recolour impact: animation, flash/glow, ring, light, particles.
	var hit_new_col := Color(0.2, 0.85, 0.35)
	_model.play_hit_impact(accent, hit_new_col, 0.5)
	_check((_model._body_mat.get_shader_parameter("accent") as Color).is_equal_approx(hit_new_col)
			and (_model._body_mat.get_shader_parameter("prev_accent") as Color).is_equal_approx(accent)
			and float(_model._body_mat.get_shader_parameter("color_mix")) < 0.01,
		"hit impact starts a colour crossfade from old to new colour")
	_check(_model._impact_glow.visible and _model._impact_ring.visible
			and _model._impact_light.visible
			and _model._impact_light.light_energy > 1.0,
		"hit impact enables glow shell, ring and coloured light")
	_check(not get_tree().get_nodes_in_group("paint_hit_bursts").is_empty(),
		"hit impact spawns radial paint droplet particles")
	for i in 15:
		_model._process(1.0 / 60.0)
	var mid_mix := float(_model._body_mat.get_shader_parameter("color_mix"))
	var mid_flash := float(_model._body_mat.get_shader_parameter("impact_flash"))
	_check(mid_mix > 0.05 and mid_mix < 0.99 and mid_flash > 0.0,
		"colour crossfades and flashes during the 0.5 s window (mix %.2f flash %.2f)" % [
			mid_mix, mid_flash])
	for i in 25:
		_model._process(1.0 / 60.0)
	_check(absf(float(_model._body_mat.get_shader_parameter("color_mix")) - 1.0) < 0.001 \
			and absf(float(_model._body_mat.get_shader_parameter("impact_flash"))) < 0.001 \
			and not _model._impact_glow.visible and not _model._impact_ring.visible \
			and not _model._impact_light.visible,
		"hit impact settles on the new colour and clears effects after 0.5 s")

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("PLAYER MODEL: PASS (%d checks)" % _passed)
	else:
		printerr("PLAYER MODEL: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
