class_name GeneratorSet
extends Node3D
## The home bunker's diesel generator, the part you work by hand (its state lives in
## Systems):
##   pull-start   the yellow T-grip on the engine's front: put your finger on it and pull
##                it out hard (drag away from the engine). A cold engine may need a few
##                pulls; a dry tank never catches
##   stop switch  the yellow lever on the control box: flip it down to shut it off
##   filler cap   on the red day tank: use a full fuel can on the generator and it's
##                poured in (if a whole can fits); you keep the empty can
## Running, it shudders, its radiator fan spins and the gauges quiver.

const PULL_MAX := 0.55          # metres of cord
const PULL_CRANK := 0.38        # pull at least this far to turn it over

var body: MeshInstance3D
var fan: Node3D
var handle: Node3D
var cord: MeshInstance3D
var cap: Node3D
var stop: MachineSwitch
var hotspots: Array[Hotspot] = []
var tries := 0                  # failed pulls since it last ran
var pull := 0.0                 # how far the cord is out now
var cranks := 0                 # times it was turned over (tests)
var _rng: RandomNumberGenerator
var _last := Vector2.ZERO
var _cranked := false
var _pull_tween: Tween
var _fan_speed := 0.0
var _sputter := 0.0
var _t := 0.0
var _busy := false


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String) -> void:
	transform = xf
	_rng = Rng.stream("generator")
	body = asm.add_dynamic("generator", xf, room, variant)
	add_child(body)
	asm.add_collision("generator", xf)

	fan = Node3D.new()
	fan.position = KitLibrary.anchor("generator", "fan")
	add_child(fan)
	fan.add_child(asm.add_dynamic("gen_fan", xf * Transform3D(Basis(), fan.position), room, variant))

	var pull_at := KitLibrary.anchor("generator", "pull")
	handle = Node3D.new()
	handle.position = pull_at
	add_child(handle)
	handle.add_child(asm.add_dynamic("gen_handle", xf * Transform3D(Basis(), pull_at), room, variant))
	cord = asm.add_dynamic("gen_cord", xf * Transform3D(Basis(), pull_at), room, variant)
	cord.position = pull_at
	cord.scale = Vector3(1, 1, 0.001)
	add_child(cord)
	var h := Hotspot.make(handle, Vector3(0.2, 0.13, 0.14), Vector3(0, 0, 0.035), "grip")
	h.on_interact = func(_by: Node) -> void:
		_tug()
		Hints.say("The pull-start. Put your finger on the grip and pull it out hard.")
	h.on_begin = _pull_begin
	h.on_move = _pull_move
	h.on_end = _pull_end
	h.on_grip = func(cam: Camera3D) -> Vector2: return cam.unproject_position(handle.global_transform * Vector3(0, 0, 0.034))
	hotspots.append(h)

	var cap_at := KitLibrary.anchor("generator", "cap")
	cap = Node3D.new()
	cap.position = cap_at
	add_child(cap)
	cap.add_child(asm.add_dynamic("gen_cap", xf * Transform3D(Basis(), cap_at), room, variant))
	var tank := Hotspot.make(self, Vector3(0.56, 0.32, 0.42), Vector3(0.55, 0.96, 0.17), "point")
	tank.on_interact = func(_by: Node) -> void:
		Hints.say("The day tank's filler. Pick up a fuel can and flick it down here to pour it in.")
	hotspots.append(tank)

	stop = MachineSwitch.new()
	add_child(stop)
	var stop_xf := Transform3D(Basis(Vector3.UP, PI / 2), KitLibrary.anchor("generator", "stop"))   # faces +x
	stop.setup(asm, xf * stop_xf, room, variant, Systems.generator_running)
	stop.transform = stop_xf
	stop.guard = func(want_on: bool) -> bool:
		if want_on:
			Hints.say("Start it with the pull-start on the engine's front.")
			return false
		return true
	stop.toggled.connect(func(on: bool) -> void:
		if not on:
			Systems.set_generator(false)
			Hints.say("You shut the generator down."))
	hotspots.append(stop.hotspot)
	for hs in hotspots:
		hs.on_accepts = func(id: String) -> bool: return id == "fuel_can" or id == "fuel_can_empty"
		hs.on_use = _pour


