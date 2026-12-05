class_name SaveGame
## Save slots (user://save_N.json): the run state (Game, including the home bunker's
## items, furniture and fuel barrels), the machinery (Systems) and your body (Vitals).
## You save at home: from the pause menu, and automatically when you get home from a run
## or wake up. A derelict isn't kept: it's rebuilt from its seed when you go back out.

const SLOTS := 3
const VERSION := 1


static func path(slot: int) -> String:
	return "user://save_%d.json" % slot


static func exists(slot: int) -> bool:
	return FileAccess.file_exists(path(slot))


## {day, minute, saved_at (unix), runs} or {} for an empty slot.
static func info(slot: int) -> Dictionary:
	var d := _read(slot)
	if d.is_empty():
		return {}
	var g: Dictionary = d.get("game", {})
	return {"day": int(g.get("day", 1)), "minute": float(g.get("minute", 0.0)), "saved_at": float(d.get("saved_at", 0.0)),
		"runs": int(g.get("runs", 0))}


## The slot saved most recently, or -1.
static func latest() -> int:
	var best := -1
	var when := -1.0
	for s in SLOTS:
		var i := info(s)
		if not i.is_empty() and float(i.saved_at) > when:
			when = i.saved_at
			best = s
	return best


static func save(slot: int) -> bool:
	var data := {"version": VERSION, "saved_at": Time.get_unix_time_from_system(),
		"game": Game.to_dict(), "systems": Systems.to_dict(), "vitals": Vitals.to_dict()}
	var f := FileAccess.open(path(slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	Game.slot = slot
	return true


static func load(slot: int) -> bool:
	var d := _read(slot)
	if d.is_empty():
		return false
	Game.from_dict(d.get("game", {}))
	Systems.from_dict(d.get("systems", {}))
	Vitals.from_dict(d.get("vitals", {}))
	Game.slot = slot
	return true


static func erase(slot: int) -> void:
	if exists(slot):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path(slot)))


static func _read(slot: int) -> Dictionary:
	if not exists(slot):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path(slot)))
	return parsed if parsed is Dictionary else {}
