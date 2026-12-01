class_name TestRoom
extends Node3D
## Stage 1 test room: a 6 x 8 m bunker room with a doorway into a dark 7.7 m corridor that
## ends at a sealed blast door. Built in code to try the PS2 look (Stage 2 swaps in the
## Blender kit): baked lamp light and AO in vertex colours, the flashlight, fog, metal
## shine, glow sprites and blob shadows. The yellow switch by the door works the lamp.

const ROOM := AABB(Vector3(-3, 0, -4), Vector3(6, 3, 8))
const CORR := AABB(Vector3(-1, 0, -12), Vector3(2, 2.6, 7.7))
const DOOR_HALF := 0.7
const DOOR_H := 2.2
const WALL_T := 0.3
const LAMP_POS := Vector3(0, 2.74, 0)
const LAMP_LIGHT := Color(1.0, 0.8, 0.56)
const FOG_COLOR := Color(0.03, 0.034, 0.038)

var spawn_position := Vector3(0, 0.05, 2.6)
var spawn_yaw := 0.0
var lamp_on := true
var switch: LightSwitch
var triangle_total := 0

var _lamps: Array = []
var _occluders: Array = []
var _props: Array = []
var _builders := {}
var _bulb_mat: ShaderMaterial
var _halo_mat: ShaderMaterial
var _red_halo: ShaderMaterial
var _red_bulb: ShaderMaterial
var _rng: RandomNumberGenerator
var _power := 1.0
var _seq: Array = []
var _seq_t := 10.0
var _dip_in := 4.0
var _dip_left := 0.0
var _time := 0.0
var _collision: StaticBody3D


func _ready() -> void:
	_rng = Rng.stream("test_room")
	PS2.set_fog(FOG_COLOR, 5.0, 22.0)
	PS2.set_ambient(Color(0.16, 0.165, 0.17))
	PS2.set_lamp_power(1.0)
	_environment()

	_collision = StaticBody3D.new()
	_collision.name = "Collision"
	_collision.collision_layer = 1
	_collision.collision_mask = 0
	add_child(_collision)

	_lamps = [{"pos": LAMP_POS, "color": LAMP_LIGHT, "energy": 2.3, "range": 9.5}]
	var t := WALL_T
	_occluders = [
		AABB(Vector3(-3.3, 0, -4 - t), Vector3(3.3 - DOOR_HALF, 3, t)),
		AABB(Vector3(DOOR_HALF, 0, -4 - t), Vector3(3.3 - DOOR_HALF, 3, t)),
		AABB(Vector3(-DOOR_HALF, DOOR_H, -4 - t), Vector3(DOOR_HALF * 2, 3 - DOOR_H, t)),
	].map(func(b: AABB) -> AABB: return b.grow(-0.02))

	_build_shell()
	_build_props()
	_build_lamp()
	_build_blast_door()
	_commit()

	switch = LightSwitch.new()
	switch.name = "LightSwitch"
	switch.position = Vector3(-1.15, 1.3, ROOM.position.z)
	add_child(switch)
	switch.build(func(mb: MeshBuilder, xf: Transform3D) -> void: mb.bake(_lamps, _occluders, _ao, xf))
	switch.toggled.connect(set_lamp)


# --------------------------------------------------------------------------- building

func _b(tex: String, tint := Color.WHITE) -> MeshBuilder:
	var key := "%s|%s" % [tex, tint.to_html()]
	if not _builders.has(key):
		_builders[key] = {"mb": MeshBuilder.new(), "tex": tex, "tint": tint}
	return _builders[key].mb


func _solid(box: AABB) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	cs.shape = shape
	cs.position = box.get_center()
	_collision.add_child(cs)


