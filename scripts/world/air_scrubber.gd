class_name AirScrubber
extends Node3D
## The air scrubber on the utility room wall (its state lives in Systems): a toggle switch,
## a fan you can see turning behind the guard while it works, a status lamp (green working,
## blinking amber when the cartridge is nearly spent, off when it's stopped) and the
## cartridge hatch: flick a new scrubber cartridge down at it to swap it in.

var fan: Node3D
var hatch: Node3D
var switch: MachineSwitch
var lamp: StatusLamp
var hotspots: Array[Hotspot] = []
var _speed := 0.0
var _busy := false


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String) -> void:
	transform = xf
	fan = Node3D.new()
	fan.position = KitLibrary.anchor("scrubber", "fan")
	add_child(fan)
	fan.add_child(asm.add_dynamic("scrubber_fan", xf * Transform3D(Basis(), fan.position), room, variant))
	hatch = Node3D.new()
	hatch.position = KitLibrary.anchor("scrubber", "hatch")
	add_child(hatch)
	hatch.add_child(asm.add_dynamic("scrubber_hatch", xf * Transform3D(Basis(), hatch.position), room, variant))
	var h := Hotspot.make(hatch, Vector3(0.34, 0.42, 0.1), Vector3(0.15, 0, 0.03), "grip")
	h.on_interact = func(_by: Node) -> void:
		var tw := create_tween()
		tw.tween_property(hatch, "rotation:y", -0.08, 0.08)
		tw.tween_property(hatch, "rotation:y", 0.0, 0.12)
		Hints.say("The cartridge hatch. Pick up a scrubber cartridge and flick it down here to swap it.")
	hotspots.append(h)
	var body := Hotspot.make(self, Vector3(0.46, 0.5, 0.1), Vector3(-0.17, KitLibrary.anchor("scrubber", "fan").y, 0.5), "point")
	body.on_interact = func(_by: Node) -> void:
		Hints.say("The air scrubber: it keeps the bunker's air breathable while it has power and a good cartridge.")
	hotspots.append(body)
	switch = MachineSwitch.new()
	add_child(switch)
	var sw_at := KitLibrary.anchor("scrubber", "switch")
	switch.setup(asm, xf * Transform3D(Basis(), sw_at), room, variant, Systems.scrubber_on)
	switch.transform = Transform3D(Basis(), sw_at)
	switch.toggled.connect(func(on: bool) -> void: Systems.scrubber_on = on)
	hotspots.append(switch.hotspot)
	lamp = StatusLamp.new()
	add_child(lamp)
	var lamp_at := KitLibrary.anchor("scrubber", "lamp")
	lamp.setup(asm, xf * Transform3D(Basis(), lamp_at), room, variant)
	lamp.transform = Transform3D(Basis(), lamp_at)
	for hs in hotspots:
		hs.on_accepts = func(id: String) -> bool: return id == "scrubber_cartridge"
		hs.on_use = _swap


func _process(delta: float) -> void:
	var working := Systems.scrubber_working()
	_speed = move_toward(_speed, 18.0 if working else 0.0, delta * (10.0 if working else 4.0))
	fan.rotate_z(_speed * delta)
	if switch.on != Systems.scrubber_on:
		switch.set_on(Systems.scrubber_on)
	if not working:
		lamp.state = "warn" if Systems.scrubber_on and Systems.powered and Systems.scrubber_life <= 0.0 else "off"
	elif Systems.scrubber_life < Systems.SCRUBBER_LIFE * 0.15:
		lamp.state = "warn"
	else:
		lamp.state = "ok"


func _swap(id: String, pickup: Pickup) -> bool:
	if id != "scrubber_cartridge" or _busy:
		return false
	_busy = true
	var bay := global_transform * Transform3D(Basis(Vector3.RIGHT, PI / 2), hatch.position + Vector3(0.15, 0, -0.1))
	var tw := create_tween()
	tw.tween_property(hatch, "rotation:y", -1.9, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void: pickup.consume(bay, 0.55))
	tw.tween_interval(0.8)
	tw.tween_callback(func() -> void: Systems.new_scrubber_cartridge())
	tw.tween_property(hatch, "rotation:y", 0.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: _busy = false)
	Hints.say("Old cartridge out, new one in.")
	return true
