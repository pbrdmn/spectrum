class_name MatchRules
extends RefCounted
## Pure, deterministic implementation of the Spectrum gameplay rules.
##
## Encodes ADR-0006 (core rules), ADR-0007 (powerup-independent parts) and
## ADR-0008 (color system). No engine nodes, no scene dependencies — fully
## unit-testable headlessly (tests/test_match_rules.gd). Physics, projectiles,
## and scene integration live outside this class; the server calls into here
## when authoritative events occur (ADR-0003).

const GameConfigClass := preload("res://scripts/config/game_config.gd")
const PlayerStateClass := preload("res://scripts/core/player_state.gd")

var config: GameConfig
var players: Array = []            # Array[PlayerState], join order
var _color_in_use: Array[bool] = []
## Monotonic id allocator: ids are never reused after a leave.
var _next_id := 0
## Pure match clock (seconds), advanced by the game/server each tick. Kept
## here instead of reading engine time so rules stay deterministic/testable.
var _match_time := 0.0

func _init(config: GameConfig = null) -> void:
	self.config = config if config != null else GameConfigClass.new()
	_color_in_use.resize(self.config.palette_size)
	_color_in_use.fill(false)

## Advance the deterministic match clock (called by the server/game loop).
func advance_time(seconds: float) -> void:
	_match_time += maxf(0.0, seconds)

func match_time() -> float:
	return _match_time

# ------------------------------------------------------------------ palette --

## Color for a palette index: equally spaced around the hue wheel (ADR-0008).
## The palette math lives in GameConfig; this delegates.
func palette_color(index: int) -> Color:
	return config.palette_color(index)

## All palette colors, in index order.
func palette() -> Array[Color]:
	var colors: Array[Color] = []
	colors.resize(config.palette_size)
	for i in config.palette_size:
		colors[i] = palette_color(i)
	return colors

# ---------------------------------------------------------- color assignment --

## Lowest unused palette index, or -1 when the palette is exhausted.
func _lowest_free_color() -> int:
	for i in config.palette_size:
		if not _color_in_use[i]:
			return i
	return -1

func assign_color(player: PlayerState) -> int:
	var idx := _lowest_free_color()
	if idx == -1:
		return -1
	_color_in_use[idx] = true
	player.color_index = idx
	return idx

func release_color(index: int) -> void:
	if index >= 0 and index < config.palette_size:
		_color_in_use[index] = false

func color_in_use(index: int) -> bool:
	return index >= 0 and index < config.palette_size and _color_in_use[index]

# ---------------------------------------------------------- player registry --

## Add a player with an explicit color index. Online clients mirror the
## server's roster this way (ADR-0014): colors are server-assigned, so the
## client cannot use lowest-free assignment. `forced_id` pins the state id
## to the server's (mirror ids must survive roster removals/joins, else
## sync re-adds the same row and duplicates pile up). Returns null when
## the room is full, the color is taken/out of range, or forced_id
## collides.
func add_player_with_color(display_name: String, color_index: int,
		is_bot: bool = false, forced_id: int = -1) -> PlayerState:
	if players.size() >= config.max_players:
		return null
	if color_index < 0 or color_index >= config.palette_size:
		return null
	if _color_in_use[color_index]:
		return null
	var id := forced_id
	if id < 0:
		id = _next_id
	else:
		for p in players:
			if p.id == id:
				return null
	if id >= _next_id:
		_next_id = id + 1
	var player: PlayerState = PlayerStateClass.new(id,
		display_name, is_bot)
	player.color_index = color_index
	_color_in_use[color_index] = true
	players.append(player)
	return player

## Restore every player's colour from an id->colour map (server resets
## starting colours between rounds; clients mirror the server roster).
func reset_colors(map: Dictionary) -> void:
	_color_in_use.fill(false)
	for p in players:
		var c: int = map.get(p.id, p.color_index)
		if c < 0 or c >= config.palette_size:
			c = p.color_index
		p.color_index = c
		p.paint_locked_until = 0.0
		if c >= 0 and c < config.palette_size:
			_color_in_use[c] = true

## Reset per-match statistics for a rematch while keeping roster/colors and
## cumulative total_score intact.
func reset_match_stats() -> void:
	for p in players:
		p.score = 0
		p.streak = 0
		p.total_paints = 0
		p.paint_locked_until = 0.0

## Fold the just-finished match scores into each player's cumulative total.
## Called once at match end before the next reset_match_stats().
func commit_match_scores() -> void:
	for p in players:
		p.total_score += p.score

## Host/offline reset: wipe both current-match and cumulative scores.
func reset_all_scores() -> void:
	for p in players:
		p.total_score = 0
	reset_match_stats()

## Apply a server paint event to a mirrored state (online clients): the
## victim takes the shooter's color; the shooter scores. Both colors stay
## marked in use (the roster still holds them).
func mirror_paint(shooter_id: int, victim_id: int, new_color: int,
		points: int, shooter_score := -1, victim_score := -1,
		shooter_streak := -1, victim_streak := -1,
		shooter_paints := -1) -> void:
	var victim: PlayerState = player_by_id(victim_id)
	if victim == null:
		return
	victim.color_index = new_color
	if victim_score >= 0:
		victim.score = victim_score
	if victim_streak >= 0:
		victim.streak = victim_streak
	var shooter: PlayerState = player_by_id(shooter_id)
	if shooter != null:
		if shooter_score >= 0:
			shooter.score = shooter_score
		elif points > 0:
			_add_score(shooter, points)
		if shooter_streak >= 0:
			shooter.streak = shooter_streak
		if shooter_paints >= 0:
			shooter.total_paints = shooter_paints

