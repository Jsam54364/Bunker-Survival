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
	check(atlases == KitLibrary.KITS.size() * 3, "clean, rusted and water-damaged atlases for every kit (%d)" % atlases)
	var no_density := 0
	for n: String in names:
		for surf: Dictionary in KitLibrary.surfaces(n):
			var dens: PackedVector2Array = surf.density
			for dv in dens:
				if dv.x <= 0.0 or dv.y <= 0.0:
					no_density += 1
	check(no_density == 0, "every vertex knows its texel density (%d missing)" % no_density)
	var no_model := []
	for id: String in Items.DB:
		if not KitLibrary.has(Items.piece(id)):
			no_model.append(id)
	check(no_model.is_empty() and Items.DB.size() >= 30, "all %d items have a model %s" % [Items.DB.size(), str(no_model)])
	var flooded := DerelictGenerator.new().generate(24757)
	var sunk_room := -1
	for r: Dictionary in flooded.rooms:
		if r.type == "flooded_wing":
			sunk_room = r.id
	var lowered := sunk_room >= 0 and flooded.layout.sunk.has(sunk_room)
	for l: Dictionary in flooded.loot:
		if l.room == sunk_room and (l.xf as Transform3D).origin.y > -0.3:
			lowered = false
	check(lowered, "a flooded wing's floor (and what's on it) sits below its doorways")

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
	check(main.pick(vp_center) is BlastWheel, "the blast door's yellow wheel can be reached")
	await _frames(8)
	check(main.viewmodel._aim == "grip", "looking at the wheel, your hand gets ready to grip (%s)" % main.viewmodel._aim)
	var inner: BlastDoor = null
	for bd: BlastDoor in home.doors:
		if bd.mode == "open":
			inner = bd
	main.pick(vp_center).interact(p)
	await _seconds(0.5)
	check(inner != null and not inner.is_open, "a tap only budges the wheel")
	# Turn it the way the phone does: a finger circling round the wheel.
	var wheel: BlastWheel = main.pick(vp_center)
	var vsz: Vector2 = main.get_viewport().get_visible_rect().size
	var to_canvas := func(v: Vector2) -> Vector2: return v / Vector2(main.world_vp.size) * vsz
	var wc: Vector2 = to_canvas.call(p.camera.unproject_position(wheel.global_position))
	var rad := 70.0
	_touch(4, wc + Vector2(rad, 0), true)
	await _frames(2)
	check(main.gesture == wheel, "a touch on the wheel takes hold of it (no look)")
	var prev := wc + Vector2(rad, 0)
	for i in range(1, 34):
		var ang := -TAU * i / 28.0
		var q := wc + Vector2(cos(ang), sin(ang)) * rad
		_drag(4, q, q - prev)
		prev = q
		await _frames(1)
	_touch(4, prev, false)
	await _seconds(2.0)
	check(inner.is_open and absf(inner.leaf_pivot.rotation.y) > 1.4, "circling it about a full turn opens the airlock's blast door")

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

	await _culling(main, "home bunker")
	await _diegetic(main)
	await _physics_items(main)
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
	var px: int = Settings.get_value("pixel_size")
	Settings.set_value("pixel_size", 2)
	var big: float = main.texel_density
	Settings.set_value("pixel_size", 0)
	var small: float = main.texel_density
	Settings.set_value("pixel_size", px)
	check(small == 80.0 and big == 40.0, "texture pixel size setting (%.0f / %.0f texels per metre)" % [small, big])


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


