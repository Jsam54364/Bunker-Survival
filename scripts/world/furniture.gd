class_name Furniture
extends StaticBody3D
## A piece of furniture in the home bunker you can move: hold a finger on it to pick it
## up, and it follows where you look until you place it (main.gd's move mode). Whatever
## rests on it or in it goes along. Some do something when tapped (on_tap: a bunk to
## sleep in, a locker's door, a fuel barrel), and some take things you're holding
## (on_accepts / on_use, like a machine's Hotspot).
##
## Solid to you and to loose items (layer 1), and tappable (layer 2).

const NAMES := {
	"chair": "A chair", "table": "A table", "crate": "A crate", "crate_small": "A small crate",
	"crate_open": "A storage crate", "shelf": "Shelving", "shelf_empty": "Shelving", "rack": "A storage rack",
	"pallet": "A pallet", "workbench": "The workbench", "bunk": "A bunk", "locker_open": "A locker",
	"fuel_barrel": "A fuel barrel", "cot": "A medical bed", "iv_stand": "An IV stand", "med_cart": "A medical cart",
	"drum": "A drum",
}

var uid := ""
var piece := ""
var room := 0
var variant := "clean"
var mesh: MeshInstance3D
var movable := true
var on_tap := Callable()          # (by) -> void: what tapping it does
var on_accepts := Callable()      # (item_id) -> bool
var on_use := Callable()          # (item_id, pickup) -> bool
var extra: Array[Node3D] = []     # moving parts that go with it (a locker's door)


func _init() -> void:
	collision_layer = 1 | 2
	collision_mask = 0


func setup(asm: KitAssembler, piece_name: String, xf: Transform3D, room_id: int, variant_name: String, id: String) -> void:
	piece = piece_name
	room = room_id
	variant = variant_name
	uid = id
	name = id.to_pascal_case()
	transform = xf
	mesh = asm.add_dynamic(piece, xf, room, variant)
	add_child(mesh)
	for c: Array in KitLibrary.meta(piece).get("collide", []):
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(c[3], c[4], c[5])
		cs.shape = b
		cs.position = Vector3(c[0], c[1], c[2])
		if c.size() > 6:
			cs.rotation = Vector3(deg_to_rad(c[6]), deg_to_rad(c[7]), deg_to_rad(c[8]))
		add_child(cs)


func label() -> String:
	return NAMES.get(piece, piece.capitalize())


func hand_pose() -> String:
	return "open"


func interact(by: Node) -> void:
	if on_tap.is_valid():
		on_tap.call(by)
	else:
		Hints.say("%s. Hold a finger on it to pick it up and move it." % label())


func accepts(item_id: String) -> bool:
	return on_accepts.is_valid() and bool(on_accepts.call(item_id))


func use_item(item_id: String, pickup: Pickup) -> bool:
	return on_use.is_valid() and bool(on_use.call(item_id, pickup))


## Its footprint and height in its own space (for placing it).
func bounds() -> AABB:
	return KitLibrary.bounds(piece)


## Collision boxes (own space) for testing a spot: [[centre, size, rotation(rad)]].
func boxes() -> Array:
	var out: Array = []
	for c: Array in KitLibrary.meta(piece).get("collide", []):
		var rot := Vector3.ZERO
		if c.size() > 6:
			rot = Vector3(deg_to_rad(c[6]), deg_to_rad(c[7]), deg_to_rad(c[8]))
		out.append([Vector3(c[0], c[1], c[2]), Vector3(c[3], c[4], c[5]), rot])
	return out
