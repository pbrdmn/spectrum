class_name MapRegistry
## Registry of playable 2001-inspired ship maps. Offline the menu selects
## a map id; online the server chooses the map and sends its id in
## WELCOME/START.

const RANDOM_ID := "random"

const MAPS := [
	{
		"id": "discovery",
		"name": "Discovery Deck",
		"description": "White-paneled centrifuge atrium with a monolith and four raised galleries.",
	},
	{
		"id": "podbay",
		"name": "EVA Pod Bay",
		"description": "Dark octagonal hangar, EVA pods, gantry catwalks and a Jupiter vista.",
	},
	{
		"id": "habitat",
		"name": "Habitat Deck",
		"description": "Crew quarters, galley, labs and medical rooms linked by narrow 3 m corridors.",
	},
	{
		"id": "cargo",
		"name": "Cargo Hold",
		"description": "Dense cargo bay of stacked crates with 3 m aisles between the stacks.",
	},
	{
		"id": "decks",
		"name": "Gantry Decks",
		"description": "Three stacked ship decks connected by gantry ramps around a central atrium.",
	},
	{
		"id": "spire",
		"name": "Ascent Spire",
		"description": "Five ascending platforms, a spiral of ramps and jump-only pads under a tall central shaft.",
	},
]

## Every map now rolls the complete regular powerup roster. Kept as map
## metadata so a future host-side enable list can still restrict a map.
static func powerup_pool(_id: String) -> Array:
	return ["cluster", "rapid", "shield", "speed",
		"super_jump", "rocket_jump", "kamikaze"]

static func list() -> Array:
	return MAPS

## Host/lobby selector choices: Random first, then every concrete map.
static func choices() -> Array:
	var out: Array = [{
		"id": RANDOM_ID,
		"name": "Random",
		"description": "Picks a different random map each round.",
	}]
	out.append_array(MAPS)
	return out

static func is_choice(id: String) -> bool:
	return id == RANDOM_ID or has_map(id)

static func display_name(id: String) -> String:
	if id == RANDOM_ID:
		return "Random"
	if has_map(id):
		return String(get_def(id).get("name", id))
	return id

## Pick a random concrete map, avoiding `exclude` (the last played map) so
## random rounds keep cycling through different maps.
static func random_map(exclude := "") -> String:
	var pool: Array = []
	for m in MAPS:
		if String(m.id) != exclude:
			pool.append(String(m.id))
	if pool.is_empty():
		return String(MAPS[0].id)
	return String(pool[randi() % pool.size()])

static func ids() -> Array:
	var out := []
	for m in MAPS:
		out.append(String(m.id))
	return out

static func has_map(id: String) -> bool:
	for m in MAPS:
		if String(m.id) == id:
			return true
	return false

static func get_def(id: String) -> Dictionary:
	for m in MAPS:
		if String(m.id) == id:
			return m
	return MAPS[0]

