class_name BlastWheel
extends StaticBody3D
## Yellow hand-wheel on a blast door leaf. Circle your finger round it to turn it (the
## wheel follows your finger); turning it far enough works the door (BlastDoor.turn).

signal tried

var wheel: MeshInstance3D
var door: BlastDoor
var _tween: Tween
var _centre := Vector2.ZERO
var _last_a := 0.0
var _facing := 1.0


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


## How your hand shapes up when you look at this.
func hand_pose() -> String:
	return "grip"


func interact(_by: Node) -> void:
	tried.emit()
	if door:
		door.nudge()
	else:
		budge()


func gesture_begin(cam: Camera3D, vp: Vector2) -> bool:
	if door == null or door.busy():
		return false
	if _tween:
		_tween.kill()
	_centre = cam.unproject_position(global_position)
	_last_a = (vp - _centre).angle()
	_facing = 1.0 if global_transform.basis.z.dot(cam.global_position - global_position) > 0.0 else -1.0
	return true


func gesture_move(_cam: Camera3D, vp: Vector2) -> void:
	var r := vp - _centre
	if r.length() < 5.0:
		return
	var a := r.angle()
	var d := wrapf(a - _last_a, -PI, PI)
	_last_a = a
	door.turn(-d * _facing)


func gesture_end(_cam: Camera3D, _vp: Vector2, _moved: bool) -> void:
	door.end_turn()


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
	var base := wheel.rotation.z
	_tween = create_tween()
	_tween.tween_property(wheel, "rotation:z", base + 0.22, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(wheel, "rotation:z", base - 0.04, 0.16).set_trans(Tween.TRANS_BACK)
	_tween.tween_property(wheel, "rotation:z", base, 0.1)


## Spring back to an angle (let go of a wheel that wouldn't turn).
func settle(angle: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(wheel, "rotation:z", angle, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
