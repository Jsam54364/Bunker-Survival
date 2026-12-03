class_name Breaker
extends StaticBody3D
## A breaker box's yellow lever: throwing it restores power to one section (light group),
## which lights it up and lets its powered blast doors work. This node is the lever pivot.
## Worked by hand: put your finger on it and drag the handle up (the lever follows your
## finger along its arc); let go short of the top and it drops back. A tap only nudges it.

signal thrown(group: int)

var group := 0
var lights: LightGroups
var on := false
var lever: MeshInstance3D
var _tween: Tween
var _last := Vector2.ZERO

const OFF := deg_to_rad(150.0)   # handle down
const ON := deg_to_rad(20.0)     # handle up
const HANDLE := Vector3(0, 0.22, 0.02)   # the T-handle, lever space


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
	lever.rotation.x = OFF


## How your hand shapes up when you look at this.
func hand_pose() -> String:
	return "grip"


func interact(_by: Node) -> void:
	if on:
		Hints.say("The breaker is already on.")
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", OFF - 0.12, 0.1)
	_tween.tween_property(lever, "rotation:x", OFF, 0.2).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	Hints.say("Pull the lever: put your finger on it and drag it up.")


## Viewport pixel of the handle (where your hand grips it).
func grip_point(cam: Camera3D) -> Vector2:
	return cam.unproject_position(global_transform * (Basis(Vector3.RIGHT, lever.rotation.x) * HANDLE))


func gesture_begin(_cam: Camera3D, vp: Vector2) -> bool:
	if on:
		return false
	if _tween:
		_tween.kill()
	_last = vp
	return true


func gesture_move(cam: Camera3D, vp: Vector2) -> void:
	if on:
		return
	var d := vp - _last
	_last = vp
	var a := lever.rotation.x
	var step := -0.06
	var p0 := cam.unproject_position(global_transform * (Basis(Vector3.RIGHT, a) * HANDLE))
	var p1 := cam.unproject_position(global_transform * (Basis(Vector3.RIGHT, a + step) * HANDLE))
	var sd := p1 - p0
	if sd.length_squared() < 0.25:
		return
	lever.rotation.x = clampf(a + d.dot(sd) / sd.length_squared() * step, ON, OFF)
	if lever.rotation.x <= ON + 0.05:
		throw()


func gesture_end(_cam: Camera3D, _vp: Vector2, _moved: bool) -> void:
	if on:
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", OFF, 0.25).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


## Power on: the lever snaps home at the top.
func throw() -> void:
	if on:
		return
	on = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(lever, "rotation:x", ON, 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Input.vibrate_handheld(40)
	if lights:
		lights.set_on(group, true)
	Hints.say("Power restored to this section.")
	thrown.emit(group)
