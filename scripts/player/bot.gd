class_name Bot
extends Player
## Server-owned bot (ADR-0009). Vision / track / follow AI ported from the
## reference build's TrackPlayer, with combat sharing the player's 3 s
## cooldown (ADR-0006).
##
## Behaviour:
##  - Acquire a visible, different-colour target within tracking range and
##    the forward-facing 170-degree FOV; prefer the highest score, then human
##    targets on ties, then the less-crowded/closer target.
##  - Track: face the target at `bot_tracking_speed`; follow until
##    `bot_min_follow_range`, then orbit-strafe while shooting (or close in
##    when line of sight is blocked).
##  - Fire on cooldown when the target has line of sight, after the initial
##    `bot_initial_fire_delay` grace period at match start.
##  - Search actively when no target is visible: patrol nav points across the
##    map while sweeping the facing through 360 degrees; re-acquire after
##    `bot_reacquire_delay`.

const HOP_CHANCE_PER_SECOND := 0.15
const LOS_EYE_HEIGHT := 0.95
const TARGET_CHEST_HEIGHT := 0.75
const SEARCH_SCAN_SPEED := 1.4       # rad/s while actively searching
const SEARCH_MIN_DISTANCE := 8.0
const SEARCH_REPICK_MIN := 4.0
const SEARCH_REPICK_MAX := 7.0
## Vertical cost makes a ground node cheaper than a node on a platform above
## even when the platform node is closer in raw 3D distance. This is what
## lets bots find ramps on multi-level maps like Ascent Spire.
const NAV_LAYER_WEIGHT := 4.0

var _target_node: Node3D = null
var _reacquire_timer := 0.0
var _retarget_timer := 0.0
var _flee_timer := 0.0
var _flee_from: Node3D = null
var _flee_goal := Vector3.ZERO
var _ai_wish_direction := Vector3.ZERO
var _ai_wants_jump := false
var _wander_direction := Vector3.ZERO
var _wander_timer := 0.0
var _wander_goal := Vector3.ZERO
var _search_scan_dir := 1.0
var _strafe_sign := 1.0
## Seconds remaining before this bot may fire (match-start grace period).
var _fire_delay := 0.0

## Optional map nav graph (waypoint nodes + undirected edges) for structured
## maps (rooms/corridors, warehouse aisles, multi-floor ramps).
var _nav_nodes: Array = []
var _nav_edges: Array = []
var _nav_adj: Array = []
var _nav_path: Array = []
var _nav_repath := 0.0
var _nav_goal := Vector3.ZERO

func setup(state: PlayerState, match_rules: MatchRules, cfg: GameConfig) -> void:
	super.setup(state, match_rules, cfg)
	if thrower != null:
		thrower.force_override = cfg.bot_throw_force
		thrower.up_force_override = cfg.bot_throw_up_force
	var variant := state.id if state != null else 0
	_search_scan_dir = 1.0 if variant % 2 == 0 else -1.0
	_strafe_sign = 1.0 if variant % 2 == 0 else -1.0
	reset_for_match()

## Start a fresh fire-delay window. Called on spawn and by the server when a
## new round starts with reused bot nodes.
func reset_for_match() -> void:
	_fire_delay = maxf(0.0, config.bot_initial_fire_delay) \
		if config != null else 0.0

func fire_delay_remaining() -> float:
	return _fire_delay

func set_nav_graph(nodes: Array, edges: Array) -> void:
	_nav_nodes = nodes.duplicate()
	_nav_edges = edges.duplicate(true)
	_nav_adj = []
	for i in _nav_nodes.size():
		_nav_adj.append([])
	for e in _nav_edges:
		var a := int(e[0])
		var b := int(e[1])
		if a >= 0 and b >= 0 and a < _nav_nodes.size() and b < _nav_nodes.size():
			_nav_adj[a].append(b)
			_nav_adj[b].append(a)
	_nav_path.clear()

func _has_nav() -> bool:
	return not _nav_nodes.is_empty() and not _nav_adj.is_empty()

## Straight-line reachability on foot (same elevation + unobstructed world).
func _can_direct_to(target_pos: Vector3) -> bool:
	if absf(target_pos.y - global_position.y) > 1.15:
		return false
	var space := get_world_3d().direct_space_state
	if space == null:
		return true
	var from := global_position + Vector3(0, 0.55, 0)
	var to := target_pos + Vector3(0, 0.55, 0)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.exclude = [get_rid()]
	return space.intersect_ray(query).is_empty()

