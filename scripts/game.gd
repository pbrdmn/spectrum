extends Node3D
## Phase 1 test game scene: greybox arena + one human player.
## Bots, powerups, HUD, and the retro-sci-fi maps land in later sub-phases.

var config: GameConfig
var rules: MatchRules
var player: Player
var spawners: Array = []
var map_info: Dictionary = {}

## Set before the scene is added to the tree (tests disable bots for
## determinism; the menu flow will configure the count).
var spawn_bots := true
var bot_count := -1  # -1 = config default
var spawn_powerups := true

func _ready() -> void:
	config = GameConfig.new()
	rules = MatchRules.new(config)
	map_info = ShipDeckMap.build(self)
	_spawn_player()
	var count := bot_count if bot_count >= 0 else config.bot_default_count
	if spawn_bots:
		BotLoader.spawn_bots(self, rules, config, count, map_info.get("spawns", []))
	if spawn_powerups:
		spawners = PowerUpLoader.build(self, config,
			config.powerup_spawner_count, config.powerup_spawner_radius,
			map_info.get("powerup_points", []))
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _spawn_player() -> void:
	var state := rules.add_player("You")
	assert(state != null, "failed to add player to match rules")
	player = Player.new()
	player.name = "Player"
	# Position BEFORE add_child: the collision shape is created in _ready and
	# synced to the physics server at the node's current transform — spawning
	# at the origin first causes phantom overlaps with other bodies.
	player.position = map_info.get("player_spawn", Vector3(0, 0.2, 0))
	add_child(player)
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