class_name Pickup
extends StaticBody3D
## A loose loot item. Tap it to take it; keycards and the logbook also catch the light
## with a small glint so they can be found in the dark.

var item_id := ""
var _glint_mat: ShaderMaterial
var _t := 0.0


func _init() -> void:
	collision_layer = 2
	collision_mask = 0


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String, id: String, glint := false) -> void:
	item_id = id
	transform = xf
	var piece := Items.piece(id)
	add_child(asm.add_dynamic(piece, xf, room, variant))
	var b := KitLibrary.bounds(piece)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(b.size.x, 0.2), maxf(b.size.y, 0.14), maxf(b.size.z, 0.2))   # easy to tap
	shape.shape = box
	shape.position = b.get_center()
	add_child(shape)
	if glint:
		var g := MeshInstance3D.new()
		g.mesh = QuadMesh.new()
		_glint_mat = MaterialLib.halo(Color(1.0, 0.95, 0.8), 0.0)
		_glint_mat.set_shader_parameter(&"pull", 0.05)
		g.material_override = _glint_mat
		g.position = b.get_center() + Vector3(0, 0.05, 0)
		g.scale = Vector3.ONE * 0.35
		add_child(g)


func _ready() -> void:
	set_process(_glint_mat != null)


func _process(delta: float) -> void:
	_t += delta
	var pulse := maxf(0.0, sin(_t * 2.3)) ** 6.0
	_glint_mat.set_shader_parameter(&"intensity", 0.15 + 0.85 * pulse)


func interact(_by: Node) -> void:
	Game.add_item(item_id)
	var info: Dictionary = Items.DB.get(item_id, {})
	if info.get("objective", false):
		Hints.say("The bunker's logbook. That's what you came for. Head back to the entrance.", 4.5)
	else:
		Hints.say("Picked up: %s" % Items.display_name(item_id))
	collision_layer = 0
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE * 0.01, 0.15)
	tw.tween_callback(queue_free)
