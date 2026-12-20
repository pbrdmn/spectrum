extends Node
## Visual probe: instantiate the game HUD standalone and screenshot the
## reticle. Not part of the test suite.

func _ready() -> void:
	var hud := GameHUD.new()
	add_child(hud)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/reticle.png")
	get_tree().quit()