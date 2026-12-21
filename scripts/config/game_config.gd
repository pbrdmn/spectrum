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
# ADR-0008: fixed palette of equally-spaced HSV colors, unique by join order.
@export_range(2, 64) var palette_size: int = 32
@export_range(2, 64) var max_players: int = 32
@export_range(0.0, 1.0) var palette_saturation: float = 1.0
@export_range(0.0, 1.0) var palette_value: float = 1.0

## Golden-angle (Vogel spiral) hue wheel — ADR-0008 amendment. Players take
## the lowest free index, so a LINEAR hue step would give the first players
## a narrow slice of the spectrum (8 players = hues 0-79 deg): similar
## colours side by side. The golden angle spreads consecutive indices as
## far apart as possible on the hue wheel, so the first players already
## cover the full spectrum of distinguishable hues.
func palette_color(index: int) -> Color:
	var i := index % palette_size
	if i < 0:
		i += palette_size
	var hue := fmod(float(i) * 0.6180339887498949, 1.0)
	return Color.from_hsv(
		hue,
		palette_saturation,
		palette_value
	)

## The palette is a FIXED set of 32 golden-angle hues (ADR-0008), so its
## names are pinned per index — exact and collision-free in logs and UI.
## Ordered by palette index, not by hue: index 1's hue is azure, etc.
const PALETTE_NAMES: Array[String] = [
	"red", "azure", "chartreuse", "magenta", "spring green", "amber",
	"blue", "green", "rose", "cerulean", "yellow", "violet", "emerald",
	"vermilion", "sapphire", "lime", "orchid", "cyan", "gold", "indigo",
	"jade", "crimson", "steel blue", "citron", "amethyst", "teal",
	"orange", "cobalt", "moss", "pink", "aqua", "canary",
]

## Human-readable name for a palette index (server logs, UI).
func palette_color_name(index: int) -> String:
	var i := index % PALETTE_NAMES.size()
	if i < 0:
		i += PALETTE_NAMES.size()
	return PALETTE_NAMES[i]

# ---------------------------------------------------------------- scoring ---
# ADR-0006: paint +10, hit -10, score never below zero.
@export var points_on_paint: int = 10
@export var points_lost_on_hit: int = 10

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
@export var player_throw_force: float = 30.0
# Zero: balls fly straight (gravity_scale 0) so shots land exactly on the
# crosshair point; any up-force biases the aim line upward.
@export var player_throw_up_force: float = 0.0

# --------------------------------------------------------------- powerups ---
# ADR-0007: tiers bronze/silver/gold; replace-on-pickup.
@export var tier_bronze_duration: float = 5.0
@export var tier_silver_duration: float = 10.0
@export var tier_gold_duration: float = 20.0

# ADR-0007: rapid fire — tier sets ball count at rapid cooldown, then an
# exhausted cooldown.
@export var rapid_bronze_balls: int = 15
@export var rapid_silver_balls: int = 22
@export var rapid_gold_balls: int = 30
@export var rapidfire_cooldown: float = 0.5
@export var rapidfire_exhausted_cooldown: float = 10.0

# ADR-0007: burst fire fires balls with a short delay; scatter adds spread.
@export var burst_ball_delay: float = 0.08
@export var scatter_spread_degrees: float = 8.0

# ADR-0007: powerups respawn after a delay; spawners placed per map.
@export var powerup_respawn_delay: float = 10.0
@export var powerup_spawner_count: int = 8
@export var powerup_spawner_radius: float = 18.0

# ------------------------------------------------------------------ bots ----
# ADR-0009: bots fill empty slots; AI values recovered from the reference build.
@export var bot_min_count: int = 2
@export var bot_max_count: int = 31
@export var bot_default_count: int = 10

# Vision (recovered: trackingRange 80, FOV 180 degrees).
@export var bot_tracking_range: float = 80.0
@export var bot_field_of_view_degrees: float = 180.0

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

# Combat (recovered: throw force 30, up-force 1; cooldown shared at 1 s).
@export var bot_throw_force: float = 30.0
@export var bot_throw_up_force: float = 0.0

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
# 3.3 m apex / 1.6 s hang — too high/floaty. 5.5 gives a ~1.5 m apex, and
# fall_multiplier makes descents snappier (~1.0 s total airtime).
@export var jump_velocity: float = 5.5
@export var fall_multiplier: float = 1.5
@export var jump_cooldown: float = 0.5
@export var air_multiplier: float = 0.2
@export var max_slope_angle_degrees: float = 45.0

# -------------------------------------------------------------- match end ---
# ADR-0006: match ends when all remaining players are the same color.
# Results: winner = highest score, ties by highest streak, then earliest join.