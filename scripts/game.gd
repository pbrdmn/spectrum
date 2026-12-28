extends Node3D
const RemoteInterpolator := preload("res://scripts/net/remote_interpolator.gd")
const InGameSettingsScript := preload("res://scripts/ui/in_game_settings.gd")
## Phase 1 test game scene: greybox arena + one human player.
## Bots, powerups, HUD, and the retro-sci-fi maps land in later sub-phases.

var config: GameConfig
var rules: MatchRules
var player: Player
var spawners: Array = []
var map_info: Dictionary = {}
var hud: GameHUD
var _match_over := false
var _leaving := false
var time_remaining := -1
var _round_end_ms := 0
var _spectator_camera: Camera3D = null
var _spectator_angle := 0.0
var _last_local_score := -1
var _settings_overlay: InGameSettings = null
var _suppress_settings_recapture := false
## Last requested mouse mode (headless display keeps reporting VISIBLE, so
## tests use this to verify capture/restore intent).
var _last_mouse_mode := Input.MOUSE_MODE_VISIBLE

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

## Online mode (ADR-0014): the server is the authority. `rules` becomes a
## MIRROR of the server roster (for HUD/palette), remote players are
## streamed proxies, local balls are cosmetic, and movement is streamed.
var _input_timer := 0.0
var _remote_nodes := {}  # mirrored state id -> {proxy, model, interp, color}
var _remote_effects := {}  # mirrored player id -> active powerup type
var _online_pickups := {}  # fixed map pad index -> mirror PowerUpPickup
const INTERP_DELAY_MS := 50.0
const MAX_EXTRAPOLATION_MS := 70.0

func _ready() -> void:
	GameFlow.settings_open = false
	config = GameConfig.new()
	if GameFlow.online:
		spawn_bots = false
		spawn_powerups = false
		rules = _mirror_roster()
	else:
		rules = MatchRules.new(config)
	map_info = ArenaMap.build(self, GameFlow.map_id)
	var spectating := GameFlow.online and GameFlow.spectator
	if not spectating:
		_spawn_player()
		# Bot count: explicit override (tests) > menu setting (GameFlow) > default.
		var count := bot_count if bot_count >= 0 else GameFlow.bot_count
		if spawn_bots:
			# The local player takes spawns[0] — offset bots so nobody starts
			# stacked inside the player capsule, and pass the map nav graph.
			var spawn_pts: Array = map_info.get("spawns", [])
			if spawn_pts.size() > 1:
				spawn_pts = spawn_pts.slice(1)
			BotLoader.spawn_bots(self, rules, config, count, spawn_pts,
				map_info.get("nav_nodes", []), map_info.get("nav_edges", []))
		if spawn_powerups:
			spawners = PowerUpLoader.build(self, config,
				config.powerup_spawner_count, config.powerup_spawner_radius,
				map_info.get("powerup_points", []),
				map_info.get("powerup_pool", []))
	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(self)
	_settings_overlay = InGameSettingsScript.new()
	_settings_overlay.name = "InGameSettings"
	add_child(_settings_overlay)
	_settings_overlay.closed.connect(_on_settings_closed)
	_settings_overlay.leave_requested.connect(_on_settings_leave_requested)
	if GameFlow.online:
		_setup_online()
	Sound.start_ambient()
	if not spectating:
		Sound.play("round_start", -15.0)
	if spectating:
		_build_spectator_view()
		_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		if not GameFlow.online:
			_round_end_ms = int(Time.get_ticks_msec()) + 600 * 1000
		_set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _exit_tree() -> void:
	if _settings_overlay != null and _settings_overlay.is_open():
		GameFlow.settings_open = false

func _build_spectator_view() -> void:
	_spectator_camera = Camera3D.new()
	_spectator_camera.name = "SpectatorCamera"
	_spectator_camera.current = true
	add_child(_spectator_camera)
	_spectator_camera.position = Vector3(0, 14, 24)
	_spectator_camera.look_at(Vector3.ZERO, Vector3.UP)
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	var label := Label.new()
	label.text = "SPECTATING — you will join the next round"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color("#7be1f6"))
	label.position = Vector2(0, 14)
	label.size = Vector2(1280, 28)
	layer.add_child(label)
	var leave := Button.new()
	leave.text = "LEAVE"
	leave.custom_minimum_size = Vector2(120, 36)
	leave.position = Vector2(16, 680)
	leave.pressed.connect(func() -> void:
		Net.close()
		leave_to_menu(false))
	layer.add_child(leave)

