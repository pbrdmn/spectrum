extends Node
## Visual probe: render head + livery contact-sheet frames from the actual
## BotStylePreview SubViewport. Not part of the headless test suite.

func _ready() -> void:
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(host)
	var preview := BotStylePreview.new()
	preview.position = Vector2(20, 20)
	preview.size = Vector2(420, 300)
	host.add_child(preview)
	await get_tree().process_frame
	var pal := GameConfig.new()
	var color := pal.palette_color(5)
	var head_dir := "/tmp/opencode/heads"
	var body_dir := "/tmp/opencode/liveries"
	DirAccess.make_dir_recursive_absolute(head_dir)
	DirAccess.make_dir_recursive_absolute(body_dir)
	for head in BotCustomization.HEAD_IDS:
		preview.set_style(String(head), "circles", color)
		for i in 4:
			await get_tree().process_frame
		var img := preview._viewport.get_texture().get_image()
		img.save_png("%s/%s.png" % [head_dir, String(head)])
	for body in BotCustomization.BODY_IDS:
		preview.set_style("dome", String(body), color)
		for i in 4:
			await get_tree().process_frame
		var img := preview._viewport.get_texture().get_image()
		img.save_png("%s/%s.png" % [body_dir, String(body)])
	host.queue_free()
	await get_tree().process_frame
	var menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._open_join()
	menu._open_style_popup()
	for i in 6:
		await get_tree().process_frame
	var modal_img := get_viewport().get_texture().get_image()
	modal_img.save_png("/tmp/opencode/style_modal.png")
	print("PROBE DONE")
	get_tree().quit()
