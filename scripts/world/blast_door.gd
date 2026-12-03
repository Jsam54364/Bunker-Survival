class_name BlastDoor
extends Node3D
## A blast door in its frame. The leaf swings on a hinge at the frame's left edge into the
## owner's side; the yellow hand-wheel works it: turn it by circling your finger round it
## (about one full turn, in as many strokes as you like). A tap only budges it.
##   mode "open":  opens and closes freely
##   mode "power": needs its light/power group switched on (a breaker somewhere)
##   mode "exit":  leads outside; using it asks to leave (exit_requested)

signal exit_requested
signal toggled(open: bool)

const HINGE_X := -0.68
const OPEN_ANGLE := deg_to_rad(-92.0)

var mode := "open"
var group := -1
var lights: LightGroups
var is_open := false
var leaf_pivot: Node3D
var leaf: MeshInstance3D
var wheels: Array = []
var _tween: Tween
var _turned := 0.0          # radians turned towards working the door
var _wheel_at := 0.0        # wheel angle when this turn started
var _last_turn := 0.0
var _clock := 0.0
var _told_no_power := false

const TURN_TO_WORK := TAU * 0.9
const STALE_TURN := 3.0     # seconds without turning and the progress is forgotten


## xf = the frame's wall frame; other_room < 0 means nothing behind it (no back wheel).
func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String, other_room: int) -> void:
	transform = xf
	leaf_pivot = Node3D.new()
	leaf_pivot.name = "Hinge"
	leaf_pivot.position = Vector3(HINGE_X, 0, 0)
	add_child(leaf_pivot)
	var leaf_local := Transform3D(Basis(), Vector3(-HINGE_X, 0, 0))
	leaf = asm.add_dynamic("blast_leaf", xf, room, variant)
	leaf.transform = leaf_local
	leaf_pivot.add_child(leaf)
	var body := AnimatableBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.sync_to_physics = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.34, 2.34, 0.14)
	shape.shape = box
	shape.position = Vector3(0, 1.17, 0)
	body.add_child(shape)
	leaf.add_child(body)
	var front := KitLibrary.anchor("blast_leaf", "wheel_front")
	var sides := [Transform3D(Basis(), front)]
	if other_room >= 0:
		sides.append(Transform3D(Basis(Vector3.UP, PI), Vector3(front.x, front.y, -front.z)))
	for local: Transform3D in sides:
		var wheel := BlastWheel.new()
		wheel.transform = local
		wheel.setup(asm.add_dynamic("blast_wheel", xf * local, room, variant))
		wheel.door = self
		leaf.add_child(wheel)
		wheels.append(wheel)


func _process(delta: float) -> void:
	_clock += delta
	if _turned != 0.0 and _clock - _last_turn > STALE_TURN and not busy():
		_turned = 0.0


## Whether you can see past it (RoomCuller): open, opening, or turned off its seal.
func see_through() -> bool:
	return is_open or busy() or absf(leaf_pivot.rotation.y) > 0.005


func busy() -> bool:
	return _tween != null and _tween.is_running()


func powered() -> bool:
	return mode != "power" or (lights != null and lights.is_on(group))


## A wheel turned by hand by `amount` radians (either way round counts).
func turn(amount: float) -> void:
	if busy():
		return
	if _turned == 0.0:
		_wheel_at = wheels[0].wheel.rotation.z if not wheels.is_empty() else 0.0
	_last_turn = _clock
	if not powered():
		_turned = clampf(_turned + amount, -0.25, 0.25)   # it barely gives
		_set_wheels(_wheel_at + _turned)
		if absf(_turned) >= 0.24 and not _told_no_power:
			_told_no_power = true
			Hints.say("It won't budge. The door's motor has no power.")
		return
	_turned += amount
	_set_wheels(_wheel_at + _turned)
	if absf(_turned) >= TURN_TO_WORK:
		_turned = 0.0
		Input.vibrate_handheld(30)
		use()


## Finger lifted: an unpowered wheel springs back.
func end_turn() -> void:
	if not powered() and _turned != 0.0:
		for w: BlastWheel in wheels:
			w.settle(_wheel_at)
		_turned = 0.0


func _set_wheels(angle: float) -> void:
	for w: BlastWheel in wheels:
		w.wheel.rotation.z = angle


## A tap on the wheel: it moves a little; the hint says how to work it.
func nudge() -> void:
	for w: BlastWheel in wheels:
		w.budge()
	if not powered():
		Hints.say("It won't budge. The door's motor has no power.")
	else:
		Hints.say("Turn the wheel: circle your finger round it.")


func use() -> void:
	match mode:
		"exit":
			_spin(1.0)
			exit_requested.emit()
		"power":
			if lights and lights.is_on(group):
				toggle()
			else:
				for w: BlastWheel in wheels:
					w.budge()
				Hints.say("It won't budge. The door's motor has no power.")
		_:
			toggle()


func toggle() -> void:
	set_open(not is_open)


func set_open(value: bool, animate := true) -> void:
	is_open = value
	if _tween:
		_tween.kill()
	var target := OPEN_ANGLE if is_open else 0.0
	if not animate or not is_inside_tree():
		leaf_pivot.rotation.y = target
		return
	_spin(1.5 if is_open else -1.5)
	_tween = create_tween()
	_tween.tween_interval(0.45)
	_tween.tween_property(leaf_pivot, "rotation:y", target, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	toggled.emit(is_open)


func _spin(turns: float) -> void:
	for w: BlastWheel in wheels:
		w.spin(turns)