func _spawn_player() -> void:
	var state: PlayerState
	if GameFlow.online:
		# The local player's state is the mirrored roster entry for our
		# connection (colors are server-assigned, ADR-0008/0014).
		state = _my_state()
		assert(state != null, "no mirrored state for our connection")
	else:
		state = rules.add_player("You")
		assert(state != null, "failed to add player to match rules")
		state.head_style = BotCustomization.normalize_head(GameFlow.head_style)
		state.body_style = BotCustomization.normalize_body(GameFlow.body_style)
	player = Player.new()
	player.name = "Player"
	# Position BEFORE add_child: the collision shape is created in _ready and
	# synced to the physics server at the node's current transform — spawning
	# at the origin first causes phantom overlaps with other bodies.
	# Online: spawn at OUR roster point (the server places our proxy and
	# everyone else's there too). Everyone at PLAYER_SPAWN would overlap
	# the other player's streamed capsule and depenetration would launch
	# us (author report: one player ended up on the roof, outside).
	if GameFlow.online:
		player.position = _my_spawn()
	else:
		player.position = map_info.get("player_spawn", Vector3(0, 0.2, 0))
	add_child(player)
	player.enable_camera_rig()
	player.setup(state, rules, config)
	player.painted.connect(_on_local_painted)
	_last_local_score = -1

func _on_local_painted(result: Dictionary) -> void:
	var new_idx := int(result.get("new_color", -1))
	if new_idx < 0 and player != null and player.player_state != null:
		new_idx = player.player_state.color_index
	var col := rules.palette_color(new_idx) if rules != null \
		else Color(1.0, 0.12, 0.08)
	if hud != null:
		hud.show_damage_flash(col)

func _update_hit_feedback() -> void:
	if player == null or player.player_state == null or hud == null:
		return
	var sc: int = player.player_state.score
	if _last_local_score < 0:
		_last_local_score = sc
		return
	if sc > _last_local_score:
		hud.show_hitmarker()
		Sound.play("hit", -7.0, randf_range(0.95, 1.06))
	_last_local_score = sc

func _process(delta: float) -> void:
	if _match_over:
		return
	_process_remote_interpolation()
	_update_remote_trails()
	if GameFlow.online and GameFlow.spectator:
		if _spectator_camera != null:
			_spectator_angle += delta * 0.12
			var r := 24.0
			_spectator_camera.position = Vector3(sin(_spectator_angle) * r,
				14.0, cos(_spectator_angle) * r)
			_spectator_camera.look_at(Vector3.ZERO, Vector3.UP)
		return
	_update_hit_feedback()
	if not GameFlow.online:
		if _round_end_ms > 0:
			time_remaining = maxi(0, int(ceil((_round_end_ms
				- Time.get_ticks_msec()) / 1000.0)))
		else:
			time_remaining = -1
	# Sample the colour distribution for the results line chart (author
	# request): one snapshot every DIST_SAMPLE_SECONDS while the match runs.
	if _dist_history.is_empty():
		_dist_history.append(rules.color_counts())
	else:
		_hist_timer -= delta
		if _hist_timer <= 0.0:
			_hist_timer = DIST_SAMPLE_SECONDS
			_dist_history.append(rules.color_counts())
	if not GameFlow.settings_open \
			and Input.is_action_just_pressed("fire") and player != null:
		if GameFlow.online:
			# Cosmetic local ball + fire intent: the server spawns and
			# resolves the authoritative ball.
			player.thrower.cosmetic = true
			player.thrower.try_fire()
			_stream_input(true)
		else:
			player.thrower.try_fire()
	# Game-over needs >= 2 players — a solo practice match (or the smoke
	# test before its target spawns) must not instantly "end". Online the
	# server is the sole authority; the local mirror may converge first, so
	# never end an online match from local rules.
	var offline_time_over := not GameFlow.online and _round_end_ms > 0 \
		and Time.get_ticks_msec() >= _round_end_ms
	if not GameFlow.online and rules.players.size() >= 2 \
			and (rules.is_game_over() or offline_time_over):
		_match_over = true
		rules.commit_match_scores()
		_dist_history.append(rules.color_counts())
		var local_state = player.player_state if player != null else null
		hud.show_results(rules.standings(), rules.winner(), local_state,
			_dist_history, 0)
		# Menus release the cursor so buttons (PLAY AGAIN) are clickable.
		_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = int(event.physical_keycode) \
			if event.physical_keycode != 0 else int(event.keycode)
		if key == KEY_ESCAPE:
			if _leaving or _settings_overlay == null:
				return
			if _settings_overlay.is_open():
				_settings_overlay.close()
			else:
				_open_in_game_settings()
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	# After game over the cursor belongs to the results screen: never
	# re-capture it while the player is aiming at READY / MAIN MENU.
	if _match_over or _leaving or GameFlow.settings_open:
		return
	# Web pointer lock is only granted inside a user gesture — the capture
	# at load fails silently in browsers, so re-capture on every click.
	# (Native: a no-op when already captured.) This also restores the lock
	# after the browser drops it (e.g. Esc).
	if event is InputEventMouseButton and event.pressed:
		_set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _set_mouse_mode(mode: int) -> void:
	_last_mouse_mode = mode
	Input.set_mouse_mode(mode)

