extends Node
## Dev tool: draw calls and triangles per frame with and without room culling, from many
## spots in the home bunker and two derelicts. Needs GL:
##   xvfb-run -s "-screen 0 1600x720x24" godot --rendering-driver opengl3 \
##     --resolution 1600x720 res://scenes/tests/perf_tour.tscn

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.set_value("subtitles", false)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.6)
	main.new_game(-1, false)
	var total := {"off": Vector2.ZERO, "on": Vector2.ZERO, "n": 0}
	await _measure("home", total)
	for sd in [4242, 24757]:
		Game.set_next_seed(sd)
		main.travel("derelict")
		await _wait(2.4)
		await _measure("derelict %d" % sd, total)
	var n: float = maxf(total.n, 1)
	print("ALL: draws %.0f -> %.0f, tris %.0f -> %.0f (average over %d views)" % [
		total.off.x / n, total.on.x / n, total.off.y / n, total.on.y / n, total.n])
	get_tree().quit()


func _measure(label: String, total: Dictionary) -> void:
	var lay: GridLayout = main.level.layout
	var cells: Array = lay.cells.keys()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var sum := {"off": Vector2.ZERO, "on": Vector2.ZERO}
	var views := 24
	for k in views:
		var cell: Vector2i = cells[rng.randi() % cells.size()]
		var pos := lay.cell_center(cell, lay.ground_of(cell)) + Vector3(rng.randf_range(-0.5, 0.5), 0.05, rng.randf_range(-0.5, 0.5))
		var yaw := rng.randf() * TAU
		for mode in ["off", "on"]:
			main.culler.enabled = mode == "on"
			main.player.camera.far = PS2.fog_end + 1.0 if mode == "on" else 40.0
			main.player.global_position = pos
			main.player.velocity = Vector3.ZERO
			main.player.face(yaw, -0.1)
			await _frames(3)
			var d := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			var t := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			sum[mode] += Vector2(d, t)
	main.culler.enabled = true
	print("%s: draws %.0f -> %.0f, tris %.0f -> %.0f (average of %d views)" % [label,
		sum.off.x / views, sum.on.x / views, sum.off.y / views, sum.on.y / views, views])
	total.off += sum.off
	total.on += sum.on
	total.n += views


func _frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout
