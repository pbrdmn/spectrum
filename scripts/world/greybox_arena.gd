class_name GreyboxArena
## Temporary greybox test arena for the Phase 1 vertical slice.
## Replaced by the retro-sci-fi ship-deck maps (ADR-0011) — the map system
## itself lands with the maps phase; this just proves gameplay in a box.

const FLOOR_COLOR := Color(0.45, 0.45, 0.48)   # medium grey (future: floors)
const WALL_COLOR := Color(0.9, 0.9, 0.88)      # white/light (future: walls)
const COVER_COLOR := Color(0.6, 0.6, 0.62)

static func build(parent: Node, arena_size := 60.0, wall_height := 6.0) -> void:
	var arena := Node3D.new()
	arena.name = "GreyboxArena"
	parent.add_child(arena)

	# Floor: top surface at y = 0.
	_box(arena, "Floor", Vector3(arena_size, 1.0, arena_size),
		Vector3(0, -0.5, 0), FLOOR_COLOR)

	# Boundary walls.
	var half := arena_size * 0.5
	var t := 1.0  # wall thickness
	_box(arena, "WallN", Vector3(arena_size + t, wall_height, t),
		Vector3(0, wall_height * 0.5, -half - t * 0.5), WALL_COLOR)
	_box(arena, "WallS", Vector3(arena_size + t, wall_height, t),
		Vector3(0, wall_height * 0.5, half + t * 0.5), WALL_COLOR)
	_box(arena, "WallE", Vector3(t, wall_height, arena_size),
		Vector3(half + t * 0.5, wall_height * 0.5, 0), WALL_COLOR)
	_box(arena, "WallW", Vector3(t, wall_height, arena_size),
		Vector3(-half - t * 0.5, wall_height * 0.5, 0), WALL_COLOR)

	# A few cover cubes (echoing the reference build's CubeLoader cubes).
	_box(arena, "Cover1", Vector3(4, 2, 4), Vector3(12, 1, -8), COVER_COLOR)
	_box(arena, "Cover2", Vector3(4, 2, 4), Vector3(-14, 1, 6), COVER_COLOR)
	_box(arena, "Cover3", Vector3(6, 3, 2), Vector3(0, 1.5, 16), COVER_COLOR)
	_box(arena, "Cover4", Vector3(2, 3, 6), Vector3(-8, 1.5, -16), COVER_COLOR)

static func _box(parent: Node, box_name: String, size: Vector3, at: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.name = box_name
	body.collision_layer = 1  # world
	body.position = at
	parent.add_child(body)

	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mesh.material_override = mat
	body.add_child(mesh)

	var col := CollisionShape3D.new()
	col.name = "Collision"
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)