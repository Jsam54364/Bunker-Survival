class_name DerelictBunker
extends Node3D
## A derelict bunker built from a DerelictGenerator plan: kit shell and dressing merged per
## room, lamps per power section (dark until a breaker is thrown), keycard doors, powered
## blast doors, rubble-blocked doorways, standing water, loot and containers. You arrive
## on the entrance landing; the exterior door there takes you home.

signal travel(destination: String)

const FOG_COLOR := Color(0.022, 0.025, 0.028)
const LAMP_LIGHT := Color(1.0, 0.82, 0.6)
const WATER_LEVEL := -0.03   # flooded rooms are sunk; their water is level with the doorways

var seed := 0
var plan: DerelictGenerator
var layout: GridLayout
var lights: LightGroups
var spawn_position := Vector3(1.0, 3.05, -1.2)
var spawn_yaw := PI
var triangle_total := 0
var draw_calls := 0
var build_msec := 0
var doors: Array = []        # BlastDoor / SwingDoor
var breaker_nodes: Array = []
var pickups: Array = []
var boxes: Array = []
var exit_door: BlastDoor

var _asm: KitAssembler
var _lamps: Array = []
var _rads: Array = []        # [{pos, room, strength}]
var _fog_air := 1.0          # the air the fog shows (eases towards where you are)
var _cut_cool := 0.0
var _cam: Camera3D
var _env: Environment
var _pending_water: Array = []
var _exit_armed := false


func _init(seed_value := 0) -> void:
	seed = seed_value


## Light where you stand, for your hands.
func light_at(p: Vector3) -> Color:
	var room := layout.room_of(Vector2i(floori(p.x / GridLayout.CELL), floori(p.z / GridLayout.CELL)))
	return MeshBuilder.light_probe(_lamps, p, room, layout.sees, lights)


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	plan = DerelictGenerator.new().generate(seed)
	layout = plan.layout
	PS2.set_fog(FOG_COLOR, 4.0, 19.0)
	PS2.set_ambient(Color(0.13, 0.135, 0.14))
	_environment()
	lights = LightGroups.new()
	lights.name = "Lights"
	add_child(lights)
	_asm = KitAssembler.new()
	layout.build_shell(_asm)
	var entrance_variant := layout.variant_of(plan.entrance)
	_asm.add("stairs", Transform3D(Basis(), Vector3(1, 0, 2)), plan.entrance, entrance_variant)
	_entrance_lamps()
	for p: Dictionary in plan.placements:
		_asm.add(p.piece, p.xf, p.room, layout.variant_of(p.room), p.collide)
	for l: Dictionary in plan.lamps:
		_ceiling_lamp(l.room, l.pos, l.broken)
	_water()
	_doors()
	_breakers()
	_containers()
	_loot()
	_hazards()
	_asm.build(self, _lamps, layout.ao, layout.sees)
	_bake_water()
	triangle_total += _asm.triangles
	draw_calls += _asm.draw_calls
	_power_up()
	build_msec = Time.get_ticks_msec() - t0
	print("Derelict %d: %d rooms, %d tris, %d draw calls, built in %d ms" % [
		seed, plan.rooms.size(), triangle_total, draw_calls, build_msec])


func _power_up() -> void:
	for s in plan.sections:
		lights.set_state(s, plan.powered[s])
		var decay := 0.0
		var n := 0
		for r: Dictionary in plan.rooms:
			if r.section == s:
				decay += r.decay
				n += 1
		lights.set_flicker(s, clampf(decay / maxi(n, 1), 0.1, 1.0))
	# The entrance runs on a weak emergency circuit.
	lights.set_level(0, 0.6)


# --------------------------------------------------------------------------- lamps

func _ceiling_lamp(room: int, pos: Vector3, broken: bool) -> void:
	var xf := Transform3D(Basis(), pos)
	_asm.add("lamp_ceiling", xf, room, layout.variant_of(room), false)
	var bulb_pos := xf * KitLibrary.anchor("lamp_ceiling", "bulb")
	_bulb(room, bulb_pos, 0.055, 1.2, 2.0, 8.5, broken)


func _entrance_lamps() -> void:
	var r := plan.entrance
	var specs := [[Vector2i(0, 1), GridLayout.W, 0.3, 0.0], [Vector2i(0, 0), GridLayout.E, 0.0, 3.0], [Vector2i(0, -1), GridLayout.W, 0.0, 3.0]]
	for s: Array in specs:
		var xf: Transform3D = layout.wall_frame(s[0], s[1], s[3]) * Transform3D(Basis(), Vector3(s[2], 0, 0))
		_asm.add("lamp_wall", xf, r, layout.variant_of(r), true)
		_bulb(r, xf * KitLibrary.anchor("lamp_wall", "bulb"), 0.04, 0.9, 1.4, 6.5, false)