func _build_shell() -> void:
	var floor_mb := _b("floor_concrete")
	var wall := _b("wall_paint")
	var ceil := _b("ceiling_concrete")
	var trim := _b("metal_olive")
	var x0 := ROOM.position.x
	var x1 := ROOM.end.x
	var z0 := ROOM.position.z
	var z1 := ROOM.end.z
	var h := ROOM.size.y

	floor_mb.flat(x0, z0, x1, z1, 0.0, Vector3.UP)
	ceil.flat(x0, z0, x1, z1, h, Vector3.DOWN)
	wall.wall(x1, z1, x0, z1, 0, h, Vector3.FORWARD, 2.0, 3.0, -x1)
	wall.wall(x1, z0, x1, z1, 0, h, Vector3.LEFT, 2.0, 3.0, z0)
	wall.wall(x0, z1, x0, z0, 0, h, Vector3.RIGHT, 2.0, 3.0, -z1)
	wall.wall(x0, z0, -DOOR_HALF, z0, 0, h, Vector3.BACK, 2.0, 3.0, x0)
	wall.wall(DOOR_HALF, z0, x1, z0, 0, h, Vector3.BACK, 2.0, 3.0, DOOR_HALF)
	wall.wall(-DOOR_HALF, z0, DOOR_HALF, z0, DOOR_H, h, Vector3.BACK, 2.0, 3.0, -DOOR_HALF)

	# Doorway: steel-lined opening through the 0.3 m wall, with a frame on the room side.
	var zb := z0 - WALL_T
	trim.wall(-DOOR_HALF, z0, -DOOR_HALF, zb, 0, DOOR_H, Vector3.RIGHT, 1.0, 1.0)
	trim.wall(DOOR_HALF, zb, DOOR_HALF, z0, 0, DOOR_H, Vector3.LEFT, 1.0, 1.0)
	trim.grid(Vector3(-DOOR_HALF, DOOR_H, zb), Vector3(DOOR_HALF * 2, 0, 0), Vector3(0, 0, WALL_T), Vector3.DOWN, Vector2(1, 1))
	floor_mb.flat(-DOOR_HALF, zb, DOOR_HALF, z0, 0.0, Vector3.UP)
	for s in [-1.0, 1.0]:
		trim.box(Vector3(s * (DOOR_HALF + 0.06), (DOOR_H + 0.12) * 0.5, z0 + 0.03), Vector3(0.12, DOOR_H + 0.12, 0.06))
	trim.box(Vector3(0, DOOR_H + 0.06, z0 + 0.03), Vector3(DOOR_HALF * 2, 0.12, 0.06))

	# Corridor.
	var cx0 := CORR.position.x
	var cx1 := CORR.end.x
	var cz0 := CORR.position.z
	var cz1 := CORR.end.z
	var ch := CORR.size.y
	floor_mb.flat(cx0, cz0, cx1, cz1, 0.0, Vector3.UP)
	ceil.flat(cx0, cz0, cx1, cz1, ch, Vector3.DOWN)
	wall.wall(cx0, cz1, cx0, cz0, 0, ch, Vector3.RIGHT, 2.0, 3.0, -cz1)
	wall.wall(cx1, cz0, cx1, cz1, 0, ch, Vector3.LEFT, 2.0, 3.0, cz0)
	wall.wall(cx1, cz1, DOOR_HALF, cz1, 0, ch, Vector3.FORWARD, 2.0, 3.0, -cx1)
	wall.wall(-DOOR_HALF, cz1, cx0, cz1, 0, ch, Vector3.FORWARD, 2.0, 3.0, DOOR_HALF)
	wall.wall(DOOR_HALF, cz1, -DOOR_HALF, cz1, DOOR_H, ch, Vector3.FORWARD, 2.0, 3.0, -DOOR_HALF)
	wall.wall(cx0, cz0, cx1, cz0, 2.4, ch, Vector3.BACK, 2.0, 3.0, cx0)

	# Collision: floor slab, outer walls, the doorway wall either side, corridor walls.
	_solid(AABB(Vector3(-3.5, -0.3, -12.5), Vector3(7, 0.3, 17)))
	_solid(AABB(Vector3(-3.3, 0, 4), Vector3(6.6, 3, 0.3)))
	_solid(AABB(Vector3(3, 0, -4.3), Vector3(0.3, 3, 8.6)))
	_solid(AABB(Vector3(-3.3, 0, -4.3), Vector3(0.3, 3, 8.6)))
	_solid(AABB(Vector3(-3.3, 0, -4.3), Vector3(3.3 - DOOR_HALF, 3, 0.3)))
	_solid(AABB(Vector3(DOOR_HALF, 0, -4.3), Vector3(3.3 - DOOR_HALF, 3, 0.3)))
	_solid(AABB(Vector3(-1.3, 0, -12.3), Vector3(0.3, 2.6, 8.0)))
	_solid(AABB(Vector3(1, 0, -12.3), Vector3(0.3, 2.6, 8.0)))
	_solid(AABB(Vector3(-1.3, 0, -12.3), Vector3(2.6, 2.6, 0.3)))


