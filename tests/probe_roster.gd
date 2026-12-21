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
	# Click simulation: toggle our own checkbox and watch Net.is_ready.
	var mine_cb = menu._roster_list.get_child(0) as CheckBox
	print("DBG before: is_ready=", Net.is_ready, " cb=", mine_cb.button_pressed,
		" disabled=", mine_cb.disabled)
	mine_cb.button_pressed = false
	await get_tree().create_timer(0.3).timeout
	print("DBG after uncheck click: is_ready=", Net.is_ready,
		" cb=", (menu._roster_list.get_child(0) as CheckBox).button_pressed)
	mine_cb = menu._roster_list.get_child(0) as CheckBox
	mine_cb.button_pressed = true
	await get_tree().create_timer(0.3).timeout
	print("DBG after recheck: is_ready=", Net.is_ready)
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/roster.png")
	get_tree().quit()