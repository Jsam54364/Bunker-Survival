extends Node
## The home bunker's machinery (autoload "Systems"), simulated in game minutes whether
## you're home or out on a run: the bunker keeps running (and running down) without you.
##
##   generator  burns diesel from its tank while it runs and makes power
##   battery    everything draws from it; the generator charges it. Flat battery and the
##              generator off: no power, lights out, machines stop
##   loads      a little standing load, each light group that's switched on, the air
##              scrubber and the water purifier when they're switched on
##   air        goes stale while you breathe it; the scrubber cleans it while it has power
##              and its cartridge isn't spent
##   water      seeps into a raw cistern; the purifier pumps it through its filter into the
##              clean tank you drink from (purification tablets do a batch by hand)
##
## The gauge panel shows fuel, clean water, air and battery (reading()).

signal generator_changed(running: bool)
signal power_changed(on: bool)

const NAMES := ["fuel", "water", "air", "battery"]
const LOW := 0.2   # below this a reading's warning lamp blinks

const FUEL_CAP := 25.0          # litres in the generator's tank
const CAN_LITRES := 10.0        # a fuel can
const GEN_KW := 3.2
const GEN_BURN := 0.55          # litres an hour while it runs
const BATTERY_KWH := 12.0
const WATER_CAP := 40.0         # clean tank (litres)
const RAW_CAP := 80.0           # raw-water cistern
const SEEP := 0.8               # litres an hour seep into the cistern
const PURIFY_RATE := 2.5        # litres an hour through the purifier
const PURIFIER_FILTER := 120.0  # litres one filter cleans
const TABLET_BATCH := 8.0       # litres a dose of purification tablets makes safe
const SCRUBBER_LIFE := 72.0     # running hours in one cartridge
const SCRUB_RATE := 0.09        # air quality an hour the scrubber gives back
const AIR_STALE_HOME := 0.026   # an hour, with you breathing it
const AIR_STALE_AWAY := 0.004
const LOAD_BASE := 0.15         # kW: pumps, fans, the radio
const LOAD_LIGHT := 0.08        # each light group switched on
const LOAD_SCRUBBER := 0.45
const LOAD_PURIFIER := 0.55
const LOW_POWER := 0.12         # battery fraction below which the lights sag and flicker

var fuel_l := 9.0
var generator_running := false
var battery_kwh := 7.0
var air := 0.82
var water_l := 18.0
var raw_l := 50.0
var scrubber_on := true
var scrubber_life := 40.0
var purifier_on := false
var purifier_life := 60.0
var lights_on: Array[bool] = [true, true, true, true, true, true, true, true]
var powered := true
var load_kw := 0.0


func reading(name: String) -> float:
	match name:
		"fuel":
			return clampf(fuel_l / FUEL_CAP, 0.0, 1.0)
		"water":
			return clampf(water_l / WATER_CAP, 0.0, 1.0)
		"air":
			return clampf(air, 0.0, 1.0)
		"battery":
			return clampf(battery_kwh / BATTERY_KWH, 0.0, 1.0)
	return 0.0


func is_low(name: String) -> bool:
	return reading(name) < LOW


## Lights sag and flicker: running on a nearly flat battery.
func low_power() -> bool:
	return powered and not generator_running and battery_kwh < BATTERY_KWH * LOW_POWER


func scrubber_working() -> bool:
	return powered and scrubber_on and scrubber_life > 0.0


func purifier_working() -> bool:
	return powered and purifier_on and purifier_life > 0.0 and raw_l > 0.01 and water_l < WATER_CAP - 0.01


func _process(delta: float) -> void:
	advance(delta * Game.MINUTES_PER_SECOND)


## Run the machinery forward (minutes of game time), a minute at a time.
func advance(minutes: float) -> void:
	while minutes > 0.0:
		var m := minf(minutes, 1.0)
		_step(m / 60.0)
		minutes -= m


func _step(h: float) -> void:
	var gen := generator_running and fuel_l > 0.0
	var supply := gen or battery_kwh > 0.0
	load_kw = 0.0
	if supply:
		load_kw = LOAD_BASE + (LOAD_SCRUBBER if scrubber_on else 0.0) + (LOAD_PURIFIER if purifier_on else 0.0)
		for on in lights_on:
			if on:
				load_kw += LOAD_LIGHT
	battery_kwh = clampf(battery_kwh + ((GEN_KW if gen else 0.0) - load_kw) * h, 0.0, BATTERY_KWH)
	if gen:
		fuel_l = maxf(fuel_l - GEN_BURN * h, 0.0)
		if fuel_l <= 0.0:
			set_generator(false)   # ran dry: it splutters and stops
	var was := powered
	powered = generator_running or battery_kwh > 0.0
	if powered != was:
		power_changed.emit(powered)
	var stale := AIR_STALE_HOME if Game.location == "home" else AIR_STALE_AWAY
	air -= stale * h
	if scrubber_working():
		air += SCRUB_RATE * h
		scrubber_life = maxf(scrubber_life - h, 0.0)
	air = clampf(air, 0.0, 1.0)
	raw_l = minf(raw_l + SEEP * h, RAW_CAP)
	if purifier_working():
		var amount := minf(minf(PURIFY_RATE * h, raw_l), minf(WATER_CAP - water_l, purifier_life))
		raw_l -= amount
		water_l += amount
		purifier_life -= amount


func set_generator(running: bool) -> void:
	if running and fuel_l <= 0.0:
		return
	if running == generator_running:
		return
	generator_running = running
	generator_changed.emit(running)
	var was := powered
	powered = generator_running or battery_kwh > 0.0
	if powered != was:
		power_changed.emit(powered)


## Pour a can in: false if there's no room for a whole can.
func refuel(litres: float) -> bool:
	if fuel_l + litres > FUEL_CAP + 0.01:
		return false
	fuel_l += litres
	return true


func new_scrubber_cartridge() -> void:
	scrubber_life = SCRUBBER_LIFE


func new_purifier_filter() -> void:
	purifier_life = PURIFIER_FILTER


## A dose of purification tablets in the raw water: a batch made safe without power.
## Returns the litres it made.
func treat_batch() -> float:
	var amount := minf(minf(TABLET_BATCH, raw_l), WATER_CAP - water_l)
	raw_l -= amount
	water_l += amount
	return amount


## Draw clean water from the tap. Returns the litres you got.
func draw_water(litres: float) -> float:
	var got := minf(litres, water_l)
	water_l -= got
	return got


# ---------------------------------------------------------------------------- saving

const SAVED := ["fuel_l", "generator_running", "battery_kwh", "air", "water_l", "raw_l", "scrubber_on", "scrubber_life", "purifier_on", "purifier_life", "lights_on"]
var _defaults := {}


func _ready() -> void:
	for k: String in SAVED:
		_defaults[k] = _copy(get(k))


func reset() -> void:
	for k: String in SAVED:
		set(k, _copy(_defaults[k]))


func to_dict() -> Dictionary:
	var d := {}
	for k: String in SAVED:
		d[k] = _copy(get(k))
	return d


func from_dict(d: Dictionary) -> void:
	reset()
	for k: String in SAVED:
		if d.has(k):
			var v: Variant = d[k]
			if get(k) is Array:
				var arr: Array = get(k)
				arr.clear()
				for x: Variant in v:
					arr.append(x)
			else:
				set(k, type_convert(v, typeof(get(k))))


static func _copy(v: Variant) -> Variant:
	return v.duplicate() if v is Array or v is Dictionary else v
