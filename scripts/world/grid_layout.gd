class_name GridLayout
extends RefCounted
## A bunker on the kit's 2 m grid: which room each cell belongs to, its floor and ceiling
## heights, and which cell edges have doors. build_shell() places floors, ceilings, walls,
## doorways, blast doors and corner pillars from the kit. The layout also answers the light
## bake's questions: how occluded a point is (walls, floor, furniture) and whether a lamp in
## one room can reach another (only through a doorway, and only past the walls between them).
##
## Cell (i, j) covers x 2i..2i+2, z 2j..2j+2. North is -z. Storeys are 3 m.
## The hand-built home bunker uses this now; the derelict generator (Stage 3) will too.

const CELL := 2.0
const STOREY := 3.0
const HALF_WALL := 0.15
const N := 0
const E := 1
const S := 2
const W := 3
const SIDES: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
## Door kinds: "door" open doorway, "locked" doorway with a keycard door leaf, "blocked"
## doorway filled with rubble, "blast" blast door, "power" blast door that needs power.
const FRAMES := {"door": "door", "locked": "door", "blocked": "door", "blast": "blast", "power": "blast"}
const OPENINGS := {"door": Vector2(0.7, 2.2), "blast": Vector2(0.68, 2.35)}
const SWING_DEPTH := 1.45       # doors with leaves swing into their owner side
const DOOR_CLEAR_DEPTH := 1.0   # keep this much floor free in front of every door...
const DOOR_CLEAR_HEIGHT := 2.0  # ...up to head height
const WALL_ITEM_FLUSH := 0.25   # wall fittings shallower than this don't count as blocking
## Long fittings that run the length of a wall high up; other fittings' conduits are
## modelled to pass behind them, so they aren't checked against other wall fittings.
const RUNS := ["pipe_run", "pipe_straight", "pipe_end_l", "pipe_end_r", "cable_tray"]
const WALK_STEP := 0.1
const WALK_RADIUS := 0.3

var cells := {}        # Vector2i -> {room, floor, ceil, stairs}
var rooms := {}        # id -> {name, variant, group}
var edges := {}        # edge key -> {type, owner: Vector2i}
var blast_doors: Array = []   # [{xf: Transform3D, room, other, variant, type, data}]
var doorways: Array = []      # [{xf (owner side frame), room, other, variant, type, data}] for leaves/rubble
var _links := {}       # "a|b" -> true when two rooms share a doorway
var _blockers := {}    # "a|b" -> [AABB] walls on their shared boundary
var _prop_boxes := {}  # Vector2i -> [AABB]
var placed: Array = []  # [{name, box: AABB, room, kind: "floor" | "wall" | "fixture"}] for validate()
var _zones_cache: Array = []
## Piece swaps for decay: "wall|x,y|side|storey_y" -> piece, "ceiling|x,y" -> piece.
var wall_overrides := {}
## Sunken rooms (flooded): room id -> how far its floor sits below its doorways. Walls,
## doors and everything about the room's shape stay at the normal floor level; only the
## floor drops, the walls get a concrete lining below it and every way in gets steps.
var sunk := {}
const POOL_DEPTH := 0.6   # matches POOL in tools/blender/kit_bunker.py


# --------------------------------------------------------------------------- authoring

func add_room(id: int, name: String, cell_list: Array, variant := "clean", floor_y := 0.0,
		ceil_y := STOREY, group := -1) -> void:
	rooms[id] = {"name": name, "variant": variant, "group": id if group < 0 else group}
	for c: Vector2i in cell_list:
		set_cell(c, id, floor_y, ceil_y)


func set_cell(c: Vector2i, room: int, floor_y: float, ceil_y: float, stairs := false) -> void:
	cells[c] = {"room": room, "floor": floor_y, "ceil": ceil_y, "stairs": stairs}


## A door on the edge between cells a and b (see FRAMES for kinds). `a` owns it: a blast
## frame is placed from a's side (b may be outside the layout), and door leaves swing
## into a. `data` travels with it to whoever builds the leaf (key colour, section...).
func door(a: Vector2i, b: Vector2i, type := "door", data := {}) -> void:
	edges[edge_key(a, b)] = {"type": type, "owner": a, "a": a, "b": b, "data": data}
	_zones_cache = []


