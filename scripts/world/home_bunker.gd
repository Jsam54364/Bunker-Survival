class_name HomeBunker
extends Node3D
## The home bunker, laid out by hand from the kit.
##
##   z\x  -1   0  |  1   2   3  |  4   5
##   -3              L                      L  landing (3 m up), sealed exit blast door north
##   -2              S                      S  stairwell, the flight rises north
##   -1              S
##    0              A                      A  airlock; blast door north to the stairwell
##    1   G   G   |  C   C   C  |  D   D    C  common room, G generator room, D dormitory
##    2   G   G   |  C   C   C  |  D   D
##    3   M   M   |  K   K   U  |  U   B    M  med bay, K workshop, U utility (water, air),
##    4              R                      B  bathroom, R corridor down to the hangar
##    5   H   H   H   H   H   H             H  the hangar: buried vehicle bay and bulk
##    6   H   H   H   H   H   H                storage, 6 m high
##    7   H   H   H   H   H   H
##
## Each room has a yellow light switch by its door (the stairwell shares the airlock's
## lights, the bathroom the dormitory's, the corridor the hangar's: there are 8 light
## groups). Machinery rooms, the stairwell and the hangar use the rusted kit.
##
## Furniture can be moved (Furniture); its place, the loose items and the fuel barrels'
## contents are kept in Game (record_state) so the bunker is as you left it.

signal travel(destination: String)
signal sleep_requested(med_bed: bool)

enum Room { COMMON, DORM, GENERATOR, WORKSHOP, UTILITY, AIRLOCK, STAIRWELL, MEDBAY, BATHROOM, CORRIDOR, HANGAR }

## Furniture you can pick up and move (everything else is built in or plumbed).
const MOVABLE := ["chair", "table", "crate", "crate_small", "crate_open", "shelf", "shelf_empty", "rack", "pallet",
	"workbench", "bunk", "locker_open", "fuel_barrel", "cot", "iv_stand", "med_cart"]
const BARREL_LITRES := 200.0

const FOG_COLOR := Color(0.03, 0.034, 0.038)
const LAMP_LIGHT := Color(1.0, 0.8, 0.56)
const N := GridLayout.N
const E := GridLayout.E
const S := GridLayout.S
const W := GridLayout.W

var spawn_position := Vector3(6.5, 0.05, 5.3)
var spawn_yaw := 0.43
var triangle_total := 0
var draw_calls := 0
var switches := {}       # light group -> LightSwitch
var wheels: Array = []   # BlastWheel
var doors: Array = []    # BlastDoor: [0] airlock <-> stairwell, [1] the exit on the landing
var lights: LightGroups
var gauges: GaugePanel
var layout: GridLayout
var generator: GeneratorSet
var scrubber: AirScrubber
var purifier: WaterPurifier
var bunks: Array[Furniture] = []
var furniture: Array[Furniture] = []
var barrels: Array[Furniture] = []
var lockers: Array[Furniture] = []
var basins: Array[Basin] = []
var stash_items: Array[Pickup] = []
var shower_water := 0.0          # seconds the shower has left to run (tests)
var shower_valve: Hotspot
var toilet_flush: Hotspot
var _flick_t := 0.0
var _uids := {}

var _asm: KitAssembler
var _lamps: Array = []
var _stash_shelves: Array[Furniture] = []

const SHELF_LEVELS := [1.08, 0.6, 1.56, 0.12]   # eye level first (kit_bunker SHELF_LEVELS)


var build_msec := 0


## The air you breathe at home is the bunker's (Systems); no radiation gets in here.
func air_at(_p: Vector3) -> float:
	return Systems.air


func dose_rate_at(_p: Vector3) -> float:
	return 0.0


## Where you come to after blacking out: beside your bunk.
func bed_position() -> Vector3:
	return Vector3(10.55, 0.05, 2.9)