func _open_in_game_settings() -> void:
	if _settings_overlay == null:
		return
	_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_settings_overlay.open()

func _on_settings_closed() -> void:
	if _leaving or _suppress_settings_recapture:
		return
	if _match_over or (GameFlow.online and GameFlow.spectator):
		_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		_set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _on_settings_leave_requested() -> void:
	if _leaving:
		return
	_suppress_settings_recapture = true
	if _settings_overlay != null:
		_settings_overlay.close()
	_suppress_settings_recapture = false
	# The leave/confirm flow needs a visible cursor (hosts with guests get
	# the existing end-session confirmation dialog).
	_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if hud != null:
		hud._request_main_menu()
	else:
		leave_to_menu(true)

# ------------------------------------------------------------- online ----

func _physics_process(delta: float) -> void:
	if not GameFlow.online and rules != null and not _match_over:
		# Offline/listen authority runs locally: advance the deterministic
		# rules clock that gates the 0.5 s post-hit colour lock (ADR-0018).
		rules.advance_time(delta)
		_tick_local_melee()
	if not GameFlow.online or player == null or _match_over:
		return
	# Movement stream: once per physics tick (60 Hz), aligned with STATE.
	_stream_input(false)

## Offline/listen Kamikaze bump resolution. Online the server runs the
## equivalent check against streamed proxies so clients cannot self-award.
func _tick_local_melee() -> void:
	var nodes := get_tree().get_nodes_in_group("players")
	for attacker_node in nodes:
		if not (attacker_node is Player):
			continue
		var attacker := attacker_node as Player
		if attacker.player_state == null or not attacker.is_kamikaze():
			continue
		for victim_node in nodes:
			if victim_node == attacker or not (victim_node is Player):
				continue
			var victim := victim_node as Player
			if victim.player_state == null \
					or victim.player_state.color_index == attacker.player_state.color_index:
				continue
			if attacker.global_position.distance_to(victim.global_position) \
					> config.kamikaze_bump_radius:
				continue
			var result: Dictionary = rules.resolve_hit(
				attacker.player_state, victim.player_state)
			if bool(result.get("valid", false)):
				result["shooter_state"] = attacker.player_state
				victim.on_painted(result)

func _stream_input(fire: bool) -> void:
	Net.send_input(player.global_position, player.rotation.y,
		player.aim_pitch(), fire, player.get_aim_target(),
		player.network_rotation())

func _mirror_roster() -> MatchRules:
	# Mirror the server roster into a local MatchRules so the HUD
	# (standings, colorboard, palette) works unchanged online. Mirror ids
	# are PINNED to the server's: free-running ids drift after removals
	# and _sync_roster then re-adds rows as duplicates (author: duplicate
	# "P2" rows on the results screen).
	var mirror := MatchRules.new(config)
	for row in Net.roster:
		if bool(row.get("spectator", false)):
			continue
		var state := mirror.add_player_with_color(
			String(row.get("name", "?")), int(row.get("color", -1)),
			bool(row.get("bot", false)), int(row.get("id", -1)))
		if state != null:
			state.display_name = String(row.get("name", "?"))
			state.head_style = BotCustomization.normalize_head(
				String(row.get("head", BotCustomization.DEFAULT_HEAD)))
			state.body_style = BotCustomization.normalize_body(
				String(row.get("body", BotCustomization.DEFAULT_BODY)))
			state.total_score = int(row.get("total_score", 0))
	return mirror

