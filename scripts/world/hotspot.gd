class_name Hotspot
extends StaticBody3D
## A usable part of a bigger machine (a pull handle, a filler cap, a hatch, a tap): a box
## on the tap layer, and whatever the machine wants to happen when you tap it, work it with
## a finger, or flick a held item down at it.

var pose := "point"
var on_interact := Callable()     # (by: Node)
var on_begin := Callable()        # (cam, vp) -> bool: start working it by hand?
var on_move := Callable()         # (cam, vp)
var on_end := Callable()          # (cam, vp, moved)
var on_grip := Callable()         # (cam) -> Vector2: where the hand holds it
var on_accepts := Callable()      # (item_id) -> bool
var on_use := Callable()          # (item_id, pickup) -> bool: took it?


func _init() -> void:
	collision_layer = 2
	collision_mask = 0


static func make(parent: Node3D, size: Vector3, at: Vector3, hand := "point") -> Hotspot:
	var h := Hotspot.new()
	h.pose = hand
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	shape.shape = b
	shape.position = at
	h.add_child(shape)
	parent.add_child(h)
	return h


func hand_pose() -> String:
	return pose


func interact(by: Node) -> void:
	if on_interact.is_valid():
		on_interact.call(by)


func gesture_begin(cam: Camera3D, vp: Vector2) -> bool:
	return on_begin.is_valid() and bool(on_begin.call(cam, vp))


func gesture_move(cam: Camera3D, vp: Vector2) -> void:
	if on_move.is_valid():
		on_move.call(cam, vp)


func gesture_end(cam: Camera3D, vp: Vector2, moved: bool) -> void:
	if on_end.is_valid():
		on_end.call(cam, vp, moved)


func grip_point(cam: Camera3D) -> Vector2:
	if on_grip.is_valid():
		return on_grip.call(cam)
	return cam.unproject_position(global_position)


func accepts(item_id: String) -> bool:
	return on_accepts.is_valid() and bool(on_accepts.call(item_id))


func use_item(item_id: String, pickup: Pickup) -> bool:
	return on_use.is_valid() and bool(on_use.call(item_id, pickup))
