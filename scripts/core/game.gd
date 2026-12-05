extends Node
## Run state (autoload "Game"): where you are, the derelict's seed, your backpack, the
## home bunker's things (where its loose items and furniture are, what's in the fuel
## barrels) and the clock. SaveGame writes all of it (with Systems and Vitals) to a slot.
##
## The clock runs while the game isn't paused: one game minute every two real seconds,
## so a day is 48 real minutes. You start on day 1 just before seven in the morning.

signal inventory_changed
signal objective_found

var location := "home"          # "home" or "derelict"
var runs := 0
var current_seed := 0           # the derelict you're in (or were last in)
var next_seed := -1             # -1: derive from the world seed and the run count
## What a new game starts with, laid out on the workshop shelves: a few days' basics, a
## fuel can, a gas mask.
const START_SUPPLIES := {"can_food": 2, "ration_bar": 1, "water_bottle": 1, "fuel_can": 1, "bandage": 1,
	"pills": 1, "scrubber_cartridge": 1, "gas_mask": 1}
var pack: Array = []            # your backpack (item ids), see Pack
var carried := {}               # what you've picked up on this run (id -> count)
## The home bunker as you left it: loose items [{id, xf: [12 floats]}], moved furniture
## {uid: [12 floats]}, fuel barrels {uid: litres}. home_built: false until the first visit
## (that one lays out START_SUPPLIES).
var home_items: Array = []
var furniture := {}
var barrels := {}
var home_built := false
var slot := 0                   # save slot in use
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


## Back home. Your pack stays packed (unpack it by hand). Returns what you picked up.
func end_run() -> Dictionary:
	var brought := carried.duplicate()
	for id: String in carried.keys():
		if Items.DB.get(id, {}).has("key"):
			brought.erase(id)
	carried.clear()
	keys.clear()
	location = "home"
	inventory_changed.emit()
	return brought


## Blacked out on a run: your pack's gone, and you're home.
func lose_run() -> Dictionary:
	var lost := {}
	for id: String in pack:
		lost[id] = lost.get(id, 0) + 1
	pack.clear()
	carried.clear()
	keys.clear()
	location = "home"
	inventory_changed.emit()
	return lost


## Put something in your pack (keys and the logbook in your pockets). False if it
## doesn't fit.
func take(id: String) -> bool:
	if not Pack.pocketed(id):
		if not Pack.fits(pack, id):
			return false
		pack.append(id)
	add_item(id)
	return true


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


## A fresh game (New Game): day 1, nothing found, the home bunker as built.
func reset() -> void:
	location = "home"
	runs = 0
	current_seed = 0
	next_seed = -1
	pack.clear()
	carried.clear()
	keys.clear()
	objective_done = false
	home_items.clear()
	furniture.clear()
	barrels.clear()
	home_built = false
	day = 1
	minute_of_day = 6.0 * 60.0 + 40.0
	inventory_changed.emit()


func to_dict() -> Dictionary:
	return {"runs": runs, "next_seed": next_seed, "pack": pack, "home_items": home_items, "furniture": furniture,
		"barrels": barrels, "home_built": home_built, "day": day, "minute": minute_of_day,
		"world_seed": Rng.world_seed}


func from_dict(d: Dictionary) -> void:
	reset()
	runs = int(d.get("runs", 0))
	next_seed = int(d.get("next_seed", -1))
	pack = Array(d.get("pack", []))
	home_items = Array(d.get("home_items", []))
	furniture = d.get("furniture", {})
	barrels = d.get("barrels", {})
	home_built = bool(d.get("home_built", false))
	day = int(d.get("day", 1))
	minute_of_day = float(d.get("minute", 400.0))
	if d.has("world_seed"):
		Rng.set_world_seed(int(d.world_seed))


static func xf_to_array(xf: Transform3D) -> Array:
	var b := xf.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, xf.origin.x, xf.origin.y, xf.origin.z]


static func array_to_xf(a: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])),
		Vector3(a[9], a[10], a[11]))


## Minutes since midnight (for the watch hands).
func clock_minutes() -> float:
	return minute_of_day


func clock_text() -> String:
	return "day %d, %02d:%02d" % [day, int(minute_of_day / 60.0), int(fmod(minute_of_day, 60.0))]
