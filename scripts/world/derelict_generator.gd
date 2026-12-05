class_name DerelictGenerator
extends RefCounted
## Plans a derelict bunker from a seed. Pure data; DerelictBunker builds the scene from it.
##
## Passes, each with its own random stream (so changing one never reshuffles the others):
##   layout   rooms of the seven types grown out from the entrance stairwell on the 2 m
##            grid, joined by corridors; a couple of extra doors make loops
##   graph    depth of every room; the objective is the deepest; the critical path to it
##   sections rooms grouped into up to 8 power sections (light groups) along the graph
##   decay    condition per room (clean / rusted / water-damaged), blocked passages (only
##            where a loop keeps everything reachable), broken lamps, flicker
##   locks    keycard doors and a power-locked blast door on the critical path; each key
##            or breaker goes in a room you can reach before that lock, verified by playing
##            the bunker through
##   dressing rule-based furniture and clutter per room type, through GridLayout's
##            placement check (nothing overlaps, pokes into walls or blocks a door)
##   loot     per-type loot tables scaled by depth, in containers and loose on floors and
##            surfaces; the objective's strongbox holds the logbook

const TYPES := {
	"dormitory": {"name": "Dormitory", "sizes": [Vector2i(2, 2), Vector2i(3, 2)], "weight": 3.0},
	"storage": {"name": "Storage", "sizes": [Vector2i(2, 1), Vector2i(2, 2)], "weight": 3.0},
	"med_bay": {"name": "Med bay", "sizes": [Vector2i(2, 2)], "weight": 2.0},
	"generator": {"name": "Generator room", "sizes": [Vector2i(2, 2)], "weight": 2.0},
	"armory": {"name": "Armory", "sizes": [Vector2i(2, 1)], "weight": 2.0},
	"flooded_wing": {"name": "Flooded wing", "sizes": [Vector2i(2, 3)], "weight": 1.0, "max": 1},
	"collapsed_tunnel": {"name": "Collapsed tunnel", "sizes": [Vector2i(1, 3)], "weight": 1.0, "max": 1},
}
const LOOT := {
	"dormitory": {"items": {"can_food": 3, "water_bottle": 3, "ration_bar": 2, "bandage": 2, "pills": 1, "battery": 1,
		"candle": 2, "matches": 2, "rags": 2, "canteen": 1, "light_bulb": 1}, "count": [1, 3], "container": "footlocker"},
	"storage": {"items": {"can_food": 4, "water_bottle": 3, "preserves_jar": 2, "ration_bar": 2, "parts": 2, "scrap": 2,
		"battery": 2, "fuel_can": 2, "duct_tape": 2, "rope": 2, "wire_spool": 1, "light_bulb": 2, "fuse": 1, "candle": 1,
		"scrubber_cartridge": 1, "purifier_filter": 1, "purification_tabs": 1},
		"count": [2, 4], "container": "cache_crate"},
	"med_bay": {"items": {"bandage": 4, "pills": 3, "antiseptic": 2, "iodine_tablets": 2, "medkit": 2,
		"purification_tabs": 2, "filter_cartridge": 1, "rags": 1, "purifier_filter": 1}, "count": [2, 3], "container": "medbox"},
	"generator": {"items": {"fuel_can": 4, "battery": 3, "parts": 3, "fuse": 3, "light_bulb": 2, "wire_spool": 2,
		"wrench": 2, "screwdriver": 2, "duct_tape": 1, "radio_valve": 1, "scrap": 2, "scrubber_cartridge": 2,
		"purifier_filter": 1}, "count": [1, 3], "container": ""},
	"armory": {"items": {"ammo_box": 4, "filter_cartridge": 2, "gas_mask": 1, "canteen": 2, "ration_bar": 2,
		"battery": 1, "duct_tape": 1, "rope": 1, "scrap": 1}, "count": [1, 3], "container": "cache_crate"},
	"flooded_wing": {"items": {"scrap": 3, "can_food": 1, "parts": 1, "filter_cartridge": 1, "rope": 1, "wrench": 1,
		"preserves_jar": 1}, "count": [1, 2], "container": ""},
	"collapsed_tunnel": {"items": {"scrap": 3, "parts": 1, "rope": 1, "wrench": 1, "screwdriver": 1}, "count": [0, 2], "container": ""},
	"corridor": {"items": {"can_food": 2, "scrap": 2, "battery": 1, "bandage": 1, "matches": 1, "candle": 1, "rags": 1},
		"count": [0, 1], "container": ""},
}

const KEY_COLORS := ["red", "blue", "green"]
const CELL := GridLayout.CELL
const HALF := GridLayout.HALF_WALL
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var seed := 0
var layout: GridLayout
var rooms: Array = []        # [{id, type, name, cells, depth, section, variant, decay, parent, air}]
var links: Array = []        # [{a, b, ca, cb, kind, data}]
var entrance := 0
var objective := -1
var path: Array = []         # link indices, entrance -> objective
var sections := 1
var powered: Array = []      # per section
var locks: Array = []        # [{link, kind: "key"|"power", color/section, key_room}]
var placements: Array = []   # [{piece, xf, room, collide}]
var breakers: Array = []     # [{xf, room, section}]
var containers: Array = []   # [{piece, xf, room, contents}]
var loot: Array = []         # [{item, xf, room, glint}]
var lamps: Array = []        # [{room, pos, broken}]
var hazards: Array = []      # [{kind: "rad" | "jagged", xf, room, strength}]
var water_rooms: Array = []  # room ids
var overrides := {}          # GridLayout wall/ceiling piece swaps
var spots := {}              # room -> [Vector2] places the player must be able to reach
var problems: Array[String] = []

