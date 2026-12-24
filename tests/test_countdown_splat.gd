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
		"overlay does not block UI input")
	overlay.show_countdown(2)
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
	_check(not overlay.is_active() and not overlay.visible,
		"cancel hides the overlay")
	# Slide-down reveal: starts visible moving down, then finishes hidden.
	overlay.show_countdown(1)
	overlay._slide_down(0.12)
	await get_tree().create_timer(0.05).timeout
	_check(overlay.visible and overlay._slide.position.y > 0.0,
		"reveal slides the splat down (y=%.0f)" % overlay._slide.position.y)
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
