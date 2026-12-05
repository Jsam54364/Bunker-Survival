class_name PackView
extends Control
## Your backpack, opened: you look down into the bag and everything in it lies there as
## the real thing, laid out side by side (Pack.layout). The floor of the bag is all the
## room there is. Tap something to take it out into your hand.

signal taken(index: int)
signal closed

const VIEW := Vector2i(1100, 760)

var _vp: SubViewport
var _cam: Camera3D
var _root: Node3D
var _items: Array = []      # [{node, index, id}]
var _shown: TextureRect
var _caption: Label
var _hot := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = WastelandTheme.get_theme()
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_vp = SubViewport.new()
	_vp.size = VIEW
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	_vp.add_child(env)
	_cam = Camera3D.new()
	_cam.fov = 34.0
	_cam.position = Vector3(0, 0.98, 0.36)
	_vp.add_child(_cam)
	_cam.look_at_from_position(_cam.position, Vector3(0, 0, 0.03), Vector3.UP)
	_root = Node3D.new()
	_vp.add_child(_root)
	_vp.add_child(_bag())

	_shown = TextureRect.new()
	_shown.texture = _vp.get_texture()
	_shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_shown.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shown.offset_top = 70
	_shown.offset_bottom = -90
	_shown.gui_input.connect(_on_input)
	add_child(_shown)

	var head := Label.new()
	head.text = "YOUR PACK"
	head.add_theme_font_size_override("font_size", 46)
	head.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	head.offset_top = 14
	head.offset_left = -300
	head.offset_right = 300
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(head)
	_caption = Label.new()
	_caption.add_theme_font_size_override("font_size", 26)
	_caption.add_theme_color_override("font_color", WastelandTheme.DIM)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_caption.offset_top = -78
	_caption.offset_bottom = -30
	_caption.offset_left = -520
	_caption.offset_right = 420
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_caption)
	var close_b := Button.new()
	close_b.text = "CLOSE"
	close_b.custom_minimum_size = Vector2(220, 84)
	close_b.anchor_left = 1.0
	close_b.anchor_right = 1.0
	close_b.anchor_top = 1.0
	close_b.anchor_bottom = 1.0
	close_b.offset_left = -250
	close_b.offset_right = -30
	close_b.offset_top = -108
	close_b.offset_bottom = -24
	close_b.pressed.connect(close)
	add_child(close_b)


## The bag: a canvas box open at the top, its inside floor exactly Pack.BAG.
func _bag() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := Pack.BAG.x * 0.5 + 0.01
	var hz := Pack.BAG.y * 0.5 + 0.01
	var h := 0.16
	var quads := [
		[Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz), Vector3.UP],
		[Vector3(-hx, h, -hz), Vector3(hx, h, -hz), Vector3(hx, 0, -hz), Vector3(-hx, 0, -hz), Vector3.BACK],
		[Vector3(-hx, h, hz), Vector3(-hx, h, -hz), Vector3(-hx, 0, -hz), Vector3(-hx, 0, hz), Vector3.RIGHT],
		[Vector3(hx, h, -hz), Vector3(hx, h, hz), Vector3(hx, 0, hz), Vector3(hx, 0, -hz), Vector3.LEFT],
		[Vector3(hx, h, hz), Vector3(-hx, h, hz), Vector3(-hx, 0, hz), Vector3(hx, 0, hz), Vector3.FORWARD],
	]
	for q: Array in quads:
		st.set_normal(q[4])
		for i in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[i])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/pack_bag.gdshader")
	mi.material_override = m
	return mi


func open() -> void:
	_rebuild()
	visible = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func close() -> void:
	if not visible:
		return
	visible = false
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	closed.emit()


func _rebuild() -> void:
	for c in _root.get_children():
		c.queue_free()
	_items.clear()
	var placed := Pack.layout(Game.pack)
	for p: Dictionary in placed:
		var node := _item_mesh(p.id)
		var b := KitLibrary.bounds(Items.piece(p.id))
		var basis := Basis(Vector3.UP, PI / 2) if p.turned else Basis()
		var centre := basis * Vector3(b.get_center().x, 0, b.get_center().z)
		node.transform = Transform3D(basis, Vector3(p.pos.x, 0.002, p.pos.y) - centre)
		_root.add_child(node)
		_items.append({"node": node, "index": p.index, "id": p.id})
	var area := 0.0
	for id: String in Game.pack:
		var f := Pack.footprint(id)
		area += f.x * f.y
	var keys := Game.keys.keys()
	_caption.text = "Empty. Hold things to carry them; PACK puts them in here." if Game.pack.is_empty() \
		else "Tap something to take it out.  About %d%% full.%s" % [roundi(area / (Pack.BAG.x * Pack.BAG.y) * 100.0),
			("  Keycards in your pocket: %s." % ", ".join(keys)) if not keys.is_empty() else ""]


func _item_mesh(id: String) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	for surf: Dictionary in KitLibrary.surfaces(Items.piece(id)):
		var arrays: Array = surf.arrays.duplicate()
		arrays[Mesh.ARRAY_CUSTOM0] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/pack_item.gdshader")
		m.set_shader_parameter(&"atlas", KitLibrary.atlas(surf.kit, "clean"))
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


func _on_input(e: InputEvent) -> void:
	var pos := Vector2.ZERO
	if e is InputEventScreenTouch and e.pressed:
		pos = e.position
	elif e is InputEventMouseButton and e.pressed:
		pos = e.position
	else:
		return
	var i := item_at(pos)
	if i >= 0:
		taken.emit(_items[i].index)


## Which item (index into _items) is under a point on the shown picture, or -1.
func item_at(local: Vector2) -> int:
	var rect := _shown.get_rect()
	var scale := minf(rect.size.x / VIEW.x, rect.size.y / VIEW.y)
	var shown := Vector2(VIEW) * scale
	var origin := (rect.size - shown) * 0.5
	var vp := (local - origin) / scale
	var best := -1
	var best_d := INF
	for i in _items.size():
		var mi: MeshInstance3D = _items[i].node
		var box := mi.global_transform * mi.get_aabb()
		var c := _cam.unproject_position(box.get_center())
		var r := 0.0
		for k in 8:
			r = maxf(r, _cam.unproject_position(box.get_endpoint(k)).distance_to(c))
		var d := vp.distance_to(c)
		if d < r * 0.8 and d < best_d:
			best_d = d
			best = i
	return best


## Where item `index` (into Game.pack) is drawn on screen, for tests.
func screen_point(index: int) -> Vector2:
	for it: Dictionary in _items:
		if it.index == index:
			var mi: MeshInstance3D = it.node
			var c := _cam.unproject_position((mi.global_transform * mi.get_aabb()).get_center())
			var rect := _shown.get_rect()
			var scale := minf(rect.size.x / VIEW.x, rect.size.y / VIEW.y)
			return (rect.size - Vector2(VIEW) * scale) * 0.5 + c * scale
	return Vector2(-1, -1)
