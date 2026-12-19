extends Node
## Cross-scene game settings for the offline flow (autoload singleton).
## The menu writes these; the game scene reads them on start. Online
## settings (room, name, ...) will join here in the networking phase.

## Bots for an offline match (menu +/- buttons; clamped in the menu).
var bot_count: int = 10