## Light where you stand, for your hands.
func light_at(p: Vector3) -> Color:
	var room := layout.room_of(Vector2i(floori(p.x / GridLayout.CELL), floori(p.z / GridLayout.CELL)))
	return MeshBuilder.light_probe(_lamps, p, room, layout.sees, lights)


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	PS2.set_fog(FOG_COLOR, 5.0, 22.0)
	PS2.set_ambient(Color(0.15, 0.155, 0.16))
	_environment()
	lights = LightGroups.new()
	lights.name = "Lights"
	add_child(lights)
	_asm = KitAssembler.new()
	layout = GridLayout.new()
	_plan()
	layout.build_shell(_asm)
	_stairwell()
	_common()
	_dorm()
	_generator()
	_workshop()
	_utility()
	_airlock()
	_medbay()
	_bathroom()
	_corridor()
	_hangar()
	_blast_doors()
	_restore_items()
	_asm.build(self, _lamps, layout.ao, layout.sees)
	triangle_total += _asm.triangles
	draw_calls += _asm.draw_calls
	lights.set_flicker(layout.group_of(Room.GENERATOR), 0.6)
	lights.set_flicker(layout.group_of(Room.UTILITY), 0.35)
	lights.set_flicker(layout.group_of(Room.AIRLOCK), 0.3)
	lights.set_flicker(layout.group_of(Room.HANGAR), 0.3)
	# The switches are where you left them; the power is whatever the machinery says.
	for g: int in switches:
		var on: bool = Systems.lights_on[g]
		switches[g].set_on(on, false)
		lights.set_state(g, on)
	build_msec = Time.get_ticks_msec() - t0
	print("Home bunker: %d tris, %d draw calls, built in %d ms" % [triangle_total, draw_calls, build_msec])


func _plan() -> void:
	layout.add_room(Room.COMMON, "Common room", _rect(1, 1, 3, 2))
	layout.add_room(Room.DORM, "Dormitory", _rect(4, 1, 5, 2))
	layout.add_room(Room.GENERATOR, "Generator room", _rect(-1, 1, 0, 2), "rusted")
	layout.add_room(Room.WORKSHOP, "Workshop", _rect(1, 3, 2, 3) + [Vector2i(1, 4)])
	layout.add_room(Room.UTILITY, "Utility room", _rect(3, 3, 4, 3), "rusted")
	layout.add_room(Room.AIRLOCK, "Airlock", [Vector2i(2, 0)])
	layout.add_room(Room.STAIRWELL, "Stairwell", [], "rusted", 0.0, GridLayout.STOREY, Room.AIRLOCK)
	layout.add_room(Room.MEDBAY, "Med bay", _rect(-1, 3, 0, 3), "clean", 0.0, GridLayout.STOREY, 6)
	layout.add_room(Room.BATHROOM, "Bathroom", [Vector2i(5, 3), Vector2i(5, 4)], "clean", 0.0, GridLayout.STOREY, Room.DORM)
	layout.add_room(Room.CORRIDOR, "Hangar corridor", [Vector2i(2, 4)], "rusted", 0.0, GridLayout.STOREY, 7)
	layout.add_room(Room.HANGAR, "Hangar", _rect(-1, 5, 4, 7), "rusted", 0.0, 6.0, 7)
	layout.set_cell(Vector2i(2, -1), Room.STAIRWELL, 0.0, 6.0, true)
	layout.set_cell(Vector2i(2, -2), Room.STAIRWELL, 0.0, 6.0, true)
	layout.set_cell(Vector2i(2, -3), Room.STAIRWELL, 3.0, 6.0)
	layout.door(Vector2i(2, 1), Vector2i(2, 0))
	layout.door(Vector2i(2, 0), Vector2i(2, -1), "blast")
	layout.door(Vector2i(2, -3), Vector2i(2, -4), "blast")
	layout.door(Vector2i(3, 1), Vector2i(4, 1))
	layout.door(Vector2i(1, 2), Vector2i(0, 2))
	layout.door(Vector2i(2, 2), Vector2i(2, 3))
	layout.door(Vector2i(3, 2), Vector2i(3, 3))
	layout.door(Vector2i(0, 2), Vector2i(0, 3))
	layout.door(Vector2i(5, 2), Vector2i(5, 3))
	layout.door(Vector2i(2, 3), Vector2i(2, 4))
	layout.door(Vector2i(2, 4), Vector2i(2, 5))


static func _rect(x0: int, z0: int, x1: int, z1: int) -> Array:
	var out := []
	for x in range(x0, x1 + 1):
		for z in range(z0, z1 + 1):
			out.append(Vector2i(x, z))
	return out


# --------------------------------------------------------------------------- placement helpers

func _variant(room: int) -> String:
	return layout.variant_of(room)


