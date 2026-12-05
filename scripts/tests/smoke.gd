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
	var hz_kinds := {}
	var foul := 0
	for i in 25:
		var g := DerelictGenerator.new().generate(500 + i * 7919)
		for h: Dictionary in g.hazards:
			hz_kinds[h.kind] = hz_kinds.get(h.kind, 0) + 1
		for r: Dictionary in g.rooms:
			if float(r.air) < 0.5:
				foul += 1
		if not g.problems.is_empty():
			gen_bad += 1
			print("      ", g.summary())
			for prob in g.problems.slice(0, 5):
				print("        ", prob)
	check(gen_bad == 0, "25 derelict seeds: solvable, walkable, nothing overlapping or blocking (%d bad, %d ms each)" % [
		gen_bad, (Time.get_ticks_msec() - t_gen) / 25])
	check(hz_kinds.get("rad", 0) >= 5 and hz_kinds.get("jagged", 0) >= 5 and foul >= 15,
		"hazards across them: %d leaking drums, %d torn sheets, %d rooms with foul air" % [hz_kinds.get("rad", 0), hz_kinds.get("jagged", 0), foul])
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
	check(home.draw_calls < 140, "home bunker draw calls: %d (all rooms; the culler draws a few)" % home.draw_calls)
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
	await _survival(main)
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
	var kept := [Systems.battery_kwh, Systems.fuel_l, Systems.generator_running]
	Systems.battery_kwh = Systems.BATTERY_KWH * 0.08
	Systems.fuel_l = Systems.FUEL_CAP * 0.5
	var blinked := false
	for i in 40:
		blinked = blinked or home.gauges._lens[3].material_override != null
		await _frames(2)
	check(blinked and home.gauges._lens[0].material_override == null, "a low battery's warning lamp blinks, the others stay dark")
	Systems.battery_kwh = kept[0]
	Systems.fuel_l = kept[1]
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


