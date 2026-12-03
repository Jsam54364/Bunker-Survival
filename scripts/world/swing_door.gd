class_name SwingDoor
extends AnimatableBody3D
## A steel door in a doorway, locked to a keycard colour (a coloured lamp over the door
## says which). Tap its yellow handle: with the card it swings open, without it rattles.
## The body sits on the hinge, so rotating it swings the leaf.

const HINGE_X := -0.665
const OPEN_ANGLE := deg_to_rad(-95.0)

var color := "red"
var locked := true
var is_open := false
var lamp_mat: ShaderMaterial
var halo_mat: ShaderMaterial
var _tween: Tween


func _init() -> void:
	collision_layer = 1 | 2   # solid, and tappable
	collision_mask = 0
	sync_to_physics = false


## xf = the owner side's doorway frame (the door swings into that side).
func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String, key_color: String) -> void:
	color = key_color
	transform = xf * Transform3D(Basis(), Vector3(HINGE_X, 0, 0))
	var leaf := asm.add_dynamic("door_leaf", transform, room, variant)
	add_child(leaf)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.38, 2.18, 0.05)
	shape.shape = box
	shape.position = Vector3(0.69, 1.09, 0)
	add_child(shape)


## The lamp over the door (built by the level, in the frame's space).
func add_lamp(parent: Node3D, frame_xf: Transform3D) -> void:
	var tint: Color = Items.KEY_COLORS[color]
	var lamp := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.12, 0.06, 0.05)
	lamp.mesh = mesh
	lamp_mat = MaterialLib.emissive(tint)
	lamp.material_override = lamp_mat
	lamp.transform = frame_xf * Transform3D(Basis(), Vector3(0, 2.42, GridLayout.HALF_WALL + 0.06))
	parent.add_child(lamp)
	var halo := MeshInstance3D.new()
	halo.mesh = QuadMesh.new()
	halo_mat = MaterialLib.halo(tint, 0.7)
	halo.material_override = halo_mat
	halo.transform = lamp.transform.scaled_local(Vector3.ONE * 0.55)
	parent.add_child(halo)


## Whether you can see past it (RoomCuller): open or swinging.
func see_through() -> bool:
	return is_open or (_tween != null and _tween.is_running())


## How your hand shapes up when you look at this.
func hand_pose() -> String:
	return "open"


func interact(_by: Node) -> void:
	if is_open:
		return
	if locked and not Game.has_key(color):
		_rattle()
		Hints.say("Locked. The light over the door is %s." % color)
		return
	if locked:
		locked = false
		Hints.say("The %s keycard opens it." % color)
		var green: Color = Items.KEY_COLORS["green"]
		if lamp_mat:
			lamp_mat.set_shader_parameter(&"color", green)
			halo_mat.set_shader_parameter(&"color", green)
	is_open = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "rotation:y", rotation.y + OPEN_ANGLE, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _rattle() -> void:
	if _tween:
		_tween.kill()
	var base := rotation.y
	_tween = create_tween()
	_tween.tween_property(self, "rotation:y", base - 0.025, 0.05)
	_tween.tween_property(self, "rotation:y", base + 0.01, 0.06)
	_tween.tween_property(self, "rotation:y", base, 0.05)
