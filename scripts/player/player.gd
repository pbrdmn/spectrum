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
	visual_model = model

	thrower = PaintballThrower.new()
	thrower.name = "Thrower"
	add_child(thrower)
	thrower.setup(state, rules, cfg, model.muzzle, camera())
	thrower.fired.connect(_on_thrower_fired)
	_build_muzzle_flash()

	add_to_group("players")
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

func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			if _muzzle_flash != null:
				_muzzle_flash.visible = false
			if _muzzle_light != null:
				_muzzle_light.visible = false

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