func _build_props() -> void:
	var olive := _b("metal_olive")
	var crate := _b("crate_wood")
	var pipe := _b("pipe_steel")
	var red := _b("pipe_steel", Color(0.95, 0.42, 0.34))
	var x0 := ROOM.position.x
	var x1 := ROOM.end.x

	# Two lockers against the west wall.
	for i in 2:
		var size := Vector3(0.5, 1.9, 0.54)
		var c := Vector3(x0 + 0.26, size.y * 0.5, -1.9 + i * 0.56)
		olive.box(c, size)
		_prop(AABB(c - size * 0.5, size), false)

	# Supply crates in the far corner. Seeded jitter: same seed, same pile.
	var crates := [
		[Vector3(2.25, 0.4, 2.7), 0.8, 0.12],
		[Vector3(2.3, 1.1, 2.62), 0.6, -0.3],
		[Vector3(1.3, 0.35, 3.25), 0.7, 0.4],
	]
	for c in crates:
		var s: float = c[1]
		var yaw: float = c[2] + _rng.randf_range(-0.08, 0.08)
		crate.box(c[0], Vector3(s, s, s), yaw)
		var box := AABB(c[0] - Vector3(s, s, s) * 0.5, Vector3(s, s, s))
		_prop(box, true, c[0].y - s * 0.5)

	# Pipe run along the east wall with brackets and a valve drop.
	pipe.tube(Vector3(x1 - 0.18, 2.55, -4), Vector3(x1 - 0.18, 2.55, 4), 0.07, 10)
	pipe.tube(Vector3(x1 - 0.34, 2.72, -4), Vector3(x1 - 0.34, 2.72, 4), 0.045, 8)
	for z in [-3.0, -1.0, 1.0, 3.0]:
		olive.box(Vector3(x1 - 0.21, 2.63, z), Vector3(0.42, 0.04, 0.07))
	pipe.tube(Vector3(x1 - 0.18, 2.55, 1.6), Vector3(x1 - 0.18, 1.3, 1.6), 0.05, 8)
	olive.box(Vector3(x1 - 0.18, 1.22, 1.6), Vector3(0.18, 0.18, 0.18))
	_ring(red, Vector3(x1 - 0.31, 1.22, 1.6), Vector3.RIGHT, 0.13, 0.016, 10)
	red.tube(Vector3(x1 - 0.31, 1.22, 1.6), Vector3(x1 - 0.27, 1.22, 1.6), 0.025, 6, 1.0, true)


func _prop(box: AABB, blob: bool, floor_y := 0.0) -> void:
	_props.append(box)
	_solid(box)
	if blob:
		var shadow := MaterialLib.blob_shadow(Vector2(box.size.x, box.size.z), true, 0.5)
		shadow.position = Vector3(box.get_center().x, floor_y + 0.012, box.get_center().z)
		add_child(shadow)