## Add a player (join order = id order). Assigns the lowest free color.
## Returns null when the room is full or no color is free.
func add_player(display_name: String, is_bot: bool = false) -> PlayerState:
	if players.size() >= config.max_players:
		return null
	var player: PlayerState = PlayerStateClass.new(_next_id, display_name, is_bot)
	if assign_color(player) == -1:
		return null
	_next_id += 1
	players.append(player)
	return player

## Remove a player and free their color (ADR-0008).
func remove_player(player: PlayerState) -> void:
	var idx := players.find(player)
	if idx == -1:
		return
	release_color(player.color_index)
	player.color_index = -1
	players.remove_at(idx)

func player_by_id(id: int) -> PlayerState:
	for p in players:
		if p.id == id:
			return p
	return null

func has_player(player: PlayerState) -> bool:
	return players.has(player)

## color_index -> count of players (drives the ColorBoard UI, ADR-0008).
func color_counts() -> Dictionary:
	var counts := {}
	for i in config.palette_size:
		counts[i] = 0
	for p in players:
		counts[p.color_index] = int(counts.get(p.color_index, 0)) + 1
	return counts

# ------------------------------------------------------------ hit resolution --

## Streak bonus for a given consecutive-paint count (ADR-0006):
## +50 at 3, +100 at 5, +500 on every 10th (10, 20, 30, ...).
func streak_bonus_for(streak: int) -> int:
	var bonus := 0
	if streak == 3:
		bonus += config.streak_bonus_3
	if streak == 5:
		bonus += config.streak_bonus_5
	if streak > 0 and streak % config.streak_repeat_every == 0:
		bonus += config.streak_bonus_repeat
	return bonus

func _add_score(player: PlayerState, delta: int) -> void:
	# Scores never go below zero (ADR-0006).
	player.score = max(0, player.score + delta)

## Resolve a paintball hit. Mutates shooter/victim state when valid.
## `at_time` optionally overrides the match clock (tests).
## Returns a result dictionary for networking + visuals:
##   { "valid": bool, "protected": bool,
##     "shooter_points": int, "shooter_bonus": int,
##     "victim_lost": int (always 0; kept for protocol compatibility),
##     "old_color": int, "new_color": int }
## Invalid (no effect): self-hit, same-color hit, players not in match, or
## the victim is still inside their 0.5 s post-hit colour lock (ADR-0018).
func resolve_hit(shooter: PlayerState, victim: PlayerState,
		at_time: float = -1.0) -> Dictionary:
	var result := {
		"valid": false,
		"protected": false,
		"shooter_points": 0,
		"shooter_bonus": 0,
		"victim_lost": 0,
		"old_color": -1,
		"new_color": -1,
	}
	if shooter == null or victim == null:
		return result
	if shooter == victim:
		return result  # self-hit (e.g. ricochet back at the shooter): no effect
	if not has_player(shooter) or not has_player(victim):
		return result
	if shooter.color_index == victim.color_index:
		return result  # same-color hits do nothing (ADR-0006)
	var t := _match_time if at_time < 0.0 else at_time
	if t < victim.paint_locked_until:
		result.protected = true
		return result  # still in the post-hit colour lock window

	result.valid = true
	result.old_color = victim.color_index
	result.new_color = shooter.color_index
	result["lock_seconds"] = config.paint_lock_seconds
	victim.paint_locked_until = t + config.paint_lock_seconds

	# Victim joins the shooter's color.
	victim.color_index = shooter.color_index

	# Shooter is rewarded: base points + streak bonus.
	shooter.streak += 1
	shooter.total_paints += 1
	result.shooter_points = config.points_on_paint
	result.shooter_bonus = streak_bonus_for(shooter.streak)
	_add_score(shooter, result.shooter_points + result.shooter_bonus)

	# Getting painted no longer costs points (ADR-0029); only the streak
	# resets. victim_lost stays 0 in the result for wire compatibility.
	result.victim_lost = 0
	victim.streak = 0

	return result

# --------------------------------------------------------------- match state --

## True when every player shares one color (ADR-0006). Zero or one player
## remaining also counts as over.
func is_game_over() -> bool:
	if players.size() <= 1:
		return true
	var first_color: int = players[0].color_index
	for p in players:
		if p.color_index != first_color:
			return false
	return true

## The winning player: highest score; ties broken by highest streak, then
## earliest join (lowest id) — ADR-0006. Null when no players.
func winner() -> PlayerState:
	var best: PlayerState = null
	for p in players:
		if best == null:
			best = p
			continue
		if p.score > best.score:
			best = p
		elif p.score == best.score:
			if p.streak > best.streak:
				best = p
			elif p.streak == best.streak and p.id < best.id:
				best = p
	return best

## Sorted scoreboard (highest score first; same tie-break as winner()).
func standings() -> Array:
	var sorted_players := players.duplicate()
	sorted_players.sort_custom(func(a: PlayerState, b: PlayerState) -> bool:
		if a.score != b.score:
			return a.score > b.score
		if a.streak != b.streak:
			return a.streak > b.streak
		return a.id < b.id
	)
	return sorted_players