## Stage 5: the bunker's machinery and your body, first as simulations, then worked by
## hand through the game's own input (holds, flicks, drags, taps).
func _survival(main: Node) -> void:
	var home: HomeBunker = main.level
	var p: Player = main.player
	var sys_keys := ["fuel_l", "generator_running", "battery_kwh", "air", "water_l", "raw_l", "scrubber_on",
		"scrubber_life", "purifier_on", "purifier_life"]
	var vit_keys := ["hunger", "thirst", "energy", "health", "bleeding", "wounds", "bandage_h", "sprain", "dose",
		"choke", "mask_on", "mask_filter", "mask_cracked", "painkiller_h", "iodine_h"]
	var keep_s := {}
	for k: String in sys_keys:
		keep_s[k] = Systems.get(k)
	var keep_v := {}
	for k: String in vit_keys:
		keep_v[k] = Vitals.get(k)
	var keep_stash: Dictionary = Game.stash.duplicate()
	var keep_clock := [Game.day, Game.minute_of_day]

	# --- the machinery, simulated
	Systems.set_generator(false)
	Systems.battery_kwh = 6.0
	Systems.scrubber_on = true
	Systems.purifier_on = false
	var b0 := Systems.battery_kwh
	Systems.advance(60.0)
	check(Systems.battery_kwh < b0 - 0.4, "generator off: lights and scrubber draw the battery down (%.2f kWh an hour)" % (b0 - Systems.battery_kwh))
	Systems.fuel_l = 10.0
	Systems.set_generator(true)
	var f0 := Systems.fuel_l
	b0 = Systems.battery_kwh
	Systems.advance(60.0)
	check(Systems.fuel_l < f0 - 0.4 and Systems.battery_kwh > b0 + 1.0,
		"running, the generator burns %.2f L an hour and charges the battery" % (f0 - Systems.fuel_l))
	Systems.fuel_l = 0.05
	Systems.advance(30.0)
	check(not Systems.generator_running, "it stops when the tank runs dry")
	Systems.battery_kwh = 0.01
	Systems.advance(10.0)
	check(not Systems.powered, "flat battery and generator off: no power")
	await _seconds(1.0)
	check(home.lights.master < 0.05, "and every light goes out")
	Systems.battery_kwh = Systems.BATTERY_KWH * 0.08
	Systems.advance(1.0)
	var dips := 0
	for i in 40:
		if home.lights.master < 0.75:
			dips += 1
		await _frames(2)
	check(Systems.low_power() and dips > 0, "on a nearly flat battery the lights sag and stutter (%d dips)" % dips)
	Systems.battery_kwh = 8.0
	Systems.scrubber_on = false
	Systems.air = 0.8
	Systems.advance(120.0)
	var stale := Systems.air
	check(stale < 0.77, "scrubber off: the air goes stale (%.2f)" % stale)
	Systems.scrubber_on = true
	var life := Systems.scrubber_life
	Systems.advance(120.0)
	check(Systems.air > stale and Systems.scrubber_life < life, "the scrubber cleans it (%.2f) and wears its cartridge" % Systems.air)
	Systems.purifier_on = true
	Systems.water_l = 10.0
	Systems.advance(60.0)
	check(Systems.water_l > 11.5, "the purifier fills the clean tank from the cistern (%.1f L)" % Systems.water_l)

	# --- your body, simulated
	Vitals.hunger = 0.8
	Vitals.thirst = 0.8
	Vitals.energy = 0.8
	Vitals.health = 1.0
	Vitals.env_air = 1.0
	Vitals.env_dose = 0.0
	Vitals.advance(180.0)
	check(Vitals.hunger < 0.8 and Vitals.thirst < 0.8 and Vitals.energy < 0.8,
		"hunger, thirst and tiredness creep up (%.2f %.2f %.2f after 3 h)" % [Vitals.hunger, Vitals.thirst, Vitals.energy])
	Vitals.thirst = 0.0
	Vitals.advance(60.0)
	check(Vitals.health < 1.0, "parched, you get worse (health %.2f)" % Vitals.health)
	Vitals.thirst = 0.8
	Vitals.health = 1.0
	Vitals.cut(0.6)
	check(Vitals.bleeding > 0.5 and Vitals.blood() > 0.3, "a deep cut bleeds, and there's blood on your arms")
	var hp := Vitals.health
	Vitals.advance(30.0)
	check(Vitals.health < hp - 0.1, "bleeding drains you (%.2f in half an hour)" % (hp - Vitals.health))
	check(Vitals.use("bandage") == "bandage", "a bandage goes on")
	Vitals.advance(20.0)
	check(Vitals.bleeding == 0.0 and Vitals.bandage_h > 0.0, "and stops the bleeding")
	Vitals.health = 1.0
	Vitals.env_air = 0.2
	Vitals.advance(30.0)
	check(Vitals.choke > 0.1 and Vitals.health < 1.0, "foul air chokes you (%.2f)" % Vitals.choke)
	check(Vitals.use("gas_mask") == "mask", "the gas mask goes on")
	Vitals.mask_filter = 1.0
	Vitals.advance(30.0)
	check(Vitals.breath > 0.9 and Vitals.mask_filter < 1.0, "through its filter you breathe easy (%.2f) while it wears (%.2f)" % [Vitals.breath, Vitals.mask_filter])
	Vitals.mask_on = false
	Vitals.env_air = 1.0
	Vitals.choke = 0.0
	Vitals.env_dose = 40.0
	Vitals.dose = 0.0
	Vitals.advance(60.0)
	var d1 := Vitals.dose
	Vitals.use("iodine_tablets")
	Vitals.advance(60.0)
	check(d1 > 35.0 and Vitals.dose - d1 < d1 * 0.6, "radiation adds up (%.0f rad), slower on iodine" % d1)
	check(Vitals.badge() > 0.0, "and the badge's film darkens")
	Vitals.env_dose = 0.0
	Vitals.dose = 0.0
	Vitals.energy = 0.02
	check(Vitals.speed_factor() < 0.8 and Vitals.drowsy() > 0.9, "exhausted, you're slow and your eyes want to close")
	Vitals.energy = 0.8
	Vitals.sprain = 0.8
	check(Vitals.speed_factor() < 0.8 and Vitals.limp() > 0.5, "a sprain makes you limp")
	Vitals.sprain = 0.0
	Vitals.health = 1.0
	Vitals.bleeding = 0.0
	Vitals.wounds = 0.0
	Vitals.bandage_h = 0.0
	var cues := []
	var on_cue := func(k: String) -> void: cues.append(k)
	Vitals.cue.connect(on_cue)
	Vitals.hunger = 0.05
	Vitals._cue_t["growl"] = 0.0
	await _frames(3)
	check(cues.has("growl"), "hungry, your stomach growls (hand to it, the view dips)")
	Vitals.cue.disconnect(on_cue)
	Vitals.hunger = 0.8

	# --- by hand: the generator's pull-start
	Systems.set_generator(false)
	Systems.fuel_l = 8.0
	var gen := home.generator
	p.global_position = Vector3(-1.0, 0.05, 5.4)
	p.face(0.12, -0.75)
	await _frames(4)
	var cs: Vector2 = main.controls.get_viewport().get_visible_rect().size
	var to_canvas := func(vp: Vector2) -> Vector2: return vp / Vector2(main.world_vp.size) * cs
	var grip: Vector2 = gen.hotspots[0].grip_point(p.camera)
	check(main.pick(grip) == gen.hotspots[0] and grip.x > main.world_vp.size.x * 0.55, "the generator's pull-start is in reach (right half of the screen)")

	var pulls := 0
	while not Systems.generator_running and pulls < 12:
		pulls += 1
		var at: Vector2 = to_canvas.call(gen.hotspots[0].grip_point(p.camera))
		_touch(6, at, true)
		await _frames(2)
		var a := gen.global_transform * (KitLibrary.anchor("generator", "pull"))
		var b := gen.global_transform * (KitLibrary.anchor("generator", "pull") + Vector3(0, 0, 0.5))
		var dir: Vector2 = (to_canvas.call(p.camera.unproject_position(b)) - to_canvas.call(p.camera.unproject_position(a)))
		for k in 8:
			_drag(6, at + dir * (k + 1) / 8.0 * 1.2, dir / 8.0 * 1.2)
			await _frames(1)
		_touch(6, at + dir * 1.2, false)
		await _seconds(0.3)
	check(gen.cranks >= 1, "dragging the grip out pulls the cord and turns the engine over (%d pulls)" % pulls)
	check(Systems.generator_running, "and it starts after a few pulls")
	await _seconds(0.5)
	check(gen.body.position != Vector3.ZERO and gen.stop.on, "running: it shudders, and its stop switch is up")
	p.global_position = Vector3(1.55, 0.05, 3.9)
	var ds := gen.stop.global_position - (p.global_position + Vector3(0, Player.EYE_HEIGHT, 0))
	p.face(atan2(-ds.x, -ds.z), atan2(ds.y, Vector2(ds.x, ds.z).length()))
	await _frames(3)
	main._pending_taps.append(p.camera.unproject_position(gen.stop.global_position))
	await _frames(4)
	check(not Systems.generator_running, "flipping the stop switch (on the end facing the door) shuts it down")

	# --- using things: pick them up off the stash shelves and flick down
	var find := func(id: String) -> Pickup:
		for pk: Pickup in home.stash_items:
			if is_instance_valid(pk) and pk.item_id == id and not pk.consuming:
				return pk
		return null
	var grab := func(pk: Pickup) -> void:
		p.global_position = pk.world_center() + Vector3(0, 0, 0) - pk.global_transform.basis.z * 0.0
		var stand := pk.world_center() + Vector3(0, 0, 0)
		var away := (Vector3(3.6, 0, 7.0) - Vector3(stand.x, 0, stand.z))
		var spot := Vector3(stand.x, 0.05, stand.z) + away.normalized() * 1.0
		p.global_position = spot
		var dd := pk.world_center() - (spot + Vector3(0, Player.EYE_HEIGHT, 0))
		p.face(atan2(-dd.x, -dd.z), atan2(dd.y, Vector2(dd.x, dd.z).length()))
	# Walking off with something teleports you here, so put it straight in your hand.
	var in_hand := func(pk: Pickup) -> void:
		pk.global_position = p.camera.global_transform * main.HAND - (pk.world_center() - pk.global_position)
		pk.grab()
		main.held = pk
	var food: Pickup = find.call("can_food")
	check(food != null, "the stash is laid out on the workshop shelves (%d things)" % home.stash_items.size())
	grab.call(food)
	await _frames(3)
	main._pending_holds.append(p.camera.unproject_position(food.world_center()))
	await _frames(4)
	check(main.held == food, "hold a finger on a tin of food to pick it up (%s)" % main.held)
	var cans: int = Game.stash.get("can_food", 0)
	Vitals.hunger = 0.3
	main._on_hold_released(Vector2(40, 2400))
	await _frames(3)
	check(Vitals.hunger > 0.6 and main.held == null and food.consuming, "flick down: you eat it (hunger %.2f)" % Vitals.hunger)
	check(Game.stash.get("can_food", 0) == cans - 1, "and it's gone from the stash")
	await _seconds(0.8)
	check(not is_instance_valid(food), "the tin's gone from the world too")

	var fuel: Pickup = find.call("fuel_can")
	grab.call(fuel)
	await _frames(3)
	main._pending_holds.append(p.camera.unproject_position(fuel.world_center()))
	await _frames(4)
	check(main.held == fuel, "pick up the fuel can")
	Systems.fuel_l = 5.0
	p.global_position = Vector3(1.35, 0.05, 4.6)
	var tank := gen.global_transform * Vector3(0.55, 0.96, 0.17)
	var dt := tank - (p.global_position + Vector3(0, Player.EYE_HEIGHT, 0))
	p.face(atan2(-dt.x, -dt.z), atan2(dt.y, Vector2(dt.x, dt.z).length()))
	await _frames(2)
	in_hand.call(fuel)
	await _seconds(0.5)
	main._on_hold_released(Vector2(0, 2400))
	await _seconds(1.8)
	check(absf(Systems.fuel_l - 15.0) < 0.3, "look at the generator and flick it down: it's poured in (%.1f L)" % Systems.fuel_l)

	var cart: Pickup = find.call("scrubber_cartridge")
	grab.call(cart)
	await _frames(3)
	main._pending_holds.append(p.camera.unproject_position(cart.world_center()))
	await _frames(4)
	Systems.scrubber_life = 1.0
	var scr := home.scrubber
	p.global_position = Vector3(7.0, 0.05, 6.8)
	var hz := scr.hatch.global_position + scr.global_transform.basis.x * 0.15
	var dh := hz - (p.global_position + Vector3(0, Player.EYE_HEIGHT, 0))
	p.face(atan2(-dh.x, -dh.z), atan2(dh.y, Vector2(dh.x, dh.z).length()))
	await _frames(2)
	in_hand.call(cart)
	await _seconds(0.5)
	main._on_hold_released(Vector2(0, 2400))
	await _seconds(1.8)
	check(Systems.scrubber_life > Systems.SCRUBBER_LIFE - 0.1, "flick a cartridge down at the scrubber's hatch: it's swapped in")

	var pur := home.purifier
	p.global_position = Vector3(8.6, 0.05, 6.6)
	var tp := pur.tap.global_position
	var dp := tp - (p.global_position + Vector3(0, Player.EYE_HEIGHT, 0))
	p.face(atan2(-dp.x, -dp.z), atan2(dp.y, Vector2(dp.x, dp.z).length()))
	await _frames(3)
	Vitals.thirst = 0.3
	Systems.water_l = 10.0
	main._pending_taps.append(p.camera.unproject_position(tp + Vector3(0, -0.05, 0)))
	await _seconds(1.6)
	check(Vitals.thirst > 0.6 and Systems.water_l < 10.0, "tap the purifier's tap: you drink (thirst %.2f)" % Vitals.thirst)

	var mask: Pickup = find.call("gas_mask")
	grab.call(mask)
	p.face(p.yaw, 0.6)
	await _frames(2)
	in_hand.call(mask)
	await _frames(4)
	main._on_hold_released(Vector2(0, 2400))
	await _seconds(0.8)
	check(Vitals.mask_on and float(main.post.get_shader_parameter("mask")) > 0.9, "flick the gas mask down: you're looking out through its lenses")
	_touch(7, Vector2(cs.x * 0.7, 20), true)
	for k in 6:
		_drag(7, Vector2(cs.x * 0.7, 20 + 40 * (k + 1)), Vector2(0, 40))
		await _frames(1)
	_touch(7, Vector2(cs.x * 0.7, 260), false)
	await _frames(3)
	check(not Vitals.mask_on and Game.stash.get("gas_mask", 0) >= 1, "a swipe down from the top edge pulls it off (it drops in front of you)")

	# --- sleep, and blacking out
	Vitals.energy = 0.2
	var m0 := Game.day * 1440.0 + Game.minute_of_day
	p.global_position = Vector3(10.4, 0.05, 2.6)
	var bed: Hotspot = home.bunks[0]
	var db := bed.global_position - (p.global_position + Vector3(0, Player.EYE_HEIGHT, 0))
	p.face(atan2(-db.x, -db.z), atan2(db.y, Vector2(db.x, db.z).length()))
	await _frames(3)
	main._pending_taps.append(p.camera.unproject_position(bed.global_position))
	await _seconds(3.0)
	var slept := Game.day * 1440.0 + Game.minute_of_day - m0
	check(Vitals.energy > 0.9 and slept > 240.0 and not main._out, "tap your bunk: you sleep %.1f hours and wake rested" % (slept / 60.0))
	Vitals.health = 0.004
	Vitals.bleeding = 1.0
	await _seconds(6.0)
	check(main.level is HomeBunker and Vitals.health >= 0.2 and not main._out, "bled out: you black out and come to at home")
	check(p.global_position.distance_to(main.level.bed_position()) < 0.6, "beside your bunk")

	for k: String in keep_s:
		Systems.set(k, keep_s[k])
	for k: String in keep_v:
		Vitals.set(k, keep_v[k])
	Game.stash = keep_stash
	Game.day = keep_clock[0]
	Game.minute_of_day = keep_clock[1]
	main._load_level("home")
	await _frames(4)