var _occ := {}               # Vector2i -> room id
var _surfaces: Array = []    # [{room, center: Vector3, half: Vector2}] tops you can put loot on
var _fields := {}            # room -> GridLayout.walk_field, once the furniture is in
var _log := {}               # room -> [{entry, list, item}] furniture in placement order (for undo)


func generate(seed_value: int) -> DerelictGenerator:
	seed = seed_value
	_layout_pass()
	_graph_pass()
	_section_pass()
	_decay_pass()
	_lock_pass()
	_build_layout()
	_dressing_pass()
	_loot_pass()
	_check()
	return self


func _rng(stream: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = Rng.mix(seed, stream.hash(), 7)
	return r


# =========================================================================== layout

func _new_room(type: String, cells: Array) -> int:
	var id := rooms.size()
	var name: String = TYPES[type].name if TYPES.has(type) else type.capitalize()
	rooms.append({"id": id, "type": type, "name": name, "cells": cells, "depth": 0, "section": 0,
		"variant": "clean", "decay": 0.0, "parent": -1})
	for c: Vector2i in cells:
		_occ[c] = id
	return id


func _link(a: int, b: int, ca: Vector2i, cb: Vector2i) -> void:
	links.append({"a": a, "b": b, "ca": ca, "cb": cb, "kind": "door", "data": {}})


func _free(c: Vector2i) -> bool:
	# Keep the cell outside the entrance's exterior door free, and stay near the origin.
	if _occ.has(c) or c == Vector2i(0, -2):
		return false
	return absi(c.x) <= 12 and c.y >= -3 and c.y <= 22


func _layout_pass() -> void:
	var rng := _rng("layout")
	# Entrance: a landing 3 m up with the exterior door, a flight down over two cells.
	entrance = _new_room("entrance", [Vector2i(0, -1), Vector2i(0, 0), Vector2i(0, 1)])
	rooms[entrance].name = "Entrance"
	var target := rng.randi_range(7, 10)
	var counts := {}
	var made := 0
	# The first room hangs off the foot of the stairs through a short corridor.
	while not _grow(rng, entrance, Vector2i(0, 1), Vector2i(0, 1), 1, counts):
		pass
	made += 1
	var attempts := 0
	while made < target and attempts < 600:
		attempts += 1
		var src := _pick_source(rng)
		var options := []
		for c: Vector2i in rooms[src].cells:
			for d: Vector2i in DIRS:
				if _free(c + d):
					options.append([c, d])
		if options.is_empty():
			continue
		var o: Array = options[rng.randi_range(0, options.size() - 1)]
		var length := 0 if (rng.randf() < 0.3 and rooms[src].type != "corridor") else rng.randi_range(1, 3)
		if _grow(rng, src, o[0], o[1], length, counts):
			made += 1


func _pick_source(rng: RandomNumberGenerator) -> int:
	var weights := []
	var total := 0.0
	for r: Dictionary in rooms:
		var w := 0.0
		if r.id != entrance:
			var degree := 0
			for l: Dictionary in links:
				if l.a == r.id or l.b == r.id:
					degree += 1
			w = (0.5 if r.type == "corridor" else 1.0) / (1.0 + degree * 0.8)
		weights.append(w)
		total += w
	var pick := rng.randf() * total
	for i in weights.size():
		pick -= weights[i]
		if pick <= 0.0:
			return i
	return rooms.size() - 1


func _pick_type(rng: RandomNumberGenerator, counts: Dictionary) -> String:
	var total := 0.0
	var options := {}
	for t: String in TYPES:
		if TYPES[t].has("max") and counts.get(t, 0) >= TYPES[t].max:
			continue
		var w: float = TYPES[t].weight
		if counts.get(t, 0) > 0:
			w *= 0.5
		options[t] = w
		total += w
	var pick := rng.randf() * total
	for t: String in options:
		pick -= options[t]
		if pick <= 0.0:
			return t
	return "storage"


## Corridor of `length` cells from `cell` heading `dir`, then a new room at its end.
func _grow(rng: RandomNumberGenerator, src: int, cell: Vector2i, dir: Vector2i, length: int, counts: Dictionary) -> bool:
	var corridor := []
	for i in length:
		var c := cell + dir * (i + 1)
		if not _free(c):
			return false
		corridor.append(c)
	var entry := cell + dir * (length + 1)
	var type := _pick_type(rng, counts)
	var sizes: Array = TYPES[type].sizes
	var size: Vector2i = sizes[rng.randi_range(0, sizes.size() - 1)]
	if rng.randf() < 0.5:
		size = Vector2i(size.y, size.x)
	var x0: int
	var y0: int
	if dir.x != 0:
		x0 = entry.x if dir.x > 0 else entry.x - size.x + 1
		y0 = entry.y - rng.randi_range(0, size.y - 1)
	else:
		y0 = entry.y if dir.y > 0 else entry.y - size.y + 1
		x0 = entry.x - rng.randi_range(0, size.x - 1)
	var cells := []
	for i in size.x:
		for j in size.y:
			var c := Vector2i(x0 + i, y0 + j)
			if not _free(c) or corridor.has(c):
				return false
			cells.append(c)
	var prev := src
	var prev_cell := cell
	if not corridor.is_empty():
		var cid := _new_room("corridor", corridor)
		_link(src, cid, cell, corridor[0])
		prev = cid
		prev_cell = corridor[-1]
	var rid := _new_room(type, cells)
	_link(prev, rid, prev_cell, entry)
	counts[type] = counts.get(type, 0) + 1
	return true


# =========================================================================== graph

func _graph_pass() -> void:
	var rng := _rng("graph")
	# A couple of extra doors between rooms that happen to touch: loops.
	var candidates := []
	for c: Vector2i in _occ:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
			var n := c + d
			if not _occ.has(n):
				continue
			var a: int = _occ[c]
			var b: int = _occ[n]
			if a == b or a == entrance or b == entrance or _linked(a, b):
				continue
			candidates.append([a, b, c, n])
	_shuffle(candidates, rng)
	var extra := rng.randi_range(1, 2)
	for cand: Array in candidates:
		if extra <= 0:
			break
		if _linked(cand[0], cand[1]):
			continue
		_link(cand[0], cand[1], cand[2], cand[3])
		extra -= 1
	# Depth from the entrance, the objective, and the path to it.
	var depth := _bfs(entrance, {})
	var best := -1
	for r: Dictionary in rooms:
		r.depth = depth.dist.get(r.id, 0)
		if r.type != "corridor" and r.id != entrance and (best < 0 or r.depth > rooms[best].depth):
			best = r.id
	objective = best
	path = []
	var at := objective
	while at != entrance:
		var li: int = depth.via[at]
		path.push_front(li)
		var l: Dictionary = links[li]
		at = l.a if l.b == at else l.b
	for r: Dictionary in rooms:
		r.parent = -1
		if depth.via.has(r.id):
			var l: Dictionary = links[depth.via[r.id]]
			r.parent = l.a if l.b == r.id else l.b


func _linked(a: int, b: int) -> bool:
	for l: Dictionary in links:
		if (l.a == a and l.b == b) or (l.a == b and l.b == a):
			return true
	return false


## Breadth-first search from `start`, not crossing the link indices in `closed`.
## {dist: room -> steps, via: room -> link index it was reached through}
func _bfs(start: int, closed: Dictionary) -> Dictionary:
	var dist := {start: 0}
	var via := {}
	var queue := [start]
	while not queue.is_empty():
		var r: int = queue.pop_front()
		for i in links.size():
			if closed.has(i):
				continue
			var l: Dictionary = links[i]
			var other := -1
			if l.a == r:
				other = l.b
			elif l.b == r:
				other = l.a
			if other >= 0 and not dist.has(other):
				dist[other] = dist[r] + 1
				via[other] = i
				queue.append(other)
	return {"dist": dist, "via": via}


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = t


# =========================================================================== sections

func _section_pass() -> void:
	var rng := _rng("sections")
	var order := range(rooms.size())
	order.sort_custom(func(x: int, y: int) -> bool: return rooms[x].depth < rooms[y].depth)
	var size := {0: 0}
	var cap := rng.randi_range(2, 3)
	sections = 1
	for id: int in order:
		var r: Dictionary = rooms[id]
		if id == entrance:
			r.section = 0
			continue
		var ps: int = rooms[r.parent].section if r.parent >= 0 else 0
		if r.type != "corridor" and size.get(ps, 0) >= cap and sections < LightGroups.GROUPS:
			r.section = sections
			size[sections] = 1
			sections += 1
		else:
			r.section = ps
			if r.type != "corridor":
				size[ps] = size.get(ps, 0) + 1
	powered = []
	for s in sections:
		powered.append(true)


# =========================================================================== decay

func _decay_pass() -> void:
	var rng := _rng("decay")
	var max_depth := 1
	for r: Dictionary in rooms:
		max_depth = maxi(max_depth, r.depth)
	for r: Dictionary in rooms:
		var d := clampf(0.2 + 0.6 * float(r.depth) / max_depth + rng.randf_range(-0.15, 0.15), 0.0, 1.0)
		r.decay = d
		# Foul air: the flooded wing's standing water and the collapsed tunnel's dust always;
		# now and then a deep room that's been sealed too long.
		r.air = 1.0
		if r.type == "flooded_wing":
			r.air = rng.randf_range(0.22, 0.34)
		elif r.type == "collapsed_tunnel" and rng.randf() < 0.7:
			r.air = rng.randf_range(0.32, 0.45)
		elif r.id != entrance and r.depth >= max_depth - 1 and rng.randf() < 0.3:
			r.air = rng.randf_range(0.3, 0.42)
		match r.type:
			"flooded_wing":
				r.variant = "water"
				water_rooms.append(r.id)
			"collapsed_tunnel":
				r.variant = "rusted"
			"entrance":
				r.variant = "rusted"
			_:
				r.variant = "rusted" if d > 0.45 else "clean"
	# Blocked passages: only doors whose loss still leaves every room reachable, never on
	# the way to the objective.
	var on_path := {}
	for li: int in path:
		on_path[li] = true
	var blocked := {}
	var want := rng.randi_range(0, 2)
	var order := range(links.size())
	_shuffle(order, rng)
	for li: int in order:
		if want <= 0:
			break
		if on_path.has(li) or links[li].a == entrance or links[li].b == entrance:
			continue
		var trial := blocked.duplicate()
		trial[li] = true
		if _bfs(entrance, trial).dist.size() == rooms.size():
			blocked[li] = true
			links[li].kind = "blocked"
			want -= 1


# =========================================================================== locks & keys

func _lock_pass() -> void:
	var rng := _rng("locks")
	var closed := {}
	for i in links.size():
		if links[i].kind == "blocked":
			closed[i] = true
	# Candidates: path doors past the first, not touching the entrance.
	var cand: Array = path.slice(1)
	var power_link := -1
	for li: int in cand:
		var l: Dictionary = links[li]
		if rooms[l.a].section != rooms[l.b].section and rng.randf() < 0.85:
			power_link = li   # the deepest section change on the path wins
	var key_count := clampi(rng.randi_range(1, 2), 0, maxi(0, cand.size() - (1 if power_link >= 0 else 0)))
	var key_links := []
	var pool := cand.filter(func(li: int) -> bool: return li != power_link)
	_shuffle(pool, rng)
	for li: int in pool:
		if key_links.size() >= key_count:
			break
		key_links.append(li)
	# Locks in path order.
	var ordered := []
	for li: int in path:
		if li == power_link:
			var deeper: int = links[li].b if rooms[links[li].b].depth > rooms[links[li].a].depth else links[li].a
			ordered.append({"link": li, "kind": "power", "section": rooms[deeper].section})
		elif li in key_links:
			ordered.append({"link": li, "kind": "key", "color": KEY_COLORS[ordered.filter(func(o: Dictionary) -> bool: return o.kind == "key").size()]})
	for o: Dictionary in ordered:
		closed[o.link] = true
	# Each key goes somewhere reachable with the earlier locks open and this one shut.
	for o: Dictionary in ordered:
		var reach: Dictionary = _bfs(entrance, closed).dist
		var choices := []
		for id: int in reach:
			var r: Dictionary = rooms[id]
			if id == entrance:
				continue
			var w: float = 1.0 + r.depth * 0.5
			if r.type == "corridor":
				w *= 0.3
			if _on_path_room(id):
				w *= 0.5
			if o.kind == "power" and r.type == "generator":
				w *= 6.0
			choices.append([id, w])
		o["candidates"] = _weighted_order(choices, rng)
		closed.erase(o.link)
		locks.append(o)
	for o: Dictionary in locks:
		var l: Dictionary = links[o.link]
		if o.kind == "power":
			l.kind = "power"
			l.data = {"section": o.section}
			powered[o.section] = false
		else:
			l.kind = "locked"
			l.data = {"color": o.color}
	# Some other sections are dark too; their breaker is somewhere inside them.
	for s in range(1, sections):
		if powered[s] and rng.randf() < 0.3:
			powered[s] = false
			var inside := []
			for r: Dictionary in rooms:
				if r.section == s:
					inside.append([r.id, 1.0 if r.type != "corridor" else 0.3])
			locks.append({"link": -1, "kind": "breaker", "section": s, "candidates": _weighted_order(inside, rng)})


func _on_path_room(id: int) -> bool:
	for li: int in path:
		if links[li].a == id or links[li].b == id:
			return true
	return false


static func _weighted_order(choices: Array, rng: RandomNumberGenerator) -> Array:
	var out := []
	var pool := choices.duplicate()
	while not pool.is_empty():
		var total := 0.0
		for c: Array in pool:
			total += c[1]
		var pick := rng.randf() * total
		var k := 0
		for i in pool.size():
			pick -= pool[i][1]
			if pick <= 0.0:
				k = i
				break
		out.append(pool[k][0])
		pool.remove_at(k)
	return out


# =========================================================================== grid layout

func _build_layout() -> void:
	layout = GridLayout.new()
	for r: Dictionary in rooms:
		layout.add_room(r.id, r.name, [], r.variant, 0.0, GridLayout.STOREY, r.section)
		if r.type == "flooded_wing":
			layout.sunk[r.id] = GridLayout.POOL_DEPTH   # floor sunk, water at doorway level
	layout.set_cell(Vector2i(0, -1), entrance, 3.0, 6.0)
	layout.set_cell(Vector2i(0, 0), entrance, 0.0, 6.0, true)
	layout.set_cell(Vector2i(0, 1), entrance, 0.0, 6.0, true)
	for r: Dictionary in rooms:
		if r.id == entrance:
			continue
		for c: Vector2i in r.cells:
			layout.set_cell(c, r.id, 0.0, GridLayout.STOREY)
	layout.door(Vector2i(0, -1), Vector2i(0, -2), "blast", {"exit": true})
	for l: Dictionary in links:
		var swings: bool = l.kind in ["locked", "power"]
		if swings:
			# Doors swing away from you: owned by the deeper side.
			var deep_b: bool = rooms[l.b].depth >= rooms[l.a].depth
			layout.door(l.cb if deep_b else l.ca, l.ca if deep_b else l.cb, l.kind, l.data)
		else:
			layout.door(l.ca, l.cb, l.kind, l.data)
	layout.wall_overrides = overrides


# =========================================================================== dressing

func _dressing_pass() -> void:
	var rng := _rng("dressing")
	# Things that must be placed come first: the objective's strongbox, keys' and
	# breakers' homes are settled here so a full room can hand over to the next candidate.
	_place_container_for_objective(rng)
	for o: Dictionary in locks:
		if o.kind == "key":
			continue
		var done := false
		for id: int in o.candidates:
			var xf: Variant = _wall_item(rng, id, "breaker_box", 8)
			if xf != null:
				breakers.append({"xf": xf, "room": id, "section": o.section})
				o["key_room"] = id
				done = true
				break
		if not done:
			problems.append("nowhere to put the breaker for section %d" % o.section)
	var hz := _rng("hazards")
	var drums := 0
	for r: Dictionary in rooms:
		_dress_structure(rng, r)
		match r.type:
			"dormitory":
				_dress_dormitory(rng, r)
			"storage":
				_dress_storage(rng, r)
			"med_bay":
				_dress_med_bay(rng, r)
			"generator":
				_dress_generator(rng, r)
			"armory":
				_dress_armory(rng, r)
			"flooded_wing":
				_dress_flooded(rng, r)
			"collapsed_tunnel":
				_dress_collapsed(rng, r)
			"corridor":
				_dress_corridor(rng, r)
		_dress_debris(rng, r)
		drums += _dress_hazards(hz, r, drums)
		_keep_walkable(r.id)
		_place_lamps(rng, r)


## Hazards: leaking waste drums (radiation) in machinery and storage rooms, more likely
## the more decayed, two at most; torn sheet metal you can cut yourself on in collapsed
## tunnels and badly decayed rooms. Returns drums placed.
func _dress_hazards(rng: RandomNumberGenerator, r: Dictionary, drums: int) -> int:
	if r.id == entrance:
		return 0
	var placed := 0
	var d: float = r.decay
	if r.type in ["generator", "storage", "armory", "flooded_wing", "dormitory"] and drums < 2 and rng.randf() < 0.2 + 0.5 * d:
		var xf: Variant = _against(rng, r.id, "rad_drum", 0.6, rng.randf_range(-0.6, 0.6), 10, false)
		if xf == null:   # no wall free: anywhere on the floor
			var b := KitLibrary.bounds("rad_drum")
			for i in 12:
				var c: Vector2i = r.cells[rng.randi_range(0, r.cells.size() - 1)]
				var t := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)),
					Vector3(c.x * CELL + rng.randf_range(0.5, 1.5), _ground(r.id), c.y * CELL + rng.randf_range(0.5, 1.5)))
				if not layout.cells[c].stairs and layout.can_place("rad_drum", t * b, r.id, "floor"):
					xf = t
					break
		if xf != null:
			_register("rad_drum", xf, r.id, "floor")
			hazards.append({"kind": "rad", "xf": xf, "room": r.id, "strength": rng.randf_range(25.0, 55.0)})
			placed += 1
	var sheets := 0
	if r.type == "collapsed_tunnel":
		sheets = rng.randi_range(1, 2)
	elif d > 0.65 and r.type != "corridor" and rng.randf() < 0.35:
		sheets = 1
	for i in sheets:
		var xf: Variant = _against(rng, r.id, "jagged_metal", 0.5, 0.0, 8, false)
		if xf != null:
			_register("jagged_metal", xf, r.id, "floor")
			hazards.append({"kind": "jagged", "xf": xf, "room": r.id, "strength": rng.randf_range(0.25, 0.45)})
	return placed