func edge_between(a: Vector2i, b: Vector2i) -> Variant:
	return edges.get(edge_key(a, b))


static func edge_key(a: Vector2i, b: Vector2i) -> String:
	var first := a.x < b.x or (a.x == b.x and a.y < b.y)
	var lo := a if first else b
	var hi := b if first else a
	return "%d,%d|%d,%d" % [lo.x, lo.y, hi.x, hi.y]


static func pair_key(a: int, b: int) -> String:
	return "%d|%d" % [mini(a, b), maxi(a, b)]


func room_of(c: Vector2i) -> int:
	return cells[c].room if cells.has(c) else -1


func variant_of(room: int) -> String:
	return rooms[room].variant


func group_of(room: int) -> int:
	return rooms[room].group


func floor_of(c: Vector2i) -> float:
	return cells[c].floor


## Where things stand in a cell: its floor, minus the drop if the room is sunken.
func ground_of(c: Vector2i) -> float:
	return cells[c].floor - float(sunk.get(room_of(c), 0.0))


func ceil_of(c: Vector2i) -> float:
	return cells[c].ceil


func cell_center(c: Vector2i, y := 0.0) -> Vector3:
	return Vector3(c.x * CELL + 1.0, y, c.y * CELL + 1.0)


## Frame of a cell's side: origin at the middle of that edge at height y, +z pointing into
## the cell, +x along the wall to the right as you face it. Wall pieces use this directly.
func wall_frame(c: Vector2i, side: int, y := 0.0) -> Transform3D:
	var x0 := c.x * CELL
	var z0 := c.y * CELL
	match side:
		N:
			return Transform3D(Basis(Vector3.UP, 0.0), Vector3(x0 + 1, y, z0))
		E:
			return Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(x0 + 2, y, z0 + 1))
		S:
			return Transform3D(Basis(Vector3.UP, PI), Vector3(x0 + 1, y, z0 + 2))
		_:
			return Transform3D(Basis(Vector3.UP, PI / 2), Vector3(x0, y, z0 + 1))


## Record a placed prop for validate(): "floor" = furniture standing in the room,
## "wall" = a fitting on a wall. Furniture also darkens the floor around it (AO).
func register(piece: String, box: AABB, room: int, kind: String) -> Dictionary:
	var entry := {"piece": piece, "name": "%s in %s" % [piece, _room_name(room)], "box": box, "room": room, "kind": kind}
	placed.append(entry)
	if kind == "floor":
		add_prop_box(box)
	return entry


## Take back a registered prop (the dressing pass undoes furniture that cut a room in two).
func unregister(entry: Dictionary) -> void:
	placed.erase(entry)
	if entry.kind == "floor":
		for c: Vector2i in _prop_boxes:
			_prop_boxes[c].erase(entry.box)


## True if every doorway of the room can be walked to from its first one.
func doors_connected(room: int) -> bool:
	var field := walk_field(room)
	var doors: Array = field.doors
	if doors.size() < 2:
		return true
	for t: Vector2 in doors.slice(1):
		if _nearest(field, t, 0.3) < 0:
			return false
	return _nearest(field, doors[0], 0.3, false) >= 0


## Register furniture so the floor and walls around it darken (AO).
func add_prop_box(box: AABB) -> void:
	var c0 := Vector2i(floori(box.position.x / CELL), floori(box.position.z / CELL))
	var c1 := Vector2i(floori(box.end.x / CELL), floori(box.end.z / CELL))
	for i in range(c0.x - 1, c1.x + 2):
		for j in range(c0.y - 1, c1.y + 2):
			var c := Vector2i(i, j)
			if not _prop_boxes.has(c):
				_prop_boxes[c] = []
			_prop_boxes[c].append(box)


# --------------------------------------------------------------------------- building