## Stage 4: your hands and watch, the gauges, and working things by hand.
func _diegetic(main: Node) -> void:
	var p: Player = main.player
	var home: HomeBunker = main.level
	var vm: Viewmodel = main.viewmodel
	var vis: Vector2 = main.get_viewport().get_visible_rect().size
	var to_canvas := func(v: Vector2) -> Vector2: return v / Vector2(main.world_vp.size) * vis
	check(vm.get_parent() == p.camera and vm.right.root.visible and not vm.left.root.visible,
		"your right hand is there (on the camera, in the world's own pass), the left is down")
	var lum := vm.light.r + vm.light.g + vm.light.b
	check(lum > 0.3, "your hands are lit by the room you're in (%.2f)" % lum)
	# The watch: a quick tap on the left half raises it, another lowers it.
	_touch(5, vis * Vector2(0.2, 0.6), true)
	_touch(5, vis * Vector2(0.2, 0.6), false)
	await _seconds(0.5)
	check(vm.watch_up and vm.left.root.visible, "a tap on the left half raises your watch")
	var m0 := Game.minute_of_day
	await _seconds(2.0)
	check(Game.minute_of_day - m0 > 0.8 and Game.minute_of_day - m0 < 1.3, "the clock runs (a game minute every 2 s): %s" % Game.clock_text())
	check(absf(wrapf(vm._minute.rotation.y + fmod(Game.minute_of_day, 60.0) / 60.0 * TAU, -PI, PI)) < 0.1,
		"and the watch's minute hand shows it")
	_touch(5, vis * Vector2(0.2, 0.6), true)
	_touch(5, vis * Vector2(0.2, 0.6), false)
	await _seconds(0.6)
	check(not vm.watch_up and not vm.left.root.visible, "another tap lowers it")
	# Gauges.
	var ok := true
	for k in 4:
		ok = ok and absf(home.gauges.needle_reading(k) - Systems.reading(Systems.NAMES[k])) < 0.04
	check(ok, "the panel's needles read fuel %.2f, water %.2f, air %.2f, battery %.2f" % [
		home.gauges.needle_reading(0), home.gauges.needle_reading(1), home.gauges.needle_reading(2), home.gauges.needle_reading(3)])
	var blinked := false
	for i in 40:
		blinked = blinked or home.gauges._lens[3].material_override != null
		await _frames(2)
	check(blinked and home.gauges._lens[0].material_override == null, "the low battery's warning lamp blinks, the others stay dark")
	# A breaker lever and a container bolt, worked with a finger.
	p.global_position = Vector3(6.5, 0.05, 5.3)
	p.face(0.0, -0.25)
	var asm := KitAssembler.new()
	var holder := Node3D.new()
	home.add_child(holder)
	var brk := Breaker.new()
	brk.setup(asm, Transform3D(Basis(), Vector3(6.62, 0.0, 4.02)), HomeBunker.Room.COMMON, "clean", HomeBunker.Room.COMMON, home.lights)
	holder.add_child(brk)
	var box := LootContainer.new()
	box.setup(asm, Transform3D(Basis(), Vector3(7.15, 0.0, 4.25)), "footlocker", HomeBunker.Room.COMMON, "clean", {"can_food": 2})
	holder.add_child(box)
	asm.build(holder, [], func(_a: Vector3, _b: Vector3, _c: int) -> float: return 1.0, func(_a: int, _b: int) -> Variant: return [])
	home.lights.set_state(HomeBunker.Room.COMMON, false)
	await _frames(4)
	var at: Vector2 = to_canvas.call(brk.grip_point(p.camera))
	check(at.x > vis.x * 0.5, "(the test breaker is on the right half)")
	_touch(6, at, true)
	await _frames(1)
	check(main.gesture == brk, "a touch on a breaker lever takes hold of it")
	for i in 30:
		var next: Vector2 = to_canvas.call(p.camera.unproject_position(brk.global_transform * (
			Basis(Vector3.RIGHT, brk.lever.rotation.x - 0.15) * Breaker.HANDLE)))
		_drag(6, next, next - at)
		at = next
		await _frames(1)
		if brk.on:
			break
	_touch(6, at, false)
	await _seconds(0.6)
	check(brk.on and home.lights.is_on(HomeBunker.Room.COMMON), "dragging the handle up throws it and the lights come on")
	p.face(0.0, -0.62)
	await _frames(4)
	var had: int = Game.carried.get("can_food", 0)
	at = to_canvas.call(box.grip_point(p.camera))
	box.interact(p)
	check(not box.opened, "a tap only rattles a container's bolt")
	_touch(7, at, true)
	await _frames(1)
	check(main.gesture == box, "a touch on a container takes hold of its bolt")
	var b0: Vector2 = to_canvas.call(p.camera.unproject_position(box.global_transform * box.bolt.position))
	var b1: Vector2 = to_canvas.call(p.camera.unproject_position(box.global_transform * (box.bolt.position + Vector3(0.012, 0, 0))))
	for i in 40:
		var next: Vector2 = at + (b1 - b0)
		_drag(7, next, next - at)
		at = next
		await _frames(1)
		if box.opened:
			break
	_touch(7, at, false)
	await _seconds(0.5)
	check(box.opened and Game.carried.get("can_food", 0) == had + 2, "sliding the bolt aside opens it and you take what's inside")
	Game.carried.erase("can_food")
	holder.queue_free()
	await _frames(2)


