class_name Viewmodel
extends Node3D
## Your arms: bare forearms with the shirt sleeves rolled up, a watch on the left wrist.
## A child of the player's camera, drawn in the world's own pass; their shaders squeeze
## their depth in front of everything (shaders/viewmodel.gdshaderinc), so they never clip
## into walls and cost no extra render pass. Placed in camera space every frame.
##
## Right hand: rests at the bottom of the screen and changes pose when you look at
## something you can use (aim). It reaches towards whatever you tap (reach) and follows
## your finger while you work a lever, wheel or bolt, or carry something (follow).
## Left hand: out of sight until you raise your wrist to read the watch (set_watch).
## Both bob as you walk, sway against your look and breathe.

signal watch_changed(up: bool)

const ARMS_SCENE := "res://assets/kit/body/body_arms.glb"
const META := "res://assets/kit/body/body_kit.json"
const ATLAS := "res://assets/kit/body/kit_body_clean.png"
const SKIN := "res://assets/kit/body/body_skin.png"
## Skin texels per metre = this x the world's (the pixel-size setting); the watch keeps
## the atlas' WATCH_SCALE (its face and badge are finer still: the kit's "fine" cells).
const SKIN_SCALE := 6.0
const WATCH_SCALE := 2.5
const FINGERS := ["index", "middle", "ring", "pinky"]

## Finger poses: curl (degrees) of joints 1-3 per finger (index, middle, ring, pinky),
## sideways spread per finger, thumb [swing under the palm, bend, tip], wrist bend.
const POSES := {
	"idle": {"fingers": [[18, 26, 14], [22, 30, 16], [27, 34, 18], [31, 38, 20]], "spread": [4, 0, -3, -7], "thumb": [10, 12, 10], "wrist": 0},
	"ready": {"fingers": [[8, 12, 8], [10, 14, 8], [13, 16, 10], [16, 18, 12]], "spread": [6, 1, -4, -10], "thumb": [4, 8, 6], "wrist": -6},
	"point": {"fingers": [[2, 3, 2], [80, 96, 58], [84, 100, 62], [86, 102, 64]], "spread": [3, 0, -2, -4], "thumb": [38, 32, 26], "wrist": -8},
	"grip": {"fingers": [[58, 70, 46], [62, 74, 48], [64, 76, 50], [66, 78, 52]], "spread": [0, 0, 0, -3], "thumb": [42, 24, 30], "wrist": 0},
	"pinch": {"fingers": [[38, 44, 28], [30, 36, 22], [44, 50, 28], [54, 58, 32]], "spread": [0, 0, -3, -6], "thumb": [38, 20, 20], "wrist": -4},
	"open": {"fingers": [[0, 2, 2], [0, 2, 2], [1, 3, 3], [2, 4, 4]], "spread": [8, 1, -6, -14], "thumb": [-4, 4, 0], "wrist": -24},
	"carry": {"fingers": [[40, 48, 32], [44, 50, 34], [48, 54, 36], [52, 56, 38]], "spread": [2, 0, -2, -5], "thumb": [30, 18, 16], "wrist": -4},
	"fist": {"fingers": [[86, 100, 70], [88, 102, 72], [88, 102, 72], [88, 100, 70]], "spread": [0, 0, 0, 0], "thumb": [48, 40, 34], "wrist": 0},
}

const R_REST_PALM := Vector3(0.175, -0.175, -0.375)   # camera space
const R_SHOULDER := Vector3(0.3, -0.48, 0.1)
const REACH_DEPTH := 0.4
const WATCH_AT := Vector3(-0.05, -0.085, -0.34)
const L_HIDDEN := Vector3(-0.2, -0.75, -0.2)

var cam: Camera3D
var player: Player
var light := Color(0.45, 0.42, 0.36)   # light where you stand; the level updates it
var watch_up := false
var dose := 0.0                        # dosimeter film darkening 0..1 (radiation, Stage 5)