func _place_container_for_objective(rng: RandomNumberGenerator) -> void:
	var xf: Variant = _against(rng, objective, "strongbox", 0.42, 0.0, 40)
	if xf == null:
		xf = _floor_spot(rng, objective, "strongbox", 40)
	if xf == null:
		problems.append("no room for the strongbox")
		return
	var item := {"piece": "strongbox", "xf": xf, "room": objective, "contents": {"logbook": 1}}
	containers.append(item)
	_remember(objective, layout.placed[-1], containers, item, true)


func _variant(id: int) -> String:
	return rooms[id].variant


## Walls of a room as (cell, side) pairs, shuffled.
func _wall_slots(rng: RandomNumberGenerator, id: int) -> Array:
	var out := []
	for c: Vector2i in rooms[id].cells:
		if layout.cells.has(c) and layout.cells[c].stairs:
			continue
		for side in 4:
			# Plain walls only: nothing goes on a wall that has a doorway in it.
			if layout.room_of(c + DIRS[side]) != id and layout.edge_between(c, c + DIRS[side]) == null:
				out.append([c, side])
	_shuffle(out, rng)
	return out


func _register(piece: String, xf: Transform3D, id: int, kind: String, collide := true) -> Dictionary:
	var entry := layout.register(piece, xf * KitLibrary.bounds(piece), id, kind)
	var item := {"piece": piece, "xf": xf, "room": id, "collide": collide}
	placements.append(item)
	_remember(id, entry, placements, item)
	return item