func _my_state() -> PlayerState:
	for row in Net.roster:
		if int(row.get("ws", -2)) == Net.my_ws_id:
			return rules.player_by_id(int(row.get("id", -1)))
	return null

func _my_id() -> int:
	var state := _my_state()
	return state.id if state != null else -1

## Keep the mirror rules in step with roster broadcasts: the client scene
## can start before the match-start roster (with its bot fill) arrives.
func _sync_roster() -> void:
	var seen := {}
	for row in Net.roster:
		if bool(row.get("spectator", false)):
			continue
		var id := int(row.get("id", -1))
		seen[id] = true
		var head_style := BotCustomization.normalize_head(
			String(row.get("head", BotCustomization.DEFAULT_HEAD)))
		var body_style := BotCustomization.normalize_body(
			String(row.get("body", BotCustomization.DEFAULT_BODY)))
		var total_score := int(row.get("total_score", 0))
		var existing := rules.player_by_id(id)
		if existing == null:
			var st := rules.add_player_with_color(
				String(row.get("name", "?")), int(row.get("color", -1)),
				bool(row.get("bot", false)), id)
			if st != null:
				st.display_name = String(row.get("name", "?"))
				st.head_style = head_style
				st.body_style = body_style
				st.total_score = total_score
				existing = st
		if existing != null:
			var style_changed := existing.head_style != head_style \
				or existing.body_style != body_style
			existing.head_style = head_style
			existing.body_style = body_style
			existing.total_score = total_score
			if style_changed:
				_apply_roster_style(id, head_style, body_style)
	for p in rules.players.duplicate():
		if not seen.has(p.id):
			rules.remove_player(p)
	# Colours follow the server roster (starting colours return on
	# return-to-lobby; mid-match paints come via PAINT events). During the
	# results screen the FINAL colours win: the match-over roster broadcast
	# carries next round's starting colours and must not repaint the results.
	if _match_over:
		return
	var color_map := {}
	for row in Net.roster:
		color_map[int(row.get("id", -1))] = int(row.get("color", -1))
	rules.reset_colors(color_map)

## Apply a roster style update to a live model (local or remote proxy).
func _apply_roster_style(id: int, head_style: String, body_style: String) -> void:
	if id == _my_id():
		if player != null and player.model != null:
			player.model.set_customization(head_style, body_style, id)
	elif _remote_nodes.has(id):
		var entry: Dictionary = _remote_nodes[id]
		var m = entry.get("model")
		if m != null:
			(m as PlayerModel).set_customization(head_style, body_style, id)

func _setup_online() -> void:
	Net.message.connect(_on_net_message)
	Net.disconnected.connect(_on_net_disconnected)
	for row in Net.roster:
		if bool(row.get("spectator", false)):
			continue
		if int(row.get("ws", -2)) != Net.my_ws_id:
			_add_remote(row)
	if not Net.powerups.is_empty():
		_apply_powerups(Net.powerups)

## Our assigned spawn from the server roster row (fair spawns, v0.8.0).
func _my_spawn() -> Vector3:
	for row in Net.roster:
		if int(row.get("ws", -2)) == Net.my_ws_id:
			var s: Array = row.get("spawn", [])
			if s.size() == 3:
				return Vector3(float(s[0]), float(s[1]), float(s[2]))
	return map_info.get("player_spawn", Vector3(0, 0.2, 0))

