class_name Prop
extends StaticBody3D
## A paintable 2001-kit prop. Every prop is an independent StaticBody3D
## with a merged visual mesh (typically two surfaces sharing its own
## material pair) and merged collision shapes. Any paintball hit tints the
## WHOLE object; last writer wins. Purely cosmetic — no score.

const BASE_PRIMARY := Color(0.52, 0.54, 0.58)
const BASE_SECONDARY := Color(0.3, 0.31, 0.34)

var prop_id := -1
var kind_name := ""
var light_node: OmniLight3D = null
var glow_mats: Array = []
var art_mat: StandardMaterial3D = null
var visual: MeshInstance3D = null

var _primary: StandardMaterial3D
var _secondary: StandardMaterial3D
var _base_primary := BASE_PRIMARY

func _ready() -> void:
	collision_layer = 1
	add_to_group("props")

func make_materials(primary_color := BASE_PRIMARY,
		secondary_color := BASE_SECONDARY) -> Dictionary:
	_base_primary = primary_color
	_primary = StandardMaterial3D.new()
	_primary.albedo_color = primary_color
	_primary.roughness = 0.82
	_secondary = StandardMaterial3D.new()
	_secondary.albedo_color = secondary_color
	_secondary.roughness = 0.88
	return {"primary": _primary, "secondary": _secondary}

func primary_material() -> StandardMaterial3D:
	return _primary

func secondary_material() -> StandardMaterial3D:
	return _secondary

func attach_mesh(mesh: Mesh) -> void:
	if mesh == null:
		return
	if visual != null and is_instance_valid(visual):
		visual.queue_free()
	visual = MeshInstance3D.new()
	visual.name = "Mesh"
	visual.mesh = mesh
	add_child(visual)

func add_box_collision(center: Vector3, size: Vector3,
		rot := Vector3.ZERO) -> CollisionShape3D:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = center
	col.rotation = rot
	add_child(col)
	return col

## Whole-object repaint (local application AND network echo). Fixtures
## carry their light with them.
func take_paint(color: Color) -> void:
	if _primary == null:
		return
	_primary.albedo_color = color
	_secondary.albedo_color = color.darkened(0.45)
	for m in glow_mats:
		var gm: StandardMaterial3D = m
		gm.albedo_color = color.lightened(0.35)
		gm.emission = color
	if art_mat != null:
		art_mat.albedo_color = color.lightened(0.6)
	if light_node != null:
		light_node.light_color = color

func is_tinted() -> bool:
	return _primary != null and _primary.albedo_color != _base_primary

func report_prop_hit() -> void:
	if not GameFlow.online or not Net.is_open():
		return
	Net.send({"t": Protocol.PROP_HIT, "id": prop_id})
