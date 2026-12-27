extends Node
## Countdown splat overlay: full-screen paint splat per number, colour/seed
## changes each second, cancel cleans up, and the reveal slides off screen.

var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	await _run()
	_finish()

func _run() -> void:
	await get_tree().process_frame
	var overlay = SplatOverlay
	overlay.cancel()
	overlay.show_countdown(3)
	_check(overlay.is_active() and overlay.visible,
		"countdown splat overlay is visible")
	_check(overlay.get_count_text() == "3",
		"first splat shows 3 (%s)" % overlay.get_count_text())
	var mat: ShaderMaterial = overlay._splat.material
	var c3: Color = mat.get_shader_parameter("splat_color")
	var s3: float = float(mat.get_shader_parameter("seed"))
	_check(c3 != Color.WHITE, "splat has a paint colour (%s)" % str(c3))
	_check(overlay._splat.mouse_filter == Control.MOUSE_FILTER_IGNORE \
			and overlay._number.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"splat and count visuals still ignore mouse input")
	# The splat is compact (just a bit larger than the digit), not full-screen.
	var viewport_size: Vector2 = overlay.get_viewport().get_visible_rect().size
	_check(overlay._input_blocker.visible
			and overlay._input_blocker.mouse_filter == Control.MOUSE_FILTER_STOP
			and overlay._input_blocker.size.x >= viewport_size.x
			and overlay._input_blocker.size.y >= viewport_size.y,
		"countdown blocker covers the screen and stops clicks on buttons behind")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	overlay._input(click)
	_check(overlay.get_viewport().is_input_handled(),
		"countdown consumes mouse-button presses before the menu sees them")
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.pressed = true
	overlay._input(key)
	_check(overlay.get_viewport().is_input_handled(),
		"countdown consumes keyboard presses before the menu sees them")
	var font_sz: int = overlay._number.get_theme_font_size("font_size")
	_check(overlay._splat.size.x <= viewport_size.x * 0.45 \
			and overlay._splat.size.x >= float(font_sz) \
			and overlay._splat.size.x <= float(font_sz) * 1.8,
		"countdown splat is a compact impact slightly larger than the number (%s)" \
			% str(overlay._splat.size))
	# Each number's splat slides downward during its countdown second.
	var base_y: float = overlay._item.position.y
	await get_tree().create_timer(0.28).timeout
	_check(overlay._item.position.y > base_y + 10.0,
		"first countdown splat slides down the screen (y %.0f -> %.0f)" % [
			base_y, overlay._item.position.y])
	overlay.show_countdown(2)
	_check(absf(overlay._item.position.y - base_y) < 2.0
			and overlay._splat_slide_tween != null
			and overlay._splat_slide_tween.is_valid(),
		"next splat restarts at centre and starts sliding again")
	await get_tree().create_timer(0.28).timeout
	_check(overlay._item.position.y > base_y + 10.0,
		"second countdown splat also slides down (y=%.0f)" %
			overlay._item.position.y)
	var c2: Color = mat.get_shader_parameter("splat_color")
	var s2: float = float(mat.get_shader_parameter("seed"))
	_check(overlay.get_count_text() == "2", "second splat shows 2")
	_check(not c2.is_equal_approx(c3) and absf(s2 - s3) > 0.01,
		"each number uses a fresh splat colour/shape")
	overlay.show_countdown(1)
	_check(overlay.get_count_text() == "1", "third splat shows 1")
	# Same number repeat (late/countdown ticks) does not change state.
	overlay.show_countdown(1)
	_check(overlay.get_count_text() == "1" and overlay.is_active(),
		"repeated countdown tick stays on the same number")
	overlay.cancel()
	_check(not overlay.is_active() and not overlay.visible
			and not overlay._input_blocker.visible,
		"cancel hides the overlay and its input blocker")
	# Slide-down reveal: starts visible moving down, then finishes hidden.
	overlay.show_countdown(1)
	overlay._slide_down(0.12)
	await get_tree().create_timer(0.05).timeout
	_check(overlay.visible and overlay._slide.position.y > 0.0
			and not overlay._input_blocker.visible,
		"reveal slides the splat down (y=%.0f) and releases input" \
			% overlay._slide.position.y)
	await get_tree().create_timer(0.2).timeout
	_check(not overlay.visible and not overlay.is_active(),
		"slide finishes by clearing the overlay")
	_check(absf(overlay._slide.position.y) < 0.1,
		"slide position resets after reveal")
	overlay.cancel()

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
		print("COUNTDOWN SPLAT: PASS (%d checks)" % _passed)
	else:
		printerr("COUNTDOWN SPLAT: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)