func _add_remote(row: Dictionary) -> void:
	var id := int(row.get("id", -1))
	if _remote_nodes.has(id):
		return
	var proxy := RemotePlayer.new()
	proxy.name = "Remote%d" % id
	# Server-assigned fair spawn rides in the roster row (v0.8.0).
	var s: Array = row.get("spawn", [])
	if s.size() == 3:
		proxy.position = Vector3(float(s[0]), float(s[1]), float(s[2]))
	else:
		var spawns: Array = map_info.get("spawns", [])
		if not spawns.is_empty():
			proxy.position = spawns[id % spawns.size()]
	add_child(proxy)
	# Visual-only on clients: a colliding proxy next to the local body
	# meant depenetration could launch players through the map (author
	# reports, twice). Hits resolve on the server, not here.
	proxy.collision_layer = 0
	var model := PlayerModel.new()
	model.name = "Model"
	proxy.add_child(model)
	var color_idx := int(row.get("color", 0))
	model.set_color(rules.palette_color(color_idx))
	model.set_customization(
		BotCustomization.normalize_head(String(row.get("head",
			BotCustomization.DEFAULT_HEAD))),
		BotCustomization.normalize_body(String(row.get("body",
			BotCustomization.DEFAULT_BODY))), id)
	var interp = RemoteInterpolator.new()
	interp.delay_ms = INTERP_DELAY_MS
	interp.max_extrapolation_ms = MAX_EXTRAPOLATION_MS
	_remote_nodes[id] = {"proxy": proxy, "model": model,
		"interp": interp, "color": color_idx}
	_apply_remote_effect_visual(id)

func _on_net_message(msg: Dictionary) -> void:
	match String(msg.get("t", "")):
		Protocol.ROSTER:
			_sync_roster()
		Protocol.LOBBY_STATE:
			pass
		Protocol.STATE:
			time_remaining = int(msg.get("remaining", -1))
			# After MATCH_OVER the mirror/live models carry final colours;
			# never let a late state frame repaint them with next round's
			# starting palette.
			if not _match_over:
				_apply_state(msg.get("players", []))
		Protocol.COUNTDOWN:
			if bool(msg.get("results", false)) and _match_over and hud != null:
				hud.set_results_auto_ready_seconds(int(msg.get("seconds", 0)))
		Protocol.PAINT:
			_apply_paint(msg)
		Protocol.BALL:
			_spawn_cosmetic_ball(msg)
		Protocol.PROP_PAINT:
			_apply_prop_paint(msg)
		Protocol.POWERUPS:
			_apply_powerups(msg)
		Protocol.MATCH_OVER:
			if not GameFlow.spectator:
				_on_match_over(msg)
		Protocol.START:
			if GameFlow.spectator:
				GameFlow.spectator = false
				GameFlow.map_id = String(msg.get("map_id", GameFlow.map_id))
				get_tree().call_deferred("change_scene_to_file",
					"res://scenes/game.tscn")
		Protocol.SHUT_DOWN, Protocol.LOBBY:
			# Server re-opened the lobby (or closed the match): leave the
			# game scene; the menu's online popup picks the connection
			# back up.
			_back_to_menu()

func _apply_remote_sample(entry: Dictionary, sample: Dictionary) -> void:
	if sample.is_empty():
		return
	var rot: Quaternion = sample.get("rot", Quaternion.IDENTITY)
	entry.proxy.global_transform = Transform3D(Basis(rot), sample.pos)
	if entry.get("model") != null:
		(entry.model as PlayerModel).set_aim_pitch(float(sample.pitch))

func _apply_state(players: Array) -> void:
	if _match_over:
		return
	var now_ms := float(Time.get_ticks_msec())
	for row in players:
		var id := int(row.get("id", -1))
		if id == _my_id():
			continue
		if not _remote_nodes.has(id):
			_add_remote(row)
		var entry: Dictionary = _remote_nodes[id]
		var col := int(row.get("color", entry.get("color", 0)))
		if col != int(entry.get("color", col)):
			entry.color = col
			var m = entry.get("model")
			if m != null:
				(m as PlayerModel).set_color(rules.palette_color(col))
		# Bots broadcast the PlayerState id they are currently targeting.
		# Show the lock-on red eye for any bot with a live target.
		var target_id := int(row.get("target_id", -1))
		entry["target_id"] = target_id
		if entry.get("model") != null:
			(entry.model as PlayerModel).set_eye_targeting(target_id >= 0)
		var pos: Array = row.get("pos", [])
		if pos.size() != 3:
			continue
		var p := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		var yaw := float(row.get("yaw", 0.0))
		var pitch := float(row.get("pitch", 0.0))
		var rot := Quaternion.IDENTITY
		var qarr: Array = row.get("quat", [])
		if qarr.size() == 4:
			var q := Quaternion(float(qarr[0]), float(qarr[1]),
				float(qarr[2]), float(qarr[3]))
			if q.length_squared() > 0.001:
				rot = q.normalized()
		var interp = entry.interp
		var was_empty: bool = interp.empty()
		interp.push(p, yaw, pitch, now_ms, rot)
		if was_empty:
			_apply_remote_sample(entry, interp.sample(now_ms))

