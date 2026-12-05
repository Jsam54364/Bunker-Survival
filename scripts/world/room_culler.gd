class_name RoomCuller
extends Node
## Room-by-room visibility (portal culling). Rooms in a bunker only see into each other
## through their doorways, so from where you stand just a few can be in view: your own,
## the rooms whose doorways you can see, and those seen through *their* doorways inside
## the part of the screen the first doorway leaves open, and so on. Everything else is
## moved to a render layer the camera doesn't draw, so the GPU never hears of it. A
## doorway shows through while its door is open or moving; rubble never hides a room
## (there are gaps over it).
##
## What is in which room is settled when the level is built: the merged room meshes know
## their room (KitAssembler), other things go by the cells their box covers (a door sits
## in both rooms), and loose items by where they are now, each update.

const HIDDEN_LAYER := 1 << 19
const MAX_DEPTH := 10
const NEAR_PORTAL := 0.7      # standing this close to a doorway: all of it counts as in view
const PAD := 0.06             # doorways grow this much all round (sway, rounding)

var layout: GridLayout
var camera: Camera3D
var enabled := true:
	set(v):
		enabled = v
		if not v:
			_apply(null)
var visible_rooms := {}     # room -> true (empty: everything shows)
var portals: Array = []     # [{a, b, corners: Array[Vector3], centre: Vector3, normal, along, half_w, door}]
var _by_room := {}          # room -> [portal index]
var _static: Array = []     # [{node: VisualInstance3D, rooms: Array, layers: int, shown: bool}]
var _mobile: Array = []     # [{node, body: Node3D, layers: int, shown: bool}]
var _all_visible := true
var _tick := 0


func setup(level: Node3D, layout_: GridLayout, cam: Camera3D) -> void:
	layout = layout_
	camera = cam
	camera.cull_mask &= ~HIDDEN_LAYER
	_build_portals()
	_match_doors(level)
	_collect(level)
	update()


func _build_portals() -> void:
	for key: String in layout.edges:
		var e: Dictionary = layout.edges[key]
		var a: Vector2i = e.a
		var b: Vector2i = e.b
		var ra := layout.room_of(a)
		var rb := layout.room_of(b)
		if ra < 0 or rb < 0 or ra == rb:
			continue
		var frame: String = GridLayout.FRAMES[e.type]
		var fy: float = layout.floor_of(e.owner)
		if frame == "door" and not is_equal_approx(layout.floor_of(a), layout.floor_of(b)):
			continue   # built as a wall
		var open: Vector2 = GridLayout.OPENINGS[frame]
		var d := Vector3(b.x - a.x, 0, b.y - a.y)
		var mid := layout.cell_center(a, fy) + d * GridLayout.CELL * 0.5
		var along := Vector3(-d.z, 0, d.x)
		var hw := open.x + PAD
		var top := fy + open.y + PAD
		var low := fy - PAD
		var corners: Array[Vector3] = [mid - along * hw + Vector3(0, low - fy, 0), mid + along * hw + Vector3(0, low - fy, 0),
			mid + along * hw + Vector3(0, top - fy, 0), mid - along * hw + Vector3(0, top - fy, 0)]
		var i := portals.size()
		portals.append({"a": ra, "b": rb, "corners": corners, "centre": mid + Vector3(0, open.y * 0.5, 0),
			"normal": d, "along": along, "half_w": hw, "door": null})
		for r in [ra, rb]:
			if not _by_room.has(r):
				_by_room[r] = []
			_by_room[r].append(i)


## Doors and blast doors say whether you can see past them (see_through()).
func _match_doors(level: Node3D) -> void:
	for n: Node in level.find_children("*", "Node3D", true, false):
		if not n.has_method("see_through"):
			continue
		var p: Vector3 = (n as Node3D).global_position
		var best := -1
		var best_d := 1.0
		for i in portals.size():
			var c: Vector3 = portals[i].centre
			var dd := Vector2(p.x - c.x, p.z - c.z).length()
			if dd < best_d:
				best_d = dd
				best = i
		if best >= 0:
			portals[best].door = n


func _collect(level: Node3D) -> void:
	_static.clear()
	_mobile.clear()
	for vi: VisualInstance3D in level.find_children("*", "VisualInstance3D", true, false):
		if vi is Light3D:
			continue
		var body := _rigid_parent(vi, level)
		if body:
			_mobile.append({"node": vi, "body": body, "layers": vi.layers, "shown": true})
			continue
		var rooms: Array = []
		if vi.has_meta("room"):
			rooms = [int(vi.get_meta("room"))]
		else:
			rooms = _rooms_under(vi.global_transform * vi.get_aabb())
		if rooms.is_empty():
			continue   # outside every room: always drawn
		_static.append({"node": vi, "rooms": rooms, "layers": vi.layers, "shown": true})


## Something's been moved (furniture you've carried): put its pieces in the rooms where
## they are now.
func reassign(node: Node3D) -> void:
	for e: Dictionary in _static:
		if is_instance_valid(e.node) and (e.node == node or node.is_ancestor_of(e.node)):
			var vi: VisualInstance3D = e.node
			e.rooms = _rooms_under(vi.global_transform * vi.get_aabb())
			if e.rooms.is_empty():
				e.rooms = [room_at(vi.global_position)]
	_all_visible = not _all_visible   # force the next update to recheck everything
	visible_rooms = {}
	update()