## Something fixed to a wall (pipes, vents, fuse box...): modelled on the wall frame.
func _wall_item(piece: String, c: Vector2i, side: int, along := 0.0, room := -1, y := -1.0) -> Transform3D:
	room = layout.room_of(c) if room < 0 else room
	var fy := layout.floor_of(c) if y < 0.0 else y
	var xf := layout.wall_frame(c, side, fy) * Transform3D(Basis(), Vector3(along, 0, 0))
	var box := _asm.add(piece, xf, room, _variant(room), true)
	layout.register(piece, box, room, "wall")
	return xf


## Wall pipes along consecutive cells of one wall: straight pieces, bending back into the
## wall at both ends (a single cell gets the standalone "pipe_run").
func _pipe_line(line: Array, side: int) -> void:
	if line.size() == 1:
		_wall_item("pipe_run", line[0], side)
		return
	var along := func(c: Vector2i) -> float:
		var f := layout.wall_frame(c, side)
		return f.origin.dot(f.basis.x)
	line.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return along.call(a) < along.call(b))
	for i in line.size():
		var piece := "pipe_straight"
		if i == 0:
			piece = "pipe_end_l"
		elif i == line.size() - 1:
			piece = "pipe_end_r"
		_wall_item(piece, line[i], side)


## Furniture standing with its back against a wall. Returns the Furniture if it's one
## you can move (null for fixtures).
func _against(piece: String, c: Vector2i, side: int, along: float, depth: float, turn := 0.0) -> Furniture:
	var room := layout.room_of(c)
	var xf := layout.wall_frame(c, side, layout.floor_of(c)) * Transform3D(
		Basis(Vector3.UP, turn), Vector3(along, 0, GridLayout.HALF_WALL + depth * 0.5 + 0.01))
	return _place(piece, room, xf)


## Furniture anywhere on the floor.
func _floor_item(piece: String, room: int, pos: Vector3, yaw_deg := 0.0) -> Furniture:
	return _place(piece, room, Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos))


func _place(piece: String, room: int, xf: Transform3D) -> Furniture:
	if not piece in MOVABLE:
		layout.register(piece, _asm.add(piece, xf, room, _variant(room)), room, "floor")
		return null
	var key := "%s_%s" % [layout.rooms[room].name.to_snake_case(), piece]
	_uids[key] = int(_uids.get(key, 0)) + 1
	var uid := "%s_%d" % [key, _uids[key]]
	var at := xf
	if Game.furniture.has(uid):   # moved before: where you left it
		at = Game.array_to_xf(Game.furniture[uid])
	var r := room_at(at.origin)
	if r < 0:
		r = room
		at = xf
	var f := Furniture.new()
	add_child(f)
	f.setup(_asm, piece, at, r, _variant(r), uid)
	furniture.append(f)
	layout.register(piece, at * KitLibrary.bounds(piece), r, "floor")
	return f


func room_at(p: Vector3) -> int:
	return layout.room_of(Vector2i(floori(p.x / GridLayout.CELL), floori(p.z / GridLayout.CELL)))


## The furniture's lighting again, for where it stands now (after you've moved it).
func rebake(f: Furniture) -> void:
	var r := room_at(f.global_position)
	if r < 0:
		return
	f.room = r
	f.mesh.mesh = KitAssembler.bake_piece(f.piece, f.global_transform, r, _variant(r), _lamps, layout.ao, layout.sees)
	for part: Node3D in f.extra:
		var mi := part.get_child(0) as MeshInstance3D
		if mi and mi.has_meta("piece"):
			mi.mesh = KitAssembler.bake_piece(mi.get_meta("piece"), mi.global_transform, r, _variant(r), _lamps, layout.ao, layout.sees)


func _ceiling_lamp(room: int, x: float, z: float) -> void:
	var c := Vector2i(floori(x / 2.0), floori(z / 2.0))
	var xf := Transform3D(Basis(), Vector3(x, layout.ceil_of(c), z))
	_asm.add("lamp_ceiling", xf, room, _variant(room), false)
	_add_lamp(room, xf * KitLibrary.anchor("lamp_ceiling", "bulb"), 2.3, 9.5, 0.055, 1.3)


func _wall_lamp(c: Vector2i, side: int, along := 0.0, y := -1.0) -> void:
	var room := layout.room_of(c)
	var xf := _wall_item("lamp_wall", c, side, along, room, y)
	_add_lamp(room, xf * KitLibrary.anchor("lamp_wall", "bulb"), 1.5, 6.5, 0.04, 0.9)


