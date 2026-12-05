class_name Basin
extends Node3D
## A wall basin with a tap (bathroom, med bay): tap the tap and you drink from the clean
## tank and rinse the worst off your hands and arms.

const GULP := 0.5

var tap: Node3D
var stream: MeshInstance3D
var hotspot: Hotspot
var _busy := false


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String) -> void:
	transform = xf
	tap = Node3D.new()
	tap.position = KitLibrary.anchor("sink", "tap")
	add_child(tap)
	tap.add_child(asm.add_dynamic("purifier_tap", xf * Transform3D(Basis(), tap.position), room, variant))
	var spout := KitLibrary.anchor("sink", "spout")
	stream = asm.add_dynamic("water_stream", xf * Transform3D(Basis(), spout), room, variant)
	stream.position = spout
	stream.scale = Vector3(1, spout.y - KitLibrary.anchor("sink", "basin").y, 1)
	stream.visible = false
	add_child(stream)
	hotspot = Hotspot.make(self, Vector3(0.36, 0.3, 0.3), spout + Vector3(0, 0.04, -0.02), "pinch")
	hotspot.on_interact = func(_by: Node) -> void: use_tap()


func use_tap() -> void:
	if _busy:
		return
	_busy = true
	var got := Systems.draw_water(GULP)
	var tw := create_tween()
	tw.tween_property(tap, "rotation:y", -PI / 2, 0.15)
	tw.tween_callback(func() -> void: stream.visible = got > 0.0)
	tw.tween_interval(0.25 + got * 2.0)
	tw.tween_callback(func() -> void:
		stream.visible = false
		Vitals.thirst = minf(Vitals.thirst + got * 0.7, 1.0)
		Vitals.wounds = maxf(Vitals.wounds - got * 0.5, 0.0))
	tw.tween_property(tap, "rotation:y", 0.0, 0.2)
	tw.tween_callback(func() -> void: _busy = false)
	Hints.say("You drink from the tap and rinse your hands." if got > 0.0 else "Nothing comes out: the clean tank's empty.")
