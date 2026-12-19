extends Node3D
## Phase 1 test game scene: greybox arena + one human player.
## Bots, powerups, HUD, and the retro-sci-fi maps land in later sub-phases.

var config: GameConfig
var rules: MatchRules
var player: Player

func _ready() -> void:
	config = GameConfig.new()
	rules = MatchRules.new(config)
	GreyboxArena.build(self)
	_spawn_player()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _spawn_player() -> void:
	var state := rules.add_player("You")
	assert(state != null, "failed to add player to match rules")
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.global_position = Vector3(0, 0.2, 0)
	player.enable_camera_rig()
	player.setup(state, rules, config)

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		_toggle_mouse_capture()
	if Input.is_action_just_pressed("fire") and player != null:
		player.thrower.try_fire()

func _toggle_mouse_capture() -> void:
	# TODO (presentation phase): pause menu. For now just free/capture the mouse.
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)