func _remember(id: int, entry: Dictionary, list: Array, item: Dictionary, keep := false) -> void:
	if not _log.has(id):
		_log[id] = []
	_log[id].append({"entry": entry, "list": list, "item": item, "keep": keep})


## If furniture has cut the room off between two of its doors, take pieces back out, most
## recent first, until you can walk through again.
func _keep_walkable(id: int) -> void:
	var log: Array = _log.get(id, [])
	while not layout.doors_connected(id):
		var undo := -1
		for i in range(log.size() - 1, -1, -1):
			if not log[i].keep and log[i].entry.kind == "floor":
				undo = i
				break
		if undo < 0:
			problems.append("%s: furniture blocks the way and can't be moved" % rooms[id].name)
			return
		var rec: Dictionary = log[undo]
		log.remove_at(undo)
		layout.unregister(rec.entry)
		(rec.list as Array).erase(rec.item)
		_surfaces = _surfaces.filter(func(sf: Dictionary) -> bool: return sf.get("owner") != rec.item)


## Floor height of a room (sunken rooms sit below their doorways).
func _ground(id: int) -> float:
	return -float(layout.sunk.get(id, 0.0))


## Furniture with its back to a wall. Returns its transform, or null if nothing fitted.
func _against(rng: RandomNumberGenerator, id: int, piece: String, depth: float, turn := 0.0, tries := 12, register := true) -> Variant:
	var b := KitLibrary.bounds(piece)
	var slots := _wall_slots(rng, id)
	var n := 0
	for s: Array in slots:
		for along: float in [rng.randf_range(-0.55, 0.55), 0.0, -0.45, 0.45]:
			n += 1
			if n > tries * 4:
				return null
			var xf := layout.wall_frame(s[0], s[1], _ground(id)) * Transform3D(
				Basis(Vector3.UP, turn), Vector3(along, 0, HALF + depth * 0.5 + 0.01))
			if layout.can_place(piece, xf * b, id, "floor"):
				if register:
					layout.register(piece, xf * b, id, "floor")
				return xf
	return null