var right: Arm
var left: Arm
var _aim := ""
var _reach_vp := Vector2.ZERO
var _reach_pose := "point"
var _reach_t := -1.0
var _follow := false
var _follow_vp := Vector2.ZERO
var _follow_pose := "grip"
var _follow_depth := REACH_DEPTH
var test_pose := ""            # tests only: hold this pose at test_vp
var test_vp := Vector2.ZERO
var _watch_w := 0.0
var _sway := Vector2.ZERO
var _bob := 0.0
var _t := 0.0
var _materials: Array[ShaderMaterial] = []
var _hour: Node3D
var _minute: Node3D
var _day: ShaderMaterial
var _film: ShaderMaterial
var _lume: ShaderMaterial
var _watch_c := Vector3.ZERO   # watch face centre, left arm space
var _act := ""                 # a little action of the body (cue()), and how far into it
var _act_t := 0.0
var _bandages: Array[MeshInstance3D] = []

## The body's own movements (cue()): the right palm goes to `at` (camera space), rolled
## `roll` degrees, in `pose`, for `time` seconds; `move` adds motion while it's there.
const ACTIONS := {
	"cough": {"at": Vector3(0.0, -0.13, -0.2), "roll": 75.0, "pose": "fist", "time": 1.4, "move": "jerk"},
	"growl": {"at": Vector3(0.06, -0.4, -0.26), "roll": 60.0, "pose": "open", "time": 1.7, "move": ""},
	"eat": {"at": Vector3(0.01, -0.13, -0.19), "roll": 55.0, "pose": "pinch", "time": 1.0, "move": "chew"},
	"drink": {"at": Vector3(0.01, -0.12, -0.19), "roll": 40.0, "pose": "carry", "time": 1.2, "move": "tip"},
	"pills": {"at": Vector3(0.01, -0.13, -0.19), "roll": 55.0, "pose": "pinch", "time": 0.8, "move": ""},
	"bandage": {"at": Vector3(0.02, -0.22, -0.3), "roll": 140.0, "pose": "open", "time": 1.8, "move": "wrap"},
	"treat": {"at": Vector3(0.02, -0.22, -0.3), "roll": 140.0, "pose": "open", "time": 1.4, "move": "wrap"},
	"mask": {"at": Vector3(0.0, 0.06, -0.14), "roll": 80.0, "pose": "grip", "time": 0.9, "move": ""},
	"filter": {"at": Vector3(0.03, -0.17, -0.17), "roll": 70.0, "pose": "grip", "time": 1.2, "move": "twist"},
}


class Arm:
	var root := Node3D.new()
	var skel: Skeleton3D
	var side := 1.0
	var xf := Transform3D()
	var bone := {}          # name -> index
	var rest := {}          # index -> Quaternion (local rest rotation)
	var global_rest := {}   # index -> Basis
	var cur := {}           # index -> Quaternion
	var pose := "idle"
	var palm := Vector3.ZERO   # palm centre, arm space

	func axis(i: int, arm_axis: Vector3) -> Vector3:
		return ((global_rest[i] as Basis).inverse() * arm_axis).normalized()


func setup(p: Player) -> void:
	player = p
	cam = p.camera
	if get_parent() != cam:
		if get_parent():
			get_parent().remove_child(self)
		cam.add_child(self)
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(META))
	var scene: Node = (load(ARMS_SCENE) as PackedScene).instantiate()
	right = _make_arm(scene, "r", meta)
	left = _make_arm(scene, "l", meta)
	scene.free()
	_add_watch(meta.arms.l)
	var wc: Array = meta.arms.l.watch_centre
	_watch_c = Vector3(wc[0], wc[1], wc[2])
	right.xf = _rest_right()
	left.xf = Transform3D(Basis(), L_HIDDEN)
	left.root.visible = false