func _rigid_parent(n: Node, stop: Node) -> Node3D:
	var p := n.get_parent()
	while p and p != stop:
		if p is RigidBody3D:
			return p
		p = p.get_parent()
	return null


func _rooms_under(box: AABB) -> Array:
	var out: Array = []
	var i0 := floori((box.position.x + 0.05) / GridLayout.CELL)
	var i1 := floori((box.end.x - 0.05) / GridLayout.CELL)
	var j0 := floori((box.position.z + 0.05) / GridLayout.CELL)
	var j1 := floori((box.end.z - 0.05) / GridLayout.CELL)
	for i in range(i0, maxi(i1, i0) + 1):
		for j in range(j0, maxi(j1, j0) + 1):
			var r := layout.room_of(Vector2i(i, j))
			if r >= 0 and not out.has(r):
				out.append(r)
	return out


func room_at(p: Vector3) -> int:
	return layout.room_of(Vector2i(floori(p.x / GridLayout.CELL), floori(p.z / GridLayout.CELL)))


func _process(_delta: float) -> void:
	if enabled and camera:
		update()


func update() -> void:
	var vis: Variant = visible_set()
	_apply(vis)


## Rooms in view from the camera right now, or null when it's outside every room.
func visible_set() -> Variant:
	var p := camera.global_position
	var room := room_at(p)
	if room < 0:
		return null
	var vis := {room: true}
	var size := Vector2(camera.get_viewport().size)
	var view := {"inv": camera.global_transform.affine_inverse(), "pos": p,
		"t": tan(deg_to_rad(camera.fov) * 0.5), "aspect": size.x / maxf(size.y, 1.0)}
	_walk(room, Rect2(-1, -1, 2, 2), [room], vis, view)
	return vis


func _walk(room: int, rect: Rect2, path: Array, vis: Dictionary, view: Dictionary) -> void:
	for i: int in _by_room.get(room, []):
		var pt: Dictionary = portals[i]
		var other: int = pt.b if pt.a == room else pt.a
		if path.has(other):
			continue
		if pt.door != null and not pt.door.see_through():
			continue
		var r := _through(pt, rect, view, path.size() == 1)
		if not r.has_area():
			continue
		vis[other] = true
		if path.size() < MAX_DEPTH:
			_walk(other, r, path + [other], vis, view)


## The part of `rect` (normalised screen space) seen through a doorway.
func _through(pt: Dictionary, rect: Rect2, view: Dictionary, first: bool) -> Rect2:
	var rel: Vector3 = view.pos - pt.centre
	if first and absf(rel.dot(pt.normal)) < NEAR_PORTAL and absf(rel.dot(pt.along)) < pt.half_w + 0.25:
		return rect
	var inv: Transform3D = view.inv
	var poly: Array[Vector3] = []
	for c: Vector3 in pt.corners:
		poly.append(inv * c)
	poly = _clip_near(poly, -camera.near)
	if poly.size() < 3:
		return Rect2()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var t: float = view.t
	var aspect: float = view.aspect
	for q: Vector3 in poly:
		var s := Vector2(q.x / (-q.z * t * aspect), q.y / (-q.z * t))
		lo = lo.min(s)
		hi = hi.max(s)
	return rect.intersection(Rect2(lo, hi - lo))


## Keep the part of a polygon (camera space) in front of z = plane (plane < 0).
static func _clip_near(poly: Array[Vector3], plane: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var ain := a.z <= plane
		var bin := b.z <= plane
		if ain:
			out.append(a)
		if ain != bin:
			out.append(a.lerp(b, (plane - a.z) / (b.z - a.z)))
	return out


func _apply(vis: Variant) -> void:
	var all := vis == null
	var same: bool = (all and _all_visible) or (not all and not _all_visible and _same_rooms(vis, visible_rooms))
	if not same:
		for e: Dictionary in _static:
			if not is_instance_valid(e.node):
				continue
			var show := all
			if not all:
				for r: int in e.rooms:
					if vis.has(r):
						show = true
						break
			if show != e.shown:
				e.shown = show
				(e.node as VisualInstance3D).layers = e.layers if show else HIDDEN_LAYER
	# Loose items move about: check where they are now and then.
	_tick += 1
	if same and _tick % 4 != 0:
		return
	for e: Dictionary in _mobile:
		if not is_instance_valid(e.node) or not is_instance_valid(e.body):
			continue
		var show := all
		if not all:
			var r := room_at((e.body as Node3D).global_position)
			show = r < 0 or vis.has(r)
		if show != e.shown:
			e.shown = show
			(e.node as VisualInstance3D).layers = e.layers if show else HIDDEN_LAYER
	_all_visible = all
	visible_rooms = {} if all else vis


static func _same_rooms(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k: int in a:
		if not b.has(k):
			return false
	return true


## For tests and the stats overlay: how many pieces are drawn / skipped.
func counts() -> Vector2i:
	var shown := 0
	var hidden := 0
	for e: Dictionary in _static + _mobile:
		if e.shown:
			shown += 1
		else:
			hidden += 1
	return Vector2i(shown, hidden)
