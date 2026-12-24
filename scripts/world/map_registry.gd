class_name MapRegistry
## Registry of playable 2001-inspired ship maps. Offline the menu selects
## a map id; online the server chooses the map and sends its id in
## WELCOME/START.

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
]

static func list() -> Array:
	return MAPS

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

