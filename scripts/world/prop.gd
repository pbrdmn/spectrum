class_name Prop
extends StaticBody3D
## A 2001-kit prop (v0.9.0): furniture / greeblies / wall art scattered
## through the arena. All bland greys by design — but any paintball hit
## TINTS THE WHOLE OBJECT to the paint colour (primary takes the hue,
## secondary a darkened shade, emissive screens stay cold white).
##
## Networking (ADR-0014 model): tints are cosmetic. Offline/listen the
## local hit applies immediately; online, the hitting client reports
## {prop_hit id} and the SERVER rebroadcasts {prop_paint id color} so
## every mirror converges (last writer wins; late joiners receive the
## accumulated state in START). Colours carry no score meaning.

## Stable table index — protocol identity for PROP_HIT/PROP_PAINT.
var prop_id := -1

## Kind label ("table", "chair", ...) — placement bookkeeping and tests.
var kind_name := ""

## Lighting fixtures register here so take_paint can recolour photons:
## the OmniLight (if any) plus every emissive/glow material and artwork
## surface that should shift with the paint.
var light_node: OmniLight3D = null
var glow_mats: Array = []   # StandardMaterial3D entries
var art_mat: StandardMaterial3D = null  # artwork quad (albedo x texture)

var _primary: StandardMaterial3D
var _secondary: StandardMaterial3D

func _ready() -> void:
	collision_layer = 1
	add_to_group("props")

## Build the shared material pair for this prop instance (per-prop clones
## so tinting one never bleeds into its neighbours; cheap — one pair per
## prop, bounded by prop count).
func make_materials() -> Dictionary:
	_primary = StandardMaterial3D.new()
	_primary.albedo_color = Color(0.52, 0.54, 0.58)
	_primary.roughness = 0.85
	_secondary = StandardMaterial3D.new()
	_secondary.albedo_color = Color(0.3, 0.31, 0.34)
	_secondary.roughness = 0.9
	return {"primary": _primary, "secondary": _secondary}

func primary_material() -> StandardMaterial3D:
	return _primary

func secondary_material() -> StandardMaterial3D:
	return _secondary

## Whole-object repaint (local application AND network echo). Fixtures
## carry their light with them: struck lamps cast their new colour.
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
	return _primary != null and _primary.albedo_color != Color(0.52, 0.54, 0.58)

## Online: tell the server this prop was struck so it can stamp the
## sender's authoritative colour and echo PROP_PAINT to every mirror.
func report_prop_hit() -> void:
	if not GameFlow.online or not Net.is_open():
		return
	Net.send({"t": Protocol.PROP_HIT, "id": prop_id})