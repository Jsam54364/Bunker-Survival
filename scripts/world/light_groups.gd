class_name LightGroups
extends Node
## Power for the 8 light groups (a room or a section each) and the master supply.
## Drives the shaders' group-power uniforms, the bulbs and their glow sprites: switching
## on stutters before it catches, old fittings dip now and then, and when the master
## supply sags every light dims and flickers together (Stage 5 ties it to the generator).

const GROUPS := 8

var master := 1.0

var _on: Array[bool] = []
var _power: Array[float] = []
var _flicker: Array[float] = []
var _level: Array[float] = []   # brightness when fully on (emergency lighting is dimmer)
var _seq: Array = []
var _seq_t: Array[float] = []
var _dip_in: Array[float] = []
var _dip_left: Array[float] = []
var _lamps: Array = []   # [{group, bulb: ShaderMaterial, halo: ShaderMaterial, glow: float}]
var _rng: RandomNumberGenerator
var _time := 0.0
var _last_a := Vector4(-1, -1, -1, -1)
var _last_b := Vector4(-1, -1, -1, -1)


func _ready() -> void:
	_rng = Rng.stream("lights")
	for g in GROUPS:
		_on.append(true)
		_power.append(1.0)
		_flicker.append(0.0)
		_level.append(1.0)
		_seq.append([])
		_seq_t.append(10.0)
		_dip_in.append(_rng.randf_range(2.0, 8.0))
		_dip_left.append(0.0)
	_push()


## A group's brightness right now (what the shaders get), times the master supply.
func power_of(group: int) -> float:
	return _power[group] * master


func register(group: int, bulb: ShaderMaterial, halo: ShaderMaterial, glow := 1.0) -> void:
	_lamps.append({"group": group, "bulb": bulb, "halo": halo, "glow": glow})


## 0 = steady, 1 = a bad fitting that dips often.
func set_flicker(group: int, amount: float) -> void:
	_flicker[group] = amount


func set_level(group: int, level: float) -> void:
	_level[group] = level


## Switch a group on or off immediately, without the stutter (setting up a level).
func set_state(group: int, on: bool) -> void:
	_on[group] = on
	_seq[group] = []
	_seq_t[group] = 10.0


func is_on(group: int) -> bool:
	return _on[group]


func power(group: int) -> float:
	return _power[group]


func set_on(group: int, on: bool) -> void:
	_on[group] = on
	_seq_t[group] = 0.0
	_seq[group] = [[0.0, 0.0], [0.07, 0.85], [0.11, 0.05], [0.24, 0.6], [0.29, 0.0], [0.46, 1.0]] if on else [[0.0, 0.0]]


func toggle(group: int) -> void:
	set_on(group, not _on[group])


func _process(delta: float) -> void:
	_time += delta
	for g in GROUPS:
		_seq_t[g] += delta
		var p := 1.0 if _on[g] else 0.0
		for step: Array in _seq[g]:
			if _seq_t[g] >= step[0]:
				p = step[1]
		if _on[g] and _seq_t[g] > 0.5:
			_dip_in[g] -= delta * (0.3 + _flicker[g] * 2.0)
			if _dip_in[g] <= 0.0:
				_dip_in[g] = _rng.randf_range(3.0, 9.0)
				_dip_left[g] = _rng.randf_range(0.04, 0.1 + 0.15 * _flicker[g])
			if _dip_left[g] > 0.0:
				_dip_left[g] -= delta
				p *= 0.5 - 0.3 * _flicker[g]
			p *= 1.0 - 0.025 * (sin(_time * (31.0 + g * 3.7)) * 0.5 + 0.5)
		_power[g] = p * _level[g]
	_push()


func _push() -> void:
	var a := Vector4(_power[0], _power[1], _power[2], _power[3])
	var b := Vector4(_power[4], _power[5], _power[6], _power[7])
	if a != _last_a:
		RenderingServer.global_shader_parameter_set(&"g_group_power_a", a)
		_last_a = a
	if b != _last_b:
		RenderingServer.global_shader_parameter_set(&"g_group_power_b", b)
		_last_b = b
	PS2.set_lamp_power(master)
	for lamp: Dictionary in _lamps:
		var p: float = _power[lamp.group] * master
		(lamp.bulb as ShaderMaterial).set_shader_parameter(&"power", p)
		(lamp.halo as ShaderMaterial).set_shader_parameter(&"intensity", p * float(lamp.glow))
