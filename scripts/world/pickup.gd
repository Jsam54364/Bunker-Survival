class_name Pickup
extends RigidBody3D
## A loose loot item, simulated as a real rigid body (Jolt). It settles where the generator
## put it, gets shoved when you walk into it, tumbles off ledges and knocks other items
## about. Tap it to take it. Hold a finger on it to pick it up in your hand: it follows your
## view until you let go (drop) or flick and let go (throw).
## Keycards and the logbook also catch the light with a small glint so they can be found
## in the dark.

const LAYER := 8          # physics items
const TAP_LAYER := 2      # what taps and holds look for
const DENSITY := 380.0    # kg per cubic metre of bounding box (tins and boxes are mostly air)
const CARRY_GAIN := 18.0  # how hard a held item is pulled to the hand point (1/s)
const CARRY_MAX_SPEED := 7.0
const CARRY_SNAP := 1.1   # once in hand, an item dragged further than this away is dropped

signal consumed

var item_id := ""
var held := false
## One of the things kept at home (Game.stash), laid out on the workshop shelves: a tap
## only names it (you pick it up to use it), and using it up takes it off the stash.
var stash := false
var consuming := false
var center_local := Vector3.ZERO   # middle of the item's box in its own space

var home_xf := Transform3D()     # where it was placed; it goes back here if it falls out of the world
var _leash := INF         # current drop distance while held
var _glint_mat: ShaderMaterial
var _t := 0.0


func _init() -> void:
	collision_layer = LAYER
	collision_mask = 1 | LAYER     # the world and each other; the player shoves them by hand
	continuous_cd = true           # keycards are 4 mm thick
	can_sleep = true
	linear_damp = 0.05
	angular_damp = 0.6
	var mat := PhysicsMaterial.new()
	mat.friction = 0.8
	mat.bounce = 0.08
	physics_material_override = mat


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String, id: String, glint := false) -> void:
	item_id = id
	transform = xf.translated(Vector3(0, 0.004, 0))
	home_xf = transform
	var piece := Items.piece(id)
	if asm:   # (tests spawn bare bodies)
		add_child(asm.add_dynamic(piece, xf, room, variant))
	var b := KitLibrary.bounds(piece)
	center_local = b.get_center()
	var size := Vector3(maxf(b.size.x, 0.02), maxf(b.size.y, 0.012), maxf(b.size.z, 0.02))
	var shape := CollisionShape3D.new()
	if absf(size.x - size.z) < 0.006 and size.y > size.x * 0.8:
		var cyl := CylinderShape3D.new()   # tins, bottles, batteries roll
		cyl.radius = size.x * 0.5
		cyl.height = size.y
		shape.shape = cyl
	else:
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
	shape.position = center_local
	add_child(shape)
	mass = clampf(size.x * size.y * size.z * DENSITY, 0.03, 12.0)
	# A tap volume a little bigger than the item, so small things are easy to hit with a thumb.
	var tap := Area3D.new()
	tap.name = "Tap"
	tap.collision_layer = TAP_LAYER
	tap.collision_mask = 0
	tap.monitoring = false
	var ts := CollisionShape3D.new()
	var tb := BoxShape3D.new()
	tb.size = Vector3(maxf(size.x + 0.06, 0.2), maxf(size.y + 0.06, 0.14), maxf(size.z + 0.06, 0.2))
	ts.shape = tb
	ts.position = center_local
	tap.add_child(ts)
	add_child(tap)
	if glint:
		var g := MeshInstance3D.new()
		g.mesh = QuadMesh.new()
		_glint_mat = MaterialLib.halo(Color(1.0, 0.95, 0.8), 0.0)
		_glint_mat.set_shader_parameter(&"pull", 0.05)
		g.material_override = _glint_mat
		g.position = center_local + Vector3(0, 0.05, 0)
		g.scale = Vector3.ONE * 0.35
		add_child(g)


func _ready() -> void:
	set_process(_glint_mat != null)


func _process(delta: float) -> void:
	_t += delta
	var pulse := maxf(0.0, sin(_t * 2.3)) ** 6.0
	_glint_mat.set_shader_parameter(&"intensity", 0.15 + 0.85 * pulse)


## Runs only while the body is awake, so sleeping items cost nothing.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if state.transform.origin.y < home_xf.origin.y - 4.0:   # slipped through something: put it back
		state.transform = home_xf
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO


func world_center() -> Vector3:
	return global_transform * center_local


## Take it in hand.
func grab() -> void:
	held = true
	_leash = INF
	gravity_scale = 0.0
	can_sleep = false
	sleeping = false
	angular_damp = 4.0


## Pull the held item towards the hand point. Returns false if it got snagged and left
## behind (you walked off and it's caught on a door or shelf): then it should be dropped.
## The leash starts at however far away the item was grabbed and tightens as it comes in.
func carry(hand: Vector3) -> bool:
	var to := hand - world_center()
	var d := to.length()
	if d > _leash:
		return false
	_leash = minf(_leash, maxf(d + 0.45, CARRY_SNAP))
	linear_velocity = (to * CARRY_GAIN).limit_length(CARRY_MAX_SPEED)
	return true


## Let go, optionally with a throw velocity added.
func release(throw := Vector3.ZERO) -> void:
	if not held:
		return
	held = false
	gravity_scale = 1.0
	can_sleep = true
	angular_damp = 0.6
	linear_velocity = linear_velocity.limit_length(2.0) + throw
	if throw != Vector3.ZERO:
		angular_velocity = Vector3(randf_range(-6, 6), randf_range(-3, 3), randf_range(-6, 6))


## How your hand shapes up when you look at this: a pinch for small things, both
## hands' worth of grip for heavy ones.
func hand_pose() -> String:
	return "carry" if mass > 1.2 else "pinch"


func interact(_by: Node) -> void:
	if consuming:
		return
	if stash:
		var how := "flick down to use it" if not Items.use_of(item_id).is_empty() or Items.machine_of(item_id) != "" else "it's for later"
		Hints.say("%s. Hold a finger on it to pick it up; %s." % [Items.display_name(item_id), how])
		return
	Game.add_item(item_id)
	var info: Dictionary = Items.DB.get(item_id, {})
	if info.get("objective", false):
		Hints.say("The bunker's logbook. That's what you came for. Head back to the entrance.", 4.5)
	else:
		Hints.say("Picked up: %s" % Items.display_name(item_id))
	held = false
	collision_layer = 0
	collision_mask = 0
	freeze = true
	var tw := create_tween().set_parallel()
	for c in get_children():
		if c is Area3D:
			(c as Area3D).collision_layer = 0
		elif c is MeshInstance3D:   # (a rigid body's own scale is owned by the physics)
			tw.tween_property(c, "scale", Vector3.ONE * 0.01, 0.15)
	tw.chain().tween_callback(queue_free)


## Used up: it stops being a physics object, glides to `to` (a world transform) over
## `seconds` (to your mouth, into a machine) and is gone. Kept-at-home items come off the
## stash.
func consume(to: Transform3D, seconds := 0.6) -> void:
	if consuming:
		return
	consuming = true
	held = false
	freeze = true
	collision_layer = 0
	collision_mask = 0
	if stash:
		Game.take_from_stash(item_id)
	var tw := create_tween()
	tw.tween_property(self, "global_transform", to, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(0.15)
	tw.tween_callback(func() -> void:
		consumed.emit()
		queue_free())