func _process_remote_interpolation() -> void:
	if _remote_nodes.is_empty():
		return
	var now_ms := float(Time.get_ticks_msec())
	for id in _remote_nodes.keys():
		var entry: Dictionary = _remote_nodes[id]
		var interp = entry.get("interp")
		if interp == null:
			continue
		var s: Dictionary = interp.sample(now_ms)
		if not s.is_empty():
			_apply_remote_sample(entry, s)

## Server-authoritative prop tint echo (v0.9.0): the local ball already
## tinted instantly for feel; this line is the truth every mirror shares.
func _apply_prop_paint(msg: Dictionary) -> void:
	var pid := int(msg.get("id", -1))
	var props: Array = map_info.get("props", [])
	if pid < 0 or pid >= props.size():
		return
	props[pid].take_paint(rules.palette_color(int(msg.get("color", 0))))

func _apply_paint(msg: Dictionary) -> void:
	var victim_id := int(msg.get("victim_id", -1))
	var new_color := int(msg.get("new_color", -1))
	var shooter_ws := int(msg.get("shooter", -1))
	var shooter_id := int(msg.get("shooter_id", -1))
	if shooter_id < 0:
		for row in Net.roster:
			if int(row.get("ws", -2)) == shooter_ws:
				shooter_id = int(row.get("id", -1))
				break
	rules.mirror_paint(shooter_id, victim_id, new_color,
		int(msg.get("points", 0)),
		int(msg.get("shooter_score", -1)),
		int(msg.get("victim_score", -1)),
		int(msg.get("shooter_streak", -1)),
		int(msg.get("victim_streak", -1)),
		int(msg.get("shooter_paints", -1)))
	# Cosmetic confirmation: splat at the victim's rendered spot so a
	# landed hit reads on every screen (the recolor alone is easy to
	# miss at range). Same-colour shots stay no-ops by rule, so no
	# splat there.
	var victim_pos := Vector3.ZERO
	if victim_id == _my_id() and player != null:
		victim_pos = player.global_position + Vector3(0, 1.0, 0)
	elif _remote_nodes.has(victim_id):
		victim_pos = _remote_nodes[victim_id].proxy.global_position \
			+ Vector3(0, 1.0, 0)
	if victim_pos != Vector3.ZERO:
		var from := victim_pos
		if shooter_id != -1 and _remote_nodes.has(shooter_id):
			from = _remote_nodes[shooter_id].proxy.global_position \
				+ Vector3(0, 1.0, 0)
		elif player != null:
			from = player.global_position + Vector3(0, 1.0, 0)
		var travel := victim_pos - from
		travel.y = 0.0
		var normal := travel.normalized() if travel.length_squared() > 0.001 \
			else Vector3(0, 0, 1)
		Splat.spawn(get_tree().current_scene, victim_pos, normal,
			rules.palette_color(new_color), 0.7, travel)
	if victim_id == _my_id():
		if player != null:
			player.on_painted({"valid": true,
				"old_color": int(msg.get("old_color", -1)),
				"new_color": new_color})
	elif _remote_nodes.has(victim_id):
		var old_entry_col := int(_remote_nodes[victim_id].get("color", -1))
		_remote_nodes[victim_id].color = new_color
		var rmodel = _remote_nodes[victim_id].get("model")
		if rmodel != null:
			var old_col := int(msg.get("old_color", old_entry_col))
			if old_col < 0:
				old_col = old_entry_col
			if old_col < 0:
				old_col = new_color
			(rmodel as PlayerModel).play_hit_impact(
				rules.palette_color(old_col),
				rules.palette_color(new_color),
				config.paint_lock_seconds)

