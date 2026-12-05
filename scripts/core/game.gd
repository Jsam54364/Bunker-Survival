extends Node
## Run state (autoload "Game"): where you are, the derelict's seed, what you carry, and
## the clock. Stage 6 turns the carried items into the backpack; Stage 8 saves all of this.
##
## The clock runs while the game isn't paused: one game minute every two real seconds,
## so a day is 48 real minutes. You start on day 1 just before seven in the morning.

signal inventory_changed
signal objective_found

var location := "home"          # "home" or "derelict"
var runs := 0
var current_seed := 0           # the derelict you're in (or were last in)
var next_seed := -1             # -1: derive from the world seed and the run count
## Kept at home (item id -> count), laid out on the workshop shelves. You start with a
## few days' basics and a gas mask.
var stash := {"can_food": 2, "ration_bar": 1, "water_bottle": 1, "fuel_can": 1, "bandage": 1,
	"pills": 1, "scrubber_cartridge": 1, "gas_mask": 1}
var carried := {}               # picked up on this run
var keys := {}                  # keycard colour -> true, this run only
var objective_done := false
var day := 1
var minute_of_day := 6.0 * 60.0 + 40.0   # 06:40
const MINUTES_PER_SECOND := 0.5


## The seed the next derelict will use.
func upcoming_seed() -> int:
	if next_seed >= 0:
		return next_seed
	return absi(Rng.mix(Rng.world_seed, "derelict".hash(), runs + 1)) % 1000000


func set_next_seed(value: int) -> void:
	next_seed = absi(value) % 1000000


func random_next_seed() -> void:
	next_seed = randi() % 1000000   # the one deliberate non-seeded roll: a fresh world


func start_run() -> int:
	current_seed = upcoming_seed()
	next_seed = -1
	runs += 1
	carried.clear()
	keys.clear()
	objective_done = false
	location = "derelict"
	return current_seed


## Back home: everything carried goes into the stash. Returns what was brought back.
func end_run() -> Dictionary:
	var brought := carried.duplicate()
	for id: String in carried:
		if Items.DB.get(id, {}).has("key"):
			continue
		stash[id] = stash.get(id, 0) + carried[id]
	carried.clear()
	keys.clear()
	location = "home"
	inventory_changed.emit()
	return brought


## Blacked out on a run: whatever you'd picked up is gone, and you're home.
func lose_run() -> Dictionary:
	var lost := carried.duplicate()
	carried.clear()
	keys.clear()
	location = "home"
	inventory_changed.emit()
	return lost


func add_item(id: String, count := 1) -> void:
	carried[id] = carried.get(id, 0) + count
	var info: Dictionary = Items.DB.get(id, {})
	if info.has("key"):
		keys[info.key] = true
	if info.get("objective", false):
		objective_done = true
		objective_found.emit()
	inventory_changed.emit()


func has_key(color: String) -> bool:
	return keys.has(color)


func _process(delta: float) -> void:
	minute_of_day += delta * MINUTES_PER_SECOND
	while minute_of_day >= 1440.0:
		minute_of_day -= 1440.0
		day += 1


## Let time go by at once (sleeping, out cold): the clock, the bunker and your body.
func pass_time(minutes: float) -> void:
	var left := minutes
	while left > 0.0:
		var m := minf(left, 1.0)
		minute_of_day += m
		while minute_of_day >= 1440.0:
			minute_of_day -= 1440.0
			day += 1
		Systems.advance(m)
		Vitals.advance(m)
		left -= m


## Use up one of something kept at home.
func take_from_stash(id: String) -> void:
	if stash.get(id, 0) > 1:
		stash[id] -= 1
	else:
		stash.erase(id)
	inventory_changed.emit()


## Minutes since midnight (for the watch hands).
func clock_minutes() -> float:
	return minute_of_day


func clock_text() -> String:
	return "day %d, %02d:%02d" % [day, int(minute_of_day / 60.0), int(fmod(minute_of_day, 60.0))]
