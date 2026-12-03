extends Node
## The home bunker's machinery readings (autoload "Systems"), each 0..1. The gauge panel in
## the generator room shows them. Stage 5 simulates them (the generator burns fuel and
## charges the battery, the purifier and air filter wear out); until then they hold steady
## values with a slow drift, and the battery reads low so its warning lamp is lit.

const NAMES := ["fuel", "water", "air", "battery"]
const LOW := 0.2   # below this a reading's warning lamp blinks

var fuel := 0.62
var water := 0.48
var air := 0.81
var battery := 0.16
var generator_running := true
var _t := 0.0


func reading(name: String) -> float:
	return clampf(float(get(name)), 0.0, 1.0)


func is_low(name: String) -> bool:
	return reading(name) < LOW


func _process(delta: float) -> void:
	_t += delta
	air = 0.81 + 0.015 * sin(_t * 0.07)
	water = 0.48 + 0.01 * sin(_t * 0.05 + 1.0)
