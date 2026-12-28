extends Node
## Cross-scene game settings for the offline flow (autoload singleton).
## The menu writes these; the game scene reads them on start. Online
## settings (room, name, ...) will join here in the networking phase.

## Bots for an offline match (menu +/- buttons; clamped in the menu).
var bot_count: int = 10

## Online session (ADR-0014): the menu connects to the dedicated server and
## sets these before switching to the game scene; the game scene reads them.
var online := false
var server_url := "ws://localhost:8001"
var player_name := "player"
## Persistent droid customisation (ADR-0031), loaded by the menu.
var head_style := BotCustomization.DEFAULT_HEAD
var body_style := BotCustomization.DEFAULT_BODY

func _ready() -> void:
	if player_name == "player":
		player_name = default_player_name()

## Default multiplayer name from the computer's login name (cross-platform),
## falling back to "player". Kept within the 16-character menu limit.
static func default_player_name() -> String:
	for key in ["USER", "USERNAME", "LOGNAME"]:
		var value := OS.get_environment(key).strip_edges()
		if value != "":
			return value.substr(0, 16)
	return "player"
## Selected map id (offline menu selection; server-provided online).
var map_id := "discovery"
## True while watching the current round after a mid-match join.
var spectator := false
## True while the in-game ESC settings overlay is open: locks local player
## movement/look/fire and HUD shortcuts without pausing the match.
var settings_open := false

## Set by the dedicated server scene so a second boot never races for
## the port (a failed scene load can leave two server nodes).
var server_booted := false