func _add_lamp(room: int, pos: Vector3, energy: float, reach: float, bulb_r: float, glow: float) -> void:
	var group := layout.group_of(room)
	_lamps.append({"pos": pos, "color": LAMP_LIGHT, "energy": energy, "range": reach, "group": group, "room": room})
	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = bulb_r
	sphere.height = bulb_r * 2.4
	sphere.radial_segments = 8
	sphere.rings = 4
	bulb.mesh = sphere
	var bulb_mat := MaterialLib.emissive(Color(1.0, 0.9, 0.7))
	bulb.material_override = bulb_mat
	bulb.position = pos
	add_child(bulb)
	var halo := MeshInstance3D.new()
	halo.mesh = QuadMesh.new()
	var halo_mat := MaterialLib.halo(Color(1.0, 0.78, 0.5), 1.0)
	halo.material_override = halo_mat
	halo.position = pos
	halo.scale = Vector3.ONE * glow
	add_child(halo)
	lights.register(group, bulb_mat, halo_mat)
	triangle_total += 34
	draw_calls += 2


func _switch(c: Vector2i, side: int, along: float) -> void:
	var room := layout.room_of(c)
	var xf := _wall_item("switch_plate", c, side, along, room)
	var sw := LightSwitch.new()
	sw.name = "Switch_%s" % layout.rooms[room].name.to_pascal_case()
	sw.setup(_asm, xf, room, _variant(room), layout.group_of(room))
	add_child(sw)
	switches[sw.group] = sw
	sw.toggled.connect(func(on: bool) -> void:
		lights.set_on(sw.group, on)
		Systems.lights_on[sw.group] = on)


# --------------------------------------------------------------------------- rooms

func _stairwell() -> void:
	var r := Room.STAIRWELL
	_asm.add("stairs", Transform3D(Basis(), Vector3(5, 0, -2)), r, _variant(r))
	_wall_lamp(Vector2i(2, -1), W, 0.3, 0.0)
	_wall_lamp(Vector2i(2, -2), E, 0.0, 3.0)
	_wall_lamp(Vector2i(2, -3), W, 0.0, 3.0)
	_wall_item("pipe_run", Vector2i(2, -1), E, 0.0, r, 3.0)
	_wall_item("pipe_run", Vector2i(2, -2), W, 0.0, r, 3.0)


func _common() -> void:
	var r := Room.COMMON
	# Five doors open off this room; everything keeps a metre clear in front of them.
	_floor_item("table", r, Vector3(4.6, 0, 4.2))
	_floor_item("chair", r, Vector3(3.75, 0, 4.2), 90)
	_floor_item("chair", r, Vector3(5.45, 0, 4.25), -90)
	_floor_item("chair", r, Vector3(4.6, 0, 3.45))
	_against("shelf", Vector2i(1, 1), N, -0.1, 0.45)
	_against("shelf", Vector2i(3, 1), N, -0.65, 0.45)
	_floor_item("crate", r, Vector3(3.7, 0, 5.4))
	_floor_item("crate_small", r, Vector3(2.65, 0, 3.55), 8)
	_floor_item("crate_small", r, Vector3(7.55, 0, 4.3), -6)
	_pipe_line([Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1)], N)
	_wall_item("vent", Vector2i(1, 1), W)
	for x in [3.0, 5.0, 7.0]:
		_asm.add("cable_tray", Transform3D(Basis(), Vector3(x, 3.0, 5.35)), r, _variant(r), false)
	_ceiling_lamp(r, 3.6, 4.0)
	_ceiling_lamp(r, 6.4, 4.0)
	_switch(Vector2i(1, 1), N, 0.75)


func _dorm() -> void:
	var r := Room.DORM
	# A bunk is 2 m long and a wall between corners is 3.7 m: one on the east wall, one
	# on the south wall, lockers clear of the door.
	for f: Furniture in [_against("bunk", Vector2i(5, 1), E, 0.2, 0.95, -PI / 2),
			_against("bunk", Vector2i(4, 2), S, -0.15, 0.95, -PI / 2)]:
		f.on_tap = func(_by: Node) -> void: sleep_requested.emit(false)
		bunks.append(f)
	_locker(_against("locker_open", Vector2i(4, 1), N, 0.45, 0.5))
	_locker(_against("locker_open", Vector2i(4, 1), N, 0.97, 0.5))
	_floor_item("crate_small", r, Vector3(11.55, 0, 4.55), 4)
	_wall_item("vent", Vector2i(4, 2), S)
	_ceiling_lamp(r, 10.0, 4.0)
	_switch(Vector2i(4, 1), N, -0.7)


