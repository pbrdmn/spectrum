class_name PowerUpEffect
extends RefCounted
## Active powerup state for one player (ADR-0007).
##
## Types:
##  - burst:   3 balls per shot with a short delay; duration by tier.
##  - rapid:   0.5 s cooldown for a burst of balls (tier = ball count),
##             then a 10 s exhausted cooldown.
##  - scatter: 3 balls at once with horizontal spread; duration by tier.
##  - shield:  unpaintable; enemy balls ricochet keeping color; duration
##             by tier.
##
## Tiers: 0 = bronze, 1 = silver, 2 = gold.

const TYPE_BURST := "burst"
const TYPE_RAPID := "rapid"
const TYPE_SCATTER := "scatter"
const TYPE_SHIELD := "shield"
const ALL_TYPES := [TYPE_BURST, TYPE_RAPID, TYPE_SCATTER, TYPE_SHIELD]

const TIER_BRONZE := 0
const TIER_SILVER := 1
const TIER_GOLD := 2

var type: String = TYPE_BURST
var tier: int = TIER_BRONZE

## Seconds remaining (burst / scatter / shield).
var duration_remaining: float = 0.0
## Balls remaining (rapid).
var shots_remaining: int = 0
## Rapid finished its ball burst -> gun is exhausted (10 s cooldown).
var exhausted: bool = false

static func create(p_type: String, p_tier: int, config: GameConfig) -> PowerUpEffect:
	var effect := PowerUpEffect.new()
	effect.type = p_type
	effect.tier = clampi(p_tier, 0, 2)
	if p_type == TYPE_RAPID:
		effect.shots_remaining = rapid_ball_count(effect.tier, config)
	else:
		effect.duration_remaining = duration_for_tier(effect.tier, config)
	return effect

static func duration_for_tier(tier: int, config: GameConfig) -> float:
	match tier:
		TIER_SILVER: return config.tier_silver_duration
		TIER_GOLD: return config.tier_gold_duration
		_: return config.tier_bronze_duration

static func rapid_ball_count(tier: int, config: GameConfig) -> int:
	match tier:
		TIER_SILVER: return config.rapid_silver_balls
		TIER_GOLD: return config.rapid_gold_balls
		_: return config.rapid_bronze_balls

func is_rapid() -> bool:
	return type == TYPE_RAPID

func is_shield() -> bool:
	return type == TYPE_SHIELD

func is_active() -> bool:
	if is_rapid():
		return shots_remaining > 0 or exhausted
	return duration_remaining > 0.0

func tick_duration(delta: float) -> void:
	if not is_rapid():
		duration_remaining = maxf(0.0, duration_remaining - delta)

func _to_string() -> String:
	return "PowerUpEffect(%s tier=%d dur=%.1f shots=%d exhausted=%s)" % [
		type, tier, duration_remaining, shots_remaining, exhausted
	]