## A wheel rim made of short tubes, facing `axis`.
func _ring(mb: MeshBuilder, center: Vector3, axis: Vector3, radius: float, thick: float, segs: int) -> void:
	var a := axis.cross(Vector3.UP)
	if a.length() < 0.1:
		a = axis.cross(Vector3.RIGHT)
	a = a.normalized()
	var b := axis.cross(a).normalized()
	for i in segs:
		var t0 := TAU * i / segs
		var t1 := TAU * (i + 1) / segs
		mb.tube(center + (a * cos(t0) + b * sin(t0)) * radius, center + (a * cos(t1) + b * sin(t1)) * radius, thick, 5)
	for i in 3:
		var t := TAU * i / 3.0 + 0.4
		mb.tube(center, center + (a * cos(t) + b * sin(t)) * radius, thick * 0.7, 4)


func _build_lamp() -> void:
	var olive := _b("metal_olive")
	var dark := _b("pipe_steel", Color(0.45, 0.45, 0.45))
	var p := LAMP_POS
	olive.tube(Vector3(p.x, 3.0, p.z), Vector3(p.x, 2.9, p.z), 0.11, 10, 1.0, true)
	for i in 4:
		var a := TAU * i / 4.0 + PI / 4.0
		var o := Vector3(cos(a), 0, sin(a))
		olive.tube(p + Vector3(0, 0.16, 0) + o * 0.085, p + Vector3(0, -0.07, 0) + o * 0.06, 0.007, 4)
	olive.tube(p + Vector3(-0.06, -0.07, 0), p + Vector3(0.06, -0.07, 0), 0.007, 4)
	olive.tube(p + Vector3(0, -0.07, -0.06), p + Vector3(0, -0.07, 0.06), 0.007, 4)
	# Conduit from the lamp to the switch by the door.
	var sx := -1.15
	var zs := ROOM.position.z + 0.03
	dark.tube(Vector3(p.x, 2.97, p.z), Vector3(sx, 2.97, p.z), 0.014, 5)
	dark.tube(Vector3(sx, 2.97, p.z), Vector3(sx, 2.97, zs), 0.014, 5)
	dark.tube(Vector3(sx, 2.97, zs), Vector3(sx, 1.44, zs), 0.014, 5)

	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.055
	sphere.height = 0.13
	sphere.radial_segments = 8
	sphere.rings = 4
	bulb.mesh = sphere
	_bulb_mat = MaterialLib.emissive(Color(1.0, 0.9, 0.7))
	bulb.material_override = _bulb_mat
	bulb.position = p
	add_child(bulb)

	var halo := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	halo.mesh = quad
	_halo_mat = MaterialLib.halo(Color(1.0, 0.78, 0.5), 1.0)
	halo.material_override = _halo_mat
	halo.position = p
	halo.scale = Vector3.ONE * 1.3
	add_child(halo)


func _build_blast_door() -> void:
	var cz0 := CORR.position.z
	var door := _b("door_blast")
	var trim := _b("metal_olive")
	var red := _b("pipe_steel", Color(0.95, 0.42, 0.34))
	door.grid(Vector3(-1, 2.4, cz0), Vector3(2, 0, 0), Vector3(0, -2.4, 0), Vector3.BACK, Vector2(2, 2.4), Vector2.ZERO, 0.4)
	for s in [-1.0, 1.0]:
		trim.box(Vector3(s * 0.94, 1.25, cz0 + 0.06), Vector3(0.12, 2.5, 0.12))
	trim.box(Vector3(0, 2.44, cz0 + 0.06), Vector3(2.0, 0.12, 0.12))
	_ring(red, Vector3(0, 1.3, cz0 + 0.14), Vector3.BACK, 0.3, 0.024, 14)
	red.tube(Vector3(0, 1.3, cz0), Vector3(0, 1.3, cz0 + 0.16), 0.05, 8, 1.0, true)

	# A red standby lamp above the door: something behind it still has power.
	var lamp := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.06, 0.05)
	lamp.mesh = box
	_red_bulb = MaterialLib.emissive(Color(1.0, 0.16, 0.08))
	_red_bulb.set_shader_parameter(&"off_color", Color(0.15, 0.03, 0.02))
	lamp.material_override = _red_bulb
	lamp.position = Vector3(0.62, 2.5, cz0 + 0.04)
	add_child(lamp)
	var glow := MeshInstance3D.new()
	var quad := QuadMesh.new()
	glow.mesh = quad
	_red_halo = MaterialLib.halo(Color(1.0, 0.15, 0.06), 0.8)
	glow.material_override = _red_halo
	glow.position = lamp.position
	glow.scale = Vector3.ONE * 0.6
	add_child(glow)


