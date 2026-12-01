class_name LightSwitch
extends StaticBody3D
## Wall-mounted lever switch. Yellow paint means "usable"; tap it to flip it.

signal toggled(on: bool)

const LAYER_INTERACT := 2

var on := true
var lever: MeshInstance3D
var _tween: Tween


func _init() -> void:
	collision_layer = LAYER_INTERACT
	collision_mask = 0


## Build the plate and lever. `bake` is called on each builder so they match the room light.
func build(bake: Callable) -> void:
	var plate := MeshBuilder.new()
	plate.box(Vector3(0, 0, 0.02), Vector3(0.16, 0.26, 0.04))
	plate.box(Vector3(0, 0.0, 0.045), Vector3(0.05, 0.05, 0.02))
	bake.call(plate, global_transform)
	var plate_mi := MeshInstance3D.new()
	plate_mi.mesh = plate.commit()
	plate_mi.material_override = MaterialLib.get_material("metal_olive")
	add_child(plate_mi)

	var lb := MeshBuilder.new()
	lb.box(Vector3(0, 0.07, 0), Vector3(0.035, 0.14, 0.035))
	lb.box(Vector3(0, 0.15, 0), Vector3(0.05, 0.04, 0.05))
	bake.call(lb, global_transform * Transform3D(Basis(), Vector3(0, 0, 0.055)))
	lever = MeshInstance3D.new()
	lever.mesh = lb.commit()
	lever.material_override = MaterialLib.get_material("paint_yellow")
	lever.position = Vector3(0, 0, 0.055)
	add_child(lever)
	_pose(false)

	# Generous hit box: thumbs are big and the switch is small.
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.34, 0.42, 0.2)
	shape.shape = b
	shape.position.z = 0.08
	add_child(shape)


func interact(_by: Node) -> void:
	on = not on
	_pose(true)
	toggled.emit(on)


func _pose(animate: bool) -> void:
	var target := deg_to_rad(30.0 if on else 150.0)  # lever up = on, down = off
	if _tween:
		_tween.kill()
	if not animate:
		lever.rotation.x = target
		return
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", target, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
