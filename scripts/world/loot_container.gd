class_name LootContainer
extends StaticBody3D
## A footlocker, crate or box with a lid. Tap its yellow latch: the lid swings up and
## whatever is inside is taken. The body is part of the room mesh and collision; this node
## is just the tappable volume and the lid.

var contents := {}   # item id -> count
var opened := false
var lid: MeshInstance3D
var _tween: Tween


func _init() -> void:
	collision_layer = 2
	collision_mask = 0


func setup(asm: KitAssembler, xf: Transform3D, piece: String, room: int, variant: String, items: Dictionary) -> void:
	contents = items
	transform = xf
	var hinge := KitLibrary.anchor(piece, "lid")
	lid = asm.add_dynamic(piece + "_lid", xf * Transform3D(Basis(), hinge), room, variant)
	lid.position = hinge
	add_child(lid)
	var b := KitLibrary.bounds(piece)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = b.size + Vector3(0.1, 0.12, 0.1)
	shape.shape = box
	shape.position = b.get_center()
	add_child(shape)


func interact(_by: Node) -> void:
	if opened:
		Hints.say("Empty.")
		return
	opened = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(lid, "rotation:x", -1.85, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if contents.is_empty():
		Hints.say("Empty.")
		return
	for id: String in contents:
		Game.add_item(id, contents[id])
	if contents.has("logbook"):
		Hints.say("The bunker's logbook is in here. That's what you came for. Head back to the entrance.", 4.5)
	else:
		Hints.say("Found: %s" % Items.describe(contents))