func _nearest_nav_node(pos: Vector3) -> int:
	# Prefer a node on the same floor band. This is essential on stacked
	# platforms: a node directly above the bot can be far closer in raw 3D
	# distance than the real same-level waypoint, and choosing it made bots
	# walk under the platform instead of taking a ramp.
	var best_same := -1
	var best_same_h := INF
	var best_fallback := -1
	var best_cost := INF
	for i in _nav_nodes.size():
		var n: Vector3 = _nav_nodes[i]
		var dx := n.x - pos.x
		var dz := n.z - pos.z
		var horizontal := Vector2(dx, dz).length()
		var dy := absf(n.y - pos.y)
		if dy <= 0.9 and horizontal < best_same_h:
			best_same_h = horizontal
			best_same = i
		var cost := horizontal + dy * NAV_LAYER_WEIGHT
		if cost < best_cost:
			best_cost = cost
			best_fallback = i
	return best_same if best_same >= 0 else best_fallback

## Server/client target introspection: "players" group covers Player bodies,
## while "player_targets" also includes RemotePlayer proxies (human clients
## on the server). Bot target selection uses only active match states.
func get_target_node() -> Node3D:
	return _target_node

func get_target_id() -> int:
	var state := _target_state(_target_node)
	return int(state.id) if state != null else -1

func _target_state(node: Node3D) -> PlayerState:
	if node == null or not is_instance_valid(node):
		return null
	var state = node.get("player_state")
	if state is PlayerState:
		return state as PlayerState
	return null

func _all_target_nodes() -> Array:
	if is_inside_tree():
		var grouped := get_tree().get_nodes_in_group("player_targets")
		if not grouped.is_empty():
			return grouped
	return get_tree().get_nodes_in_group("players")

func _set_target(node: Node3D) -> void:
	if _target_node == node:
		return
	_target_node = node
	if model != null:
		model.set_eye_targeting(node != null)
	_retarget_timer = config.bot_target_refresh if config != null else 0.8

