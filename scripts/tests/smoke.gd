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

	# The kit: every piece loaded with its baked AO channel, both condition atlases.
	var names := KitLibrary.names()
	check(names.size() >= 60, "kits have %d pieces" % names.size())
	var missing_ao := 0
	for n: String in names:
		for surf: Dictionary in KitLibrary.surfaces(n):
			if surf.arrays[Mesh.ARRAY_TEX_UV2] == null:
				missing_ao += 1
	check(missing_ao == 0, "every kit surface carries baked AO")
	var atlases := 0
	for kit: String in KitLibrary.KITS:
		for v: String in KitLibrary.VARIANTS:
			if KitLibrary.atlas(kit, v) != null:
				atlases += 1
	check(atlases == 6, "clean, rusted and water-damaged atlases for both kits (%d)" % atlases)

	# The derelict generator: many seeds, every one solvable and clean.
	var gen_bad := 0
	var t_gen := Time.get_ticks_msec()
	for i in 25:
		var g := DerelictGenerator.new().generate(500 + i * 7919)
		if not g.problems.is_empty():
			gen_bad += 1
			print("      ", g.summary())
			for prob in g.problems.slice(0, 5):
				print("        ", prob)
	check(gen_bad == 0, "25 derelict seeds: solvable, walkable, nothing overlapping or blocking (%d bad, %d ms each)" % [
		gen_bad, (Time.get_ticks_msec() - t_gen) / 25])
	var g1 := DerelictGenerator.new().generate(4242)
	var g2 := DerelictGenerator.new().generate(4242)
	check(g1.summary() == g2.summary() and g1.placements.size() == g2.placements.size() and g1.loot.size() == g2.loot.size(),
		"the same seed builds the same derelict")
	check(DerelictGenerator.new().generate(4243).summary() != g1.summary(), "a different seed builds a different one")

	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(12)
	check(main.world_vp.size.y == 448, "world renders 448 lines tall (%s)" % str(main.world_vp.size))
	var home: HomeBunker = main.level
	check(home.triangle_total > 5000 and home.triangle_total < 60000, "home bunker triangles: %d" % home.triangle_total)
	check(home.draw_calls < 90, "home bunker draw calls: %d" % home.draw_calls)
	check(home.switches.size() == 6, "a light switch in every room but the stairwell (%d)" % home.switches.size())
	var problems := home.layout.validate()
	for prob in problems:
		print("      ", prob)
	check(problems.is_empty(), "nothing overlaps, pokes into walls or blocks a door (%d problems)" % problems.size())

	var p: Player = main.player
	check(p.is_on_floor(), "player spawns standing on the floor")
	var start := p.global_position
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(1.0)
	main.controls.move_vector = Vector2.ZERO
	var walked := start.distance_to(p.global_position)
	check(walked > 1.6 and walked < 3.2, "full stick walks about 2.8 m/s (%.2f m in 1 s)" % walked)

	p.global_position = Vector3(10.0, 0.05, 4.0)
	p.face(PI)
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(1.5)
	main.controls.move_vector = Vector2.ZERO
	check(p.global_position.z < 5.86, "walls stop the player (z = %.2f)" % p.global_position.z)

	# Up the stairs to the landing by the exit door.
	p.global_position = Vector3(5.0, 1.0, -0.6)
	p.face(0.0)
	await _frames(4)
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(2.6)
	main.controls.move_vector = Vector2.ZERO
	await _frames(6)
	check(p.global_position.y > 2.9 and p.global_position.z < -4.0 and p.is_on_floor(),
		"the stairs climb to the landing (%s)" % str(p.global_position.snapped(Vector3.ONE * 0.01)))

	# Tap the common room's yellow switch.
	var vp_center := Vector2(main.world_vp.size) * 0.5
	p.global_position = Vector3(3.75, 0.05, 3.2)
	p.face(0.0, -0.36)
	await _frames(3)
	var sw: LightSwitch = home.switches[HomeBunker.Room.COMMON]
	check(main.pick(vp_center) == sw, "a tap on the common-room switch hits it")
	var screen_center: Vector2 = main.get_viewport().get_visible_rect().size * 0.5
	main._on_tap(screen_center)
	await _frames(3)
	check(not home.lights.is_on(HomeBunker.Room.COMMON), "the switch turns the room's lights off")
	check(home.lights.is_on(HomeBunker.Room.DORM), "and only that room's")
	main._on_tap(screen_center)
	await _seconds(0.7)
	check(home.lights.is_on(HomeBunker.Room.COMMON) and home.lights.power(HomeBunker.Room.COMMON) > 0.5, "and back on")

	p.global_position = Vector3(3.75, 0.05, 5.4)
	p.face(0.0, -0.1)
	await _frames(3)
	check(main.pick(vp_center) == null, "things out of reach can't be tapped")

	p.global_position = Vector3(5.0, 0.05, 1.25)
	p.face(0.0, -0.42)
	await _frames(3)
	check(main.pick(vp_center) is BlastWheel, "the blast door's yellow wheel can be tapped")
	var inner: BlastDoor = null
	for bd: BlastDoor in home.doors:
		if bd.mode == "open":
			inner = bd
	main.pick(vp_center).interact(p)
	await _seconds(2.0)
	check(inner != null and inner.is_open and absf(inner.leaf_pivot.rotation.y) > 1.4, "the wheel opens the airlock's blast door")

	# The real touch path, as the phone sends it.
	check(Engine.max_fps == 60 and Engine.physics_ticks_per_second == 60, "runs at 60 fps with 60 physics ticks")
	var vis: Vector2 = main.get_viewport().get_visible_rect().size
	p.global_position = Vector3(6.5, 0.05, 5.3)
	p.face(0.0)
	await _frames(3)
	var thumb := Vector2(vis.x * 0.2, vis.y * 0.7)
	_touch(0, thumb, true)
	_drag(0, thumb + Vector2(0, -60), Vector2(0, -60))
	_drag(0, thumb + Vector2(0, -260), Vector2(0, -200))
	await _frames(2)
	check(main.controls.move_vector.y > 0.9, "dragging up on the left half pushes the stick forward %s" % str(main.controls.move_vector))
	var held: Vector2 = main.controls._move_origin
	check(held.is_equal_approx(thumb), "the stick stays where the thumb landed")
	var z_before := p.global_position.z
	await _seconds(0.8)
	check(p.global_position.z < z_before - 0.8, "and the player walks forward (%.2f m)" % (z_before - p.global_position.z))
	var look_from := Vector2(vis.x * 0.75, vis.y * 0.5)
	var yaw_before := p.yaw
	_touch(1, look_from, true)
	_drag(1, look_from + Vector2(160, 0), Vector2(160, 0))
	_touch(1, look_from + Vector2(160, 0), false)
	check(p.yaw < yaw_before - 0.3, "swiping on the right half turns while walking")
	_touch(0, thumb + Vector2(0, -260), false)
	await _frames(2)
	check(main.controls.move_vector == Vector2.ZERO, "lifting the thumb stops")

	p.global_position = Vector3(3.75, 0.05, 3.2)
	p.face(0.0, -0.36)
	await _frames(3)
	_touch(2, vis * 0.5, true)
	_touch(2, vis * 0.5, false)
	await _frames(3)
	check(not home.lights.is_on(HomeBunker.Room.COMMON), "a quick tap on the switch flips it")
	_touch(2, vis * 0.5, true)
	_touch(2, vis * 0.5, false)
	await _frames(3)

	await _derelict(main)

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


