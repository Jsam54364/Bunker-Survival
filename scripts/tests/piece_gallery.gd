extends Node3D
## Dev tool: renders every kit piece on its own through the game's shaders, from a 3/4 view
## above and a view from below, to /tmp/gallery/<piece>_a.png and _b.png. Needs a GL driver:
##   xvfb-run -s "-screen 0 512x512x24" godot --rendering-driver opengl3 \
##     --resolution 512x512 res://scenes/tests/piece_gallery.tscn [-- piece names...]

var cam: Camera3D
var holder: Node3D


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/gallery")
	RenderingServer.global_shader_parameter_set(&"g_ambient", Vector3(0.9, 0.9, 0.9))
	RenderingServer.global_shader_parameter_set(&"g_lamp_power", 0.0)
	RenderingServer.global_shader_parameter_set(&"g_fog_range", Vector2(50, 60))
	RenderingServer.global_shader_parameter_set(&"g_flash_cone", Vector4(0.5, 0.6, 15, 0.0))
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.32, 0.36, 0.42)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.fov = 40
	add_child(cam)
	cam.make_current()
	var only := OS.get_cmdline_user_args()
	var names: Array = KitLibrary.names()
	names.sort()
	for piece: String in names:
		if not only.is_empty() and not only.has(piece):
			continue
		await _shoot(piece)
	get_tree().quit()


func _shoot(piece: String) -> void:
	if holder:
		holder.queue_free()
	holder = Node3D.new()
	add_child(holder)
	var asm := KitAssembler.new()
	asm.add(piece, Transform3D.IDENTITY, 0, "clean", false)
	asm.build(holder, [], func(_p: Vector3, _n: Vector3, _r: int) -> float: return 1.0,
		func(_a: int, _b: int) -> Variant: return [])
	var b := KitLibrary.bounds(piece)
	var c := b.get_center()
	var r := maxf(b.size.length() * 0.5, 0.05)
	var dist := r / sin(deg_to_rad(cam.fov * 0.5)) * 1.05
	for view in [["a", Vector3(0.75, 0.55, 1.0)], ["b", Vector3(-0.6, -0.7, 1.0)]]:
		var dir: Vector3 = (view[1] as Vector3).normalized()
		cam.global_position = c + dir * dist
		cam.look_at(c, Vector3.UP if absf(dir.y) < 0.95 else Vector3.BACK)
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/gallery/%s_%s.png" % [piece, view[0]])