func _target_is_valid(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node == self:
		return false
	var state := _target_state(node)
	if state == null or player_state == null:
		return false
	if state.color_index == player_state.color_index:
		return false
	if global_position.distance_to(node.global_position) \
			> config.bot_tracking_range * 1.5:
		return false
	return true

func _target_visible(node: Node3D) -> bool:
	if not _target_is_valid(node):
		return false
	var to_other := node.global_position - global_position
	to_other.y = 0.0
	if to_other.length_squared() < 0.0001:
		return false
	if not _in_fov(to_other.normalized()):
		return false
	return _has_line_of_sight(
		node.global_position + Vector3(0, LOS_EYE_HEIGHT, 0))

func _bot_crowd_count(node: Node3D) -> int:
	var count := 0
	for other in _all_target_nodes():
		if other is Bot and other != self and other.get_target_node() == node:
			count += 1
	return count

func _horizontal_distance(node: Node3D) -> float:
	var d := node.global_position - global_position
	d.y = 0.0
	return d.length()

func _crowd_adjusted_distance(node: Node3D, dist: float) -> float:
	return dist * (1.0 + config.bot_target_crowd_penalty
		* float(_bot_crowd_count(node)))

## Highest score wins. Equal scores prefer a human target (previous
## requirement), then the less-crowded/closer target. Current-target
## stickiness is applied only inside that distance tie-break.
func _is_better_target(cand: Node3D, cstate: PlayerState, cdist: float,
		best: Node3D, bstate: PlayerState, bdist: float) -> bool:
	if cstate.score != bstate.score:
		return cstate.score > bstate.score
	if cstate.is_bot != bstate.is_bot:
		return not cstate.is_bot
	var cs := _crowd_adjusted_distance(cand, cdist)
	var bs := _crowd_adjusted_distance(best, bdist)
	return cs < bs

func _find_nav_path(from_pos: Vector3, goal_pos: Vector3) -> Array:
	if not _has_nav():
		return []
	var start_i := _nearest_nav_node(from_pos)
	var goal_i := _nearest_nav_node(goal_pos)
	if start_i < 0 or goal_i < 0:
		return []
	if start_i == goal_i:
		if absf(goal_pos.y - (from_pos.y)) < 1.2 \
				and from_pos.distance_to(goal_pos) > 0.8:
			return [goal_pos]
		return []
	var n := _nav_nodes.size()
	var parent := []
	parent.resize(n)
	parent.fill(-2)
	var queue: Array = [start_i]
	parent[start_i] = -1
	var head := 0
	while head < queue.size():
		var cur := int(queue[head])
		head += 1
		if cur == goal_i:
			break
		for nb in _nav_adj[cur]:
			if int(parent[int(nb)]) == -2:
				parent[int(nb)] = cur
				queue.append(int(nb))
	if int(parent[goal_i]) == -2:
		return []
	var rev: Array = []
	var c := goal_i
	while c != start_i and c >= 0:
		rev.push_front(_nav_nodes[c])
		c = int(parent[c])
	# If the bot is offset from its nearest waypoint (spawn jitter, combat
	# drift), walk back to the waypoint centre before taking the next edge so
	# diagonal shortcuts never clip a stack/room corner.
	var start_n: Vector3 = _nav_nodes[start_i]
	var off := Vector2(from_pos.x - start_n.x, from_pos.z - start_n.z)
	if off.length() > 0.45 and absf(from_pos.y - start_n.y) < 1.35:
		rev.push_front(start_n)
	return rev

func _nav_direction_to(goal: Vector3, delta: float) -> Vector3:
	var flat_goal := Vector3(goal.x - global_position.x, 0.0,
		goal.z - global_position.z)
	# Keep the active route while the goal is essentially unchanged. A timed
	# repath from mid-ramp could pick the ramp's bottom node as the nearest
	# layer node and send the bot back down/behind itself.
	if _nav_path.is_empty() or _nav_goal.distance_to(goal) > 2.5:
		_nav_path = _find_nav_path(global_position, goal)
		_nav_goal = goal
	while not _nav_path.is_empty():
		var wp: Vector3 = _nav_path[0]
		var flat := Vector3(wp.x - global_position.x, 0.0, wp.z - global_position.z)
		if flat.length() < 0.85 and absf(wp.y - global_position.y) < 1.35:
			_nav_path.pop_front()
			continue
		if flat.length_squared() > 0.0001:
			return flat.normalized()
		# Directly below/above the waypoint: fall through to the next
		# path node or use the unstick helper instead of standing still.
		_nav_path.pop_front()
	# Fallback: steer directly at the goal (unstick handles obstructions).
	if flat_goal.length_squared() < 0.0001:
		return Vector3.ZERO
	return flat_goal.normalized()

## Last seen target position (for seeking through lost line of sight).
var _last_seen_pos := Vector3.ZERO
var _last_seen_age := 1e9

## Stuck detection + unstick: the ship deck's rooms and corners trap bots
## whose wish points into a wall (the reference build's open map never did).
## When a bot wants to move but barely does, it commits to a random escape
## direction for a moment.
const STUCK_CHECK_INTERVAL := 0.5
const STUCK_MOVE_THRESHOLD := 0.15
var _stuck_check_timer := 0.0
var _stuck_check_pos := Vector3.ZERO
var _unstick_dir := Vector3.ZERO
var _unstick_timer := 0.0

func _physics_process(delta: float) -> void:
	_ai_think(delta)
	_movement_tick(delta)  # inherited flow; hooks dispatch to Bot's overrides
	_update_kamikaze_visuals(delta)

# --- movement hooks (override PlayerController's input-driven versions) ----

func _get_wish_direction() -> Vector3:
	return _ai_wish_direction

## Magnetic bots keep following their AI direction projected onto the
## contact plane instead of reading human WASD/camera input.
func _get_magnetic_wish_direction(normal: Vector3) -> Vector3:
	var wish := _ai_wish_direction - normal * _ai_wish_direction.dot(normal)
	if wish.length_squared() < 0.0001:
		return Vector3.ZERO
	return wish.normalized()

func _wants_jump() -> bool:
	return _ai_wants_jump

# --------------------------------------------------------------------- AI ---

func _ai_think(delta: float) -> void:
	_ai_wants_jump = false
	if _fire_delay > 0.0:
		_fire_delay = maxf(0.0, _fire_delay - delta)
	_validate_target()
	if _flee_timer > 0.0:
		_flee_timer -= delta
		if _flee_timer > 0.0:
			_flee(delta)
			_apply_separation()
			_apply_unstick(delta)
			return
		_flee_from = null
		_flee_goal = Vector3.ZERO
	# If another bot is targeting us, attack back when we can see it and
	# otherwise break line of sight / run to a far nav node.
	_react_to_incoming()
	if _flee_timer > 0.0:
		_flee(delta)
		_apply_separation()
		_apply_unstick(delta)
		return
	if _target_node == null:
		_reacquire_timer -= delta
		if _reacquire_timer <= 0.0:
			_try_acquire_target()
	else:
		_retarget_timer -= delta
		if _retarget_timer <= 0.0:
			_try_acquire_target()

	if _target_node != null:
		_track_and_follow(delta)
		_maybe_fire()
	else:
		_wander(delta)
		_apply_search_scan(delta)
	_apply_separation()
	_apply_unstick(delta)

func _validate_target() -> void:
	if _target_node == null:
		return
	if not _target_is_valid(_target_node):
		_lose_target()

func _lose_target() -> void:
	_set_target(null)
	_reacquire_timer = config.bot_reacquire_delay
	if model != null:
		model.reset_eye()

func _try_acquire_target() -> void:
	if player_state == null:
		return
	var current := _target_node
	var best: Node3D = null
	var best_state: PlayerState = null
	var best_dist := INF
	if current != null and _target_visible(current):
		best = current
		best_state = _target_state(current)
		best_dist = _horizontal_distance(current)
	for node in _all_target_nodes():
		var other := node as Node3D
		if other == null or other == self or other == current:
			continue
		var state := _target_state(other)
		if state == null or state.color_index == player_state.color_index:
			continue
		if not _target_visible(other):
			continue
		var dist := _horizontal_distance(other)
		if best == null:
			best = other
			best_state = state
			best_dist = dist
			continue
		var best_for_compare := best_dist
		if best == current:
			best_for_compare *= config.bot_target_stickiness
		if _is_better_target(other, state, dist, best, best_state,
				best_for_compare):
			best = other
			best_state = state
			best_dist = dist
	if best != null:
		_set_target(best)
	elif current != null and not _target_is_valid(current):
		_lose_target()

func _incoming_bot_attacker() -> Node3D:
	var best: Node3D = null
	var best_dist := INF
	for node in _all_target_nodes():
		if not (node is Bot) or node == self:
			continue
		if not node.has_method("get_target_node"):
			continue
		if node.get_target_node() != self:
			continue
		var d := global_position.distance_to(node.global_position)
		if d < best_dist:
			best_dist = d
			best = node
	return best

func _react_to_incoming() -> void:
	var attacker := _incoming_bot_attacker()
	if attacker == null:
		return
	# Visible attacker: turn and fight back (and prioritise it over the
	# previous target). No line of sight: flee to a far nav node.
	if _has_line_of_sight(attacker.global_position
			+ Vector3(0, LOS_EYE_HEIGHT, 0)):
		_set_target(attacker)
		_retarget_timer = config.bot_target_refresh
		_flee_timer = 0.0
		_flee_from = null
	else:
		_begin_flee(attacker)

func _begin_flee(attacker: Node3D) -> void:
	_flee_from = attacker
	_flee_timer = maxf(0.5, config.bot_flee_seconds)
	_flee_goal = _choose_flee_goal(attacker)
	_nav_path.clear()
	_set_target(null)
	_reacquire_timer = config.bot_reacquire_delay

func _choose_flee_goal(attacker: Node3D) -> Vector3:
	var away := global_position - attacker.global_position
	away.y = 0.0
	if away.length_squared() < 0.0001:
		away = Vector3.FORWARD
	away = away.normalized()
	if not _has_nav():
		return global_position + away * 8.0
	var best := Vector3.ZERO
	var best_score := -INF
	for raw in _nav_nodes:
		var node: Vector3 = raw
		if absf(node.y - global_position.y) > 1.2:
			continue
		var near := Vector2(node.x - global_position.x,
			node.z - global_position.z).length()
		if near < 2.0:
			continue
		var far := Vector2(node.x - attacker.global_position.x,
			node.z - attacker.global_position.z).length()
		var score := far - near * 0.2
		if score > best_score:
			best_score = score
			best = node
	if best == Vector3.ZERO:
		return global_position + away * 8.0
	return best

func _flee(delta: float) -> void:
	var from := _flee_from
	if from == null or not is_instance_valid(from):
		_flee_timer = 0.0
		return
	var wish := Vector3.ZERO
	if _has_nav():
		wish = _nav_direction_to(_flee_goal, delta)
	else:
		wish = global_position - from.global_position
		wish.y = 0.0
		if wish.length_squared() > 0.0001:
			wish = wish.normalized()
	if wish.length_squared() > 0.01:
		_ai_wish_direction = wish
		_face_direction(wish, config.bot_tracking_speed, delta)
	else:
		_ai_wish_direction = Vector3.ZERO

func _apply_separation() -> void:
	var sep := Vector3.ZERO
	var radius: float = config.bot_separation_radius
	if radius <= 0.01:
		return
	for node in _all_target_nodes():
		var other := node as Node3D
		if other == null or other == self:
			continue
		# Separate from other bots only. Pushing away from the human target
		# would prevent Kamikaze bots from ever reaching melee contact.
		if not (other is Bot):
			continue
		if absf(other.global_position.y - global_position.y) > 2.2:
			continue
		var d := global_position - other.global_position
		d.y = 0.0
		var dist := d.length()
		if dist <= 0.001 or dist >= radius:
			continue
		sep += (d / dist) * (1.0 - dist / radius)
	if sep.length_squared() < 0.0001:
		return
	var wish := _ai_wish_direction
	if wish.length_squared() < 0.0001:
		_ai_wish_direction = sep.limit_length(1.0) * config.bot_separation_strength
		return
	_ai_wish_direction = (wish.normalized()
		+ sep.limit_length(1.0) * config.bot_separation_strength).limit_length(1.0)

func _in_fov(direction: Vector3) -> bool:
	var facing := -global_transform.basis.z
	facing.y = 0.0
	if facing.length_squared() < 0.001:
		return false
	facing = facing.normalized()
	var half_fov := deg_to_rad(config.bot_field_of_view_degrees * 0.5)
	return facing.dot(direction) >= cos(half_fov) - 0.001

func _has_line_of_sight(target_point: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0, LOS_EYE_HEIGHT, 0), target_point, 1)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	return hit.is_empty()

