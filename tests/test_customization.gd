extends Node
## Droid customisation: head/livery registry, model swapping, all livery
## shader modes, Kamikaze paint overlays, draggable preview, menu Style popup
## and profile persistence.

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	GameFlow.settings_open = false
	GameFlow.online = false
	await _run()
	_finish()

func _run() -> void:
	_test_registry()
	await _test_heads()
	await _test_liveries()
	await _test_preview()
	await _test_menu_style_popup()

func _test_registry() -> void:
	_check(BotCustomization.HEAD_IDS.size() >= 9,
		"head roster has at least nine styles (%d)" %
		BotCustomization.HEAD_IDS.size())
	_check(BotCustomization.head_name("birthday_cake") == "Birthday Cake",
		"Birthday Cake head is in the roster")
	_check(BotCustomization.BODY_IDS.size() >= 7,
		"livery roster has at least seven skins (%d)" %
		BotCustomization.BODY_IDS.size())
	_check(BotCustomization.DEFAULT_HEAD == BotCustomization.RANDOM_ID
			and BotCustomization.DEFAULT_BODY == BotCustomization.RANDOM_ID,
		"Random is the default Head and Body selection")
	_check(BotCustomization.normalize_head("bogus") == BotCustomization.RANDOM_ID
			and BotCustomization.normalize_body("") == BotCustomization.RANDOM_ID,
		"unknown saved styles fall back to Random")
	_check(BotCustomization.cycle_head("random", 1) == "dome"
			and BotCustomization.cycle_head("random", -1)
			== BotCustomization.HEAD_IDS[BotCustomization.HEAD_IDS.size() - 1],
		"head choices include Random and cycle through every concrete style")
	_check(BotCustomization.cycle_body("random", 1) == "circles"
			and BotCustomization.cycle_body("random", -1)
			== BotCustomization.BODY_IDS[BotCustomization.BODY_IDS.size() - 1],
		"body choices include Random and cycle through every concrete skin")
	_check(BotCustomization.head_name("cube") == "Cube"
			and BotCustomization.body_name("stripes") == "Racing Stripes"
			and BotCustomization.head_name("random") == "Random"
			and BotCustomization.body_name("random") == "Random",
		"styles and Random have readable display names")
	var resolved_heads := {}
	var resolved_bodies := {}
	var resolved_valid := true
	for seed in 24:
		var rh := BotCustomization.resolve_head("random", seed)
		var rb := BotCustomization.resolve_body("random", seed)
		resolved_valid = resolved_valid \
			and rh in BotCustomization.HEAD_IDS \
			and rb in BotCustomization.BODY_IDS
		resolved_heads[rh] = true
		resolved_bodies[rb] = true
	_check(resolved_valid and resolved_heads.size() >= 2
			and resolved_bodies.size() >= 2,
		"Random resolves across multiple concrete heads and bodies")

func _count_head_meshes(node: Node) -> int:
	var n := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		n += _count_head_meshes(child)
	return n

func _min_world_z(node: Node) -> float:
	var out := INF
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var aabb := mi.mesh.get_aabb()
			for corner in 8:
				var p: Vector3 = mi.global_transform * aabb.get_endpoint(corner)
				out = minf(out, p.z)
	for child in node.get_children():
		out = minf(out, _min_world_z(child))
	return out

