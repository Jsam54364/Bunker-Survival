extends Node
## Dev tool: walks the test room and saves screenshots to /tmp/tour. Needs a GL driver:
##   xvfb-run -s "-screen 0 1600x720x24" godot --rendering-driver opengl3 \
##     --resolution 1600x720 res://scenes/tests/visual_tour.tscn

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute("/tmp/tour")
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.6)
	main.menu.close()
	var p: Player = main.player
	await _shot("01_spawn_lamp_on")
	_place(Vector3(-1.2, 0.05, -1.0), deg_to_rad(-140.0), -0.12)
	await _shot("02_crates_pipes")
	_place(Vector3(0.6, 0.05, -0.6), deg_to_rad(95.0), -0.1)
	await _shot("03_lockers_west")
	_place(Vector3(-1.15, 0.05, -2.8), 0.0, -0.32)
	await _shot("04_switch_close")
	main.level.set_lamp(false)
	main.level.switch.on = false
	_place(Vector3(0, 0.05, 2.6), 0.0, 0.0)
	await _shot("05_lamp_off_flashlight")
	_place(Vector3(0.2, 0.05, -6.0), 0.0, 0.02)
	await _shot("06_corridor_blast_door")
	main.level.set_lamp(true)
	await _wait(0.6)
	_place(Vector3(0.1, 0.05, -10.5), PI, 0.0)
	await _shot("07_corridor_back_to_room")
	_place(Vector3(2.0, 0.05, -1.0), deg_to_rad(-30.0), 0.35)
	await _shot("08_lamp_glow_ceiling")
	Settings.set_value("tv_filter", false)
	_place(Vector3(0, 0.05, 2.6), 0.0, 0.0)
	await _shot("09_tv_filter_off")
	Settings.set_value("tv_filter", true)
	main.menu.open()
	await _shot("10_pause_menu")
	main.menu.close()
	get_tree().quit()


func _place(pos: Vector3, yaw: float, pitch: float) -> void:
	main.player.global_position = pos
	main.player.velocity = Vector3.ZERO
	main.player.face(yaw, pitch)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _shot(name: String) -> void:
	await _wait(0.5)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/tour/%s.png" % name)
	main.world_vp.get_texture().get_image().save_png("/tmp/tour/%s_raw.png" % name)
	print("shot ", name)