func _generator() -> void:
	var r := Room.GENERATOR
	var gxf := Transform3D(Basis(), Vector3(-0.2, 0, 4.0))
	generator = GeneratorSet.new()
	generator.name = "Generator"
	add_child(generator)
	generator.setup(_asm, gxf, r, _variant(r))
	layout.register("generator", gxf * KitLibrary.bounds("generator"), r, "floor")
	_barrel(_floor_item("fuel_barrel", r, Vector3(-1.55, 0, 2.62)), 40.0)
	_barrel(_floor_item("fuel_barrel", r, Vector3(-0.4, 0, 2.62)), 0.0)
	_barrel(_floor_item("fuel_barrel", r, Vector3(1.45, 0, 2.62)), 0.0)
	_wall_item("fuse_box", Vector2i(-1, 1), N)
	_pipe_line([Vector2i(-1, 1), Vector2i(0, 1)], N)
	_wall_item("pipe_drop", Vector2i(-1, 2), W)
	var panel_xf := _wall_item("gauge_panel", Vector2i(-1, 2), S, 0.0)
	gauges = GaugePanel.new()
	gauges.name = "Gauges"
	gauges.setup(_asm, panel_xf, r, _variant(r))
	add_child(gauges)
	_ceiling_lamp(r, 0.9, 2.9)
	_switch(Vector2i(0, 1), E, 0.7)


func _workshop() -> void:
	var r := Room.WORKSHOP
	# An L: the bench and a shelf down the back (west) wall, a shelf at the far end.
	var bench := _against("workbench", Vector2i(1, 4), W, 0.7, 0.8)
	bench.on_tap = func(_by: Node) -> void:
		Hints.say("The workbench. Nothing to make on it yet: put things on it, or hold a finger on it to move it.")
	_stash_shelves.append(_against("shelf_empty", Vector2i(1, 3), W, 0.25, 0.45))
	_stash_shelves.append(_against("shelf_empty", Vector2i(1, 4), S, -0.35, 0.45))
	_floor_item("crate_open", r, Vector3(3.35, 0, 6.48), -4)
	_ceiling_lamp(r, 4.0, 7.0)
	_ceiling_lamp(r, 3.0, 8.9)
	_switch(Vector2i(1, 3), N, 0.75)


func _utility() -> void:
	var r := Room.UTILITY
	_floor_item("water_tank", r, Vector3(9.25, 0, 7.33), -90)   # plumbed in: stays put
	var sxf := _wall_item("scrubber", Vector2i(3, 3), S)
	scrubber = AirScrubber.new()
	scrubber.name = "AirScrubber"
	add_child(scrubber)
	scrubber.setup(_asm, sxf, r, _variant(r))
	var pxf := _wall_item("purifier", Vector2i(4, 3), E, -0.52)
	purifier = WaterPurifier.new()
	purifier.name = "WaterPurifier"
	add_child(purifier)
	purifier.setup(_asm, pxf, r, _variant(r))
	_wall_item("pipe_drop", Vector2i(4, 3), N, -0.35)
	_wall_item("vent", Vector2i(3, 3), W)
	_ceiling_lamp(r, 7.6, 7.0)
	_switch(Vector2i(4, 3), N, -0.8)


func _medbay() -> void:
	var r := Room.MEDBAY
	var bed := _against("cot", Vector2i(-1, 3), S, -0.2, 0.84, PI / 2)
	bed.on_tap = func(_by: Node) -> void: sleep_requested.emit(true)
	bunks.append(bed)
	_floor_item("iv_stand", r, Vector3(0.45, 0, 7.55))
	_against("med_cart", Vector2i(0, 3), E, 0.5, 0.45)
	_wall_item("med_cabinet", Vector2i(-1, 3), N, 0.0)
	var cab := Hotspot.make(self, Vector3(0.62, 0.78, 0.3), layout.wall_frame(Vector2i(-1, 3), N, 0.0) * Vector3(0.0, 1.55, 0.27))
	cab.on_interact = func(_by: Node) -> void:
		Hints.say("The medicine cabinet, long since emptied. Keep your medical supplies on the cart.")
	_basin(Vector2i(-1, 3), W, 0.5)
	_ceiling_lamp(r, 0.0, 7.0)
	_switch(Vector2i(-1, 3), N, 0.6)


