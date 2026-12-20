extends Node3D
## Phase 1 test game scene: greybox arena + one human player.
## Bots, powerups, HUD, and the retro-sci-fi maps land in later sub-phases.

var config: GameConfig
var rules: MatchRules
var player: Player
var spawners: Array = []
var map_info: Dictionary = {}
var hud: GameHUD
var _match_over := false

## Colour-distribution history for the results line chart: sampled every
## DIST_SAMPLE_SECONDS while the match runs (first sample at match start).
const DIST_SAMPLE_SECONDS := 2.0
var _dist_history: Array = []
var _hist_timer := DIST_SAMPLE_SECONDS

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
	# Bot count: explicit override (tests) > menu setting (GameFlow) > default.
	var count := bot_count if bot_count >= 0 else GameFlow.bot_count
	if spawn_bots:
		BotLoader.spawn_bots(self, rules, config, count, map_info.get("spawns", []))
	if spawn_powerups:
		spawners = PowerUpLoader.build(self, config,
			config.powerup_spawner_count, config.powerup_spawner_radius,
			map_info.get("powerup_points", []))
	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(self)
	# Keep input handling alive while the tree is paused (Esc unpause).
	process_mode = Node.PROCESS_MODE_ALWAYS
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

func _process(delta: float) -> void:
	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
	if _match_over:
		return
	# Sample the colour distribution for the results line chart (author
	# request): one snapshot every DIST_SAMPLE_SECONDS while the match runs.
	if _dist_history.is_empty():
		_dist_history.append(rules.color_counts())
	else:
		_hist_timer -= delta
		if _hist_timer <= 0.0:
			_hist_timer = DIST_SAMPLE_SECONDS
			_dist_history.append(rules.color_counts())
	if Input.is_action_just_pressed("fire") and player != null:
		player.thrower.try_fire()
	# Game-over needs >= 2 players — a solo practice match (or the smoke
	# test before its target spawns) must not instantly "end".
	if rules.players.size() >= 2 and rules.is_game_over():
		_match_over = true
		_dist_history.append(rules.color_counts())
		var local_state = player.player_state if player != null else null
		hud.show_results(rules.standings(), rules.winner(), local_state,
			_dist_history)
		# Menus release the cursor so buttons (PLAY AGAIN) are clickable.
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _unhandled_input(event: InputEvent) -> void:
	# Web pointer lock is only granted inside a user gesture — the capture
	# at load fails silently in browsers, so re-capture on every click.
	# (Native: a no-op when already captured.) This also restores the lock
	# after the browser drops it (e.g. Esc).
	if event is InputEventMouseButton and event.pressed:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _toggle_pause() -> void:
	var paused := not get_tree().paused
	get_tree().paused = paused
	hud.show_pause(paused)
	if paused:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)