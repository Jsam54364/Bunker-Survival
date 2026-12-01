extends Node
## Headless smoke test, run by CI before the APK export:
##   godot --headless --path . res://scenes/tests/smoke.tscn
## Prints PASS/FAIL lines and "RESULT: PASS" when everything works.

var fails := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _run()
	print("RESULT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)


func check(ok: bool, what: String) -> void:
	if ok:
		print("PASS  ", what)
	else:
		fails += 1
		print("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _run() -> void:
	# Seeded randomness is repeatable and each named stream is independent.
	var keep := Rng.world_seed
	Rng.set_world_seed(42)
	var a := Rng.stream("loot").randi()
	var b := Rng.stream("loot").randi()
	var c := Rng.stream("rooms").randi()
	Rng.set_world_seed(43)
	var d := Rng.stream("loot").randi()
	Rng.set_world_seed(keep)
	check(a == b, "same seed and stream name give the same numbers")
	check(a != c and a != d, "other names and seeds give different numbers")

	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(12)
	check(main.world_vp.size.y == 448, "world renders 448 lines tall (%s)" % str(main.world_vp.size))
	var tris: int = main.level.triangle_total
	check(tris > 1000 and tris < 20000, "test room triangle count %d" % tris)

	var p: Player = main.player
	check(p.is_on_floor(), "player spawns standing on the floor")
	var start := p.global_position
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(1.0)
	main.controls.move_vector = Vector2.ZERO
	var walked := start.distance_to(p.global_position)
	check(walked > 1.0 and walked < 3.0, "full stick walks about 2 m/s (%.2f m in 1 s)" % walked)

	p.global_position = Vector3(0, 0.05, 3.0)
	p.face(PI)
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(1.5)
	main.controls.move_vector = Vector2.ZERO
	check(p.global_position.z < 3.8, "walls stop the player (z = %.2f)" % p.global_position.z)

	# Tap the yellow switch: stand in front of it and tap the middle of the screen.
	p.global_position = Vector3(-1.15, 0.05, -2.9)
	p.face(0.0, -0.3)
	await _frames(3)
	var vp_center := Vector2(main.world_vp.size) * 0.5
	check(main.pick(vp_center) == main.level.switch, "a tap on the switch hits it")
	var screen_center: Vector2 = main.get_viewport().get_visible_rect().size * 0.5
	main._on_tap(screen_center)
	await _frames(3)
	check(not main.level.lamp_on, "the switch turns the lamp off")
	main._on_tap(screen_center)
	await _seconds(0.7)
	check(main.level.lamp_on, "and back on")

	# Out of reach: from the middle of the room the switch can't be used.
	p.global_position = Vector3(-1.15, 0.05, 0.5)
	p.face(0.0, -0.08)
	await _frames(3)
	check(main.pick(vp_center) == null, "things out of reach can't be tapped")

	# The real touch path, as the phone sends it.
	check(Engine.max_fps == 60 and Engine.physics_ticks_per_second == 60, "runs at 60 fps with 60 physics ticks")
	var vis: Vector2 = main.get_viewport().get_visible_rect().size
	p.global_position = Vector3(0, 0.05, 2.6)
	p.face(0.0)
	await _frames(3)
	var thumb := Vector2(vis.x * 0.2, vis.y * 0.7)
	_touch(0, thumb, true)
	_drag(0, thumb + Vector2(0, -120), Vector2(0, -120))
	await _frames(2)
	check(main.controls.move_vector.y > 0.9, "dragging up on the left half pushes the stick forward %s" % str(main.controls.move_vector))
	var z_before := p.global_position.z
	await _seconds(0.8)
	check(p.global_position.z < z_before - 0.8, "and the player walks forward (%.2f m)" % (z_before - p.global_position.z))
	var look_from := Vector2(vis.x * 0.75, vis.y * 0.5)
	var yaw_before := p.yaw
	_touch(1, look_from, true)
	_drag(1, look_from + Vector2(160, 0), Vector2(160, 0))
	_touch(1, look_from + Vector2(160, 0), false)
	check(p.yaw < yaw_before - 0.3, "swiping on the right half turns while walking")
	_touch(0, thumb + Vector2(0, -120), false)
	await _frames(2)
	check(main.controls.move_vector == Vector2.ZERO, "lifting the thumb stops")

	p.global_position = Vector3(-1.15, 0.05, -2.9)
	p.face(0.0, -0.3)
	await _frames(3)
	var was_on: bool = main.level.lamp_on
	_touch(2, vis * 0.5, true)
	_touch(2, vis * 0.5, false)
	await _frames(3)
	check(main.level.lamp_on != was_on, "a quick tap on the switch flips it")
	_touch(2, vis * 0.5, true)
	_touch(2, vis * 0.5, false)
	await _frames(3)

	main.menu.open()
	check(get_tree().paused, "the menu pauses the game")
	main.menu.close()
	check(not get_tree().paused, "closing it resumes")

	var tv: bool = Settings.get_value("tv_filter")
	Settings.set_value("tv_filter", false)
	check(main.post.get_shader_parameter("composite") == 0.0, "TV filter setting turns the filter off")
	Settings.set_value("tv_filter", true)
	check(main.post.get_shader_parameter("composite") == 1.0, "and on")
	Settings.set_value("tv_filter", tv)


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	get_viewport().push_input(e, true)


func _drag(index: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = rel
	e.screen_relative = rel
	get_viewport().push_input(e, true)