func _track_and_follow(delta: float) -> void:
	var to_target3 := _target_node.global_position - global_position
	var vertical := absf(to_target3.y)
	var to_target := Vector3(to_target3.x, 0.0, to_target3.z)
	var dist := to_target.length()
	if dist > 0.001:
		var dir := to_target / dist
		_face_direction(dir, config.bot_tracking_speed, delta)
	var chest := _target_node.global_position + Vector3(0, TARGET_CHEST_HEIGHT, 0)
	if model != null:
		model.aim_eye(_target_node.global_position + Vector3(0, 1.0, 0))
		# Gun stalk pitches with the shot angle (visual parity with humans).
		var to_chest := chest - global_position
		model.set_aim_pitch(atan2(to_chest.y - 1.1,
			Vector2(to_chest.x, to_chest.z).length()))
	_last_seen_pos = _target_node.global_position
	_last_seen_age = 0.0
	# Kamikaze bots have no gun: close all the way in and bump. At range and
	# on the same tier with clear line of sight, orbit-strafe around the
	# target instead of standing frozen. If LOS is blocked, keep closing.
	var hold_range := 0.0 if is_kamikaze() else config.bot_min_follow_range
	var same_level := vertical <= 1.5
	if same_level and dist <= hold_range and dist > 0.001 \
			and _has_line_of_sight(chest):
		var tangent := Vector3(-to_target.z, 0.0, to_target.x) / dist
		_ai_wish_direction = tangent * _strafe_sign * config.bot_follow_speed
		return
	var direct := same_level and dist > 0.001 \
		and _can_direct_to(_target_node.global_position)
	if direct:
		_ai_wish_direction = (to_target / dist) * config.bot_follow_speed
		return
	if _has_nav():
		_ai_wish_direction = _nav_direction_to(_target_node.global_position,
			delta) * config.bot_follow_speed
	elif dist > 0.001:
		_ai_wish_direction = (to_target / dist) * config.bot_follow_speed
	else:
		_ai_wish_direction = Vector3.ZERO