func _spawn_cosmetic_ball(msg: Dictionary) -> void:
	# The shooter already flies its own local cosmetic ball for instant
	# feedback; rendering the server's broadcast of its own shot too would
	# double every shot on the shooter's screen.
	if int(msg.get("shooter_ws", -2)) == Net.my_ws_id:
		return
	var pos: Array = msg.get("pos", [])
	var dir: Array = msg.get("dir", [])
	if pos.size() < 3 or dir.size() < 3:
		return
	var ball := Paintball.new()
	# Cosmetic only: no owner/state/rules, so it splats but cannot resolve
	# hits (the server is the authority).
	# paint_color MUST be set before add_child: Paintball._ready builds
	# the visual material from it, so a late assignment renders white.
	var col_val: Variant = msg.get("color", 0)
	if col_val is Array and (col_val as Array).size() >= 3:
		ball.paint_color = Color(float(col_val[0]), float(col_val[1]),
			float(col_val[2]))
	else:
		ball.paint_color = rules.palette_color(int(col_val))
	ball.linear_velocity = Vector3(float(dir[0]), float(dir[1]),
		float(dir[2])) * config.player_throw_force
	ball.position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	add_child(ball)

func _apply_powerups(msg: Dictionary) -> void:
	_sync_local_powerup_effect(msg.get("effects", []))
	_sync_online_pickups(msg.get("pickups", []))
	_sync_remote_effects(msg.get("effects", []))

func _sync_remote_effects(rows: Array) -> void:
	var seen := {}
	for row in rows:
		var id := int(row.get("id", -1))
		if id < 0 or id == _my_id():
			continue
		seen[id] = true
		_remote_effects[id] = PowerUpEffect.type_from_index(
			int(row.get("type", 0)))
	for id in _remote_effects.keys():
		if not seen.has(id):
			_remote_effects.erase(id)
	for id in _remote_nodes.keys():
		_apply_remote_effect_visual(id)

func _apply_remote_effect_visual(id: int) -> void:
	var entry: Dictionary = _remote_nodes.get(id, {})
	if entry.is_empty():
		return
	var model = entry.get("model")
	if model == null:
		return
	(model as PlayerModel).set_kamikaze(
		String(_remote_effects.get(id, "")) == PowerUpEffect.TYPE_KAMIKAZE)

func _update_remote_trails() -> void:
	if not GameFlow.online or _remote_nodes.is_empty():
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var now := Time.get_ticks_msec()
	for id in _remote_nodes.keys():
		var entry: Dictionary = _remote_nodes[id]
		if String(_remote_effects.get(id, "")) != PowerUpEffect.TYPE_KAMIKAZE:
			entry.erase("trail_last")
			continue
		if now - int(entry.get("trail_at", 0)) < 45:
			continue
		var proxy: Node3D = entry.get("proxy")
		if proxy == null or not is_instance_valid(proxy):
			continue
		var from := proxy.global_position + Vector3.UP * 0.35
		var query := PhysicsRayQueryParameters3D.create(from,
			from + Vector3.DOWN * 1.2, 1)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var pos: Vector3 = hit.position
		if entry.has("trail_last") \
				and pos.distance_to(entry.trail_last) < config.kamikaze_trail_spacing:
			continue
		var col := rules.palette_color(int(entry.get("color", 0)))
		Splat.spawn(scene, pos, hit.normal, col, 0.64, Vector3.ZERO)
		entry["trail_last"] = pos
		entry["trail_at"] = now

func _sync_local_powerup_effect(rows: Array) -> void:
	if not GameFlow.online or player == null or player.thrower == null:
		return
	var thr := player.thrower
	var my_row := {}
	for row in rows:
		if int(row.get("ws", -2)) == Net.my_ws_id:
			my_row = row
			break
	if my_row.is_empty():
		if thr.active_effect != null:
			thr.clear_effect()
		return
	var ptype := PowerUpEffect.type_from_index(int(my_row.get("type", 0)))
	var eff: PowerUpEffect = thr.active_effect
	var fresh := eff == null or eff.type != ptype
	if fresh:
		eff = PowerUpEffect.create(ptype, config)
		player.apply_powerup(eff)
		if not GameFlow.spectator and not _match_over:
			Sound.play_at("pickup", player.global_position, -4.0, 1.0, 7.0)
			var scene := get_tree().current_scene
			if scene != null:
				Splat.spawn_burst(scene,
					player.global_position + Vector3(0, 1.0, 0), Vector3.UP,
					PowerUpPickup.TYPE_COLORS.get(ptype, Color.WHITE))
	eff.duration_remaining = float(my_row.get("duration", eff.duration_remaining))
	eff.shots_remaining = int(my_row.get("shots", eff.shots_remaining))
	eff.exhausted = bool(my_row.get("exhausted", eff.exhausted))

