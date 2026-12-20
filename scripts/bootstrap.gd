extends Node
## Main scene: picks the entry scene by build. Headless (dedicated server)
## builds boot the server scene directly; everything else boots the menu.
## Booting via this bootstrap instead of a scene switch keeps the server
## binary's tree clean (switching scenes from a menu _ready leaves the
## tree half-swapped and, in exported builds, the first post-handshake
## writes never reach the client).

func _ready() -> void:
	if DisplayServer.get_name() == "headless" and not OS.has_feature("web"):
		add_child(load("res://scenes/server.tscn").instantiate())
	else:
		add_child(load("res://scenes/menu.tscn").instantiate())