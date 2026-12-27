class_name PowerUpEffect
extends RefCounted
## Active powerup state for one player (ADR-0007, ADR-0016, ADR-0028).
##
## Uniform powerups (no tiers): every pickup lasts 10 s (Rapid is a fixed
## 20-shot burst at 0.5 s cadence, then 10 s exhausted cooldown).
##
## Regular roster (all maps roll from this full list):
##  - cluster: 3 balls at once with horizontal spread; 10 s.
##  - rapid:   0.5 s cooldown for a burst of balls, then a 10 s exhausted
##             cooldown.
##  - shield:  unpaintable; enemy balls ricochet keeping color; 10 s.
##  - speed:   movement speed boost; 10 s.
##  - super_jump: triple-height jump; 10 s.
##  - rocket_jump: rocket boost jump (2.25x height + forward launch); 10 s.
##  - kamikaze: no shooting, melee bumps + paint trail; 10 s.

const TYPE_CLUSTER := "cluster"
const TYPE_RAPID := "rapid"
const TYPE_SHIELD := "shield"
const TYPE_SPEED := "speed"
const TYPE_SUPER_JUMP := "super_jump"
const TYPE_ROCKET_JUMP := "rocket_jump"
const TYPE_KAMIKAZE := "kamikaze"
const ALL_TYPES := [TYPE_CLUSTER, TYPE_RAPID, TYPE_SHIELD, TYPE_SPEED,
	TYPE_SUPER_JUMP, TYPE_ROCKET_JUMP, TYPE_KAMIKAZE]
const REGULAR_TYPES := ALL_TYPES
const DISPLAY_NAMES := {
	TYPE_CLUSTER: "CLUSTER FIRE",
	TYPE_RAPID: "RAPID FIRE",
	TYPE_SHIELD: "SHIELD",
	TYPE_SPEED: "SPEED BOOST",
	TYPE_SUPER_JUMP: "SUPER JUMP",
	TYPE_ROCKET_JUMP: "ROCKET JUMP",
	TYPE_KAMIKAZE: "KAMIKAZE",
}

static func display_name(p_type: String) -> String:
	return String(DISPLAY_NAMES.get(p_type, p_type.to_upper()))

var type: String = TYPE_CLUSTER

## Seconds remaining (cluster / shield / speed / jumps / kamikaze).
var duration_remaining: float = 0.0
## Balls remaining (rapid).
var shots_remaining: int = 0
## Rapid finished its ball burst -> gun is exhausted (10 s cooldown).
var exhausted: bool = false

static func create(p_type: String, config: GameConfig) -> PowerUpEffect:
	var effect := PowerUpEffect.new()
	effect.type = p_type if p_type in ALL_TYPES else TYPE_CLUSTER
	if effect.type == TYPE_RAPID:
		effect.shots_remaining = config.rapidfire_ball_count
	else:
		effect.duration_remaining = config.powerup_effect_duration
	return effect

static func type_index(p_type: String) -> int:
	var i := ALL_TYPES.find(p_type)
	return i if i >= 0 else 0

static func type_from_index(index: int) -> String:
	if index < 0 or index >= ALL_TYPES.size():
		return TYPE_CLUSTER
	return ALL_TYPES[index]

func is_rapid() -> bool:
	return type == TYPE_RAPID

func is_shield() -> bool:
	return type == TYPE_SHIELD

func is_speed() -> bool:
	return type == TYPE_SPEED

func is_super_jump() -> bool:
	return type == TYPE_SUPER_JUMP

func is_rocket_jump() -> bool:
	return type == TYPE_ROCKET_JUMP

func is_kamikaze() -> bool:
	return type == TYPE_KAMIKAZE

func is_active() -> bool:
	if is_rapid():
		return shots_remaining > 0 or exhausted
	return duration_remaining > 0.0

func tick_duration(delta: float) -> void:
	if not is_rapid():
		duration_remaining = maxf(0.0, duration_remaining - delta)

func _to_string() -> String:
	return "PowerUpEffect(%s dur=%.1f shots=%d exhausted=%s)" % [
		type, duration_remaining, shots_remaining, exhausted
	]