func _test_heads() -> void:
	var host := Node3D.new()
	add_child(host)
	var model := PlayerModel.new()
	host.add_child(model)
	await get_tree().process_frame
	_check(model.get_head_selection() == "random"
			and model.get_body_selection() == "random"
			and model.get_head_style() in BotCustomization.HEAD_IDS
			and model.get_body_style() in BotCustomization.BODY_IDS,
		"new model defaults to Random selection with a concrete resolved style")
	var dome := model.get_node_or_null("HeadPivot/HeadDome") as MeshInstance3D
	_check(dome != null and dome.mesh is SphereMesh
			and (dome.mesh as SphereMesh).is_hemisphere
			and absf((dome.mesh as SphereMesh).radius - 0.3) < 0.001,
		"The Dome head keeps the original 0.3 m hemisphere")
	for style in BotCustomization.HEAD_IDS:
		var id := String(style)
		model.set_customization(id, "circles")
		_check(model.get_head_style() == id,
			"model selects %s head" % id)
		var visible_roots := 0
		var visible_meshes := 0
		for root_style in model._head_roots.keys():
			var root: Node3D = model._head_roots[root_style]
			if root.visible:
				visible_roots += 1
				visible_meshes += _count_head_meshes(root)
		_check(visible_roots == 1 and visible_meshes >= 1,
			"%s head shows one visible silhouette (%d meshes)" % [
				id, visible_meshes])
		# Eye/gun stay forward and on the shared muzzle helper for every head.
		var eye := model.get_node_or_null("HeadPivot/EyeMount") as Node3D
		model.set_aim_pitch(0.0)
		var muzzle_pos := model.muzzle.global_position
		var expected := PlayerModel.muzzle_world(host.global_position, 0.0, 0.0)
		_check(eye != null and muzzle_pos.distance_to(expected) < 0.01
				and absf(eye.global_position.x - muzzle_pos.x) < 0.001,
			"%s head keeps the forward eye/blaster rig aligned" % id)
		# Nothing on the head may stick out in front of the eye lens.
		var lens := model.get_node("HeadPivot/EyeMount/EyeLens") as MeshInstance3D
		var lens_front := lens.global_position.z - 0.055
		var head_front := _min_world_z(model._head_roots[id])
		_check(lens_front < head_front - 0.01,
			"%s head leaves the eye unobscured (lens %.3f vs head %.3f)" % [
				id, lens_front, head_front])
		# Kamikaze paint overlay matches the selected head silhouette.
		model.set_kamikaze(true)
		var active_paint_visible := false
		var other_paint_visible := false
		for pstyle in model._paint_head_roots.keys():
			var proot: Node3D = model._paint_head_roots[pstyle]
			if proot.visible and String(pstyle) == id:
				active_paint_visible = true
			elif proot.visible:
				other_paint_visible = true
		_check(model._paint_head_root.visible and active_paint_visible
				and not other_paint_visible,
			"kamikaze paint overlay follows the %s head" % id)
		model.set_kamikaze(false)
		_check(not model._paint_head_root.visible,
			"kamikaze paint overlay hides again for %s" % id)
	# Crown crenellations ring the whole circumference (not just a single fin).
	var crown_root: Node3D = model._head_roots["crown"]
	var crown_teeth: Array = []
	for child in crown_root.get_children():
		if child is MeshInstance3D and String(child.name).begins_with("CrownTooth"):
			crown_teeth.append(child)
	var x_min := INF
	var x_max := -INF
	var z_min := INF
	var z_max := -INF
	for tooth in crown_teeth:
		x_min = minf(x_min, (tooth as Node3D).position.x)
		x_max = maxf(x_max, (tooth as Node3D).position.x)
		z_min = minf(z_min, (tooth as Node3D).position.z)
		z_max = maxf(z_max, (tooth as Node3D).position.z)
	_check(crown_teeth.size() >= 8 and x_max - x_min > 0.3
			and z_max - z_min > 0.3,
		"crown has crenellations around its circumference (%d teeth, %.2f x %.2f)" % [
			crown_teeth.size(), x_max - x_min, z_max - z_min])
	# Birthday Cake has cake tiers, candles and flames.
	var cake_root: Node3D = model._head_roots["birthday_cake"]
	var cake_meshes: Array = []
	for child in cake_root.get_children():
		if child is MeshInstance3D:
			cake_meshes.append(child)
	var candles := 0
	var flames := 0
	var flame_glow := false
	for mesh in cake_meshes:
		var n := String((mesh as Node).name)
		if n.contains("CakeCandle"):
			candles += 1
		elif n.contains("CakeFlame"):
			flames += 1
			var m := (mesh as MeshInstance3D).material_override as StandardMaterial3D
			if m != null and m.emission_enabled and m.emission_energy_multiplier > 1.0:
				flame_glow = true
	_check(candles == 5 and flames == 5 and flame_glow,
		"Birthday Cake has five candles with glowing flames")
	# Random selections are deterministic for the same seed and pick from
	# the concrete roster.
	model.set_customization("random", "random", 17)
	var rand_head_1 := model.get_head_style()
	var rand_body_1 := model.get_body_style()
	model.set_customization("random", "random", 17)
	_check(model.get_head_selection() == "random"
			and model.get_body_selection() == "random"
			and model.get_head_style() == rand_head_1
			and model.get_body_style() == rand_body_1
			and rand_head_1 in BotCustomization.HEAD_IDS
			and rand_body_1 in BotCustomization.BODY_IDS,
		"Random model selection resolves consistently for a seed")
	host.queue_free()
	await get_tree().process_frame

