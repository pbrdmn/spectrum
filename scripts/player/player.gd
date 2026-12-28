class_name Player
extends PlayerController
## The complete player: movement (PlayerController) + model + thrower +
## match state (PlayerState). Humans get a camera rig and read input;
## bots (later phase) subclass this and override the movement hooks.
##
## `player_state` is discovered by paintballs on collision (get("player_state")).

var player_state: PlayerState = null
var model: PlayerModel = null
var thrower: PaintballThrower = null
var rules: MatchRules = null
var _muzzle_flash: MeshInstance3D = null
var _muzzle_light: OmniLight3D = null
var _flash_timer := 0.0
var _magnetic_sparks: CPUParticles3D = null
var _rocket_fx: CPUParticles3D = null
var _rocket_light: OmniLight3D = null
var _rocket_light_time := 0.0
var _was_kamikaze := false
var _trail_last := Vector3.ZERO
var _trail_has_last := false

## Wire up state, visuals, and throwing. Call AFTER add_child (the muzzle
## must exist in the tree).
func setup(state: PlayerState, match_rules: MatchRules, cfg: GameConfig) -> void:
	player_state = state
	rules = match_rules
	config = cfg

	model = PlayerModel.new()
	model.name = "Model"
	add_child(model)
	model.set_color(rules.palette_color(state.color_index))
	model.set_customization(state.head_style, state.body_style, state.id)
	visual_model = model

	thrower = PaintballThrower.new()
	thrower.name = "Thrower"
	add_child(thrower)
	thrower.setup(state, rules, cfg, model.muzzle, camera())
	thrower.fired.connect(_on_thrower_fired)
	_build_muzzle_flash()
	_build_magnetic_sparks()
	_build_rocket_fx()

	add_to_group("players")
	# Bot target discovery includes both Player and server-side RemotePlayer
	# proxies; "players" alone is the human/bot body group used elsewhere.
	add_to_group("player_targets")
	# Apply the current camera mode now that the model exists (first person
	# hides the local player's eye so it doesn't block the view).
	_set_camera_mode(_is_third_person)

func _build_muzzle_flash() -> void:
	_muzzle_flash = MeshInstance3D.new()
	_muzzle_flash.name = "MuzzleFlash"
	var sphere := SphereMesh.new()
	sphere.radius = 0.10
	sphere.height = 0.20
	sphere.radial_segments = 8
	sphere.rings = 4
	_muzzle_flash.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.95, 0.8)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.9, 0.6)
	mat.emission_energy_multiplier = 3.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_muzzle_flash.material_override = mat
	_muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_flash.visible = false
	add_child(_muzzle_flash)
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.omni_range = 4.5
	_muzzle_light.light_energy = 1.7
	_muzzle_light.shadow_enabled = false
	_muzzle_light.visible = false
	add_child(_muzzle_light)

func _on_thrower_fired() -> void:
	if _muzzle_flash == null or thrower == null or thrower._muzzle == null:
		return
	var pos: Vector3 = thrower._muzzle.global_position
	var col: Color = rules.palette_color(player_state.color_index) \
		if rules != null and player_state != null else Color.WHITE
	var mat := _muzzle_flash.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = col.lightened(0.55)
		mat.emission = col.lightened(0.35)
	if _muzzle_light != null:
		_muzzle_light.light_color = col.lightened(0.4)
	_muzzle_flash.visible = true
	_muzzle_flash.global_position = pos
	_muzzle_flash.rotation = Vector3(randf() * TAU, randf() * TAU, 0.0)
	_muzzle_light.visible = true
	_muzzle_light.global_position = pos
	_flash_timer = 0.055
	if model != null:
		model.play_recoil()
	if _camera_pivot != null:
		on_weapon_fired()