func _face_direction(world_dir: Vector3, rate: float, delta: float) -> void:
	# Yaw so the node's forward (-Z basis) points along world_dir.
	var target_yaw := atan2(-world_dir.x, -world_dir.z)
	var diff := wrapf(target_yaw - rotation.y + PI, -PI, PI)
	rotation.y += clampf(diff, -rate * delta, rate * delta)

## Active search when no suitable target is visible. Movement goes to a
## recent last-seen position or patrols nav points across all tiers; facing
## sweeps 360 degrees independently so the 170-degree FOV sees all around.
func _wander(delta: float) -> void:
	_wander_timer -= delta
	_last_seen_age += delta
	if model != null:
		model.set_aim_pitch(0.0)  # no target: gun rests level
	if _has_nav():
		if _wander_timer <= 0.0 or _wander_goal == Vector3.ZERO:
			# Pick a random nav node, preferably across the map/tier and not
			# the same point we just searched.
			var pick: Vector3 = _nav_nodes[randi() % _nav_nodes.size()]
			for attempt in 6:
				var cand: Vector3 = _nav_nodes[randi() % _nav_nodes.size()]
				if cand.distance_to(global_position) > SEARCH_MIN_DISTANCE \
						and cand.distance_to(_wander_goal) > 2.0:
					pick = cand
					break
			_wander_goal = pick
			_wander_timer = randf_range(SEARCH_REPICK_MIN, SEARCH_REPICK_MAX)
		var goal := _wander_goal
		if _last_seen_age < config.bot_last_seen_expiry:
			goal = _last_seen_pos
		var wish := Vector3.ZERO
		var to_goal := Vector3(goal.x - global_position.x, 0.0,
			goal.z - global_position.z)
		if to_goal.length() > 1.2:
			if _can_direct_to(goal):
				wish = to_goal.normalized()
			else:
				wish = _nav_direction_to(goal, delta)
		_ai_wish_direction = wish
		if is_on_floor() and randf() < HOP_CHANCE_PER_SECOND * delta:
			_ai_wants_jump = true
		return
	if _wander_timer <= 0.0 or _wander_direction.length_squared() < 0.01:
		var angle := randf() * TAU
		_wander_direction = Vector3(cos(angle), 0.0, sin(angle))
		_wander_timer = randf_range(1.5, 4.0)

	var wish := _wander_direction
	if _last_seen_age < config.bot_last_seen_expiry:
		# Seek the last seen target position (rooms block sightlines).
		var to_pos := _last_seen_pos - global_position
		to_pos.y = 0.0
		if to_pos.length() > 2.0:
			wish = (wish * 0.35 + to_pos.normalized() * 0.65).normalized()
	else:
		# No fresh lead: sweep around the arena heart so encounters happen.
		var to_center := config.bot_roam_point - global_position
		to_center.y = 0.0
		if to_center.length() > 3.0:
			wish = (wish * 0.45 + to_center.normalized() * 0.55).normalized()
	_ai_wish_direction = wish
	if is_on_floor() and randf() < HOP_CHANCE_PER_SECOND * delta:
		_ai_wants_jump = true

