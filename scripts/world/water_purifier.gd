class_name WaterPurifier
extends Node3D
## The water purifier on the utility room wall (its state lives in Systems): a toggle
## switch and status lamp, the filter canister underneath (flick a new purifier filter down
## at it to swap it; purification tablets do a batch by hand), and the tap over the basin:
## tap it to drink from the clean tank.

const GULP := 0.5        # litres a drink takes from the tank
const QUENCH := 0.7      # thirst a litre puts right

var canister: Node3D
var tap: Node3D
var stream: MeshInstance3D
var switch: MachineSwitch
var lamp: StatusLamp
var hotspots: Array[Hotspot] = []
var drinks := 0
var _busy := false


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String) -> void:
	transform = xf
	canister = Node3D.new()
	canister.position = KitLibrary.anchor("purifier", "canister")
	add_child(canister)
	canister.add_child(asm.add_dynamic("purifier_canister", xf * Transform3D(Basis(), canister.position), room, variant))
	var c := Hotspot.make(canister, Vector3(0.16, 0.32, 0.16), Vector3(0, -0.15, 0), "grip")
	c.on_interact = func(_by: Node) -> void:
		Hints.say("The filter canister. Pick up a purifier filter and flick it down here to change it.")
	hotspots.append(c)

	tap = Node3D.new()
	tap.position = KitLibrary.anchor("purifier", "tap")
	add_child(tap)
	tap.add_child(asm.add_dynamic("purifier_tap", xf * Transform3D(Basis(), tap.position), room, variant))
	var spout := KitLibrary.anchor("purifier", "spout")
	stream = asm.add_dynamic("water_stream", xf * Transform3D(Basis(), spout), room, variant)
	stream.position = spout
	stream.scale = Vector3(1, spout.y - KitLibrary.anchor("purifier", "basin").y, 1)
	stream.visible = false
	add_child(stream)
	var t := Hotspot.make(self, Vector3(0.2, 0.24, 0.2), tap.position + Vector3(0, -0.07, 0), "pinch")
	t.on_interact = func(_by: Node) -> void: drink()
	hotspots.append(t)
	var body := Hotspot.make(self, Vector3(0.52, 0.36, 0.08), Vector3(0, KitLibrary.anchor("purifier", "switch").y - 0.06, 0.4), "point")
	body.on_interact = func(_by: Node) -> void:
		Hints.say("The water purifier: with power and a good filter it fills the clean tank from the cistern.")
	hotspots.append(body)

	switch = MachineSwitch.new()
	add_child(switch)
	var sw_at := KitLibrary.anchor("purifier", "switch")
	switch.setup(asm, xf * Transform3D(Basis(), sw_at), room, variant, Systems.purifier_on)
	switch.transform = Transform3D(Basis(), sw_at)
	switch.toggled.connect(func(on: bool) -> void: Systems.purifier_on = on)
	hotspots.append(switch.hotspot)
	lamp = StatusLamp.new()
	add_child(lamp)
	var lamp_at := KitLibrary.anchor("purifier", "lamp")
	lamp.setup(asm, xf * Transform3D(Basis(), lamp_at), room, variant)
	lamp.transform = Transform3D(Basis(), lamp_at)
	for hs in hotspots:
		hs.on_accepts = func(id: String) -> bool: return id == "purifier_filter" or id == "purification_tabs"
		hs.on_use = _use


func _process(_delta: float) -> void:
	if switch.on != Systems.purifier_on:
		switch.set_on(Systems.purifier_on)
	if not (Systems.purifier_on and Systems.powered):
		lamp.state = "off"
	elif Systems.purifier_life < Systems.PURIFIER_FILTER * 0.15:
		lamp.state = "warn"
	elif Systems.purifier_working():
		lamp.state = "ok"
	else:
		lamp.state = "idle"   # on, but the tank's full or the cistern's dry


## Turn the tap, cup your hand, drink.
func drink() -> void:
	if _busy:
		return
	_busy = true
	var got := Systems.draw_water(GULP)
	var tw := create_tween()
	tw.tween_property(tap, "rotation:y", -PI / 2, 0.15)
	tw.tween_callback(func() -> void: stream.visible = got > 0.0)
	tw.tween_interval(0.25 + got * 2.0)
	tw.tween_callback(func() -> void:
		stream.visible = false
		Vitals.thirst = minf(Vitals.thirst + got * QUENCH, 1.0))
	tw.tween_property(tap, "rotation:y", 0.0, 0.2)
	tw.tween_callback(func() -> void: _busy = false)
	if got <= 0.0:
		Hints.say("Nothing comes out: the clean tank's empty.")
	else:
		drinks += 1
		Hints.say("You drink from the tap." if got >= GULP else "A last trickle: the clean tank's nearly empty.")


func _use(id: String, pickup: Pickup) -> bool:
	if _busy:
		return false
	if id == "purification_tabs":
		_busy = true
		pickup.consume(global_transform * Transform3D(Basis(), Vector3(-0.18, KitLibrary.anchor("purifier", "switch").y + 0.25, 0.2)), 0.6)
		var made := Systems.treat_batch()
		get_tree().create_timer(0.8).timeout.connect(func() -> void: _busy = false)
		Hints.say("You drop the tablets into the cistern hatch: about %d litres made safe." % roundi(made))
		return true
	if id != "purifier_filter":
		return false
	_busy = true
	var down := canister.position
	var tw := create_tween()
	tw.tween_property(canister, "rotation:y", 3.0, 0.5)
	tw.parallel().tween_property(canister, "position:y", down.y - 0.06, 0.5)
	tw.tween_callback(func() -> void: pickup.consume(global_transform * Transform3D(Basis(), down + Vector3(0, -0.2, 0.1)), 0.5))
	tw.tween_interval(0.7)
	tw.tween_callback(func() -> void: Systems.new_purifier_filter())
	tw.tween_property(canister, "rotation:y", 0.0, 0.5)
	tw.parallel().tween_property(canister, "position:y", down.y, 0.5)
	tw.tween_callback(func() -> void: _busy = false)
	Hints.say("You unscrew the canister and change the filter.")
	return true
