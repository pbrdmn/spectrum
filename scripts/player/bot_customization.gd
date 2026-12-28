class_name BotCustomization
extends RefCounted
## Shared cosmetic roster for droid heads and body/head liveries.
## IDs are stable strings persisted in the player profile and sent over the
## network; the wire format maps selections to compact indices.
##
## "random" is a selectable choice for both slots and the default. Concrete
## IDs are kept in HEAD_IDS / BODY_IDS for rendering and mesh/shader lookup;
## resolve_head()/resolve_body() turn a selection plus a seed into a concrete
## style so the server and all clients render the same random roll.

const RANDOM_ID := "random"
const HEAD_IDS: Array[String] = [
	"dome", "cube", "mohawk", "plate", "wedge", "canopy", "antenna", "crown",
	"birthday_cake",
]
const HEAD_NAMES: Array[String] = [
	"Dome", "Cube", "Mohawk", "Plate", "Wedge", "Canopy", "Antenna", "Crown",
	"Birthday Cake",
]
const BODY_IDS: Array[String] = [
	"circles", "checkerboard", "stripes", "camo", "chevrons", "hex",
	"splatter",
]
const BODY_NAMES: Array[String] = [
	"Circles", "Checkerboard", "Racing Stripes", "Digital Camo", "Chevrons",
	"Hex Grid", "Splatter",
]
const HEAD_CHOICES: Array[String] = [
	"random", "dome", "cube", "mohawk", "plate", "wedge", "canopy", "antenna",
	"crown", "birthday_cake",
]
const BODY_CHOICES: Array[String] = [
	"random", "circles", "checkerboard", "stripes", "camo", "chevrons", "hex",
	"splatter",
]
const DEFAULT_HEAD := RANDOM_ID
const DEFAULT_BODY := RANDOM_ID

static func normalize_head(value: String) -> String:
	var id := value.strip_edges().to_lower()
	return id if id in HEAD_CHOICES else DEFAULT_HEAD

static func normalize_body(value: String) -> String:
	var id := value.strip_edges().to_lower()
	return id if id in BODY_CHOICES else DEFAULT_BODY

## Concrete style index (used for mesh/shader lookups).
static func head_index(value: String) -> int:
	var id := normalize_head(value)
	if id == RANDOM_ID:
		id = resolve_head(RANDOM_ID, 0)
	var idx := HEAD_IDS.find(id)
	return idx if idx >= 0 else 0

static func body_index(value: String) -> int:
	var id := normalize_body(value)
	if id == RANDOM_ID:
		id = resolve_body(RANDOM_ID, 0)
	var idx := BODY_IDS.find(id)
	return idx if idx >= 0 else 0

static func head_at(index: int) -> String:
	var n := HEAD_IDS.size()
	return HEAD_IDS[posmod(index, n)] if n > 0 else HEAD_IDS[0]

static func body_at(index: int) -> String:
	var n := BODY_IDS.size()
	return BODY_IDS[posmod(index, n)] if n > 0 else BODY_IDS[0]

## Selectable-choice index (includes "random" at index 0) for the wire.
static func head_choice_index(value: String) -> int:
	var id := normalize_head(value)
	var idx := HEAD_CHOICES.find(id)
	return idx if idx >= 0 else 0

static func body_choice_index(value: String) -> int:
	var id := normalize_body(value)
	var idx := BODY_CHOICES.find(id)
	return idx if idx >= 0 else 0

static func head_choice_at(index: int) -> String:
	var n := HEAD_CHOICES.size()
	return HEAD_CHOICES[posmod(index, n)] if n > 0 else DEFAULT_HEAD

static func body_choice_at(index: int) -> String:
	var n := BODY_CHOICES.size()
	return BODY_CHOICES[posmod(index, n)] if n > 0 else DEFAULT_BODY

static func head_name(value: String) -> String:
	var id := normalize_head(value)
	if id == RANDOM_ID:
		return "Random"
	var idx := HEAD_IDS.find(id)
	return HEAD_NAMES[idx] if idx >= 0 and idx < HEAD_NAMES.size() else "Dome"

static func body_name(value: String) -> String:
	var id := normalize_body(value)
	if id == RANDOM_ID:
		return "Random"
	var idx := BODY_IDS.find(id)
	return BODY_NAMES[idx] if idx >= 0 and idx < BODY_NAMES.size() else "Circles"

static func cycle_head(value: String, delta: int) -> String:
	var id := normalize_head(value)
	var idx := HEAD_CHOICES.find(id)
	if idx < 0:
		idx = 0
	var n := HEAD_CHOICES.size()
	return HEAD_CHOICES[posmod(idx + delta, n)]

static func cycle_body(value: String, delta: int) -> String:
	var id := normalize_body(value)
	var idx := BODY_CHOICES.find(id)
	if idx < 0:
		idx = 0
	var n := BODY_CHOICES.size()
	return BODY_CHOICES[posmod(idx + delta, n)]

static func _roll(seed_value: int, salt: int, count: int) -> int:
	if count <= 0:
		return 0
	var x := (seed_value * 1103515245 + salt * 12345 + 0x45d9f3b) & 0x7fffffff
	x = (x ^ (x >> 13)) & 0x7fffffff
	x = (x * 1274126177 + salt * 97) & 0x7fffffff
	return posmod(x ^ (x >> 16), count)

## Resolve a selection to a concrete style. Random picks deterministically
## from the seed so every client renders the same roll for a given player.
static func resolve_head(selection: String, seed_value: int = 0) -> String:
	var id := normalize_head(selection)
	if id != RANDOM_ID:
		return id
	return head_at(_roll(seed_value, 1, HEAD_IDS.size()))

static func resolve_body(selection: String, seed_value: int = 0) -> String:
	var id := normalize_body(selection)
	if id != RANDOM_ID:
		return id
	return body_at(_roll(seed_value, 2, BODY_IDS.size()))
