class_name GameConfig
extends Resource
## Central, tunable game configuration.
##
## Every gameplay rule value lives here (ADR-0006, ADR-0007, ADR-0008, ADR-0009).
## The defaults below encode the agreed rules — changing a default is a rule
## change and requires a superseding ADR plus a minor version bump (ADR-0012).
##
## MatchRules consumes an instance; tests may instantiate with custom values.

# ---------------------------------------------------------------- palette ---
# ADR-0015 (supersedes ADR-0008): a CURATED palette chosen for cinematic
# cohesion and legibility, not hue-wheel coverage. 24 swatches picked from
# a hand-authored candidate set by max-min CIELAB distance, then ordered
# so consecutive indices (join order fills lowest-free-first) maximise
# contrast between neighbours: min pairwise dE* 20.6, min adjacency 23.6.
# Players take the lowest free index; uniqueness by join order unchanged.
@export_range(2, 64) var palette_size: int = 24
@export_range(2, 64) var max_players: int = 24

## Curated swatches in join-contrast order (hex). ADR-0032 replaced the
## washed-out/near-duplicate swatches: every colour sits in a medium,
## saturated range (L* 24-70) so it reads against the light grey droid body
## and dark UI panels. Min pairwise dE* >= 26, min adjacent dE* >= 38.
const PALETTE_HEX: Array[String] = [
	"#795690", "#d8922a", "#559c84", "#8a5ff0", "#d8683f", "#3cb8cc",
	"#5d2390", "#cc8b70", "#2a534a", "#b738c0", "#b49950", "#053484",
	"#cc5ba6", "#89b435", "#055184", "#d88cad", "#5d843b", "#09a2e4",
	"#cc1219", "#9c9cf0", "#772f4a", "#0976e4", "#776948", "#65829c",
]

## Pinned names per index (ADR-0015): station/astronomy flavour matching
## each swatch's character. Exact and collision-free in logs and UI.
const PALETTE_NAMES: Array[String] = [
	"dusk", "apollo", "lagoon", "nebula", "ember", "zenith",
	"eclipse", "dawn", "abyss", "nova", "starlight", "midnight",
	"bloom", "gaia", "deepfield", "blossom", "fern", "azure",
	"redshift", "halo", "umbra", "astral", "regolith", "lunar",
]

var _palette_colors: Array[Color] = []

## Palette colour for an index (wraps; negative-safe). Cached per config.
func palette_color(index: int) -> Color:
	if _palette_colors.is_empty():
		for hex in PALETTE_HEX:
			_palette_colors.append(Color(hex))
	var i := index % PALETTE_HEX.size()
	if i < 0:
		i += PALETTE_HEX.size()
	return _palette_colors[i]

## Human-readable name for a palette index (server logs, UI).
func palette_color_name(index: int) -> String:
	var i := index % PALETTE_NAMES.size()
	if i < 0:
		i += PALETTE_NAMES.size()
	return PALETTE_NAMES[i]

# ---------------------------------------------------------------- scoring ---
# ADR-0006/0029: painting an opponent grants +10; getting painted no longer
# removes any points.
@export var points_on_paint: int = 10

# ADR-0018: after a player is repainted, their colour is locked for 0.5 s
# (matching the hit-impact animation) so rapid multi-hits can't ping-pong
# their colour back and forth before the visual feedback lands.
@export var paint_lock_seconds: float = 0.5

# ADR-0006: streak bonuses at 3 and 5 consecutive paints (first cycle only),
# then +500 on every 10th consecutive paint (10, 20, 30, ...).
# Getting painted resets the streak to zero.
@export var streak_bonus_3: int = 50
@export var streak_bonus_5: int = 100
@export var streak_repeat_every: int = 10
@export var streak_bonus_repeat: int = 500

# ---------------------------------------------------------------- weapons ---
# ADR-0006: players and bots share one cooldown. Tuned 3 s -> 1 s by player
# request (pacing); the reference build's 3 s remains documented in ADR-0006.
@export var fire_cooldown: float = 1.0

# Throw forces (baseline from the reference build's BotThrowing values;
# tunable per ADR-0001).
@export var player_throw_force: float = 22.0
# Zero: balls fly straight (gravity_scale 0) so shots land exactly on the
# crosshair point; any up-force biases the aim line upward.
@export var player_throw_up_force: float = 0.0

