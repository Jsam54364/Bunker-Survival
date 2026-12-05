extends Node
## Dev tool: screenshots of your arms (poses, reach, the watch) to /tmp/hands. Needs GL:
##   xvfb-run -s "-screen 0 1600x720x24" godot --rendering-driver opengl3 \
##     --resolution 1600x720 res://scenes/tests/hands_tour.tscn

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute("/tmp/hands")
	Settings.set_value("subtitles", false)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.6)
	main.new_game(-1, false)
	var vm: Viewmodel = main.viewmodel
	_place(Vector3(7.4, 0.05, 5.5), deg_to_rad(90.0), -0.08)
	await _shot("01_rest")
	if OS.get_cmdline_user_args().has("rest"):
		get_tree().quit()
		return
	for pose in ["ready", "point", "grip", "pinch", "open", "carry", "fist"]:
		vm.test_vp = Vector2(main.world_vp.size) * Vector2(0.6, 0.58)
		vm.test_pose = pose
		await _shot("02_pose_%s" % pose)
	vm.test_pose = ""
	Game.minute_of_day = 10 * 60 + 8
	Game.day = 3
	vm.set_watch(true)
	await _wait(0.6)
	await _shot("03_watch")
	vm.dose = 0.7
	await _shot("03b_watch_dosed")
	vm.set_watch(false)
	vm.dose = 0.0
	# The gauge panel on the generator room's south wall, and the hand ready by it.
	_place(Vector3(-0.9, 0.05, 4.95), PI, -0.08)
	await _wait(1.5)
	await _shot("04_gauges")
	_place(Vector3(-0.95, 0.05, 5.25), PI + 0.1, -0.12)
	await _wait(0.8)
	await _shot("04b_gauges_close")
	# Looking at the airlock wheel: the hand shapes up to grip.
	_place(Vector3(5.0, 0.05, 1.25), 0.0, -0.42)
	await _wait(0.6)
	await _shot("05_aim_wheel")
	get_tree().quit()


func _place(pos: Vector3, yaw: float, pitch: float) -> void:
	main.player.global_position = pos
	main.player.velocity = Vector3.ZERO
	main.player.face(yaw, pitch)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _shot(name: String) -> void:
	await _wait(0.45)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/hands/%s.png" % name)
	print("shot ", name)