func _commit() -> void:
	for key in _builders:
		var entry: Dictionary = _builders[key]
		var mb: MeshBuilder = entry.mb
		if mb.is_empty():
			continue
		mb.bake(_lamps, _occluders, _ao)
		var mi := MeshInstance3D.new()
		mi.name = String(entry.tex).to_pascal_case()
		mi.mesh = mb.commit()
		mi.material_override = MaterialLib.get_material(entry.tex, entry.tint)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		triangle_total += mb.triangle_count()


# --------------------------------------------------------------------------- ambient occlusion

func _ao(p: Vector3, n: Vector3) -> float:
	var occ := 1.0
	for space: AABB in [ROOM, CORR]:
		if not space.grow(0.06).has_point(p):
			continue
		var door_gap := absf(p.x) < DOOR_HALF - 0.05 and p.y < DOOR_H - 0.05
		occ *= _plane(p.y - space.position.y, n.y > 0.9)
		occ *= _plane(space.end.y - p.y, n.y < -0.9)
		occ *= _plane(p.x - space.position.x, n.x > 0.9)
		occ *= _plane(space.end.x - p.x, n.x < -0.9)
		occ *= 1.0 if (door_gap and space == ROOM) else _plane(p.z - space.position.z, n.z > 0.9)
		occ *= 1.0 if (door_gap and space == CORR) else _plane(space.end.z - p.z, n.z < -0.9)
	for box: AABB in _props:
		var d := _box_distance(box, p)
		if d > 0.005:
			occ *= 1.0 - 0.45 * exp(-d / 0.16)
	return clampf(occ, 0.18, 1.0)


static func _plane(d: float, own: bool) -> float:
	if d < 0.0 or (own and d < 0.02):
		return 1.0
	return 1.0 - 0.36 * exp(-d / 0.3)


static func _box_distance(b: AABB, p: Vector3) -> float:
	var q := Vector3(
		maxf(b.position.x - p.x, maxf(0.0, p.x - b.end.x)),
		maxf(b.position.y - p.y, maxf(0.0, p.y - b.end.y)),
		maxf(b.position.z - p.z, maxf(0.0, p.z - b.end.z)))
	return q.length()


# --------------------------------------------------------------------------- lamp

func set_lamp(on: bool) -> void:
	lamp_on = on
	_seq_t = 0.0
	# Switching on stutters before it catches; switching off is instant.
	_seq = [[0.0, 0.0], [0.07, 0.85], [0.11, 0.05], [0.24, 0.6], [0.29, 0.0], [0.46, 1.0]] if on else [[0.0, 0.0]]


func _process(delta: float) -> void:
	_time += delta
	_seq_t += delta
	var p := 1.0 if lamp_on else 0.0
	for step in _seq:
		if _seq_t >= step[0]:
			p = step[1]
	if lamp_on and _seq_t > 0.5:
		_dip_in -= delta
		if _dip_in <= 0.0:
			_dip_in = _rng.randf_range(3.0, 9.0)
			_dip_left = _rng.randf_range(0.04, 0.12)
		if _dip_left > 0.0:
			_dip_left -= delta
			p *= 0.55
		p *= 1.0 - 0.025 * (sin(_time * 37.0) * 0.5 + 0.5)
	if not is_equal_approx(p, _power):
		_power = p
		PS2.set_lamp_power(_power)
		_bulb_mat.set_shader_parameter(&"power", _power)
		_halo_mat.set_shader_parameter(&"intensity", _power)
	var blink := 1.0 if fmod(_time, 2.4) < 1.6 else 0.25
	_red_bulb.set_shader_parameter(&"power", blink)
	_red_halo.set_shader_parameter(&"intensity", 0.8 * blink)


func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = FOG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
