class_name LightSwitch
extends StaticBody3D
## Wall-mounted lever switch for one light group. Yellow paint means "usable": tap it to
## flip it. The plate is part of the merged room mesh; this node is the lever's pivot.

signal toggled(on: bool)

const LAYER_INTERACT := 2

var group := 0
var on := true
var lever: MeshInstance3D
var _tween: Tween


func _init() -> void:
	collision_layer = LAYER_INTERACT
	collision_mask = 0


## `plate_xf` is where the switch_plate piece was placed (its wall frame).
func setup(asm: KitAssembler, plate_xf: Transform3D, room: int, variant: String, light_group: int) -> void:
	group = light_group
	transform = plate_xf * Transform3D(Basis(), KitLibrary.anchor("switch_plate", "lever"))
	lever = asm.add_dynamic("switch_lever", transform, room, variant)
	add_child(lever)
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.36, 0.44, 0.22)   # generous: thumbs are big and the switch is small
	shape.shape = b
	shape.position.z = 0.06
	add_child(shape)
	_pose(false)


func set_on(value: bool, animate := true) -> void:
	on = value
	_pose(animate)


## How your hand shapes up when you look at this.
func hand_pose() -> String:
	return "point"


func interact(_by: Node) -> void:
	on = not on
	_pose(true)
	toggled.emit(on)


func _pose(animate: bool) -> void:
	var target := deg_to_rad(30.0 if on else 150.0)   # lever up = on, down = off
	if _tween:
		_tween.kill()
	if not animate or not is_inside_tree():
		lever.rotation.x = target
		return
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", target, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