func build_shell(asm: KitAssembler) -> void:
	for c: Vector2i in cells:
		var cd: Dictionary = cells[c]
		var room: int = cd.room
		var variant := variant_of(room)
		var f: float = cd.floor
		var h: float = cd.ceil
		var centre := cell_center(c)
		var drop: float = sunk.get(room, 0.0)
		if not cd.stairs:
			asm.add("floor", Transform3D(Basis(), centre + Vector3(0, f - drop, 0)), room, variant)
		if drop > 0.0:
			_pool_sides(asm, c, room, variant, f - drop)
		var ceiling: String = wall_overrides.get("ceiling|%d,%d" % [c.x, c.y], "ceiling")
		asm.add(ceiling, Transform3D(Basis(), centre + Vector3(0, h, 0)), room, variant, false)
		for side in 4:
			_build_side(asm, c, side, room, variant, f, h)
		_pillars(asm, c, room, variant, f, h)


func _build_side(asm: KitAssembler, c: Vector2i, side: int, room: int, variant: String, f: float, h: float) -> void:
	var n := c + SIDES[side]
	var nd: Variant = cells.get(n)
	var other := room_of(n)
	var e: Variant = edges.get(edge_key(c, n))
	var covered := []
	if nd != null and other == room:
		# A flight of stairs fills the space under the landing it climbs to: no wall there.
		var lo: float = f if cells[c].stairs else maxf(f, nd.floor)
		covered.append(Vector2(lo, minf(h, nd.ceil)))
	elif e != null:
		if FRAMES[e.type] == "door" and nd != null and is_equal_approx(nd.floor, f):
			var xf := wall_frame(c, side, f)
			asm.add("doorway", xf, room, variant)
			_block(room, other, asm.collision_aabbs("doorway", xf))
			if e.type == "door":
				_links[pair_key(room, other)] = true   # closed or blocked doors stop light
			if c == e.owner:
				doorways.append({"xf": xf, "room": room, "other": other, "variant": variant, "type": e.type, "data": e.data})
			covered.append(Vector2(f, f + STOREY))
		elif FRAMES[e.type] == "blast":
			var owner: Vector2i = e.owner
			var fy: float = cells[owner].floor
			if c == owner:
				var oside := SIDES.find(n - c)
				var xf := wall_frame(c, oside, fy)
				asm.add("blast_frame", xf, room, variant)
				blast_doors.append({"xf": xf, "room": room, "other": other, "variant": variant, "type": e.type, "data": e.data})
				if other >= 0:
					_block(room, other, asm.collision_aabbs("blast_frame", xf))
			covered.append(Vector2(fy, fy + STOREY))
	var y := f
	while y < h - 0.01:
		if not _is_covered(covered, y):
			var xf := wall_frame(c, side, y)
			var piece: String = wall_overrides.get("wall|%d,%d|%d|%d" % [c.x, c.y, side, int(y)], "wall")
			asm.add(piece, xf, room, variant)
			if other >= 0 and other != room:
				_block(room, other, asm.collision_aabbs(piece, xf))
		y += STOREY


## A sunken cell's sides: concrete lining under every wall, steps under every doorway.
func _pool_sides(asm: KitAssembler, c: Vector2i, room: int, variant: String, y: float) -> void:
	for side in 4:
		var n := c + SIDES[side]
		if room_of(n) == room:
			continue
		var xf := wall_frame(c, side, y)
		asm.add("pool_wall", xf, room, variant)
		var e: Variant = edges.get(edge_key(c, n))
		if e != null and e.type != "blocked" and cells.has(n):
			asm.add("pool_steps", xf, room, variant)


static func _is_covered(spans: Array, y: float) -> bool:
	for s: Vector2 in spans:
		if y >= s.x - 0.01 and y + STOREY <= s.y + 0.01:
			return true
	return false


func _block(a: int, b: int, boxes: Array) -> void:
	if b < 0:
		return
	var key := pair_key(a, b)
	if not _blockers.has(key):
		_blockers[key] = []
	for box: AABB in boxes:
		_blockers[key].append(box.grow(-0.02))


