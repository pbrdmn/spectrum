class_name PlayerState
extends RefCounted
## Per-player match state. Server-authoritative (ADR-0003): this data is only
## mutated by MatchRules on the server and replicated to clients.

## Server-assigned player id (join order; also the tie-break for winners).
var id: int = -1
## Display name (lobby-chosen; see ADR-0012 in-game display).
var display_name: String = ""
## Palette index (ADR-0008). -1 while unassigned.
var color_index: int = -1
## Current match score, never below zero (ADR-0006).
var score: int = 0
## Cumulative score across consecutive matches in this server/session.
var total_score: int = 0
## Consecutive paints without getting painted; resets to 0 when hit (ADR-0006).
var streak: int = 0
## Total successful paints this match (results/tie-break data).
var total_paints: int = 0
## Bots are server-owned (ADR-0009).
var is_bot: bool = false
## Cosmetic droid customisation (ADR-0031). Strings are the shared IDs from
## BotCustomization; the protocol maps them to compact indices.
var head_style: String = BotCustomization.DEFAULT_HEAD
var body_style: String = BotCustomization.DEFAULT_BODY
## Match time (seconds) before which this player cannot be repainted again
## (ADR-0018, 0.5 s colour lock after a hit).
var paint_locked_until: float = 0.0

func _init(id: int = -1, display_name: String = "", is_bot: bool = false) -> void:
	self.id = id
	self.display_name = display_name
	self.is_bot = is_bot

func _to_string() -> String:
	return "PlayerState(id=%d, name=%r, color=%d, score=%d, total=%d, streak=%d, paints=%d, bot=%s)" % [
		id, display_name, color_index, score, total_score, streak, total_paints,
		is_bot
	]