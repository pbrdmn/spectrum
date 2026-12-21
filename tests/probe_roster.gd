extends Node
## Visual probe: lobby roster rows with a fake roster (no server needed).
## Not part of the test suite.

func _ready() -> void:
	var menu = load("res://scenes/menu.tscn").instantiate()
	add_child(menu)
	menu._open_online()
	Net.my_ws_id = 1
	Net.is_ready = true
	Net.roster = [
		{"id": 0, "ws": 1, "name": "You", "color": 0, "ready": true, "bot": false},
		{"id": 1, "ws": 2, "name": "Bob", "color": 1, "ready": false, "bot": false},
		{"id": 2, "ws": 3, "name": "Cy", "color": 3, "ready": false, "bot": false},
		{"id": 3, "ws": 4, "name": "Dee", "color": 5, "ready": true, "bot": false},
	]
	menu._roster_scroll.visible = true
	menu._ready_count.visible = true
	menu._actions_row.visible = true
	menu._refresh_lobby()
	await get_tree().create_timer(0.3).timeout
	# Toggle our own checkbox the way a click does (toggled signal):
	# the optimistic echo must make the rebuilt row show the new state
	# immediately, even with no server echo.
	var mine_cb = menu._roster_list.get_child(0) as CheckBox
	print("DBG before: is_ready=", Net.is_ready, " cb=", mine_cb.button_pressed)
	mine_cb.button_pressed = false
	await get_tree().create_timer(0.3).timeout
	var row0: Dictionary = Net.roster[0]
	var cb_after = menu._roster_list.get_child(0) as CheckBox
	print("DBG after uncheck: is_ready=", Net.is_ready,
		" cb=", cb_after.button_pressed, " roster_row_ready=", row0.ready,
		" ready_btn=", menu._ready_button.text)
	mine_cb = menu._roster_list.get_child(0) as CheckBox
	mine_cb.button_pressed = true
	await get_tree().create_timer(0.3).timeout
	print("DBG after recheck: is_ready=", Net.is_ready,
		" cb=", (menu._roster_list.get_child(0) as CheckBox).button_pressed)
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/roster.png")
	get_tree().quit()