## A column at every outside corner of a room, where two walls would otherwise leave a notch.
func _pillars(asm: KitAssembler, c: Vector2i, room: int, variant: String, f: float, h: float) -> void:
	var corners := [[N, E, Vector2i(1, -1), Vector2(2, 0)], [E, S, Vector2i(1, 1), Vector2(2, 2)],
		[S, W, Vector2i(-1, 1), Vector2(0, 2)], [W, N, Vector2i(-1, -1), Vector2(0, 0)]]
	for k: Array in corners:
		if room_of(c + SIDES[k[0]]) == room and room_of(c + SIDES[k[1]]) == room and room_of(c + k[2]) != room:
			var y := f
			while y < h - 0.01:
				var p := Vector3(c.x * CELL + k[3].x, y, c.y * CELL + k[3].y)
				register("pillar", asm.add("pillar", Transform3D(Basis(), p), room, variant), room, "fixture")
				y += STOREY


# --------------------------------------------------------------------------- validation

## The space that must stay free in front of each door, on both sides.
## [{label, box: AABB (furniture), flush: AABB (wall fittings, starting WALL_ITEM_FLUSH out)}]
func door_zones() -> Array:
	if not _zones_cache.is_empty():
		return _zones_cache
	var out := []
	for key: String in edges:
		var e: Dictionary = edges[key]
		var open: Vector2 = OPENINGS[FRAMES[e.type]]
		var label := "%s %s / %s" % [e.type if e.type != "door" else "doorway",
			_room_name(room_of(e.a)), _room_name(room_of(e.b))]
		for c: Vector2i in [e.a, e.b]:
			if not cells.has(c):
				continue
			var other: Vector2i = e.b if c == e.a else e.a
			var f: float = cells[e.owner].floor
			var frame := wall_frame(c, SIDES.find(other - c), f)
			var w := open.x + 0.1
			var swings: bool = e.type in ["blast", "power", "locked"] and c == e.owner
			var depth := SWING_DEPTH if swings else DOOR_CLEAR_DEPTH
			out.append({
				"label": label,
				"box": frame * AABB(Vector3(-w, 0.05, HALF_WALL), Vector3(2 * w, DOOR_CLEAR_HEIGHT - 0.05, depth)),
				"flush": frame * AABB(Vector3(-w, 0.05, HALF_WALL + WALL_ITEM_FLUSH),
					Vector3(2 * w, DOOR_CLEAR_HEIGHT - 0.05, depth - WALL_ITEM_FLUSH)),
				# The opening itself, through the wall: nothing may hang in it at all.
				"opening": frame * AABB(Vector3(-open.x, 0.05, -HALF_WALL), Vector3(2 * open.x, open.y - 0.1, 2 * HALF_WALL + 0.3)),
			})
	_zones_cache = out
	return out


## Everything wrong with the placed props: furniture poking into walls or other rooms,
## things overlapping each other, and anything standing in front of a door.
func validate() -> Array[String]:
	var problems: Array[String] = []
	var zones := door_zones()
	for i in placed.size():
		var a: Dictionary = placed[i]
		var box: AABB = _shrink(a.box)
		if a.kind == "floor":
			var why := _outside_room(box, a.room)
			if why != "":
				problems.append("%s pokes into %s" % [a.name, why])
		var zb := _floor_relative(box, a.room, a.kind)
		for z: Dictionary in zones:
			if a.kind != "fixture" and (zb.intersects(z.box if a.kind == "floor" else z.flush) or zb.intersects(z.opening)):
				problems.append("%s blocks the %s" % [a.name, z.label])
		for j in range(i + 1, placed.size()):
			var b: Dictionary = placed[j]
			if a.kind == "wall" and b.kind == "wall" and (a.piece in RUNS or b.piece in RUNS):
				continue
			if a.kind == "fixture" and b.kind == "fixture":
				continue
			if box.intersects(_shrink(b.box)):
				problems.append("%s overlaps %s" % [a.name, b.name])
	return problems


## Door zones are measured from the doorway's floor. Furniture and items in a sunken room
## stand lower, so compare them as if their floor were at doorway level: a low heap of
## rubble in front of a flooded room's door blocks it just the same.
func _floor_relative(b: AABB, room: int, kind: String) -> AABB:
	if (kind == "floor" or kind == "item") and sunk.has(room):
		return AABB(b.position + Vector3(0, float(sunk[room]), 0), b.size)
	return b


