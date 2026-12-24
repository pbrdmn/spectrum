extends Node
## Menu scene test: the web build's MAIN scene must load (a parse error
## here shows as a grey screen in the browser while every other suite
## stays green — they instantiate game.tscn, never the menu), and the
## join flow must report connection failure against a dead port.
##
## Run:  godot --headless res://tests/test_menu.tscn

const FINISH_FRAME := 90

var _menu: Control
var _frame := 0
var _passed := 0
var _failed := 0
var _finished := false

func _ready() -> void:
	_menu = load("res://scenes/menu.tscn").instantiate()
	add_child(_menu)
	_check(_menu != null and _menu._ready_button != null
		and _menu._status_label != null, "menu builds its lobby widgets")
	_check(_menu._map_option != null \
			and _menu._map_option.item_count == MapRegistry.list().size() \
			and _menu._map_option.item_count >= 5,
		"SOLO map selector lists all ship maps (%d)" \
			% (_menu._map_option.item_count if _menu._map_option != null else 0))
	_check(_menu._lan_list != null and _menu._lobby_map_option != null,
		"online popup builds LAN browser + host lobby settings")
	# Join against a definitely-dead port (a real server may be running on
	# the default one on this machine): the failure path must report
	# instead of hanging.
	_menu._open_host()
	_check(_menu._host_popup != null and _menu._host_popup.visible
			and _menu._host_name_edit != null and _menu._host_map_option != null,
		"HOST opens the host/invite panel")
	_menu._host_url_edit.text = "ws://127.0.0.1:7901"
	_menu._check_server()
	_check(_menu._url_edit.text == _menu._host_url_edit.text,
		"host address edits sync to the JOIN field")
	_menu._copy_invite()
	_menu._open_online()
	# is_visible_in_tree(): a child's own .visible stays true while a
	# parent row hides it; effective visibility is what the check wants.
	_check(not _menu._ready_button.is_visible_in_tree()
			and not _menu._start_button.is_visible_in_tree()
			and not _menu._leave_btn.is_visible_in_tree()
			and _menu._join_btn.is_visible_in_tree(),
		"disconnected lobby hides ready/start/leave")
	_check(_menu._popup_blocker.visible,
		"open popup dims and blocks the background buttons")
	_menu._online_close_btn.pressed.emit()
	_check(not _menu._popup_blocker.visible,
		"closing the popup releases the background")
	_menu._open_online()
	_menu._url_edit.text = "ws://127.0.0.1:7901"
	_menu._name_edit.text = "Alice"
	_menu._save_name("Alice")
	_check(_menu._load_name() == "Alice", "name persists across sessions")
	# user:// survives between runs: clean up so later runs (and native
	# sessions) don't inherit the test's name.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		"user://spectrum.cfg"))
	_menu._join()
	_check(Net.local_name == "Alice",
		"name edit before joining is what gets sent")

func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_frame += 1
	if _frame == 60:
		_check("connection failed" in _menu._status_label.text,
			"dead-port JOIN reports the failure (%s)" % _menu._status_label.text)
	if _frame >= FINISH_FRAME:
		_finish()

func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
		print("  ok  %s" % message)
	else:
		_failed += 1
		printerr("  FAIL %s" % message)

func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _failed == 0 and _passed > 0:
		print("MENU: PASS (%d checks)" % _passed)
	else:
		printerr("MENU: FAIL (%d passed, %d failed)" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 and _passed > 0 else 1)