func _sync_online_pickups(rows: Array) -> void:
	var points: Array = map_info.get("powerup_points", [])
	var seen := {}
	for row in rows:
		var idx := int(row.get("index", -1))
		if idx < 0 or idx >= points.size():
			continue
		seen[idx] = true
		if not bool(row.get("active", false)):
			if _online_pickups.has(idx):
				var old = _online_pickups[idx]
				if is_instance_valid(old):
					old.queue_free()
				_online_pickups.erase(idx)
			continue
		var ptype := PowerUpEffect.type_from_index(int(row.get("type", 0)))
		if _online_pickups.has(idx):
			var existing = _online_pickups[idx]
			if is_instance_valid(existing) and existing.powerup_type == ptype:
				continue
			if is_instance_valid(existing):
				existing.queue_free()
			_online_pickups.erase(idx)
		var pickup := PowerUpPickup.new()
		pickup.name = "PowerUpPad%d" % idx
		pickup.mirror_only = true
		pickup.powerup_type = ptype
		pickup.position = points[idx]
		add_child(pickup)
		_online_pickups[idx] = pickup
	for idx in _online_pickups.keys():
		if not seen.has(idx):
			var old = _online_pickups[idx]
			if is_instance_valid(old):
				old.queue_free()
			_online_pickups.erase(idx)

func _clear_online_pickups() -> void:
	for idx in _online_pickups.keys():
		var n = _online_pickups[idx]
		if is_instance_valid(n):
			n.queue_free()
	_online_pickups.clear()

func _on_net_disconnected() -> void:
	_back_to_menu()

## Authoritative match end (server broadcast): show the results screen
## from the server's standings, not from mirror convergence.
func _on_match_over(msg: Dictionary) -> void:
	if _match_over:
		return
	_match_over = true
	_clear_online_pickups()
	if player != null and player.thrower != null:
		player.thrower.clear_effect()
	var states := {}
	var winner_state = null
	for row in msg.get("standings", []):
		var st := PlayerState.new(int(row.get("id", -1)),
			String(row.get("name", "?")), false)
		st.color_index = int(row.get("color", 0))
		st.score = int(row.get("score", 0))
		st.total_score = int(row.get("total_score", 0))
		states[int(row.get("id", -1))] = st
		if int(row.get("id", -2)) == int(msg.get("winner", -2)):
			winner_state = st
	var standings := []
	for row in msg.get("standings", []):
		standings.append(states[int(row.get("id", -1))])
	# Apply final authoritative colours/scores to the mirror so the live
	# colour pie and history's final sample show the end-of-match state.
	for row in msg.get("standings", []):
		var state := rules.player_by_id(int(row.get("id", -1)))
		if state != null:
			state.color_index = int(row.get("color", state.color_index))
			state.score = int(row.get("score", state.score))
			state.total_score = int(row.get("total_score", state.total_score))
	rules.reset_colors({})
	_dist_history.append(rules.color_counts())
	# Results rows compare by object identity in the HUD, so the local
	# player must be the exact standings object, not the stale mirror one.
	var local_state = states.get(_my_id())
	hud._update_colorboard()
	hud._update_scoreboard()
	hud.show_results(standings, winner_state, local_state, _dist_history,
		int(msg.get("auto_ready_seconds", 0)))
	_set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

## Single safe exit path for results buttons and server/network bounces.
## Deferred so it never swaps scenes re-entrantly from inside a net poll or
## button signal, and guarded so a server LOBBY arriving while the results
## scene is already leaving cannot trigger a second transition.
func leave_to_menu(disconnect := false) -> void:
	if _leaving:
		return
	_leaving = true
	Sound.stop_ambient()
	GameFlow.online = false
	GameFlow.spectator = false
	if disconnect:
		if Net.is_client_hosting():
			Net.request_host_stop()
		if Net.is_open():
			Net.close()
	get_tree().call_deferred("change_scene_to_file", "res://scenes/menu.tscn")

func _back_to_menu() -> void:
	leave_to_menu(false)