## Shrink a box a few millimetres so things that merely touch don't count as overlapping.
static func _shrink(b: AABB) -> AABB:
	var g := Vector3(0.005, minf(0.005, b.size.y * 0.25), 0.005)
	return AABB(b.position + g, (b.size - g * 2.0).max(Vector3.ZERO))


func _room_name(room: int) -> String:
	return rooms[room].name if rooms.has(room) else "outside"


func _outside_room(box: AABB, room: int) -> String:
	var c0 := Vector2i(floori(box.position.x / CELL), floori(box.position.z / CELL))
	var c1 := Vector2i(floori(box.end.x / CELL), floori(box.end.z / CELL))
	for i in range(c0.x, c1.x + 1):
		for j in range(c0.y, c1.y + 1):
			var c := Vector2i(i, j)
			if room_of(c) != room:
				return "%s next door" % _room_name(room_of(c))
			var x0 := i * CELL
			var z0 := j * CELL
			var r := AABB(Vector3(x0, box.position.y, z0), Vector3(CELL, box.size.y, CELL)).intersection(box)
			if r.size.x <= 0.0 or r.size.z <= 0.0:
				continue
			if _wall_at(c, N) and r.position.z < z0 + HALF_WALL:
				return "the north wall"
			if _wall_at(c, S) and r.end.z > z0 + CELL - HALF_WALL:
				return "the south wall"
			if _wall_at(c, W) and r.position.x < x0 + HALF_WALL:
				return "the west wall"
			if _wall_at(c, E) and r.end.x > x0 + CELL - HALF_WALL:
				return "the east wall"
	return ""


func _wall_at(c: Vector2i, side: int) -> bool:
	return room_of(c + SIDES[side]) != room_of(c)


## Would a prop with this world box fit here right now? Same rules as validate(), checked
## against everything placed so far. Used by the procedural dressing pass.
func can_place(piece: String, box: AABB, room: int, kind: String) -> bool:
	var b := _shrink(box)
	var solid := kind == "floor" or kind == "item"
	if solid and _outside_room(b, room) != "":
		return false
	var zb := _floor_relative(b, room, kind)
	for z: Dictionary in door_zones():
		if zb.intersects(z.box if solid else z.flush) or zb.intersects(z.opening):
			return false
	for other: Dictionary in placed:
		if kind == "wall" and other.kind == "wall" and (piece in RUNS or other.piece in RUNS):
			continue
		if b.intersects(_shrink(other.box)):
			return false
	return true


## Where in a room can the player stand and get to? Samples every 0.1 m; walls and
## furniture are grown by the player's radius; flood-filled from the room's first doorway.
## {lo: Vector2, nx, nz, free: PackedByteArray, seen: PackedByteArray, doors: [Vector2]}
func walk_field(room: int) -> Dictionary:
	var doors := []
	for key: String in edges:
		var e: Dictionary = edges[key]
		if e.type == "blocked":
			continue
		for c: Vector2i in [e.a, e.b]:
			if cells.has(c) and room_of(c) == room:
				var other: Vector2i = e.b if c == e.a else e.a
				var p := wall_frame(c, SIDES.find(other - c), 0.0) * Vector3(0, 0, HALF_WALL + 0.4)
				doors.append(Vector2(p.x, p.z))
	var obstacles := []
	for pl: Dictionary in placed:
		var pb: AABB = pl.box
		if pl.room == room and pl.kind != "item" and pb.position.y < 1.2:
			obstacles.append(Rect2(pb.position.x - WALK_RADIUS, pb.position.z - WALK_RADIUS,
				pb.size.x + 2 * WALK_RADIUS, pb.size.z + 2 * WALK_RADIUS))
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c: Vector2i in cells:
		if cells[c].room == room:
			lo = lo.min(Vector2(c.x * CELL, c.y * CELL))
			hi = hi.max(Vector2(c.x * CELL + CELL, c.y * CELL + CELL))
	var nx := int(round((hi.x - lo.x) / WALK_STEP))
	var nz := int(round((hi.y - lo.y) / WALK_STEP))
	var free := PackedByteArray()
	free.resize(nx * nz)
	for j in nz:
		for i in nx:
			var p := lo + Vector2((i + 0.5) * WALK_STEP, (j + 0.5) * WALK_STEP)
			var ok := _open_floor(p, room, WALK_RADIUS)
			if ok:
				for r: Rect2 in obstacles:
					if r.has_point(p):
						ok = false
						break
			free[j * nx + i] = 1 if ok else 0
	var seen := PackedByteArray()
	seen.resize(nx * nz)
	var field := {"lo": lo, "nx": nx, "nz": nz, "free": free, "seen": seen, "doors": doors}
	if doors.is_empty():
		return field
	var start := _nearest(field, doors[0], 0.3, false)
	if start < 0:
		return field
	var queue: Array[int] = [start]
	seen[start] = 1
	while not queue.is_empty():
		var k: int = queue.pop_back()
		var ki := k % nx
		var kj := k / nx
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var ni := ki + d.x
			var nj := kj + d.y
			if ni < 0 or nj < 0 or ni >= nx or nj >= nz:
				continue
			var nk := nj * nx + ni
			if free[nk] == 1 and seen[nk] == 0:
				seen[nk] = 1
				queue.append(nk)
	return field