## Rooms out of sight aren't drawn, and nothing you could see is ever left out: from 60
## random spots and directions (CULL_SPOTS=n for more), rays through a grid over the
## screen (stopped by walls, shut doors and everything solid) only ever pass through rooms
## the culler shows.
func _culling(main: Node, label: String) -> void:
	var p: Player = main.player
	var c: RoomCuller = main.culler
	var lay: GridLayout = main.level.layout
	var keep := [p.global_position, p.yaw, p.pitch]
	await _frames(2)
	var space := p.get_world_3d().direct_space_state
	var cells: Array = lay.cells.keys()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var probe := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.025
	probe.shape = ball
	probe.collision_mask = 1
	probe.exclude = [p.get_rid()]
	var misses: Array[String] = []
	var spots := 0
	var seen := 0
	var points := 0
	for k in int(OS.get_environment("CULL_SPOTS")) if OS.get_environment("CULL_SPOTS") != "" else 60:
		var cell: Vector2i = cells[rng.randi() % cells.size()]
		p.global_position = lay.cell_center(cell, lay.ground_of(cell)) + Vector3(rng.randf_range(-0.97, 0.97), 0.05, rng.randf_range(-0.97, 0.97))
		p.face(rng.randf() * TAU, rng.randf_range(-0.35, 0.25))
		var vis: Variant = c.visible_set()
		var eye := p.camera.global_position
		probe.transform = Transform3D(Basis(), eye)
		probe.motion = Vector3.ZERO
		if vis == null or not space.intersect_shape(probe, 1).is_empty():
			continue   # outside, or your head inside a shelf: you can't stand there
		spots += 1
		seen += vis.size()
		for gx in 11:
			for gy in 6:
				var vp := Vector2(main.world_vp.size) * Vector2((gx + 0.5) / 11.0, (gy + 0.5) / 6.0)
				var dir := p.camera.project_ray_normal(vp)
				# A thin sphere rather than a ray, so it can't slip through the hairline gaps
				# between collision boxes (a door leaf and its frame) that the meshes cover.
				probe.transform = Transform3D(Basis(), eye)
				probe.motion = dir * PS2.fog_end
				var reach: float = space.cast_motion(probe)[0] * PS2.fog_end - 0.04
				var t := 0.0
				while t < reach:
					var at := eye + dir * t
					var cl := Vector2i(floori(at.x / GridLayout.CELL), floori(at.z / GridLayout.CELL))
					if lay.cells.has(cl) and (at.y > lay.ceil_of(cl) or at.y < lay.ground_of(cl) - 0.05):
						break   # through the ceiling or floor (they have no collision)
					t += 0.2
					var fx := at.x - cl.x * GridLayout.CELL
					var fz := at.z - cl.y * GridLayout.CELL
					if minf(minf(fx, GridLayout.CELL - fx), minf(fz, GridLayout.CELL - fz)) < GridLayout.HALF_WALL + 0.03:
						continue   # inside a wall or a door frame's thickness, not in a room
					var r := c.room_at(at)
					points += 1
					if r >= 0 and not vis.has(r) and misses.size() < 6:
						misses.append("room %d from %s looking %s" % [r, str(eye.snapped(Vector3.ONE * 0.01)), str(dir.snapped(Vector3.ONE * 0.01))])
	for m in misses:
		print("      missed ", m)
	check(misses.is_empty(), "%s: every room a ray can reach is drawn (%d spots, %d points)" % [label, spots, points])
	var avg := float(seen) / maxf(spots, 1)
	check(avg < lay.rooms.size() * 0.75, "%s: on average %.1f of %d rooms are drawn" % [label, avg, lay.rooms.size()])
	p.global_position = keep[0]
	p.face(keep[1], keep[2])
	c.update()
	var n := c.counts()
	print("      %s from where you stand: %d pieces drawn, %d skipped" % [label, n.x, n.y])
	await _frames(2)


func _spawn_item(parent: Node, id: String, pos: Vector3) -> Pickup:
	var pk := Pickup.new()
	pk.setup(null, Transform3D(Basis(), pos), 0, "clean", id)
	parent.add_child(pk)
	return pk