## A fitting on a wall (vents, cabinets, breakers...). Kind "wall" for shallow things.
func _wall_item(rng: RandomNumberGenerator, id: int, piece: String, tries := 6, kind := "wall") -> Variant:
	var b := KitLibrary.bounds(piece)
	var n := 0
	for s: Array in _wall_slots(rng, id):
		for along: float in [rng.randf_range(-0.5, 0.5), 0.0]:
			n += 1
			if n > tries * 2:
				return null
			var xf := layout.wall_frame(s[0], s[1], 0.0) * Transform3D(Basis(), Vector3(along, 0, 0))
			if layout.can_place(piece, xf * b, id, kind):
				_register(piece, xf, id, kind)
				return xf
	return null


## Somewhere on the open floor, any angle.
func _floor_spot(rng: RandomNumberGenerator, id: int, piece: String, tries := 10, kind := "floor") -> Variant:
	var b := KitLibrary.bounds(piece)
	var cells: Array = rooms[id].cells
	for i in tries:
		var c: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
		if layout.cells.has(c) and layout.cells[c].stairs:
			continue
		var p := Vector3(c.x * CELL + rng.randf_range(0.45, 1.55), _ground(id), c.y * CELL + rng.randf_range(0.45, 1.55))
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), p)
		if layout.can_place(piece, xf * b, id, kind):
			layout.register(piece, xf * b, id, kind)
			return xf
	return null