## Index of the walk-field sample nearest `t` within `reach` (only reachable samples if
## `reachable`), or -1.
static func _nearest(field: Dictionary, t: Vector2, reach: float, reachable := true) -> int:
	var nx: int = field.nx
	var nz: int = field.nz
	var lo: Vector2 = field.lo
	var free: PackedByteArray = field.free
	var seen: PackedByteArray = field.seen
	var ci := int((t.x - lo.x) / WALK_STEP)
	var cj := int((t.y - lo.y) / WALK_STEP)
	var r := int(ceil(reach / WALK_STEP))
	var best := -1
	var best_d := INF
	for j in range(cj - r, cj + r + 1):
		for i in range(ci - r, ci + r + 1):
			if i < 0 or j < 0 or i >= nx or j >= nz:
				continue
			var k := j * nx + i
			if free[k] == 0 or (reachable and seen[k] == 0):
				continue
			var d := Vector2(i - ci, j - cj).length() * WALK_STEP
			if d < best_d and d <= reach:
				best_d = d
				best = k
	return best


static func field_point(field: Dictionary, k: int) -> Vector2:
	return (field.lo as Vector2) + Vector2((k % int(field.nx) + 0.5) * WALK_STEP, (k / int(field.nx) + 0.5) * WALK_STEP)


## Can you walk between every doorway of every room and reach every point in `spots`
## (loot, keys...) from within arm's length? Rooms with stairs are skipped.
func walk_problems(spots := {}) -> Array[String]:
	var problems: Array[String] = []
	var stairs_rooms := {}
	for c: Vector2i in cells:
		if cells[c].stairs:
			stairs_rooms[cells[c].room] = true
	for room: int in rooms:
		if stairs_rooms.has(room):
			continue
		var field := walk_field(room)
		var doors: Array = field.doors
		if doors.is_empty():
			continue
		if _nearest(field, doors[0], 0.3, false) < 0:
			problems.append("%s: can't stand at its first doorway" % _room_name(room))
			continue
		for t: Vector2 in doors.slice(1):
			if _nearest(field, t, 0.3) < 0:
				problems.append("%s: can't walk between its doorways" % _room_name(room))
		for t: Vector2 in spots.get(room, []):
			if _nearest(field, t, 1.0) < 0:
				problems.append("%s: can't reach (%.1f, %.1f)" % [_room_name(room), t.x, t.y])
	return problems


func _open_floor(p: Vector2, room: int, radius: float) -> bool:
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	if room_of(c) != room:
		return false
	var x0 := c.x * CELL
	var z0 := c.y * CELL
	var p3 := Vector3(p.x, 0.5, p.y)
	if _side_blocked(c, N, p3) and p.y - (z0 + HALF_WALL) < radius:
		return false
	if _side_blocked(c, S, p3) and (z0 + CELL - HALF_WALL) - p.y < radius:
		return false
	if _side_blocked(c, W, p3) and p.x - (x0 + HALF_WALL) < radius:
		return false
	if _side_blocked(c, E, p3) and (x0 + CELL - HALF_WALL) - p.x < radius:
		return false
	return true