func _make_arm(scene: Node, side: String, meta: Dictionary) -> Arm:
	var a := Arm.new()
	a.side = 1.0 if side == "r" else -1.0
	var rig: Node3D = scene.get_node("rig_" + side)
	rig.get_parent().remove_child(rig)
	rig.owner = null
	for n in rig.find_children("*", "", true, false):
		n.owner = null
	rig.transform = Transform3D.IDENTITY
	a.root.name = "Arm_" + side
	a.root.add_child(rig)
	# Swap the meshes before the arm enters the tree: a skinned mesh binds to its skeleton
	# on entering, and a mesh swapped in afterwards would render unskinned.
	for mi: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		mi.mesh = _with_density(mi.mesh as ArrayMesh, meta)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 0.5
		if mi.name.begins_with("bandage"):
			mi.visible = false
			if side == "r":   # the right forearm, where you can see it
				_bandages.append(mi)
	add_child(a.root)
	a.skel = rig.get_node("Skeleton3D")
	for i in a.skel.get_bone_count():
		a.bone[a.skel.get_bone_name(i)] = i
		a.rest[i] = a.skel.get_bone_rest(i).basis.get_rotation_quaternion()
		a.global_rest[i] = a.skel.get_bone_global_rest(i).basis.orthonormalized()
		a.cur[i] = a.rest[i]
	var palm: Array = meta.arms[side].palm
	a.palm = Vector3(palm[0], palm[1], palm[2])
	return a


## The imported skinned mesh again, with each vertex's texel density added and the hand
## materials on: the painted skin texture for the arm, the body atlas for the watch.
func _with_density(src: ArrayMesh, meta: Dictionary) -> ArrayMesh:
	var out := ArrayMesh.new()
	var atlas: Texture2D = load(ATLAS)
	var skin: Texture2D = load(SKIN)
	var skin_px := float(meta.skin.px)
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var mat := src.surface_get_material(s)
		var painted := mat != null and mat.resource_name == "arm_skin"
		var dens := MeshBuilder.uv_density(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_TEX_UV], arrays[Mesh.ARRAY_INDEX])
		if painted:
			for i in dens.size():
				dens[i] *= skin_px / MeshBuilder.ATLAS_PX
		else:
			KitLibrary.fine_detail(dens, arrays[Mesh.ARRAY_TEX_UV], meta.get("fine", []))
		# Density rides in UV2.y (UV2.x is the baked AO): the Compatibility renderer's
		# skinning drops custom vertex channels, but UVs survive.
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for i in dens.size():
			uv2[i].y = (dens[i].x + dens[i].y) * 0.5
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		var flags := 0
		if src.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/hands.gdshader")
		m.set_shader_parameter(&"albedo_tex", skin if painted else atlas)
		m.set_shader_parameter(&"painted_px", skin_px if painted else 0.0)
		m.set_shader_parameter(&"texel_scale", SKIN_SCALE if painted else WATCH_SCALE)
		m.set_shader_parameter(&"matcap_tex", MaterialLib.MATCAP)
		m.set_shader_parameter(&"metal", 1.0 if mat and mat.resource_name == "kit_metal" else 0.0)
		out.surface_set_material(s, m)
		_materials.append(m)
	return out


## Watch hands, the day number and the dosimeter film, on the left forearm bone.
func _add_watch(info: Dictionary) -> void:
	var att := BoneAttachment3D.new()
	att.bone_name = "forearm"
	left.skel.add_child(att)
	var bone_rest := left.skel.get_bone_global_rest(left.bone["forearm"])
	var c: Array = info.watch_centre
	# Dial frame: y out of the face, -z towards 12 o'clock (the little-finger side, -x).
	var dial := Node3D.new()
	dial.transform = bone_rest.affine_inverse() * Transform3D(
		Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0)), Vector3(c[0], c[1], c[2]))
	att.add_child(dial)
	_lume = ShaderMaterial.new()
	_lume.shader = preload("res://shaders/lume.gdshader")
	_lume.set_shader_parameter(&"colour", Vector3(0.09, 0.09, 0.1))   # blued-steel hands
	_hour = _watch_hand(dial, Vector3(0.0019, 0.0006, 0.0092), 0.0004)
	_minute = _watch_hand(dial, Vector3(0.0013, 0.0006, 0.0138), 0.0011)
	var hub := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.0012
	hm.bottom_radius = 0.0012
	hm.height = 0.0006
	hub.mesh = hm
	hub.position = Vector3(0, 0.0016, 0)
	hub.material_override = _lume
	dial.add_child(hub)
	# The day window at 3 o'clock.
	var day := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.0045, 0.0035)
	day.mesh = qm
	_day = ShaderMaterial.new()
	_day.shader = preload("res://shaders/watch_digits.gdshader")
	day.material_override = _day
	day.position = Vector3(0.0099, 0.0003, 0.0)
	day.rotation = Vector3(-PI / 2, 0, 0)
	dial.add_child(day)
	var w: Array = info.badge_window
	var film := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = float(info.badge_window_radius)
	fm.bottom_radius = fm.top_radius
	fm.height = 0.0004
	fm.radial_segments = 10
	film.mesh = fm
	film.transform = bone_rest.affine_inverse() * Transform3D(Basis(), Vector3(w[0], w[1], w[2]))
	_film = ShaderMaterial.new()
	_film.shader = preload("res://shaders/lume.gdshader")
	_film.set_shader_parameter(&"glow", 0.0)
	film.material_override = _film
	att.add_child(film)