func _build_magnetic_sparks() -> void:
	_magnetic_sparks = CPUParticles3D.new()
	_magnetic_sparks.name = "MagneticSparks"
	_magnetic_sparks.amount = 14
	_magnetic_sparks.lifetime = 0.34
	_magnetic_sparks.one_shot = false
	_magnetic_sparks.explosiveness = 0.2
	_magnetic_sparks.randomness = 0.5
	_magnetic_sparks.direction = Vector3.UP
	_magnetic_sparks.spread = 78.0
	_magnetic_sparks.initial_velocity_min = 1.4
	_magnetic_sparks.initial_velocity_max = 3.4
	_magnetic_sparks.gravity = Vector3(0, -3.2, 0)
	_magnetic_sparks.damping_min = 1.0
	_magnetic_sparks.damping_max = 2.4
	_magnetic_sparks.scale_amount_min = 0.5
	_magnetic_sparks.scale_amount_max = 1.2
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.035
	spark_mesh.height = 0.07
	spark_mesh.radial_segments = 5
	spark_mesh.rings = 3
	var spark_mat := StandardMaterial3D.new()
	spark_mat.albedo_color = Color(0.55, 0.92, 1.0)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(0.35, 0.82, 1.0)
	spark_mat.emission_energy_multiplier = 3.6
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mesh.material = spark_mat
	_magnetic_sparks.mesh = spark_mesh
	_magnetic_sparks.position = Vector3(0, 0.045, 0)
	_magnetic_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magnetic_sparks.emitting = false
	_magnetic_sparks.visible = false
	add_child(_magnetic_sparks)

func _build_rocket_fx() -> void:
	# Parented to the player (not the model) so the local player can see
	# their own jump blast in first person too.
	_rocket_fx = CPUParticles3D.new()
	_rocket_fx.name = "RocketBlast"
	_rocket_fx.amount = 12
	_rocket_fx.lifetime = 0.24
	_rocket_fx.one_shot = true
	_rocket_fx.explosiveness = 0.95
	_rocket_fx.randomness = 0.35
	_rocket_fx.direction = Vector3.DOWN
	_rocket_fx.spread = 23.0
	_rocket_fx.initial_velocity_min = 3.4
	_rocket_fx.initial_velocity_max = 7.2
	_rocket_fx.gravity = Vector3(0, -4.0, 0)
	_rocket_fx.damping_min = 1.4
	_rocket_fx.damping_max = 3.2
	_rocket_fx.scale_amount_min = 0.55
	_rocket_fx.scale_amount_max = 1.15
	var mesh := SphereMesh.new()
	mesh.radius = 0.055
	mesh.height = 0.11
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.82, 0.36)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.48, 0.10)
	mat.emission_energy_multiplier = 3.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	_rocket_fx.mesh = mesh
	_rocket_fx.position = Vector3(0, 0.16, 0)
	_rocket_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocket_fx.local_coords = false
	_rocket_fx.emitting = false
	add_child(_rocket_fx)
	_rocket_light = OmniLight3D.new()
	_rocket_light.name = "RocketLight"
	_rocket_light.position = Vector3(0, 0.05, 0)
	_rocket_light.light_color = Color(1.0, 0.62, 0.24)
	_rocket_light.omni_range = 3.8
	_rocket_light.light_energy = 0.0
	_rocket_light.shadow_enabled = false
	add_child(_rocket_light)

## Rocket Jump / Super Jump exhaust, emitted from the bottom of the droid.
## `kind` is "rocket" or "super".
func play_rocket_fx(kind := "rocket") -> void:
	if _rocket_fx == null:
		return
	var light: bool = kind != "super"
	_rocket_fx.amount = 10 if light else 16
	_rocket_fx.initial_velocity_min = 3.2 if light else 3.8
	_rocket_fx.initial_velocity_max = 6.6 if light else 8.4
	_rocket_fx.restart()
	_rocket_fx.emitting = true
	_rocket_light_time = 0.12 if light else 0.16
	if _rocket_light != null:
		_rocket_light.light_energy = 1.7 if light else 2.2

func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			if _muzzle_flash != null:
				_muzzle_flash.visible = false
			if _muzzle_light != null:
				_muzzle_light.visible = false
	if _rocket_light_time > 0.0:
		_rocket_light_time = maxf(0.0, _rocket_light_time - delta)
		if _rocket_light != null:
			_rocket_light.light_energy = move_toward(
				_rocket_light.light_energy, 0.0, delta * 18.0)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _magnetic_attached:
		_sync_magnetic_sparks()
	_update_kamikaze_visuals(delta)

func _update_kamikaze_visuals(_delta: float) -> void:
	var active := is_kamikaze()
	if active != _was_kamikaze:
		_was_kamikaze = active
		_trail_has_last = false
		if model != null:
			model.set_kamikaze(active)
	if not active:
		return
	if GameFlow.server_booted or not is_inside_tree() or not is_on_floor():
		return
	if Vector2(velocity.x, velocity.z).length() < 0.55:
		return
	var scene := get_parent()
	if scene == null:
		scene = get_tree().current_scene
	if scene == null:
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var from := global_position + Vector3.UP * 0.35
	var query := PhysicsRayQueryParameters3D.create(from,
		from + Vector3.DOWN * 1.1, 1)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return
	var pos: Vector3 = hit.position
	if _trail_has_last and pos.distance_to(_trail_last) \
			< config.kamikaze_trail_spacing:
		return
	var col := Color.WHITE
	if player_state != null and rules != null:
		col = rules.palette_color(player_state.color_index)
	var travel := Vector3(velocity.x, 0.0, velocity.z)
	Splat.spawn(scene, pos, hit.normal, col, 0.64, travel)
	_trail_last = pos
	_trail_has_last = true

