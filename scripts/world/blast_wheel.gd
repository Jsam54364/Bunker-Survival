class_name BlastWheel
extends StaticBody3D
## Yellow hand-wheel on a blast door leaf. Tapping it works the door (BlastDoor.use);
## Stage 4 replaces the tap with a turning gesture.

signal tried

var wheel: MeshInstance3D
var door: BlastDoor
var _tween: Tween


func _init() -> void:
	collision_layer = 2
	collision_mask = 0


func setup(mesh_node: MeshInstance3D) -> void:
	wheel = mesh_node
	add_child(wheel)
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.72, 0.72, 0.16)
	shape.shape = b
	add_child(shape)


func interact(_by: Node) -> void:
	tried.emit()
	if door:
		door.use()
	else:
		budge()


## Turn the wheel `turns` times round.
func spin(turns: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(wheel, "rotation:z", wheel.rotation.z + TAU * turns, 0.5).set_trans(Tween.TRANS_QUAD)


## It moves a little and springs back: stuck, sealed or unpowered.
func budge() -> void:
	if _tween:
		_tween.kill()
	wheel.rotation.z = 0.0
	_tween = create_tween()
	_tween.tween_property(wheel, "rotation:z", 0.22, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(wheel, "rotation:z", -0.04, 0.16).set_trans(Tween.TRANS_BACK)
	_tween.tween_property(wheel, "rotation:z", 0.0, 0.1)
