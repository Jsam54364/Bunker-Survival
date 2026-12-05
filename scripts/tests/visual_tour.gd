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
	main.new_game(-1, false)
	var home: HomeBunker = main.level
	await _shot("01_spawn")
	_place(Vector3(7.4, 0.05, 5.5), deg_to_rad(90.0), -0.08)
	await _shot("02_common_west")
	_place(Vector3(8.6, 0.05, 2.8), -2.11, -0.12)
	await _shot("03_dorm")
	_place(Vector3(1.6, 0.05, 5.6), 0.85, -0.18)
	await _shot("04_generator")
	_place(Vector3(5.4, 0.05, 6.5), 2.0, -0.15)
	await _shot("05_workshop")
	_place(Vector3(6.6, 0.05, 6.5), -1.79, -0.05)
	await _shot("06_utility")
	_place(Vector3(5.0, 0.05, 1.75), 0.0, 0.05)
	await _shot("07_airlock_blast_door")
	_place(Vector3(5.6, 0.05, 0.9), 0.55, 0.1)
	await _shot("07b_blast_frame_edge")
	_place(Vector3(5.6, 0.05, 3.0), 2.3, -0.2)
	await _shot("02b_common_crates")
	_place(Vector3(5.0, 0.7, -0.6), 0.0, 0.3)
	await _shot("08_stairs_up")
	_place(Vector3(5.0, 3.05, -4.5), 0.0, 0.0)
	await _shot("09_landing_exit")
	_place(Vector3(5.0, 3.05, -5.2), PI, -0.45)
	await _shot("10_stairs_down")
	home.lights.set_on(HomeBunker.Room.COMMON, false)
	home.switches[HomeBunker.Room.COMMON].set_on(false)
	_place(Vector3(6.5, 0.05, 5.3), 0.43, 0.0)
	await _shot("11_common_lights_off")
	main.menu.open()
	await _shot("12_pause_menu")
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
