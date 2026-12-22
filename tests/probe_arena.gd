extends Node3D
## Visual probe: render the circular arena from above and from the floor.
## Not part of the test suite.

func _ready() -> void:
	var info := ArenaMap.build(self)
	var cam := Camera3D.new()
	cam.current = true
	add_child(cam)
	# Overhead view: ring, spokes, decks, hub, spawn bands.
	cam.position = Vector3(0, 120, 0.1)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/arena-top.png")
	# Floor view from mid-lane looking across the bowl (mid-lane spot:
	# the old spawn-adjacent framing ended up nose-to-wall after the maze).
	var s: Vector3 = info.spawns[0]
	cam.position = Vector3(s.x * 0.55, 1.7, s.z * 0.55)
	# Face the centre: forward is -Z rotated by yaw => yaw = atan2(x, z).
	cam.rotation_degrees = Vector3(-5, rad_to_deg(atan2(cam.position.x, cam.position.z)), 0)
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/arena-floor.png")
	# Look UP at the canopy + stars through the structure.
	cam.position = Vector3(10.0, 1.7, 6.0)
	cam.rotation_degrees = Vector3(55.0, rad_to_deg(atan2(-10.0, -6.0)) + 180.0, 0)
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/opencode/arena-canopy.png")
	print("DBG spawns=", info.spawns.size(), " footprints=", info.footprints.size())
	get_tree().quit()