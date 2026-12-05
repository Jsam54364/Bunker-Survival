extends Node
## Dev tool: screenshots of generated derelicts, one per room type, plus doors.
##   xvfb-run ... godot --rendering-driver opengl3 --resolution 1600x720 res://scenes/tests/derelict_tour.tscn -- 24757

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute("/tmp/dtour")
	var seeds := [24757, 4242]
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		seeds = []
		for a in args:
			seeds.append(int(a))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(0.5, true, true).timeout
	main.new_game(-1, false)
	await _wait(0.5)
	Settings.set_value("subtitles", false)
	for sd: int in seeds:
		Game.set_next_seed(sd)
		main.travel("derelict")
		await _wait(2.2)
		var d: DerelictBunker = main.level
		await _shot("%d_00_landing" % sd)
		var seen := {}
		for r: Dictionary in d.plan.rooms:
			if r.type in ["entrance"] or seen.has(r.type):
				continue
			seen[r.type] = true
			var field := d.layout.walk_field(r.id)
			if field.doors.is_empty():
				continue
			var door: Vector2 = field.doors[0]
			var centre := Vector2.ZERO
			for c: Vector2i in r.cells:
				centre += Vector2(c.x * 2 + 1, c.y * 2 + 1)
			centre /= r.cells.size()
			var dir := (centre - door).normalized()
			var p := door - dir * 0.15
			_place(Vector3(p.x, 0.05, p.y), atan2(-dir.x, -dir.y), -0.12)
			d.lights.set_state(r.section, true)
			await _shot("%d_%s" % [sd, r.type])
			if r.type == "flooded_wing":   # wade in and look down at the water
				var q := door + dir * 1.6
				_place(Vector3(q.x, -0.55, q.y), atan2(-dir.x, -dir.y) + 0.5, -0.5)
				main.player.velocity = Vector3(dir.x, 0, dir.y) * 1.2
				await _shot("%d_%s_wading" % [sd, r.type])
				_place(Vector3(p.x, 0.05, p.y), atan2(-dir.x, -dir.y), -0.55)
				await _shot("%d_%s_steps" % [sd, r.type])
		for dd in d.doors:
			if dd is SwingDoor:
				var xf: Transform3D = (dd as SwingDoor).global_transform
				var front: Vector3 = xf * Vector3(0.665, 0, 1.9)
				_place(Vector3(front.x, 0.05, front.z), xf.basis.get_euler().y, -0.05)
				await _shot("%d_zz_locked_door" % sd)
				break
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
	get_viewport().get_texture().get_image().save_png("/tmp/dtour/%s.png" % name)
	print("shot ", name)
