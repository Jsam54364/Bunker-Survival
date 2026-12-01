extends Node
## Dev tool: generate many derelicts and report problems.
##   godot --headless --path . res://scenes/tests/gen_check.tscn -- 40

func _ready() -> void:
	var n := 30
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		n = int(args[0])
	var bad := 0
	var t0 := Time.get_ticks_msec()
	for i in n:
		var g := DerelictGenerator.new().generate(1000 + i * 7919)
		if not g.problems.is_empty():
			bad += 1
			print("PROBLEMS ", g.summary())
			for p in g.problems.slice(0, 8):
				print("    ", p)
		elif i < 5:
			print(g.summary())
	print("%d/%d clean, %.1f ms each" % [n - bad, n, float(Time.get_ticks_msec() - t0) / n])
	get_tree().quit()