func _bathroom() -> void:
	var r := Room.BATHROOM
	var txf := layout.wall_frame(Vector2i(5, 4), W, 0.0) * Transform3D(Basis(), Vector3(0.3, 0, GridLayout.HALF_WALL + 0.31))
	_asm.add("toilet", txf, r, _variant(r))
	layout.register("toilet", txf * KitLibrary.bounds("toilet"), r, "floor")
	var flush := Hotspot.make(self, Vector3(0.5, 0.5, 0.4), txf * Vector3(0, 0.55, -0.1), "point")
	toilet_flush = flush
	flush.on_interact = func(_by: Node) -> void:
		var got := Systems.draw_water(4.0)
		Hints.say("Flushed." if got >= 4.0 else "It gurgles: not enough water in the tank to flush.")
	_basin(Vector2i(5, 3), E, 0.6)
	_wall_item("mirror", Vector2i(5, 3), E, 0.6)
	var sxf := Transform3D(Basis(Vector3.UP, PI), Vector3(11.38, 0, 9.38))
	_asm.add("shower", sxf, r, _variant(r))
	layout.register("shower", sxf * KitLibrary.bounds("shower"), r, "floor")
	# The spray: a ring of thin streams fanning out a little from the rose.
	var head := KitLibrary.anchor("shower", "head")
	var water := Node3D.new()
	water.name = "ShowerSpray"
	water.visible = false
	add_child(water)
	for k in 9:
		var ang := TAU * k / 8.0
		var off := Vector3(cos(ang), 0, sin(ang)) * (0.05 if k < 8 else 0.0)
		var tilt := Basis.from_euler(Vector3(sin(ang), 0, -cos(ang)) * (0.09 if k < 8 else 0.0))
		var xf := sxf * Transform3D(tilt, head + off)
		var jet := _asm.add_dynamic("water_stream", xf, r, _variant(r))
		jet.transform = xf.scaled_local(Vector3(1.7, head.y - 0.08, 1.7))
		water.add_child(jet)
	var valve := Hotspot.make(self, Vector3(0.3, 0.3, 0.25), sxf * KitLibrary.anchor("shower", "valve"), "grip")
	shower_valve = valve
	valve.on_interact = func(_by: Node) -> void:
		if shower_water > 0.0:
			return
		var got := Systems.draw_water(6.0)
		if got < 1.0:
			Hints.say("The valve turns, but nothing comes out: the clean tank's empty.")
			return
		shower_water = 2.5
		water.visible = true
		Vitals.wounds = 0.0
		Hints.say("You wash the blood and grime off.")
		get_tree().create_timer(2.5, false).timeout.connect(func() -> void:
			water.visible = false
			shower_water = 0.0)
	_ceiling_lamp(r, 11.0, 8.0)


func _corridor() -> void:
	var r := Room.CORRIDOR
	_wall_lamp(Vector2i(2, 4), W, 0.0)
	_wall_item("pipe_run", Vector2i(2, 4), E)
	_switch(Vector2i(2, 4), W, -0.55)


