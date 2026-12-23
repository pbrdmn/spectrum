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

	add_to_group("players")
	# Apply the current camera mode now that the model exists (first person
	# hides the local player's eye so it doesn't block the view).
	_set_camera_mode(_is_third_person)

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
	model.set_color(rules.palette_color(player_state.color_index))
	# TODO (visuals phase): paint splatter accumulation, hit feedback,
	# streak aura, score UI notification.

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