func _has_effect(type: String) -> bool:
	return thrower != null and thrower.active_effect != null \
		and thrower.active_effect.is_active() \
		and thrower.active_effect.type == type

func is_kamikaze() -> bool:
	return _has_effect(PowerUpEffect.TYPE_KAMIKAZE)

func _on_jump_fx(kind: String) -> void:
	if kind == "rocket" or kind == "super":
		play_rocket_fx(kind)

func _on_magnetic_changed(attached: bool, _normal: Vector3) -> void:
	if _magnetic_sparks == null:
		return
	_magnetic_sparks.visible = attached
	_magnetic_sparks.emitting = attached
	if attached:
		_sync_magnetic_sparks()
		_magnetic_sparks.restart()

## In magnet-ball mode the contact point is wherever the sphere touches the
## surface (wall side, ceiling top, floor bottom), not always the feet.
func _sync_magnetic_sparks() -> void:
	if _magnetic_sparks == null:
		return
	if not _magnetic_attached:
		_magnetic_sparks.visible = false
		_magnetic_sparks.emitting = false
		return
	var center_world := global_position + Vector3.UP * PlayerController.BALL_RADIUS
	var contact_world := center_world - _surface_normal * PlayerController.BALL_RADIUS
	var inv := global_transform.affine_inverse()
	_magnetic_sparks.position = inv * contact_world
	_magnetic_sparks.direction = (global_transform.basis.orthonormalized().inverse()
		* _surface_normal).normalized()

func _set_camera_mode(is_third_person: bool) -> void:
	if model == null:
		return
	# Only a player with a camera rig (the local human) hides its own model
	# in first person. Bots and driverless test bodies have no camera and
	# must always render their model.
	if _camera_pivot == null:
		model.visible = true
		model.set_eye_visible(true)
		return
	# First person: hide our whole model — the camera sits inside it, and
	# the gun stalk swinging with aim pitch swept the barrel through the
	# view. Third person: full model with the aim-pitched gun.
	model.visible = is_third_person
	model.set_eye_visible(is_third_person)

## Fired on a valid hit (ADR-0006): the dedicated server listens to this
## to broadcast paint events for bots as well as connected players.
signal painted(result: Dictionary)

## Called by a paintball when this player was validly hit (ADR-0006).
func on_painted(result: Dictionary) -> void:
	painted.emit(result)
	if rules != null and player_state != null and model != null:
		var new_idx := int(result.get("new_color", -1))
		var old_idx := int(result.get("old_color", -1))
		if new_idx < 0:
			new_idx = player_state.color_index
		if old_idx < 0:
			old_idx = new_idx
		var lock_secs := PlayerModel.HIT_IMPACT_SECONDS
		if rules.config != null and rules.config.paint_lock_seconds > 0.0:
			lock_secs = rules.config.paint_lock_seconds
		# Animated recolour + flash/glow/ring/particles (ADR-0018).
		model.play_hit_impact(rules.palette_color(old_idx),
			rules.palette_color(new_idx), lock_secs)
	Sound.play_at("hurt", global_position, -7.0, randf_range(0.95, 1.08), 6.0)
	if _camera_pivot != null:
		on_damaged()

## Apply a collected powerup (ADR-0007: replaces any active effect —
## the thrower owns the single active-effect slot).
func apply_powerup(effect: PowerUpEffect) -> void:
	thrower.apply_effect(effect)
	# TODO (visuals phase): shield bubble / muzzle styles / HUD timer.

func is_shielded() -> bool:
	return thrower != null \
		and thrower.active_effect != null \
		and thrower.active_effect.is_shield() \
		and thrower.active_effect.is_active()

func _move_speed_multiplier() -> float:
	if thrower != null and thrower.active_effect != null \
			and thrower.active_effect.is_speed() \
			and thrower.active_effect.is_active():
		return config.speed_boost_multiplier
	return 1.0
