class_name LootContainer
extends StaticBody3D
## A footlocker, crate or box with a lid, shut with a yellow slide bolt. Put your finger on
## it and drag sideways: the bolt slides with your finger, and once it clears the hasp the
## lid springs up and whatever is inside is taken. A tap only rattles it. The body is part
## of the room mesh and collision; this node is the touch volume, the lid and the bolt.

var _piece := ""
var contents := {}   # item id -> count
var opened := false
var lid: MeshInstance3D
var bolt: MeshInstance3D
var bolt_home := Vector3.ZERO   # bolt centre when shut, container space
var slid := 0.0                 # 0 shut .. 1 drawn
var _tween: Tween
var _last := Vector2.ZERO

const BOLT_TRAVEL := 0.07


func _init() -> void:
	collision_layer = 2
	collision_mask = 0


func setup(asm: KitAssembler, xf: Transform3D, piece: String, room: int, variant: String, items: Dictionary) -> void:
	contents = items
	_piece = piece
	transform = xf
	var hinge := KitLibrary.anchor(piece, "lid")
	lid = asm.add_dynamic(piece + "_lid", xf * Transform3D(Basis(), hinge), room, variant)
	lid.position = hinge
	add_child(lid)
	bolt_home = KitLibrary.anchor(piece, "bolt")
	bolt = asm.add_dynamic("slide_bolt", xf * Transform3D(Basis(), bolt_home), room, variant)
	bolt.position = bolt_home
	add_child(bolt)
	var b := KitLibrary.bounds(piece)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = b.size + Vector3(0.1, 0.12, 0.1)
	shape.shape = box
	shape.position = b.get_center()
	add_child(shape)


## How your hand shapes up when you look at this.
func hand_pose() -> String:
	return "grip"


func interact(_by: Node) -> void:
	if opened:
		Hints.say("Empty.")
		return
	if _tween:
		_tween.kill()
	var x := bolt.position.x
	_tween = create_tween()
	_tween.tween_property(bolt, "position:x", x + 0.008, 0.05)
	_tween.tween_property(bolt, "position:x", x, 0.08)
	Hints.say("Slide the bolt: put your finger on it and drag it sideways.")


## Viewport pixel of the bolt's knob (where your fingers grip it).
func grip_point(cam: Camera3D) -> Vector2:
	return cam.unproject_position(global_transform * (bolt.position + Vector3(0.03, 0.02, 0)))


func gesture_begin(_cam: Camera3D, vp: Vector2) -> bool:
	if opened:
		return false
	_last = vp
	return true


func gesture_move(cam: Camera3D, vp: Vector2) -> void:
	if opened:
		return
	var d := vp - _last
	_last = vp
	var p0 := cam.unproject_position(global_transform * bolt.position)
	var p1 := cam.unproject_position(global_transform * (bolt.position + Vector3(0.02, 0, 0)))
	var sd := p1 - p0
	if sd.length_squared() < 0.25:
		return
	slid = clampf(slid + d.dot(sd) / sd.length_squared() * 0.02 / BOLT_TRAVEL, 0.0, 1.0)
	bolt.position.x = bolt_home.x + slid * BOLT_TRAVEL
	if slid >= 0.97:
		open()


func gesture_end(_cam: Camera3D, _vp: Vector2, _moved: bool) -> void:
	pass   # a bolt stays where you leave it


## The bolt is clear of the hasp: the lid springs up and the contents are yours.
func open() -> void:
	if opened:
		return
	opened = true
	slid = 1.0
	bolt.position.x = bolt_home.x + BOLT_TRAVEL
	if _tween:
		_tween.kill()
	Input.vibrate_handheld(25)
	_tween = create_tween()
	_tween.tween_property(lid, "rotation:x", -1.85, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if contents.is_empty():
		Hints.say("Empty.")
		return
	# What fits goes in your pack; the rest is left out on top for you to carry.
	var left := {}
	var level := get_parent()
	var top := KitLibrary.bounds(_piece).end.y + 0.04
	var k := 0
	for id: String in contents:
		for n in int(contents[id]):
			if Game.take(id):
				continue
			left[id] = left.get(id, 0) + 1
			if level and level.has_method("spawn_item"):
				var off := Vector3(-0.18 + 0.18 * (k % 3), top, -0.08 + 0.16 * (k / 3))
				level.spawn_item(id, global_transform * Transform3D(Basis(), off))
				k += 1
	if contents.has("logbook"):
		Hints.say("The bunker's logbook is in here. That's what you came for. Head back to the entrance.", 4.5)
	elif left.is_empty():
		Hints.say("Found: %s (into your pack)" % Items.describe(contents))
	else:
		Hints.say("Found: %s. No room in your pack for %s: it's left on top." % [Items.describe(contents), Items.describe(left)])
