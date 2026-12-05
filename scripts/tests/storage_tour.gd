extends Node
## Dev tool: screenshots of the title screen, the new rooms, carrying and placing things
## and the pack, to /tmp/storage.
##   xvfb-run -s "-screen 0 1600x720x24" godot --rendering-driver opengl3 \
##     --resolution 1600x720 res://scenes/tests/storage_tour.tscn

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.set_value("subtitles", false)
	DirAccess.make_dir_recursive_absolute("/tmp/storage")
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(2.5)
	await _shot("01_title")
	main.title._show_slots("new")
	await _wait(0.3)
	await _shot("02_title_new_game_slots")
	main.title._slots_panel.visible = false
	main.menu.settings_only = true
	main.menu.open()
	await _wait(0.3)
	await _shot("03_title_settings")
	main.menu.close()
	main.new_game(-1, false)
	await _wait(0.5)
	var home: HomeBunker = main.level
	Systems.set_generator(true)
	_look_at(Vector3(1.1, 0.05, 6.4), Vector3(-0.9, 0.7, 7.6))
	await _wait(0.3)
	await _shot("04_med_bay")
	_look_at(Vector3(1.3, 0.05, 7.3), Vector3(-1.2, 1.1, 6.4))
	await _shot("05_med_bay_sink_cabinet")
	_look_at(Vector3(11.0, 0.05, 6.5), Vector3(11.0, 0.8, 9.6))
	await _shot("06_bathroom")
	home.shower_valve.interact(main.player)
	_look_at(Vector3(10.6, 0.05, 7.6), Vector3(11.4, 1.0, 9.4))
	await _wait(0.3)
	await _shot("07_shower_running")
	_look_at(Vector3(5.0, 0.05, 8.4), Vector3(5.0, 1.2, 12.0))
	await _shot("08_hangar_corridor")
	_look_at(Vector3(5.2, 0.05, 10.7), Vector3(3.0, 1.0, 13.5))
	await _wait(0.2)
	await _shot("09_hangar_truck")
	_look_at(Vector3(6.5, 0.05, 12.5), Vector3(9.4, 0.7, 11.2))
	await _shot("10_hangar_barrels_crates")
	_look_at(Vector3(2.5, 0.05, 12.0), Vector3(-1.5, 1.2, 12.5))
	await _shot("11_hangar_racks")
	_look_at(Vector3(4.6, 0.05, 6.6), Vector3(2.4, 0.9, 8.8))
	await _shot("12_workshop")
	_look_at(Vector3(0.6, 0.05, 4.9), Vector3(-0.8, 0.6, 2.6))
	await _shot("13_generator_room_barrels")
	_look_at(Vector3(10.0, 0.05, 3.6), Vector3(9.8, 0.8, 5.6))
	await _shot("14_dorm")
	# Holding things.
	_look_at(Vector3(4.6, 0.05, 5.4), Vector3(4.6, 0.6, 4.0))
	await _wait(0.1)
	var tin: Pickup = home.spawn_item("can_food", main.player.camera.global_transform * Transform3D(Basis(), main.HAND))
	tin.grab()
	main.held = tin
	await _wait(0.6)
	await _shot("15_holding_tin_buttons")
	main.drop_held()
	var chair: Furniture = null
	for f: Furniture in home.furniture:
		if f.uid == "common_room_chair_1":
			chair = f
	main._start_move(chair)
	_look_at(Vector3(4.8, 0.05, 5.0), Vector3(6.3, 0.0, 5.0))
	await _wait(0.3)
	await _shot("16_moving_chair_fits")
	_look_at(Vector3(5.0, 0.05, 5.4), Vector3(3.75, 0.8, 5.4))
	await _wait(0.3)
	await _shot("17_moving_chair_blocked")
	main._end_move(false)
	Game.pack.clear()
	for id: String in ["fuel_can", "can_food", "can_food", "ration_bar", "bandage", "pills", "water_bottle", "keycard_red"]:
		Game.take(id)
	main.open_pack()
	await _wait(0.6)
	await _shot("18_pack")
	main.pack_view.close()
	main.menu.open()
	await _wait(0.3)
	await _shot("19_pause_menu")
	main.menu.close()
	get_tree().quit()


func _look_at(pos: Vector3, target: Vector3) -> void:
	main.player.global_position = pos
	main.player.velocity = Vector3.ZERO
	var eye := pos + Vector3(0, Player.EYE_HEIGHT, 0)
	var d := target - eye
	main.player.face(atan2(-d.x, -d.z), atan2(d.y, Vector2(d.x, d.z).length()))


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/storage/%s.png" % name)
	print("shot ", name)