# --------------------------------------------------------------- powerups ---
# ADR-0016 (supersedes the tiered values in ADR-0007): uniform, predictable
# powerups. Cluster / Rapid / Shield / Speed all last 10 s; no bronze/silver/
# gold tiers. Rapid fire is a fixed 20-shot burst (0.5 s cadence ~= 10 s).
@export var powerup_effect_duration: float = 10.0
@export var rapidfire_ball_count: int = 20
@export var rapidfire_cooldown: float = 0.5
@export var rapidfire_exhausted_cooldown: float = 10.0
@export var cluster_spread_degrees: float = 8.0
@export var speed_boost_multiplier: float = 1.35
# Vertical travel powerups (Ascent Spire) — uniform 10 s like the core set.
@export var super_jump_height_multiplier: float = 3.0
# Rocket Jump: a lower vertical boost than Super Jump plus a forward launch.
@export var rocket_jump_height_multiplier: float = 2.25
@export var rocket_jump_forward_boost: float = 3.5
@export var kamikaze_bump_radius: float = 1.12
@export var kamikaze_bump_cooldown: float = 0.25
@export var kamikaze_trail_spacing: float = 0.42

# ADR-0027: powerups respawn after 5 s; spawners use fixed map pads.
@export var powerup_respawn_delay: float = 5.0
@export var powerup_spawner_count: int = 8
@export var powerup_spawner_radius: float = 18.0

# ------------------------------------------------------------------ bots ----
# ADR-0009: bots fill empty slots; AI values recovered from the reference build.
@export var bot_min_count: int = 2
@export var bot_max_count: int = 23
@export var bot_default_count: int = 10

# Vision (trackingRange 80; forward-facing FOV 170 degrees).
@export var bot_tracking_range: float = 80.0
@export var bot_field_of_view_degrees: float = 170.0

# Tracking / following. Recovered values, semantics fixed for the rebuild:
#  - tracking_speed: yaw turn rate toward the target, radians/second.
#  - follow_speed: movement speed multiplier while chasing (1.0 = player speed).
#  - min_follow_range: bots hold position at this distance instead of crowding.
@export var bot_tracking_speed: float = 2.0
@export var bot_min_follow_range: float = 10.0
@export var bot_follow_speed: float = 1.0

# Re-acquire delay after losing a target. The reference build's recovered
# idleTime (15 s) proved too passive for the retuned pacing; this replaces
# it (see ADR-0009 amendment). Tunable.
@export var bot_reacquire_delay: float = 2.0
# Target preference / spacing (bot smarts):
#  - visible targets are ranked by highest score first; humans win score ties
#  - bots re-check visible targets on this cadence; current target gets a
#    small distance tie-break bonus
#  - near bots steer apart within the separation radius
@export var bot_target_refresh: float = 0.80
@export var bot_target_stickiness: float = 0.82
@export var bot_target_crowd_penalty: float = 0.10
@export var bot_separation_radius: float = 2.2
@export var bot_separation_strength: float = 0.75
@export var bot_flee_seconds: float = 2.0

# Combat (recovered: throw force 30, up-force 1; cooldown shared at 1 s).
@export var bot_throw_force: float = 22.0
@export var bot_throw_up_force: float = 0.0
# Bots may track and move from the opening frame but hold fire for this long
# after each match starts (author request: 5 s grace period).
@export var bot_initial_fire_delay: float = 5.0

# Hunting (map-aware wandering): the reference build's open flat map gave
# bots line of sight almost everywhere, so plain wander found targets. The
# ship deck's rooms block sightlines, so idle bots drift toward the arena
# heart and seek their last seen target position instead.
@export var bot_roam_point: Vector3 = Vector3.ZERO
@export var bot_last_seen_expiry: float = 8.0

# Spawn ring (recovered BotLoader: height 1, radius 24-40; maps may override
# with their own spawn markers later).
@export var bot_spawn_radius: float = 20.0
@export var bot_spawn_height: float = 1.0

# --------------------------------------------------------------- movement ---
# ADR-0001: recovered from the reference build; Godot-native tuning follows.
@export var move_speed: float = 6.0
# Tuned for feel (player feedback): the recovered jump force 8.0 gave a
# 3.3 m apex / 1.6 s hang — too high/floaty. 5.0 gives a ~1.3 m apex, and
# fall_multiplier makes descents snappier (~0.9 s total airtime).
@export var jump_velocity: float = 5.0
@export var fall_multiplier: float = 1.5
@export var jump_cooldown: float = 0.5
@export var air_multiplier: float = 0.2
@export var max_slope_angle_degrees: float = 45.0

# -------------------------------------------------------------- match end ---
# ADR-0006: match ends when all remaining players are the same color.
# Results: winner = highest score, ties by highest streak, then earliest join.