## Place a piece against a wall `count` times; optional top surface for loot.
func _many_against(rng: RandomNumberGenerator, id: int, piece: String, depth: float, count: int, turn := 0.0, top := -1.0) -> int:
	var placed := 0
	for i in count:
		var xf: Variant = _against(rng, id, piece, depth, turn, 8, false)
		if xf == null:
			break
		var item := _register(piece, xf, id, "floor")
		if top > 0.0:
			_add_surface(id, xf, piece, top, item)
		placed += 1
	return placed


func _add_surface(id: int, xf: Transform3D, piece: String, top: float, owner: Dictionary) -> void:
	var b := KitLibrary.bounds(piece)
	var c: Vector3 = xf * Vector3(b.get_center().x, top, b.get_center().z)
	_surfaces.append({"room": id, "xf": Transform3D(xf.basis, c), "owner": owner,
		"half": Vector2(b.size.x, b.size.z) * 0.5 - Vector2(0.1, 0.1)})


func _container(rng: RandomNumberGenerator, id: int, piece: String) -> void:
	var b := KitLibrary.bounds(piece)
	var xf: Variant = _against(rng, id, piece, b.size.z + 0.08, 0.0, 8, false)
	if xf != null:
		var entry := layout.register(piece, (xf as Transform3D) * b, id, "floor")
		var item := {"piece": piece, "xf": xf, "room": id, "contents": {}}
		containers.append(item)
		_remember(id, entry, containers, item)


func _dress_dormitory(rng: RandomNumberGenerator, r: Dictionary) -> void:
	_many_against(rng, r.id, "bunk", 0.95, rng.randi_range(2, 3), -PI / 2)
	_many_against(rng, r.id, "locker", 0.5, rng.randi_range(1, 3))
	for i in rng.randi_range(1, 2):
		_container(rng, r.id, "footlocker")


func _dress_storage(rng: RandomNumberGenerator, r: Dictionary) -> void:
	_many_against(rng, r.id, "shelf", 0.45, rng.randi_range(2, 4))
	_many_against(rng, r.id, "crate", 0.8, rng.randi_range(1, 2), rng.randf_range(-0.1, 0.1), 0.8)
	_many_against(rng, r.id, "crate_small", 0.5, rng.randi_range(0, 2), rng.randf_range(-0.2, 0.2), 0.5)
	for i in rng.randi_range(1, 2):
		_container(rng, r.id, "cache_crate")


func _dress_med_bay(rng: RandomNumberGenerator, r: Dictionary) -> void:
	_many_against(rng, r.id, "cot", 0.85, 2, -PI / 2)
	_wall_item(rng, r.id, "med_cabinet")
	_many_against(rng, r.id, "med_cart", 0.45, 1, 0.0, 0.86)
	_many_against(rng, r.id, "iv_stand", 0.4, rng.randi_range(1, 2))
	_container(rng, r.id, "medbox")