## A derelict's hazards as you meet them: foul air, radiation near a leaking drum (and the
## Geiger rattling), torn metal that cuts you. Uses whichever of these seed 4242 has, and
## puts you back on the landing afterwards.
func _hazards(main: Node, d: DerelictBunker) -> void:
	var p: Player = main.player
	var keep := [p.global_position, p.yaw, p.pitch]
	var keep_v := [Vitals.health, Vitals.bleeding, Vitals.wounds, Vitals.dose, Vitals.choke]
	for r: Dictionary in d.plan.rooms:
		if float(r.air) < 0.5:
			var c: Vector2i = r.cells[0]
			check(d.air_at(Vector3(c.x * 2 + 1, 1.0, c.y * 2 + 1)) < 0.5, "the %s's air is foul (%.2f)" % [r.name.to_lower(), float(r.air)])
			break
	check(d.air_at(d.spawn_position) > 0.99, "the entrance's air is fine")
	for h: Dictionary in d.plan.hazards:
		var xf: Transform3D = h.xf
		if h.kind == "rad":
			var near := d.dose_rate_at(xf * Vector3(0, 1.0, 0.9))
			check(near > 5.0 and d.dose_rate_at(d.spawn_position) < near * 0.1, "a leaking drum: %.0f rad an hour a metre off" % near)
			p.global_position = xf * Vector3(0, 0.05, 0.9)
			var c0: int = main.clicks
			await _seconds(1.5)
			check(main.clicks - c0 >= 3, "the Geiger counter rattles beside it (%d clicks)" % (main.clicks - c0))
		elif h.kind == "jagged":
			Vitals.bleeding = 0.0
			p.global_position = xf * Vector3(0, 0.05, 1.4)
			var dd := xf.origin - p.global_position
			p.face(atan2(-dd.x, -dd.z), 0.0)
			await _frames(3)
			main.controls.move_vector = Vector2(0, 1)
			await _seconds(0.9)
			main.controls.move_vector = Vector2.ZERO
			check(Vitals.bleeding > 0.1, "walking into torn metal cuts you (bleeding %.2f)" % Vitals.bleeding)
	Vitals.health = keep_v[0]
	Vitals.bleeding = keep_v[1]
	Vitals.wounds = keep_v[2]
	Vitals.dose = keep_v[3]
	Vitals.choke = keep_v[4]
	p.global_position = keep[0]
	p.face(keep[1], keep[2])
	await _frames(4)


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
	await _hazards(main, d)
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