func _apply_search_scan(delta: float) -> void:
	if _target_node != null or _flee_timer > 0.0:
		return
	rotation.y = wrapf(rotation.y
		+ _search_scan_dir * SEARCH_SCAN_SPEED * delta, -PI, PI)

## Detect "wants to move but isn't" and commit to a random escape direction.
func _apply_unstick(delta: float) -> void:
	_stuck_check_timer -= delta
	if _stuck_check_timer <= 0.0:
		_stuck_check_timer = STUCK_CHECK_INTERVAL
		var moved := global_position.distance_to(_stuck_check_pos)
		_stuck_check_pos = global_position
		if moved < STUCK_MOVE_THRESHOLD and _ai_wish_direction.length_squared() > 0.01:
			_unstick_timer = randf_range(0.8, 1.6)
			var angle := randf() * TAU
			_unstick_dir = Vector3(cos(angle), 0.0, sin(angle))
			_nav_path.clear()
	if _unstick_timer > 0.0:
		_unstick_timer -= delta
		_ai_wish_direction = _unstick_dir
		_face_direction(_unstick_dir, config.bot_tracking_speed * 1.5, delta)

func _maybe_fire() -> void:
	if _fire_delay > 0.0 or is_kamikaze():
		return
	if thrower == null or model == null or not thrower.can_fire():
		return
	var chest := _target_node.global_position + Vector3(0, TARGET_CHEST_HEIGHT, 0)
	if not _has_line_of_sight(chest):
		return
	var muzzle_pos: Vector3 = model.muzzle.global_position
	# Ballistic compensation: the ball launches straight at the aim point
	# but drops under gravity, so aim above the chest by the drop at this
	# range (what the reticle rungs help human players do by hand).
	var to_chest := chest - muzzle_pos
	var flight_time := to_chest.length() / config.bot_throw_force
	var g := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	thrower.aim_override_direction = (chest
		+ Vector3(0, 0.5 * g * flight_time * flight_time, 0)
		- muzzle_pos).normalized()
	thrower.try_fire()
	thrower.aim_override_direction = Vector3.ZERO