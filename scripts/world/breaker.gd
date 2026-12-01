class_name Breaker
extends StaticBody3D
## A breaker box's yellow lever: throwing it restores power to one section (light group),
## which lights it up and lets its powered blast doors work. This node is the lever pivot.

signal thrown(group: int)

var group := 0
var lights: LightGroups
var on := false
var lever: MeshInstance3D
var _tween: Tween


func _init() -> void:
	collision_layer = 2
	collision_mask = 0


func setup(asm: KitAssembler, box_xf: Transform3D, room: int, variant: String, light_group: int, groups: LightGroups) -> void:
	group = light_group
	lights = groups
	transform = box_xf * Transform3D(Basis(), KitLibrary.anchor("breaker_box", "lever"))
	lever = asm.add_dynamic("breaker_lever", transform, room, variant)
	add_child(lever)
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.36, 0.44, 0.24)
	shape.shape = b
	shape.position = Vector3(0, 0.08, 0.05)
	add_child(shape)
	lever.rotation.x = deg_to_rad(150.0)   # down: off


func interact(_by: Node) -> void:
	if on:
		Hints.say("The breaker is already on.")
		return
	on = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", deg_to_rad(20.0), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if lights:
		lights.set_on(group, true)
	Hints.say("Power restored to this section.")
	thrown.emit(group)