func _dress_generator(rng: RandomNumberGenerator, r: Dictionary) -> void:
	_many_against(rng, r.id, "generator", 0.9, 1)
	_many_against(rng, r.id, "drum", 0.62, rng.randi_range(2, 3), 0.0, 0.88)
	_wall_item(rng, r.id, "fuse_box")
	for i in 2:
		_wall_item(rng, r.id, "pipe_run")


func _dress_armory(rng: RandomNumberGenerator, r: Dictionary) -> void:
	for i in rng.randi_range(1, 2):
		_wall_item(rng, r.id, "weapon_rack", 6, "floor")
	_many_against(rng, r.id, "ammo_crate", 0.36, rng.randi_range(1, 3), 0.0, 0.32)
	_container(rng, r.id, "cache_crate")


func _dress_flooded(rng: RandomNumberGenerator, r: Dictionary) -> void:
	for i in rng.randi_range(1, 2):
		_wall_item(rng, r.id, "pipe_drop")
	_many_against(rng, r.id, "drum", 0.62, rng.randi_range(1, 2))
	_many_against(rng, r.id, "crate", 0.8, 1, 0.2)


func _dress_collapsed(rng: RandomNumberGenerator, r: Dictionary) -> void:
	var cells: Array = r.cells
	var c: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
	overrides["ceiling|%d,%d" % [c.x, c.y]] = "ceiling_collapsed"
	_wall_item(rng, r.id, "beam_fallen", 6, "floor")
	for i in rng.randi_range(2, 3):
		_many_against(rng, r.id, "rubble_small", 0.5, 1, rng.randf_range(0, TAU))


func _dress_corridor(rng: RandomNumberGenerator, r: Dictionary) -> void:
	if rng.randf() < 0.6:
		_wall_item(rng, r.id, "pipe_run")
	# Supply caches gather near storage rooms.
	for l: Dictionary in links:
		var other := -1
		if l.a == r.id:
			other = l.b
		elif l.b == r.id:
			other = l.a
		if other >= 0 and rooms[other].type == "storage" and rng.randf() < 0.7:
			_container(rng, r.id, "cache_crate")
			break


func _dress_structure(rng: RandomNumberGenerator, r: Dictionary) -> void:
	if r.id == entrance:
		return
	var d: float = r.decay
	for c: Vector2i in r.cells:
		for side in 4:
			if layout.room_of(c + DIRS[side]) != r.id and layout.edge_between(c, c + DIRS[side]) == null:
				if rng.randf() < d * 0.25:
					overrides["wall|%d,%d|%d|0" % [c.x, c.y, side]] = "wall_cracked"
		if r.type != "corridor" and rng.randf() < d * 0.12:
			overrides["ceiling|%d,%d" % [c.x, c.y]] = "ceiling_collapsed"


func _dress_debris(rng: RandomNumberGenerator, r: Dictionary) -> void:
	if r.id == entrance:
		return
	var d: float = r.decay
	for c: Vector2i in r.cells:
		if overrides.get("ceiling|%d,%d" % [c.x, c.y], "") == "ceiling_collapsed":
			var g := _ground(r.id)
			var xf: Variant = _floor_spot_at(rng, r.id, "rubble_heap", Vector3(c.x * CELL + 1, g, c.y * CELL + 1))
			if xf == null:
				_floor_spot_at(rng, r.id, "rubble_small", Vector3(c.x * CELL + 1, g, c.y * CELL + 1))
	for i in int(d * 3.0 + rng.randf()):
		_many_against(rng, r.id, "rubble_small", 0.5, 1, rng.randf_range(0, TAU))
	if rng.randf() < 0.3 + d * 0.4:
		var xf: Variant = _floor_spot(rng, r.id, "papers", 6, "item")
		if xf != null:
			placements.append({"piece": "papers", "xf": xf, "room": r.id, "collide": false})


func _floor_spot_at(rng: RandomNumberGenerator, id: int, piece: String, p: Vector3) -> Variant:
	var b := KitLibrary.bounds(piece)
	for i in 6:
		var q := p + Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3))
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), q)
		if layout.can_place(piece, xf * b, id, "floor"):
			_register(piece, xf, id, "floor")
			return xf
	return null


func _place_lamps(rng: RandomNumberGenerator, r: Dictionary) -> void:
	if r.id == entrance:
		return
	var cells: Array = r.cells.duplicate()
	cells.sort()
	for i in cells.size():
		var c: Vector2i = cells[i]
		if i % 2 == 1 and cells.size() > 2:
			continue
		if overrides.get("ceiling|%d,%d" % [c.x, c.y], "") == "ceiling_collapsed":
			continue
		lamps.append({"room": r.id, "pos": Vector3(c.x * CELL + 1, GridLayout.STOREY, c.y * CELL + 1),
			"broken": rng.randf() < r.decay * 0.45})


# =========================================================================== loot