func _derelict(main: Node) -> void:
	Game.set_next_seed(4242)
	main.travel("derelict")
	await _seconds(2.5)
	var d = main.level
	check(d is DerelictBunker and Game.location == "derelict" and Game.current_seed == 4242, "the exit takes you to a derelict (seed 4242)")
	if not d is DerelictBunker:
		return
	var p: Player = main.player
	await _frames(10)
	check(p.is_on_floor() and p.global_position.y > 2.9, "you arrive on the entrance landing")
	check(d.triangle_total < 90000, "derelict triangles: %d, draw calls: %d, built in %d ms" % [d.triangle_total, d.draw_calls, d.build_msec])
	# Down the stairs.
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(2.4)
	main.controls.move_vector = Vector2.ZERO
	await _frames(6)
	check(p.global_position.y < 0.3 and p.is_on_floor(), "and can walk down into it (%s)" % str(p.global_position.snapped(Vector3.ONE * 0.01)))
	# Loot, containers, breakers, doors.
	var before := Game.carried.size()
	var plain: Array = d.pickups.filter(func(x: Pickup) -> bool: return not Items.DB[x.item_id].has("key"))
	if not plain.is_empty():
		var pk: Pickup = plain[0]
		var id := pk.item_id
		pk.interact(p)
		check(Game.carried.get(id, 0) >= 1, "picking up %s" % Items.display_name(id))
	var box: LootContainer = null
	for b: LootContainer in d.boxes:
		if not b.contents.is_empty():
			box = b
	if box:
		var first: String = box.contents.keys()[0]
		var had: int = Game.carried.get(first, 0)
		box.interact(p)
		check(box.opened and Game.carried.get(first, 0) > had, "opening a container takes what's inside")
	var locked: SwingDoor = null
	var power: BlastDoor = null
	for door in d.doors:
		if door is SwingDoor:
			locked = door
		elif door is BlastDoor and door.mode == "power":
			power = door
	if locked:
		Game.keys.clear()
		locked.interact(p)
		check(not locked.is_open, "a keycard door stays shut without its card")
		Game.add_item("keycard_" + locked.color)
		locked.interact(p)
		check(locked.is_open, "and opens with it")
	if power:
		power.use()
		check(not power.is_open, "a powered blast door won't open without power")
		for b: Breaker in d.breaker_nodes:
			if b.group == power.group:
				b.interact(p)
		await _seconds(0.7)
		power.use()
		check(power.is_open, "throwing its section's breaker lets it open")
	# Home again.
	Game.objective_done = true
	d.exit_door.use()
	await _seconds(2.5)
	check(main.level is HomeBunker and Game.location == "home", "the derelict's exit takes you home")
	check(Game.stash.size() > 0, "and what you carried goes into the stash (%s)" % Items.describe(Game.stash))