func _bulb(room: int, pos: Vector3, radius: float, glow: float, energy: float, reach: float, broken: bool) -> void:
	var group := layout.group_of(room)
	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.4
	sphere.radial_segments = 8
	sphere.rings = 4
	bulb.mesh = sphere
	var bulb_mat := MaterialLib.emissive(Color(1.0, 0.9, 0.7), 0.0 if broken else 1.0)
	bulb.material_override = bulb_mat
	bulb.position = pos
	add_child(bulb)
	triangle_total += 32
	draw_calls += 1
	if broken:
		return
	_lamps.append({"pos": pos, "color": LAMP_LIGHT, "energy": energy, "range": reach, "group": group, "room": room})
	var halo := MeshInstance3D.new()
	halo.mesh = QuadMesh.new()
	var halo_mat := MaterialLib.halo(Color(1.0, 0.78, 0.5), 1.0)
	halo.material_override = halo_mat
	halo.position = pos
	halo.scale = Vector3.ONE * glow
	add_child(halo)
	lights.register(group, bulb_mat, halo_mat)
	draw_calls += 1


# --------------------------------------------------------------------------- water

func _water() -> void:
	for id: int in plan.water_rooms:
		var mb := MeshBuilder.new()
		for c: Vector2i in plan.rooms[id].cells:
			var x0 := c.x * GridLayout.CELL
			var z0 := c.y * GridLayout.CELL
			mb.flat_grid(Rect2(x0, z0, GridLayout.CELL, GridLayout.CELL), WATER_LEVEL, Rect2(0, 0, 1, 1), id)
		_asm_water(mb, id)


func _asm_water(mb: MeshBuilder, id: int) -> void:
	var node := MeshInstance3D.new()
	node.name = "Water_%d" % id
	add_child(node)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/water.gdshader")
	mat.set_shader_parameter(&"matcap_tex", MaterialLib.MATCAP)
	# Baked with the room's lamps once everything else is built.
	_pending_water.append({"node": node, "mb": mb, "mat": mat})
	var area := WaterVolume.new()
	area.setup(plan.rooms[id].cells, WATER_LEVEL, -float(layout.sunk.get(id, 0.0)), mat)
	add_child(area)



func _bake_water() -> void:
	for w: Dictionary in _pending_water:
		var mb: MeshBuilder = w.mb
		mb.bake(_lamps, layout.ao, layout.sees)
		(w.node as MeshInstance3D).mesh = mb.commit(w.mat)
		triangle_total += mb.triangle_count()
		draw_calls += 1


# --------------------------------------------------------------------------- doors

func _doors() -> void:
	for d: Dictionary in layout.blast_doors:
		var door := BlastDoor.new()
		add_child(door)
		door.setup(_asm, d.xf, d.room, d.variant, d.other)
		door.lights = lights
		if d.data.get("exit", false):
			door.mode = "exit"
			exit_door = door
			door.exit_requested.connect(_on_exit)
		elif d.type == "power":
			door.mode = "power"
			door.group = d.data.section
		doors.append(door)
	for d: Dictionary in layout.doorways:
		match d.type:
			"locked":
				var door := SwingDoor.new()
				door.setup(_asm, d.xf, d.room, d.variant, d.data.color)
				add_child(door)
				door.add_lamp(self, d.xf)
				doors.append(door)
			"blocked":
				_asm.add("rubble_doorway", d.xf, d.room, layout.variant_of(d.room))


func _on_exit() -> void:
	if Game.objective_done:
		travel.emit("home")
	else:
		Hints.say("Leaving without the logbook. Tap the wheel again to go home anyway.", 3.0)
		if _exit_armed:
			travel.emit("home")
		_exit_armed = true



func _breakers() -> void:
	for b: Dictionary in plan.breakers:
		var node := Breaker.new()
		node.setup(_asm, b.xf, b.room, layout.variant_of(b.room), b.section, lights)
		add_child(node)
		breaker_nodes.append(node)


func _containers() -> void:
	for c: Dictionary in plan.containers:
		_asm.add(c.piece, c.xf, c.room, layout.variant_of(c.room))
		var box := LootContainer.new()
		box.setup(_asm, c.xf, c.piece, c.room, layout.variant_of(c.room), c.contents)
		add_child(box)
		boxes.append(box)