func _watch_hand(dial: Node3D, size: Vector3, lift: float) -> Node3D:
	var pivot := Node3D.new()
	dial.add_child(pivot)
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = Vector3(0, lift + size.y * 0.5, -size.z * 0.5 + 0.0015)
	m.material_override = _lume
	pivot.add_child(m)
	return pivot


# ---------------------------------------------------------------------------- control

## What the centre of the view rests on: a hand pose name, or "" for nothing usable.
func aim(pose: String) -> void:
	_aim = pose


## Your body doing something by itself or with what you're using: a cough into your fist,
## a hand to your growling stomach, food or a bottle to your mouth, binding a cut on your
## forearm, the gas mask going on, a filter screwed in. See ACTIONS.
func cue(kind: String) -> void:
	if not ACTIONS.has(kind):
		return
	_act = kind
	_act_t = 0.0


## A quick reach towards a viewport pixel (a tap) with the given pose.
func reach(vp: Vector2, pose: String) -> void:
	_reach_vp = vp
	_reach_pose = pose
	_reach_t = 0.0


## Keep the hand on a viewport pixel (working a lever or wheel, carrying something).
func follow(vp: Vector2, pose: String, depth := REACH_DEPTH) -> void:
	_follow = true
	_follow_vp = vp
	_follow_pose = pose
	_follow_depth = depth


func unfollow() -> void:
	_follow = false


func set_watch(up: bool) -> void:
	if up == watch_up:
		return
	watch_up = up
	if up:
		left.root.visible = true
	watch_changed.emit(up)


## Look input, to sway the arms against it.
func look_kick(delta: Vector2) -> void:
	_sway = (_sway + delta * 0.00035).limit_length(0.06)