# --------------------------------------------------------------------------- light bake queries

## Can a lamp in `lamp_room` light `vertex_room`? null = no; else walls that may block it.
func sees(lamp_room: int, vertex_room: int) -> Variant:
	if lamp_room == vertex_room:
		return []
	var key := pair_key(lamp_room, vertex_room)
	if _links.has(key):
		return _blockers.get(key, [])
	return null


## Room-level ambient occlusion: darker near walls, floor, ceiling and furniture.
func ao(p: Vector3, n: Vector3, room: int) -> float:
	var c: Variant = _cell_of(p, room)
	if c == null:
		return 1.0
	var cd: Dictionary = cells[c]
	var ground: float = cd.floor - float(sunk.get(cd.room, 0.0))
	var occ := _plane(p.y - ground, n.y > 0.9) * _plane(cd.ceil - p.y, n.y < -0.9)
	var x0: float = c.x * CELL
	var z0: float = c.y * CELL
	if _side_blocked(c, N, p):
		occ *= _plane(p.z - (z0 + HALF_WALL), n.z > 0.9)
	if _side_blocked(c, E, p):
		occ *= _plane(x0 + CELL - HALF_WALL - p.x, n.x < -0.9)
	if _side_blocked(c, S, p):
		occ *= _plane(z0 + CELL - HALF_WALL - p.z, n.z < -0.9)
	if _side_blocked(c, W, p):
		occ *= _plane(p.x - (x0 + HALF_WALL), n.x > 0.9)
	for box: AABB in _prop_boxes.get(c, []):
		var d := _box_distance(box, p)
		if d > 0.005:
			occ *= 1.0 - 0.45 * exp(-d / 0.16)
	return occ


func _side_blocked(c: Vector2i, side: int, p: Vector3) -> bool:
	var n := c + SIDES[side]
	var nd: Variant = cells.get(n)
	if nd != null and nd.room == cells[c].room:
		if cells[c].stairs:
			return false
		return p.y < nd.floor - 0.01 or p.y > nd.ceil + 0.01
	var e: Variant = edges.get(edge_key(c, n))
	if e != null and e.type != "blocked":
		var open: Vector2 = OPENINGS[FRAMES[e.type]]
		var fy: float = cells[e.owner].floor
		var along := p.x - (c.x * CELL + 1.0) if side == N or side == S else p.z - (c.y * CELL + 1.0)
		if absf(along) < open.x - 0.03 and p.y >= fy - 0.01 and p.y - fy < open.y - 0.03:
			return false
	return true


const _SEARCH := [Vector2(0, 0), Vector2(0.06, 0), Vector2(-0.06, 0), Vector2(0, 0.06), Vector2(0, -0.06),
	Vector2(0.06, 0.06), Vector2(-0.06, -0.06), Vector2(0.06, -0.06), Vector2(-0.06, 0.06),
	Vector2(0.35, 0), Vector2(-0.35, 0), Vector2(0, 0.35), Vector2(0, -0.35)]


func _cell_of(p: Vector3, room: int) -> Variant:
	for o: Vector2 in _SEARCH:
		var c := Vector2i(floori((p.x + o.x) / CELL), floori((p.z + o.y) / CELL))
		if cells.has(c) and cells[c].room == room:
			return c
	return null


static func _plane(d: float, own: bool) -> float:
	if d < 0.0 or (own and d < 0.02):
		return 1.0
	return 1.0 - 0.36 * exp(-d / 0.3)


static func _box_distance(b: AABB, p: Vector3) -> float:
	return Vector3(
		maxf(b.position.x - p.x, maxf(0.0, p.x - b.end.x)),
		maxf(b.position.y - p.y, maxf(0.0, p.y - b.end.y)),
		maxf(b.position.z - p.z, maxf(0.0, p.z - b.end.z))).length()