func _loot() -> void:
	for l: Dictionary in plan.loot:
		var xf: Transform3D = l.xf
		var p := Pickup.new()
		p.setup(_asm, xf, l.room, layout.variant_of(l.room), l.item, l.glint)
		add_child(p)
		pickups.append(p)


# --------------------------------------------------------------------------- hazards

## Leaking drums give off radiation (falling off with distance, walls cutting most of it)
## and sit in a faintly glowing slick; torn sheet metal cuts you if you walk into it.
func _hazards() -> void:
	for h: Dictionary in plan.hazards:
		var xf: Transform3D = h.xf
		if h.kind == "rad":
			_rads.append({"pos": xf.origin + Vector3(0, 0.45, 0), "room": h.room, "strength": h.strength})
			var slick := _asm.add_dynamic("rad_slick", xf, h.room, layout.variant_of(h.room))
			slick.transform = xf
			slick.material_override = MaterialLib.emissive(Color(0.36, 0.58, 0.16), 0.22)
			add_child(slick)
			var glow := MeshInstance3D.new()
			glow.mesh = QuadMesh.new()
			var hm := MaterialLib.halo(Color(0.5, 0.9, 0.3), 0.35)
			hm.set_shader_parameter(&"pull", 0.1)
			glow.material_override = hm
			glow.position = xf * Vector3(0.25, 0.15, 0.15)
			glow.scale = Vector3.ONE * 1.4
			add_child(glow)
		elif h.kind == "jagged":
			var area := Area3D.new()
			area.collision_layer = 0
			area.collision_mask = 4   # you
			var shape := CollisionShape3D.new()
			var b := BoxShape3D.new()
			b.size = Vector3(1.05, 1.0, 0.85)
			shape.shape = b
			shape.position = Vector3(0, 0.5, 0.3)
			area.add_child(shape)
			area.transform = xf
			add_child(area)
			var depth: float = h.strength
			area.body_entered.connect(func(body: Node3D) -> void:
				if body is Player and _cut_cool <= 0.0 and Vector2(body.velocity.x, body.velocity.z).length() > 0.4:
					_cut_cool = 2.5
					Vitals.cut(depth)
					Hints.say("You catch your arm on the torn metal. It's bleeding."))


## The air where you stand: the room's.
func air_at(p: Vector3) -> float:
	var r := layout.room_of(Vector2i(floori(p.x / GridLayout.CELL), floori(p.z / GridLayout.CELL)))
	return float(plan.rooms[r].air) if r >= 0 else 1.0


## Radiation (rad an hour) where you stand.
func dose_rate_at(p: Vector3) -> float:
	if _rads.is_empty():
		return 0.0
	var r := layout.room_of(Vector2i(floori(p.x / GridLayout.CELL), floori(p.z / GridLayout.CELL)))
	var total := 0.0
	for s: Dictionary in _rads:
		var d2 := maxf(p.distance_squared_to(s.pos), 0.35)
		total += float(s.strength) / d2 * (1.0 if s.room == r else 0.12)
	return total


## An item made now (taking off the gas mask), lit like the rest.
func spawn_item(id: String, xf: Transform3D) -> Pickup:
	var asm := KitAssembler.new()
	var pk := Pickup.new()
	var r := layout.room_of(Vector2i(floori(xf.origin.x / GridLayout.CELL), floori(xf.origin.z / GridLayout.CELL)))
	pk.setup(asm, xf, maxi(r, 0), "clean", id)
	add_child(pk)
	asm.build_loose(_lamps, layout.ao, layout.sees)
	pickups.append(pk)
	return pk


## Foul air shows: the fog thickens and turns a sickly green-brown as you walk in.
func _process(delta: float) -> void:
	_cut_cool = maxf(_cut_cool - delta, 0.0)
	if _cam == null:
		_cam = get_viewport().get_camera_3d()
		if _cam == null:
			return
	var want := air_at(_cam.global_position)
	if absf(want - _fog_air) < 0.002:
		return
	_fog_air = move_toward(_fog_air, want, delta * 0.6)
	var foul := clampf((1.0 - _fog_air) / 0.75, 0.0, 1.0)
	var fc := FOG_COLOR.lerp(Color(0.085, 0.095, 0.05), foul)
	PS2.set_fog(fc, lerpf(4.0, 0.6, foul), lerpf(19.0, 9.0, foul))
	if _env:
		_env.background_color = fc


func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = FOG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
