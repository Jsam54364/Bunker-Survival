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
##    3              K   K   U   U          K  workshop / storage, U utility (water, air)
##
## Each room is one light group with a yellow switch by its door. Machinery rooms and the
## stairwell use the rusted variant of the kit; living rooms are kept clean.

signal travel(destination: String)
signal sleep_requested

enum Room { COMMON, DORM, GENERATOR, WORKSHOP, UTILITY, AIRLOCK, STAIRWELL }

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
var bunks: Array[Hotspot] = []
var stash_items: Array[Pickup] = []
var _flick_t := 0.0

var _asm: KitAssembler
var _lamps: Array = []
var _stash_shelves: Array[Transform3D] = []

const SHELF_LEVELS := [1.08, 0.6, 1.56, 0.12]   # eye level first (kit_bunker SHELF_LEVELS)


var build_msec := 0


## The air you breathe at home is the bunker's (Systems); no radiation gets in here.
func air_at(_p: Vector3) -> float:
	return Systems.air


func dose_rate_at(_p: Vector3) -> float:
	return 0.0


## Where you come to after blacking out: beside your bunk.
func bed_position() -> Vector3:
	return Vector3(10.6, 0.05, 2.9)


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
	_blast_doors()
	_lay_out_stash()
	_asm.build(self, _lamps, layout.ao, layout.sees)
	triangle_total += _asm.triangles
	draw_calls += _asm.draw_calls
	lights.set_flicker(Room.GENERATOR, 0.6)
	lights.set_flicker(Room.UTILITY, 0.35)
	lights.set_flicker(Room.STAIRWELL, 0.3)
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
	layout.add_room(Room.WORKSHOP, "Workshop", _rect(1, 3, 2, 3))
	layout.add_room(Room.UTILITY, "Utility room", _rect(3, 3, 4, 3), "rusted")
	layout.add_room(Room.AIRLOCK, "Airlock", [Vector2i(2, 0)])
	layout.add_room(Room.STAIRWELL, "Stairwell", [], "rusted")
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


## Furniture standing with its back against a wall.
func _against(piece: String, c: Vector2i, side: int, along: float, depth: float, turn := 0.0) -> Transform3D:
	var room := layout.room_of(c)
	var xf := layout.wall_frame(c, side, layout.floor_of(c)) * Transform3D(
		Basis(Vector3.UP, turn), Vector3(along, 0, GridLayout.HALF_WALL + depth * 0.5 + 0.01))
	layout.register(piece, _asm.add(piece, xf, room, _variant(room)), room, "floor")
	return xf


## Furniture anywhere on the floor.
func _floor_item(piece: String, room: int, pos: Vector3, yaw_deg := 0.0) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
	layout.register(piece, _asm.add(piece, xf, room, _variant(room)), room, "floor")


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
	_floor_item("crate_small", r, Vector3(3.7, 0.8, 5.42), 8)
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
	for xf: Transform3D in [_against("bunk", Vector2i(5, 1), E, 0.2, 0.95, -PI / 2),
			_against("bunk", Vector2i(4, 2), S, -0.3, 0.95, -PI / 2)]:
		# The lower bunk: tap it to sleep.
		# (a little proud of the bunk's own collision box so it's the first thing a tap meets)
		var bed := Hotspot.make(self, Vector3(1.25, 0.85, 2.08), Vector3.ZERO, "point")
		bed.transform = xf * Transform3D(Basis(), Vector3(0, 0.6, 0))
		bed.on_interact = func(_by: Node) -> void: sleep_requested.emit()
		bunks.append(bed)
	_against("locker", Vector2i(4, 1), N, 0.45, 0.5)
	_against("locker", Vector2i(4, 1), N, 0.97, 0.5)
	_floor_item("crate_small", r, Vector3(11.5, 0, 5.45), 4)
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
	_floor_item("drum", r, Vector3(-1.4, 0, 2.62))
	_floor_item("drum", r, Vector3(-0.75, 0, 2.62))
	_floor_item("drum", r, Vector3(-1.4, 0, 5.5))
	_wall_item("fuse_box", Vector2i(-1, 1), N)
	_pipe_line([Vector2i(-1, 1), Vector2i(0, 1)], N)
	_wall_item("pipe_drop", Vector2i(-1, 2), W)
	var panel_xf := _wall_item("gauge_panel", Vector2i(0, 2), S, 0.62)
	gauges = GaugePanel.new()
	gauges.name = "Gauges"
	gauges.setup(_asm, panel_xf, r, _variant(r))
	add_child(gauges)
	_ceiling_lamp(r, 0.9, 2.9)
	_switch(Vector2i(0, 1), E, 0.7)


func _workshop() -> void:
	var r := Room.WORKSHOP
	_against("workbench", Vector2i(1, 3), S, -0.15, 0.8)
	_stash_shelves.append(_against("shelf_empty", Vector2i(1, 3), N, -0.3, 0.45))
	_stash_shelves.append(_against("shelf_empty", Vector2i(2, 3), S, 0.4, 0.45))
	_floor_item("crate_small", r, Vector3(5.55, 0, 7.5), -12)
	_ceiling_lamp(r, 4.0, 7.0)
	_switch(Vector2i(1, 3), N, 0.75)


func _utility() -> void:
	var r := Room.UTILITY
	_floor_item("water_tank", r, Vector3(9.25, 0, 7.33), -90)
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


## What you keep at home, laid out on the workshop shelves: one real item per thing you
## have (Game.stash), left to right along each shelf, eye level first.
func _lay_out_stash() -> void:
	var ids: Array = Game.stash.keys()
	ids.sort()
	var queue: Array[String] = []
	for id: String in ids:
		for k in int(Game.stash[id]):
			queue.append(id)
	var room := Room.WORKSHOP
	for shelf: Transform3D in _stash_shelves:
		for y: float in SHELF_LEVELS:
			var x := -0.44
			while not queue.is_empty():
				var b := KitLibrary.bounds(Items.piece(queue[0]))
				var w := maxf(b.size.x, 0.06)
				if x + w > 0.45:
					break
				var at := shelf * Transform3D(Basis(), Vector3(x + w * 0.5 - b.get_center().x, y + 0.017, 0.02 - b.get_center().z))
				_stash_item(queue.pop_front(), at, room)
				x += w + 0.035
	# Whatever doesn't fit goes on the floor in front of the bench.
	var i := 0
	while not queue.is_empty():
		_stash_item(queue.pop_front(), Transform3D(Basis(), Vector3(2.6 + (i % 6) * 0.3, 0.0, 6.9 - (i / 6) * 0.3)), room)
		i += 1


func _stash_item(id: String, xf: Transform3D, room: int) -> void:
	var pk := Pickup.new()
	pk.name = "Stash_%s_%d" % [id, stash_items.size()]
	pk.setup(_asm, xf, room, _variant(room), id)
	pk.stash = true
	add_child(pk)
	stash_items.append(pk)


## An item made now (taking off the gas mask puts it in your hand), lit like the rest.
func spawn_item(id: String, xf: Transform3D) -> Pickup:
	var asm := KitAssembler.new()
	var pk := Pickup.new()
	var room := layout.room_of(Vector2i(floori(xf.origin.x / GridLayout.CELL), floori(xf.origin.z / GridLayout.CELL)))
	pk.setup(asm, xf, maxi(room, 0), "clean", id)
	pk.stash = Game.location == "home" and Game.stash.has(id)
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