func _test_liveries() -> void:
	var host := Node3D.new()
	add_child(host)
	var model := PlayerModel.new()
	host.add_child(model)
	await get_tree().process_frame
	var color := Color(0.92, 0.25, 0.18)
	model.set_color(color)
	for i in BotCustomization.BODY_IDS.size():
		var id := String(BotCustomization.BODY_IDS[i])
		model.set_customization("cube", id)
		_check(model.get_body_style() == id,
			"model selects %s livery" % id)
		_check(absf(float(model._body_mat.get_shader_parameter("skin_mode")) - float(i)) < 0.01
				and absf(float(model._head_mat.get_shader_parameter("skin_mode")) - float(i)) < 0.01,
			"%s livery drives body + head shader modes" % id)
		_check((model._body_mat.get_shader_parameter("accent") as Color).is_equal_approx(color)
				and (model._head_mat.get_shader_parameter("accent") as Color).is_equal_approx(color),
			"%s livery keeps the player colour accent" % id)
	# Hit impact still crossfades all the way across a non-default livery.
	model.set_customization("mohawk", "camo")
	var new_color := Color(0.2, 0.82, 0.38)
	model.play_hit_impact(color, new_color, 0.5)
	for i in 40:
		model._process(1.0 / 60.0)
	_check(absf(float(model._body_mat.get_shader_parameter("color_mix")) - 1.0) < 0.001
			and (model._body_mat.get_shader_parameter("accent") as Color).is_equal_approx(new_color),
		"hit recolour completes on non-default livery/head")
	host.queue_free()
	await get_tree().process_frame

func _test_preview() -> void:
	var preview := BotStylePreview.new()
	add_child(preview)
	await get_tree().process_frame
	var pal := GameConfig.new()
	preview.set_style("crown", "splatter", pal.palette_color(5))
	var pm := preview.get_preview_model()
	_check(pm != null and pm.get_head_style() == "crown"
			and pm.get_body_style() == "splatter",
		"preview model applies the selected head and livery")
	preview.set_style("random", "random", pal.palette_color(5), 123)
	_check(preview.get_head_selection() == "random"
			and preview.get_body_selection() == "random"
			and pm.get_head_style() in BotCustomization.HEAD_IDS
			and pm.get_body_style() in BotCustomization.BODY_IDS,
		"preview supports Random selections with a seeded concrete roll")
	preview.set_style("crown", "splatter", pal.palette_color(5))
	_check(pm != null and pm._color_to.is_equal_approx(pal.palette_color(5)),
		"preview model uses the chosen preview colour")
	_check(preview._camera != null and preview._camera.current,
		"preview provides an active 3D camera")
	_check(preview._viewport.size.x >= BotStylePreview.PREVIEW_SIZE.x * 2
			and preview._viewport.size.y >= BotStylePreview.PREVIEW_SIZE.y * 2
			and preview._viewport.msaa_3d == Viewport.MSAA_4X
			and preview._viewport.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA,
		"preview renders supersampled with MSAA + FXAA (%s)" %
			str(preview._viewport.size))
	_check(preview._display != null and preview._display.texture != null
			and preview._display.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR,
		"preview is downscaled through a linear-filtered display texture")
	var yaw0 := preview.camera_yaw()
	var pitch0 := preview.camera_pitch()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(100, 100)
	preview._gui_input(press)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(60, -24)
	preview._gui_input(drag)
	_check(absf(preview.camera_yaw() - yaw0) > 0.1
			and preview.camera_pitch() > pitch0,
		"dragging the preview orbits the camera")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	preview._gui_input(release)
	var yaw_after_release := preview.camera_yaw()
	drag.relative = Vector2(60, 0)
	preview._gui_input(drag)
	_check(absf(preview.camera_yaw() - yaw_after_release) < 0.001,
		"preview stops orbiting after mouse release")
	# Pitch clamps so the camera never flips under the floor or over the top.
	press.pressed = true
	preview._gui_input(press)
	drag.relative = Vector2(0, -100000)
	preview._gui_input(drag)
	_check(preview.camera_pitch() <= BotStylePreview.PITCH_MAX + 0.001,
		"preview pitch clamps at the upper limit")
	drag.relative = Vector2(0, 100000)
	preview._gui_input(drag)
	_check(preview.camera_pitch() >= BotStylePreview.PITCH_MIN - 0.001,
		"preview pitch clamps at the lower limit")
	preview.reset_view()
	_check(absf(preview.camera_yaw() - BotStylePreview.DEFAULT_YAW) < 0.001
			and absf(preview.camera_pitch() - BotStylePreview.DEFAULT_PITCH) < 0.001,
		"reset returns the preview to its three-quarter front angle")
	preview.queue_free()
	await get_tree().process_frame