func _loot_pass() -> void:
	var rng := _rng("loot")
	_fields.clear()
	var max_depth := 1
	for r: Dictionary in rooms:
		max_depth = maxi(max_depth, r.depth)
	# Keys first: loose, glinting, in their chosen room.
	for o: Dictionary in locks:
		if o.kind != "key":
			continue
		var done := false
		for id: int in o.candidates:
			if _loose(rng, id, "keycard_" + o.color, true):
				o["key_room"] = id
				done = true
				break
		if not done:
			problems.append("nowhere to put the %s keycard" % o.color)
	for r: Dictionary in rooms:
		var table: Dictionary = LOOT.get(r.type, {})
		if table.is_empty():
			continue
		var depth_k := float(r.depth) / max_depth
		var n := rng.randi_range(table.count[0], table.count[1]) + int(depth_k * 2.0 * rng.randf())
		var items := []
		for i in n:
			items.append(_roll(rng, table.items, depth_k))
		var boxes := containers.filter(func(c: Dictionary) -> bool: return c.room == r.id and not c.contents.has("logbook"))
		for item: String in items:
			if not boxes.is_empty() and rng.randf() < 0.6:
				var box: Dictionary = boxes[rng.randi_range(0, boxes.size() - 1)]
				box.contents[item] = box.contents.get(item, 0) + 1
			else:
				_loose(rng, r.id, item, false)
	# The objective's strongbox: the logbook and the best of the rest.
	for c: Dictionary in containers:
		if c.contents.has("logbook"):
			for i in rng.randi_range(2, 3):
				var it := _roll(rng, {"medkit": 2, "filter_cartridge": 2, "ammo_box": 2, "fuel_can": 1, "battery": 1}, 1.0)
				c.contents[it] = c.contents.get(it, 0) + 1


func _roll(rng: RandomNumberGenerator, weights: Dictionary, depth_k: float) -> String:
	var total := 0.0
	for id: String in weights:
		total += float(weights[id]) * (1.0 + depth_k * 1.5 if Items.is_rare(id) else 1.0)
	var pick := rng.randf() * total
	for id: String in weights:
		pick -= float(weights[id]) * (1.0 + depth_k * 1.5 if Items.is_rare(id) else 1.0)
		if pick <= 0.0:
			return id
	return weights.keys()[0]


## A loose item on a surface in the room, or on its floor near a wall.
func _loose(rng: RandomNumberGenerator, id: int, item: String, glint: bool) -> bool:
	var piece := Items.piece(item)
	if not _fields.has(id):
		_fields[id] = layout.walk_field(id)
	var tops := _surfaces.filter(func(s: Dictionary) -> bool:
		if s.room != id:
			return false
		var o: Vector3 = (s.xf as Transform3D).origin
		return GridLayout._nearest(_fields[id], Vector2(o.x, o.z), 0.9) >= 0)
	var b := KitLibrary.bounds(piece)
	if not tops.is_empty() and rng.randf() < 0.55:
		var s: Dictionary = tops[rng.randi_range(0, tops.size() - 1)]
		# Items are physics objects now: keep the whole item (at any spin) on the top.
		var r := Vector2(b.size.x, b.size.z).length() * 0.5
		var hx := maxf((s.half as Vector2).x + 0.1 - r - 0.02, 0.0)
		var hz := maxf((s.half as Vector2).y + 0.1 - r - 0.02, 0.0)
		for i in 4:
			var off := Vector3(rng.randf_range(-hx, hx), 0, rng.randf_range(-hz, hz))
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), (s.xf as Transform3D) * off)
			if GridLayout._nearest(_fields[id], Vector2(xf.origin.x, xf.origin.z), 0.9) >= 0:
				loot.append({"item": item, "xf": xf, "room": id, "glint": glint})
				_spot(id, xf.origin)
				return true
	# On the floor: somewhere you can actually walk to.
	var field: Dictionary = _fields[id]
	var reachable := []
	var seen: PackedByteArray = field.seen
	for k in seen.size():
		if seen[k] == 1:
			reachable.append(k)
	if reachable.is_empty():
		return false
	for i in 16:
		var k: int = reachable[rng.randi_range(0, reachable.size() - 1)]
		var p2 := GridLayout.field_point(field, k)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), Vector3(p2.x, _ground(id), p2.y))
		if layout.can_place(piece, xf * b, id, "item"):
			layout.register(piece, xf * b, id, "item")
			loot.append({"item": item, "xf": xf, "room": id, "glint": glint})
			_spot(id, xf.origin)
			return true
	return false


func _spot(id: int, p: Vector3) -> void:
	if not spots.has(id):
		spots[id] = []
	spots[id].append(Vector2(p.x, p.z))


# =========================================================================== checks

## Play it through: collect every key or breaker you can reach, open what they open,
## repeat. The objective has to come out reachable.
func solvable() -> bool:
	var closed := {}
	for i in links.size():
		if links[i].kind in ["blocked", "locked", "power"]:
			closed[i] = true
	while true:
		var reach: Dictionary = _bfs(entrance, closed).dist
		if reach.has(objective):
			return true
		var opened := false
		for o: Dictionary in locks:
			if o.link < 0 or not closed.has(o.link):
				continue
			if o.has("key_room") and reach.has(o.key_room):
				closed.erase(o.link)
				opened = true
		if not opened:
			return false
	return false


func _check() -> void:
	if not solvable():
		problems.append("the objective can't be reached")
	for o: Dictionary in locks:
		if not o.has("key_room"):
			problems.append("a %s lock has no key placed" % o.kind)
	problems.append_array(layout.validate())
	problems.append_array(layout.walk_problems(spots))


func summary() -> String:
	var types := {}
	for r: Dictionary in rooms:
		types[r.type] = types.get(r.type, 0) + 1
	return "seed %d: %d rooms %s, %d sections, %d locks, objective depth %d, %d loose items, %d containers" % [
		seed, rooms.size(), str(types), sections, locks.size(), rooms[objective].depth, loot.size(), containers.size()]