func _hangar() -> void:
	var r := Room.HANGAR
	var truck := Transform3D(Basis(), Vector3(4.2, 0, 13.0))
	_asm.add("hangar_truck", truck, r, _variant(r))
	layout.register("hangar_truck", truck * KitLibrary.bounds("hangar_truck"), r, "floor")
	var t := Hotspot.make(self, Vector3(5.4, 2.7, 2.4), truck * Vector3(0, 1.3, 0))
	t.on_interact = func(_by: Node) -> void:
		Hints.say("A truck under a tarp, its tyres flat and its tank long dry. It isn't going anywhere.")
	var dxf := _wall_item("rollup_door", Vector2i(1, 7), S, -1.0)
	var d := Hotspot.make(self, Vector3(3.8, 3.8, 0.4), dxf * Vector3(0, 1.9, 0.3))
	d.on_interact = func(_by: Node) -> void:
		Hints.say("The vehicle door, buried under tons of earth. You'd need a bulldozer.")
	_against("rack", Vector2i(-1, 5), W, -0.4, 0.6)
	_against("rack", Vector2i(-1, 6), W, -0.6, 0.6)
	_against("rack", Vector2i(0, 5), N, 0.2, 0.6)
	_barrel(_floor_item("fuel_barrel", r, Vector3(9.5, 0, 10.55), -90), 25.0)
	_barrel(_floor_item("fuel_barrel", r, Vector3(9.5, 0, 11.25), -94), 0.0)
	_barrel(_floor_item("fuel_barrel", r, Vector3(9.5, 0, 11.95), -88), 0.0)
	_floor_item("pallet", r, Vector3(8.95, 0, 15.35))
	_floor_item("pallet", r, Vector3(7.6, 0, 15.3))
	_floor_item("crate_open", r, Vector3(9.3, 0, 13.6), 90)
	_floor_item("crate_open", r, Vector3(9.3, 0, 14.5), 90)
	_floor_item("crate_open", r, Vector3(0.2, 0, 15.3), 4)
	_floor_item("crate", r, Vector3(-1.2, 0, 15.3))
	_floor_item("crate_small", r, Vector3(1.1, 0, 15.45), 10)
	_floor_item("table", r, Vector3(7.3, 0, 10.9))
	for p: Vector2 in [Vector2(1.0, 11.6), Vector2(7.0, 11.6), Vector2(1.0, 14.4), Vector2(7.0, 14.4)]:
		var c := Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))
		var xf := Transform3D(Basis(), Vector3(p.x, layout.ceil_of(c), p.y))
		_asm.add("lamp_ceiling", xf, r, _variant(r), false)
		_add_lamp(r, xf * KitLibrary.anchor("lamp_ceiling", "bulb"), 3.4, 11.0, 0.06, 1.6)
	_wall_item("vent", Vector2i(4, 6), E)


# --------------------------------------------------------------------------- storage

## A fuel barrel: pour a full can in, or fill an empty can from its tap (both by
## flicking the can at it); tap it to knock and hear how full it is.
func _barrel(f: Furniture, litres: float) -> void:
	f.set_meta("litres", float(Game.barrels.get(f.uid, litres)))
	barrels.append(f)
	f.on_tap = func(_by: Node) -> void:
		var l: float = f.get_meta("litres")
		var how := "empty" if l < 1.0 else "almost empty" if l < 25.0 else "about a quarter full" if l < 75.0 \
			else "about half full" if l < 125.0 else "nearly full" if l < 185.0 else "full"
		Hints.say("You knock on the fuel barrel: it sounds %s." % how)
	f.on_accepts = func(id: String) -> bool: return id == "fuel_can" or id == "fuel_can_empty"
	f.on_use = func(id: String, pk: Pickup) -> bool:
		var l: float = f.get_meta("litres")
		if id == "fuel_can":
			if l + Systems.CAN_LITRES > BARREL_LITRES:
				Hints.say("The barrel's full.")
				return false
			f.set_meta("litres", l + Systems.CAN_LITRES)
			pk.set_item("fuel_can_empty")
			Hints.say("You empty the can into the barrel.")
			return true
		if l < Systems.CAN_LITRES:
			Hints.say("Not enough left in this barrel to fill a can.")
			return false
		f.set_meta("litres", l - Systems.CAN_LITRES)
		pk.set_item("fuel_can")
		Hints.say("You fill the can from the barrel's tap.")
		return true