func _test_menu_style_popup() -> void:
	# Start from clean defaults and exercise the real menu popup.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		"user://spectrum.cfg"))
	GameFlow.head_style = BotCustomization.DEFAULT_HEAD
	GameFlow.body_style = BotCustomization.DEFAULT_BODY
	var menu: Control = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._open_host_setup()
	_check(menu._host_style_btn != null and menu._host_style_btn.text == "STYLE",
		"HOST setup has a Style button beside the player name")
	var menu_bg := menu.get_node_or_null("AnimatedBackground") as ColorRect
	_check(menu._menu_background_material != null
			and menu_bg != null
			and menu_bg.material == menu._menu_background_material
			and menu._popup_blocker.material == menu._menu_background_material,
		"modal blocker reuses the main menu background shader")
	var host_sb := menu._host_popup.get_theme_stylebox("panel") as StyleBoxFlat
	_check(host_sb != null and host_sb.bg_color.a >= 0.999,
		"HOST modal panel has an opaque background")
	menu._open_join()
	_check(menu._join_style_btn != null and menu._join_style_btn.text == "STYLE"
			and menu._lobby_style_btn != null,
		"JOIN and connected lobby expose Style buttons")
	var join_sb := menu._online_popup.get_theme_stylebox("panel") as StyleBoxFlat
	_check(join_sb != null and join_sb.bg_color.a >= 0.999,
		"JOIN modal panel has an opaque background")
	menu._open_style_popup()
	await get_tree().process_frame
	_check(menu._style_popup != null and menu._style_popup.visible
			and menu._style_preview != null and menu._popup_blocker.visible,
		"Style button opens the BOT STYLE popup over the lobby")
	_check(menu._style_backdrop != null and menu._style_backdrop.visible
			and menu._style_backdrop.material == menu._menu_background_material
			and menu._style_backdrop.mouse_filter == Control.MOUSE_FILTER_STOP,
		"Style modal draws an opaque gradient click-blocking backdrop")
	_check(menu._style_backdrop.get_index() > menu._online_popup.get_index()
			and menu._style_popup.get_index() > menu._style_backdrop.get_index(),
		"Style backdrop covers the underlying modal and sits under its panel")
	_check("RANDOM" in menu._style_head_label.text
			and "RANDOM" in menu._style_body_label.text
			and menu._style_preview.get_preview_model().get_head_selection() == "random"
			and menu._style_preview.get_preview_model().get_body_selection() == "random",
		"style popup defaults to Random Head and Body")
	menu._style_head_next.pressed.emit()
	menu._style_body_next.pressed.emit()
	_check(GameFlow.head_style == BotCustomization.cycle_head("random", 1)
			and GameFlow.body_style == BotCustomization.cycle_body("random", 1),
		"arrow buttons cycle from Random into concrete head and body styles")
	_check(menu._style_preview.get_preview_model().get_head_selection() == GameFlow.head_style
			and menu._style_preview.get_preview_model().get_body_selection() == GameFlow.body_style
			and menu._style_preview.get_preview_model().get_head_style() == GameFlow.head_style
			and menu._style_preview.get_preview_model().get_body_style() == GameFlow.body_style,
		"arrow selections update the live 3D preview model")
	menu._style_color_slider.value = 7
	await get_tree().process_frame
	var pal := GameConfig.new()
	_check(menu._style_preview.get_preview_model()._color_to.is_equal_approx(
			pal.palette_color(7))
			and menu._style_color_label.text == pal.palette_color_name(7),
		"colour preview slider recolours the preview with a palette colour")
	# Persistence of both selections.
	_check(menu._load_head_style() == GameFlow.head_style
			and menu._load_body_style() == GameFlow.body_style,
		"head and body selections persist alongside the player name")
	menu._cycle_style_head(-1)
	menu._cycle_style_body(-1)
	_check(GameFlow.head_style == "random" and GameFlow.body_style == "random",
		"cycling backwards returns to the Random defaults")
	menu._close_style_popup()
	_check(not menu._style_popup.visible and not menu._style_backdrop.visible
			and menu._popup_blocker.visible,
		"closing Style hides its backdrop and keeps the underlying modal blocked")
	menu._online_close_btn.pressed.emit()
	_check(not menu._popup_blocker.visible,
		"closing the lobby releases the blocker after Style")
	menu.queue_free()
	await get_tree().process_frame
	GameFlow.head_style = BotCustomization.DEFAULT_HEAD
	GameFlow.body_style = BotCustomization.DEFAULT_BODY
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		"user://spectrum.cfg"))

func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  ok  %s" % msg)
	else:
		_failed += 1
		printerr("  FAIL %s" % msg)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("CUSTOMIZATION: PASS (%d checks)" % _passed)
	else:
		printerr("CUSTOMIZATION: FAIL (%d passed, %d failed)" %
			[_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