## Loose items are Jolt rigid bodies: they rest, can be tapped, held, thrown and shoved.
func _physics_items(main: Node) -> void:
	var p: Player = main.player
	var lvl: Node3D = main.level
	p.global_position = Vector3(6.5, 0.05, 5.3)
	p.face(0.0, -0.55)
	await _frames(4)
	var can := _spawn_item(lvl, "can_food", Vector3(6.5, 0.0, 4.3))
	var card := _spawn_item(lvl, "keycard_red", Vector3(6.9, 0.0, 4.5))
	var fuel := _spawn_item(lvl, "fuel_can", Vector3(6.0, 0.0, 4.5))
	await _seconds(1.6)
	var still := true
	for pk: Pickup in [can, card, fuel]:
		still = still and pk.global_position.distance_to(pk.home_xf.origin) < 0.03
	check(still, "loose items rest where they're put (no jitter or launch)")
	check(can.sleeping and card.sleeping and fuel.sleeping, "and fall asleep (no physics cost while still)")
	check(can.mass < 1.0 and fuel.mass > 3.0, "masses: tin %.2f kg, fuel can %.1f kg" % [can.mass, fuel.mass])
	var vp_card := p.camera.unproject_position(card.world_center())
	check(main.pick(vp_card) == card, "a 4 mm keycard on the floor can still be tapped")
	# Touch: a still finger on the right half becomes a hold, a fast flick on release throws.
	var got := []
	var c1 := func(pos: Vector2) -> void: got.append(["hold", pos])
	var c2 := func(flick: Vector2) -> void: got.append(["release", flick])
	main.controls.hold.connect(c1)
	main.controls.hold_released.connect(c2)
	var cs: Vector2 = main.controls.get_viewport().get_visible_rect().size
	_touch(3, Vector2(cs.x * 0.75, cs.y * 0.5), true)
	await _seconds(0.5)
	check(got.size() == 1 and got[0][0] == "hold", "holding a finger still on the right half is a hold")
	for i in 4:
		_drag(3, Vector2(cs.x * 0.75, cs.y * 0.5 - 40 * (i + 1)), Vector2(0, -40))
		await get_tree().process_frame
	_touch(3, Vector2(cs.x * 0.75, cs.y * 0.5 - 160), false)
	await get_tree().process_frame
	check(got.size() == 2 and got[1][0] == "release" and (got[1][1] as Vector2).length() > 650.0,
		"and a quick flick before lifting reports a throw speed (%s)" % (str(got[1][1]) if got.size() > 1 else "-"))
	main.controls.hold.disconnect(c1)
	main.controls.hold_released.disconnect(c2)
	main.held = null
	main._release_pending = false
	p.face(0.0, -0.55)
	await _frames(2)
	var vp_can := p.camera.unproject_position(can.world_center())
	main._pending_holds.append(vp_can)
	await _frames(3)
	check(main.held == can and can.held, "holding on a tin picks it up")
	await _seconds(0.5)
	var hand: Vector3 = p.camera.global_transform * main.HAND
	check(can.world_center().distance_to(hand) < 0.12, "and it floats in your hand (%.2f m off)" % can.world_center().distance_to(hand))
	p.face(0.0, 0.15)
	await _frames(20)
	var from := can.world_center()
	main._on_hold_released(Vector2(0, -2600))
	await _frames(3)
	check(main.held == null and not can.held and can.linear_velocity.length() > 3.0, "a flick throws it (%.1f m/s)" % can.linear_velocity.length())
	await _seconds(1.2)
	var flew := Vector2(can.global_position.x - from.x, can.global_position.z - from.z).length()
	check(flew > 1.0 and can.global_position.y > -0.2, "it flies %.1f m and lands on the floor" % flew)
	# Walking into things shoves them.
	can.queue_free()
	var tin := _spawn_item(lvl, "can_food", Vector3(6.5, 0.0, 4.3))
	await _seconds(0.6)
	p.global_position = Vector3(6.5, 0.05, 5.3)
	p.face(0.0)
	main.controls.move_vector = Vector2(0, 1)
	await _seconds(0.9)
	main.controls.move_vector = Vector2.ZERO
	await _seconds(0.5)
	var moved := tin.global_position.distance_to(tin.home_xf.origin)
	check(moved > 0.3, "walking into a tin shoves it %.2f m" % moved)
	check(p.global_position.z < 4.5, "without blocking you (z %.2f)" % p.global_position.z)
	# Anything that falls out of the world is put back.
	fuel.sleeping = false
	fuel.global_position = Vector3(6.0, -8.0, 4.5)
	await _frames(4)
	check(fuel.global_position.y > -0.5, "an item that falls out of the world comes back")
	for pk in [tin, card, fuel]:
		pk.queue_free()
	await _frames(2)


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
	var drift := 0.0
	var asleep := 0
	for pk: Pickup in d.pickups:
		drift = maxf(drift, pk.global_position.distance_to(pk.home_xf.origin))
		asleep += 1 if pk.sleeping else 0
	check(drift < 0.2, "%d loose items settle where they were placed (worst drift %.3f m)" % [d.pickups.size(), drift])
	check(asleep >= d.pickups.size() * 0.9, "and go to sleep (%d of %d)" % [asleep, d.pickups.size()])
	check(d.triangle_total < 90000, "derelict triangles: %d, draw calls: %d, built in %d ms" % [d.triangle_total, d.draw_calls, d.build_msec])
	await _culling(main, "derelict")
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
		box.open()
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
		power.turn(TAU)
		check(not power.is_open, "nor will its wheel turn")
		for b: Breaker in d.breaker_nodes:
			if b.group == power.group:
				b.throw()
		await _seconds(0.7)
		power.use()
		check(power.is_open, "throwing its section's breaker lets it open")
	# Home again.
	Game.objective_done = true
	d.exit_door.use()
	await _seconds(2.5)
	check(main.level is HomeBunker and Game.location == "home", "the derelict's exit takes you home")
	check(Game.stash.size() > 0, "and what you carried goes into the stash (%s)" % Items.describe(Game.stash))
