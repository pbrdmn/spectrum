class_name RemotePlayer
extends CharacterBody3D
## Server-side proxy for a remote (client-controlled) player (ADR-0014).
## Owns the PlayerState so paintballs resolve against it; position and aim
## follow the streamed client input. The server never simulates its
## movement (the client owns it) — it just keeps the proxy in sync.

signal painted(result: Dictionary)

var player_state: PlayerState = null
var ws_id := -1
## Server-side shield flag mirrored from the connection's active powerup.
var shielded := false

func _ready() -> void:
	# Server-side bot AI must be able to target human clients, not just bots.
	add_to_group("player_targets")
	# Players live on layer 2 so paintball HitAreas detect them; mask 0 —
	# server-side player-vs-player physics is pointless (clients simulate
	# themselves) and would fight the streamed positions.
	collision_layer = 2
	collision_mask = 0
	var col := CollisionShape3D.new()
	col.name = "Collision"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.5
	capsule.height = 1.3
	col.shape = capsule
	col.position = Vector3(0, 0.65, 0)
	add_child(col)

## Called by paintballs on a valid hit (rules already mutated the states).
func on_painted(result: Dictionary) -> void:
	painted.emit(result)

func is_shielded() -> bool:
	return shielded