# ---------------------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if cam == null or player == null:
		return
	_t += delta
	_sway = _sway.lerp(Vector2.ZERO, 1.0 - exp(-delta * 6.0))
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	_bob += delta * speed * 6.2
	var walk := clampf(speed / 2.0, 0.0, 1.0)
	var bob := Vector3(sin(_bob) * 0.006, -absf(cos(_bob)) * 0.007, 0.0) * walk + Vector3(0, sin(_t * 1.6) * 0.0022, 0)
	var sway := Transform3D(Basis.from_euler(Vector3(_sway.y, _sway.x, 0.0)), bob)

	# Right arm: rest, aimed at something usable, reaching, or following a finger.
	var target := _rest_right()
	var pose := "idle"
	var k := 7.0
	if _aim != "":
		target = target.translated(Vector3(-0.012, 0.035, -0.02))
		pose = "ready" if _aim != "point" else "point"
	if test_pose != "":
		target = _hand_at(test_vp, REACH_DEPTH)
		pose = test_pose
	elif _follow:
		target = _hand_at(_follow_vp, _follow_depth)
		pose = _follow_pose
		k = 18.0
	elif _reach_t >= 0.0:
		_reach_t += delta / 0.34
		var w := sin(clampf(_reach_t, 0.0, 1.0) * PI)
		target = target.interpolate_with(_hand_at(_reach_vp, REACH_DEPTH), w)
		pose = _reach_pose
		k = 22.0
		if _reach_t >= 1.0:
			_reach_t = -1.0
	elif _act != "":
		var a: Dictionary = ACTIONS[_act]
		_act_t += delta
		var dur: float = a.time
		var w := clampf(_act_t / 0.25, 0.0, 1.0) * clampf((dur - _act_t) / 0.3, 0.0, 1.0)
		w = w * w * (3.0 - 2.0 * w)
		var at: Vector3 = a.at
		var roll: float = a.roll
		match a.move:
			"jerk":
				at += Vector3(0, absf(sin(_act_t * 22.0)) * 0.012, 0)
			"chew":
				at += Vector3(0, sin(_act_t * 14.0) * 0.006, 0)
			"tip":
				roll += sin(clampf(_act_t / dur, 0.0, 1.0) * PI) * 35.0
			"wrap":
				at += Vector3(cos(_act_t * 9.0) * 0.03, sin(_act_t * 9.0) * 0.025, 0)
			"twist":
				roll += sin(_act_t * 10.0) * 30.0
		target = target.interpolate_with(_arm_xf(right, at, R_SHOULDER, deg_to_rad(roll)), w)
		if w > 0.4:
			pose = a.pose
		k = 14.0
		if _act_t >= dur:
			_act = ""
	right.xf = right.xf.interpolate_with(target, 1.0 - exp(-delta * k))
	# Shaking hands: hunger, injury, bad air, sickness.
	var tremble := Vitals.hand_shake()
	if tremble > 0.0:
		var j := Vector3(sin(_t * 31.0) + sin(_t * 47.0) * 0.6, sin(_t * 37.0 + 1.0) + sin(_t * 53.0) * 0.5, 0.0)
		sway = sway.translated(j * 0.0028 * tremble).rotated_local(Vector3.FORWARD, sin(_t * 41.0) * 0.01 * tremble)
	right.root.transform = sway * right.xf
	_pose_hand(right, pose, delta)

	# Left arm: the watch.
	_watch_w = move_toward(_watch_w, 1.0 if watch_up else 0.0, delta / 0.38)
	if _watch_w > 0.0:
		var e := _watch_w * _watch_w * (3.0 - 2.0 * _watch_w)
		var hidden := _watch_xf().translated(Vector3(-0.05, -0.32, 0.12)).rotated_local(Vector3.FORWARD, 0.6)
		left.xf = hidden.interpolate_with(_watch_xf(), e)
		left.root.transform = sway * left.xf
		_pose_hand(left, "idle", delta)
		_update_watch()
	elif left.root.visible:
		left.root.visible = false

	# A lamp right overhead shouldn't blow the hands out.
	var lv := Vector3(light.r, light.g, light.b)
	var peak := maxf(lv.x, maxf(lv.y, lv.z))
	if peak > 0.85:
		lv *= 0.85 / peak
	var blood := Vitals.blood()
	for m in _materials:
		m.set_shader_parameter(&"hand_light", lv)
		m.set_shader_parameter(&"blood", blood)
	var bandaged := Vitals.bandage_h > 0.0
	for b in _bandages:
		b.visible = bandaged
	dose = Vitals.badge()
	if _lume:
		_lume.set_shader_parameter(&"hand_light", lv)
		_film.set_shader_parameter(&"hand_light", lv)
		_day.set_shader_parameter(&"hand_light", lv)


func _rest_right() -> Transform3D:
	return _arm_xf(right, R_REST_PALM, R_SHOULDER, deg_to_rad(28.0))


## Camera-space transform that puts `arm`'s palm at `palm_at`, the forearm coming from
## `shoulder`, rolled `roll` radians (palm turned inwards).
func _arm_xf(arm: Arm, palm_at: Vector3, shoulder: Vector3, roll: float) -> Transform3D:
	var fwd := (palm_at - shoulder).normalized()
	var z := -fwd
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x)
	var b := Basis(x, y, z).rotated(fwd, roll * arm.side)
	return Transform3D(b, palm_at - b * arm.palm)


