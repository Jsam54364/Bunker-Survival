class_name MachineSwitch
extends Node3D
## A machine's toggle switch: steel plate, yellow lever (up and out = on). Tap to flip.
## `guard` can refuse a flip (and say why).

signal toggled(on: bool)

const UP := PI / 2 - 0.7
const DOWN := PI / 2 + 0.7

var on := false
var lever: MeshInstance3D
var hotspot: Hotspot
var guard := Callable()   # (want_on: bool) -> bool
var _tween: Tween


## `xf`: where the plate sits, facing +z.
func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String, start_on: bool) -> void:
	transform = xf
	add_child(asm.add_dynamic("toggle_base", xf, room, variant))
	var at := Vector3(0, 0, 0.015)
	lever = asm.add_dynamic("toggle_lever", xf * Transform3D(Basis(), at), room, variant)
	lever.position = at
	add_child(lever)
	hotspot = Hotspot.make(self, Vector3(0.17, 0.2, 0.12), Vector3(0, 0, 0.05), "point")
	hotspot.on_interact = func(_by: Node) -> void: flip()
	on = start_on
	lever.rotation.x = UP if on else DOWN


func flip() -> void:
	if guard.is_valid() and not guard.call(not on):
		_wiggle()
		return
	set_on(not on)
	toggled.emit(on)


func set_on(value: bool, animate := true) -> void:
	on = value
	if _tween:
		_tween.kill()
	var target := UP if on else DOWN
	if not animate or not is_inside_tree():
		lever.rotation.x = target
		return
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", target, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _wiggle() -> void:
	if _tween:
		_tween.kill()
	var base := UP if on else DOWN
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", base + (0.15 if on else -0.15), 0.07)
	_tween.tween_property(lever, "rotation:x", base, 0.12)