func _process(delta: float) -> void:
	_t += delta
	var running := Systems.generator_running
	if stop.on != running:
		stop.set_on(running)
	_fan_speed = move_toward(_fan_speed, 26.0 if running else 0.0, delta * (14.0 if running else 6.0))
	fan.rotate_x(_fan_speed * delta)
	_sputter = maxf(_sputter - delta, 0.0)
	var shake := (0.0016 if running else 0.0) + _sputter * 0.006
	if shake > 0.0:
		body.position = Vector3(sin(_t * 151.0) * shake, sin(_t * 97.0 + 1.3) * shake * 0.6, cos(_t * 123.0) * shake * 0.5)
	else:
		body.position = Vector3.ZERO


# ---------------------------------------------------------------------------- pull-start

func _pull_begin(_cam: Camera3D, vp: Vector2) -> bool:
	if _busy:
		return false
	if _pull_tween:
		_pull_tween.kill()
	_last = vp
	_cranked = false
	return true


## The finger's motion along the cord's direction on screen draws the cord out.
func _pull_move(cam: Camera3D, vp: Vector2) -> void:
	var d := vp - _last
	_last = vp
	var a := global_transform * (KitLibrary.anchor("generator", "pull") + Vector3(0, 0, pull))
	var b := global_transform * (KitLibrary.anchor("generator", "pull") + Vector3(0, 0, pull + 0.05))
	var sd := cam.unproject_position(b) - cam.unproject_position(a)
	if sd.length_squared() < 0.25:
		sd = Vector2(0, 6)   # looking straight down the cord: pull down the screen
	_set_pull(clampf(pull + d.dot(sd) / sd.length_squared() * 0.05, 0.0, PULL_MAX))
	if pull >= PULL_CRANK and not _cranked:
		_cranked = true
		crank()


func _pull_end(_cam: Camera3D, _vp: Vector2, _moved: bool) -> void:
	_rewind()


func _set_pull(v: float) -> void:
	pull = v
	handle.position = KitLibrary.anchor("generator", "pull") + Vector3(0, 0, pull)
	cord.scale = Vector3(1, 1, maxf(pull, 0.001))


func _rewind() -> void:
	if _pull_tween:
		_pull_tween.kill()
	_pull_tween = create_tween()
	_pull_tween.tween_method(_set_pull, pull, 0.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _tug() -> void:
	if _pull_tween:
		_pull_tween.kill()
	_pull_tween = create_tween()
	_pull_tween.tween_method(_set_pull, 0.0, 0.06, 0.08)
	_pull_tween.tween_method(_set_pull, 0.06, 0.0, 0.12)


## The cord's been pulled: the engine turns over. Whether it catches is luck (better each
## try, as it warms), unless the tank is dry.
func crank() -> void:
	cranks += 1
	Input.vibrate_handheld(30)
	if Systems.generator_running:
		return
	_sputter = 0.35
	if Systems.fuel_l <= 0.0:
		Hints.say("It turns over but won't catch: the tank's dry.")
		return
	var chance := 0.4 + 0.22 * tries
	if _rng.randf() < chance:
		tries = 0
		_sputter = 1.0
		Systems.set_generator(true)
		Hints.say("It coughs, catches, and settles into a steady thump.")
	else:
		tries += 1
		Hints.say("It coughs but doesn't catch. Pull again.")


# ---------------------------------------------------------------------------- fuel

## A full fuel can used on the generator: unscrew the cap, pour, cap back on. You keep
## the empty can (fill it again from a barrel).
func _pour(id: String, pickup: Pickup) -> bool:
	if id != "fuel_can" or _busy:
		if id == "fuel_can_empty":
			Hints.say("That can's empty. Fill it from a fuel barrel.")
		return false
	if Systems.fuel_l + Systems.CAN_LITRES > Systems.FUEL_CAP + 0.01:
		Hints.say("The tank's too full for a whole can.")
		return false
	_busy = true
	pickup.set_item("fuel_can_empty")
	var tw := create_tween()
	tw.tween_property(cap, "position:y", cap.position.y + 0.05, 0.25)
	tw.parallel().tween_property(cap, "rotation:y", -4.0, 0.25)
	tw.tween_interval(1.0)
	tw.tween_callback(func() -> void: Systems.refuel(Systems.CAN_LITRES))
	tw.tween_property(cap, "position:y", cap.position.y, 0.25)
	tw.parallel().tween_property(cap, "rotation:y", 0.0, 0.25)
	tw.tween_callback(func() -> void: _busy = false)
	Hints.say("You pour the can into the day tank.")
	return true