## A locker: tap it to swing its door open or shut; things go on its shelves.
func _locker(f: Furniture) -> void:
	var hinge := Node3D.new()
	hinge.position = KitLibrary.anchor("locker_open", "hinge")
	f.add_child(hinge)
	var door := _asm.add_dynamic("locker_door", f.global_transform * Transform3D(Basis(), hinge.position), f.room, _variant(f.room))
	door.set_meta("piece", "locker_door")
	hinge.add_child(door)
	f.extra.append(hinge)
	lockers.append(f)
	f.set_meta("open", false)
	f.on_tap = func(_by: Node) -> void:
		var open: bool = not f.get_meta("open")
		f.set_meta("open", open)
		var tw := f.create_tween()
		tw.tween_property(hinge, "rotation:y", -1.9 if open else 0.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _basin(c: Vector2i, side: int, along: float) -> void:
	var room := layout.room_of(c)
	var xf := _wall_item("sink", c, side, along, room)
	var b := Basin.new()
	add_child(b)
	b.setup(_asm, xf, room, _variant(room))
	basins.append(b)


func _airlock() -> void:
	var r := Room.AIRLOCK
	# Doors at both ends: the airlock keeps its floor clear, fittings only.
	_wall_lamp(Vector2i(2, 0), E, -0.3)
	_switch(Vector2i(2, 0), E, 0.7)


## The inner door opens and shuts with its wheel (Stage 4 makes that a turning gesture);
## the one on the landing leads outside: for now, straight into a derelict.
func _blast_doors() -> void:
	for d: Dictionary in layout.blast_doors:
		var door := BlastDoor.new()
		add_child(door)
		door.setup(_asm, d.xf, d.room, d.variant, d.other)
		if d.other < 0:
			door.mode = "exit"
			door.exit_requested.connect(func() -> void: travel.emit("derelict"))
		doors.append(door)
		wheels.append_array(door.wheels)


## The loose items: where you left them, or (first visit of a new game) the starting
## supplies laid out on the workshop shelves, left to right, eye level first.
func _restore_items() -> void:
	if Game.home_built:
		for it: Dictionary in Game.home_items:
			var xf := Game.array_to_xf(it.xf)
			var r := room_at(xf.origin)
			_stash_item(it.id, xf, r if r >= 0 else Room.COMMON)
		return
	Game.home_built = true
	var ids: Array = Game.START_SUPPLIES.keys()
	ids.sort()
	var queue: Array[String] = []
	for id: String in ids:
		for k in int(Game.START_SUPPLIES[id]):
			queue.append(id)
	var room := Room.WORKSHOP
	for shelf: Furniture in _stash_shelves:
		for y: float in SHELF_LEVELS:
			var x := -0.44
			while not queue.is_empty():
				var b := KitLibrary.bounds(Items.piece(queue[0]))
				var w := maxf(b.size.x, 0.06)
				if x + w > 0.45:
					break
				var at := shelf.transform * Transform3D(Basis(), Vector3(x + w * 0.5 - b.get_center().x, y + 0.017, 0.02 - b.get_center().z))
				_stash_item(queue.pop_front(), at, room)
				x += w + 0.035
	var i := 0
	while not queue.is_empty():
		_stash_item(queue.pop_front(), Transform3D(Basis(), Vector3(2.6 + (i % 6) * 0.3, 0.0, 6.9 - (i / 6) * 0.3)), room)
		i += 1


func _stash_item(id: String, xf: Transform3D, room: int) -> void:
	var pk := Pickup.new()
	pk.name = "Item_%s_%d" % [id, stash_items.size()]
	pk.setup(_asm, xf, room, _variant(room), id)
	add_child(pk)
	stash_items.append(pk)


## Remember the bunker as it is now (loose items, furniture, barrels) in Game, before you
## leave it or save.
func record_state() -> void:
	Game.home_items.clear()
	for pk: Pickup in find_children("*", "Pickup", true, false):
		if is_instance_valid(pk) and not pk.consuming and not pk.is_queued_for_deletion():
			Game.home_items.append({"id": pk.item_id, "xf": Game.xf_to_array(pk.global_transform)})
	Game.furniture.clear()
	for f: Furniture in furniture:
		Game.furniture[f.uid] = Game.xf_to_array(f.global_transform)
	Game.barrels.clear()
	for f: Furniture in barrels:
		Game.barrels[f.uid] = f.get_meta("litres")
	Game.home_built = true


## An item made now (taking off the gas mask puts it in your hand), lit like the rest.
func spawn_item(id: String, xf: Transform3D) -> Pickup:
	var asm := KitAssembler.new()
	var pk := Pickup.new()
	var room := room_at(xf.origin)
	pk.setup(asm, xf, maxi(room, 0), "clean", id)
	add_child(pk)
	asm.build_loose(_lamps, layout.ao, layout.sees)
	return pk


## The lights follow the power: out with it, sagging and stuttering on a flat battery.
func _process(delta: float) -> void:
	var m := 1.0
	if not Systems.powered:
		m = 0.0
	elif Systems.low_power():
		_flick_t -= delta
		if _flick_t <= 0.0:
			_flick_t = randf_range(0.04, 0.5)
			m = randf_range(0.15, 0.75) if randf() < 0.35 else randf_range(0.55, 0.8)
			lights.master = m
		return
	lights.master = move_toward(lights.master, m, delta * 3.0)


func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = FOG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
