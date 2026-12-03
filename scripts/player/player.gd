class_name Player
extends CharacterBody3D
## First-person body: capsule, head and camera, plus the flashlight. The flashlight isn't a
## Godot light: its position and aim go into global shader uniforms every frame and the
## PS2 shaders light the world with it.

const SPEED := 2.8            # m/s at full stick: a brisk, careful walk
const ACCEL := 9.0
const DECEL := 14.0
const GRAVITY := 9.8
const EYE_HEIGHT := 1.62
const LOOK_RAD_PER_UNIT := 0.0045   # radians per screen unit (1280x720 canvas) at sensitivity 1
const PITCH_LIMIT := deg_to_rad(82.0)
const PUSH_LAYER := 8          # loose physics items
const PUSH_RADIUS := 0.42      # a little wider than the capsule: you shove things with your feet
const PUSH_STRENGTH := 0.6

var move_input := Vector2.ZERO   # x = strafe right, y = forward, length <= 1
var speed_scale := 1.0           # wading through water slows you down
var yaw := 0.0
var pitch := 0.0
var flashlight_on := true

var head: Node3D
var camera: Camera3D

var _flash_aim := Vector3.FORWARD
var _push_query: PhysicsShapeQueryParameters3D
var _bob_phase := 0.0
var _bob_amount := 0.0


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(46.0)
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.75
	var shape := CollisionShape3D.new()
	shape.shape = cap
	shape.position.y = cap.height * 0.5
	add_child(shape)
	var feet := CylinderShape3D.new()
	feet.radius = PUSH_RADIUS
	feet.height = 1.0
	_push_query = PhysicsShapeQueryParameters3D.new()
	_push_query.shape = feet
	_push_query.collision_mask = PUSH_LAYER

	head = Node3D.new()
	head.name = "Head"
	head.position.y = EYE_HEIGHT
	add_child(head)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 58.0
	camera.near = 0.05   # shaders/viewmodel.gdshaderinc (VM_NEAR) squeezes your arms just past this
	camera.far = 40.0
	head.add_child(camera)
	camera.make_current()
	yaw = rotation.y
	_flash_aim = -global_transform.basis.z


## Turn by a swipe of `delta` screen units.
func look(delta: Vector2) -> void:
	var k: float = LOOK_RAD_PER_UNIT * float(Settings.get_value("look_sensitivity"))
	var inv := -1.0 if Settings.get_value("invert_look") else 1.0
	yaw -= delta.x * k
	pitch = clampf(pitch - delta.y * k * inv, -PITCH_LIMIT, PITCH_LIMIT)


func face(new_yaw: float, new_pitch := 0.0) -> void:
	yaw = new_yaw
	pitch = new_pitch
	rotation.y = yaw
	head.rotation.x = pitch
	_flash_aim = -camera.global_transform.basis.z


func _physics_process(delta: float) -> void:
	rotation.y = yaw
	var wish := global_transform.basis * Vector3(move_input.x, 0.0, -move_input.y)
	wish.y = 0.0
	var target := wish.limit_length(1.0) * SPEED * speed_scale
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var rate := ACCEL if target.length() > flat.length() else DECEL
	flat = flat.move_toward(target, rate * delta)
	velocity.x = flat.x
	velocity.z = flat.z
	if is_on_floor():
		velocity.y = -0.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	_shove_items()


## The body ignores loose items (so a tin can never trip you up); instead anything your
## legs walk into gets shoved along ahead and aside. Light things fly, heavy ones budge.
func _shove_items() -> void:
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var speed := flat.length()
	if speed < 0.25:
		return
	_push_query.transform = Transform3D(Basis(), global_position + Vector3(0, 0.5, 0))
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(_push_query, 8):
		var body := hit.collider as RigidBody3D
		if body == null or body.get("held"):
			continue
		var away := body.global_position - global_position
		away.y = 0.0
		var dir := (flat / speed * 0.6 + away.normalized() * 0.4).normalized()
		var want := speed * 1.15
		var have := body.linear_velocity.dot(dir)
		if have < want:
			body.apply_central_impulse(dir * (want - have) * minf(body.mass, 2.0) * PUSH_STRENGTH)


func _process(delta: float) -> void:
	rotation.y = yaw
	head.rotation.x = pitch
	var speed := Vector2(velocity.x, velocity.z).length()
	var moving := clampf(speed / SPEED, 0.0, 1.0)
	_bob_amount = lerpf(_bob_amount, moving, 1.0 - exp(-6.0 * delta))
	_bob_phase = fmod(_bob_phase + delta * TAU * 0.95 * moving, TAU * 2.0)
	camera.position = Vector3(sin(_bob_phase) * 0.014, absf(sin(_bob_phase)) * 0.028 - 0.014, 0.0) * _bob_amount
	camera.rotation.z = sin(_bob_phase) * 0.005 * _bob_amount
	_update_flashlight(delta)


func _update_flashlight(delta: float) -> void:
	var cam := camera.global_transform
	# The beam trails the view a little, like a torch held in a hand.
	var view := (-cam.basis.z).normalized()
	if _flash_aim.dot(view) < 0.2:
		_flash_aim = view  # after a teleport or snap turn
	else:
		_flash_aim = _flash_aim.lerp(view, 1.0 - exp(-13.0 * delta)).normalized()
	var origin := cam.origin + cam.basis * Vector3(0.17, -0.2, -0.1)
	var aim_point := cam.origin + _flash_aim * 6.0
	PS2.set_flashlight(origin, aim_point - origin, flashlight_on)
