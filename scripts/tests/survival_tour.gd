extends Node
## Dev tool: Stage 5 screenshots to /tmp/survival: the home machinery, the stash shelves,
## your body's state (blood, bandage, failing eyes, the gas mask) and a derelict's hazards.
##   xvfb-run -s "-screen 0 1600x720x24" godot --rendering-driver opengl3 \
##     --resolution 1600x720 res://scenes/tests/survival_tour.tscn

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.set_value("subtitles", false)
	DirAccess.make_dir_recursive_absolute("/tmp/survival")
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.6)
	main.new_game(-1, false)
	var home: HomeBunker = main.level
	_look_at(Vector3(0.9, 0.05, 5.9), home.generator.global_position + Vector3(0.0, 0.6, 0.0))
	await _shot("01_generator")
	Systems.set_generator(true)
	await _wait(0.3)
	_look_at(Vector3(-0.5, 0.05, 5.4), home.generator.global_transform * Vector3(-0.45, 0.45, 0.4))
	await _shot("02_generator_pullstart")
	_look_at(Vector3(7.6, 0.05, 6.9), home.scrubber.global_transform * Vector3(0.0, 1.9, 0.4))
	await _shot("03_scrubber")
	_look_at(Vector3(8.4, 0.05, 6.9), home.purifier.global_transform * Vector3(0.0, 1.0, 0.4))
	await _shot("04_purifier")
	home.purifier.drink()
	await _wait(0.4)
	await _shot("04b_purifier_tap_running")
	_look_at(Vector3(3.6, 0.05, 6.8), Vector3(2.2, 1.0, 6.8))
	await _shot("05_supply_shelf_west")
	_look_at(Vector3(3.4, 0.05, 8.3), Vector3(3.35, 0.9, 9.8))
	await _shot("06_supply_shelf_south")
	# The body.
	_look_at(Vector3(6.5, 0.05, 5.3), Vector3(6.5, 1.2, 3.0))
	Vitals.wounds = 0.6
	Vitals.bleeding = 0.4
	await _wait(0.3)
	await _shot("07_blood_on_arms")
	Vitals.bandage_h = 10.0
	await _wait(0.3)
	await _shot("08_bandaged")
	Vitals.health = 0.18
	await _wait(0.4)
	await _shot("09_badly_hurt")
	Vitals.health = 1.0
	Vitals.wounds = 0.0
	Vitals.bleeding = 0.0
	Vitals.bandage_h = 0.0
	Vitals.mask_on = true
	Vitals.mask_filter = 0.9
	await _wait(0.8)
	await _shot("10_gas_mask")
	Vitals.mask_filter = 0.15
	Vitals.mask_cracked = 0.8
	await _wait(0.3)
	await _shot("11_gas_mask_clogged_cracked")
	Vitals.mask_on = false
	Vitals.mask_cracked = 0.0
	Vitals.energy = 0.02
	main._blink_in = 0.0
	await _wait(0.5)
	await _shot("12_heavy_blink")
	Vitals.energy = 0.9
	main.viewmodel.cue("cough")
	await _wait(0.45)
	await _shot("13_cough")
	main.viewmodel.cue("eat")
	await _wait(0.4)
	await _shot("14_eat")
	# A derelict with hazards.
	var sd := 4242
	for s in range(4242, 4342):
		var g := DerelictGenerator.new().generate(s)
		var kinds := {}
		for h: Dictionary in g.hazards:
			kinds[h.kind] = true
		if kinds.size() == 2:
			sd = s
			break
	Game.set_next_seed(sd)
	main.travel("derelict")
	await _wait(2.6)
	var d: DerelictBunker = main.level
	for h: Dictionary in d.plan.hazards:
		var xf: Transform3D = h.xf
		var front := xf * Vector3(0, 0, 1.25)
		_look_at(Vector3(front.x, xf.origin.y + 0.05, front.z), xf * Vector3(0, 0.5, 0))
		await _wait(1.5)
		await _shot("20_%s_%d" % [h.kind, d.plan.hazards.find(h)])
	for r: Dictionary in d.plan.rooms:
		if float(r.air) < 0.5:
			var c: Vector2i = r.cells[0]
			_look_at(Vector3(c.x * 2 + 1, -float(d.layout.sunk.get(r.id, 0.0)) + 0.05, c.y * 2 + 1), Vector3(c.x * 2 + 1, 1.0, c.y * 2 + 5))
			await _wait(3.0)
			await _shot("30_foul_air_%s" % r.type)
			break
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
	get_viewport().get_texture().get_image().save_png("/tmp/survival/%s.png" % name)
	print("shot ", name)