## The right hand reaching for a viewport pixel, `depth` metres in front of the eye.
func _hand_at(vp: Vector2, depth: float) -> Transform3D:
	var dir := cam.project_local_ray_normal(vp)
	var p := dir * (depth / maxf(-dir.z, 0.2))
	p -= dir * 0.06
	return _arm_xf(right, p, R_SHOULDER, deg_to_rad(18.0))


## Left arm raised: the back of the wrist towards your eyes, 12 o'clock up.
func _watch_xf() -> Transform3D:
	var b := Basis(Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0))
	# Forearm rising from the lower left, the face tipped a little towards you.
	b = Basis(Vector3.FORWARD, deg_to_rad(-24.0)) * Basis(Vector3.RIGHT, deg_to_rad(-20.0)) \
		* Basis(Vector3.UP, deg_to_rad(-10.0)) * b
	return Transform3D(b, WATCH_AT - b * _watch_c)


func _update_watch() -> void:
	var mins := Game.clock_minutes()
	_minute.rotation.y = -fmod(mins, 60.0) / 60.0 * TAU
	_hour.rotation.y = -fmod(mins / 60.0, 12.0) / 12.0 * TAU
	_day.set_shader_parameter(&"day", Game.day % 100)
	var fresh := Color(0.86, 0.84, 0.76)
	var dark := Color(0.16, 0.12, 0.09)
	var c := fresh.lerp(dark, clampf(dose, 0.0, 1.0))
	_film.set_shader_parameter(&"colour", Vector3(c.r, c.g, c.b))


## Blend the fingers towards a named pose.
func _pose_hand(arm: Arm, pose_name: String, delta: float) -> void:
	arm.pose = pose_name
	var p: Dictionary = POSES.get(pose_name, POSES.idle)
	var k := 1.0 - exp(-delta * 16.0)
	var side := arm.side
	for f in 4:
		var name: String = FINGERS[f]
		var curls: Array = p.fingers[f]
		for j in 3:
			var i: int = arm.bone["%s_%d" % [name, j + 1]]
			var q: Quaternion = arm.rest[i] * Quaternion(arm.axis(i, Vector3.LEFT), deg_to_rad(curls[j]))
			if j == 0:
				q = arm.rest[i] * Quaternion(arm.axis(i, Vector3(0, side, 0)), deg_to_rad(p.spread[f])) \
					* Quaternion(arm.axis(i, Vector3.LEFT), deg_to_rad(curls[j]))
			arm.cur[i] = (arm.cur[i] as Quaternion).slerp(q, k)
			arm.skel.set_bone_pose_rotation(i, arm.cur[i])
	var th: Array = p.thumb
	var t1: int = arm.bone["thumb_1"]
	var tdir := (arm.global_rest[arm.bone["thumb_2"]] as Basis).y.normalized()
	var flex := tdir.cross(Vector3(side, -0.4, 0.0)).normalized()
	var tq: Quaternion = arm.rest[t1] * Quaternion(arm.axis(t1, Vector3(0, 0, side)), deg_to_rad(th[0]))
	arm.cur[t1] = (arm.cur[t1] as Quaternion).slerp(tq, k)
	arm.skel.set_bone_pose_rotation(t1, arm.cur[t1])
	for j in 2:
		var i: int = arm.bone["thumb_%d" % (j + 2)]
		var q: Quaternion = arm.rest[i] * Quaternion(arm.axis(i, flex), deg_to_rad(th[j + 1]))
		arm.cur[i] = (arm.cur[i] as Quaternion).slerp(q, k)
		arm.skel.set_bone_pose_rotation(i, arm.cur[i])
	var h: int = arm.bone["hand"]
	var hq: Quaternion = arm.rest[h] * Quaternion(arm.axis(h, Vector3.LEFT), deg_to_rad(p.get("wrist", 0)))
	arm.cur[h] = (arm.cur[h] as Quaternion).slerp(hq, k)
	arm.skel.set_bone_pose_rotation(h, arm.cur[h])
