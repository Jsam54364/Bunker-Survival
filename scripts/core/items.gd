class_name Items
## Every loot item: display name and the kit piece it looks like. Rare items get more
## common the deeper into a derelict you go.

const DB := {
	"can_food": {"name": "Canned food", "piece": "can_food"},
	"water_bottle": {"name": "Bottled water", "piece": "water_bottle"},
	"filter_cartridge": {"name": "Gas mask filter", "piece": "filter_cartridge", "rare": true},
	"bandage": {"name": "Bandage", "piece": "bandage"},
	"pills": {"name": "Painkillers", "piece": "pills"},
	"medkit": {"name": "First-aid kit", "piece": "medkit", "rare": true},
	"battery": {"name": "Battery", "piece": "battery"},
	"fuel_can": {"name": "Fuel can", "piece": "fuel_can", "rare": true},
	"scrap": {"name": "Scrap metal", "piece": "scrap"},
	"parts": {"name": "Electrical parts", "piece": "parts"},
	"ammo_box": {"name": "Ammunition", "piece": "ammo_box", "rare": true},
	"keycard_red": {"name": "Red keycard", "piece": "keycard_red", "key": "red"},
	"keycard_blue": {"name": "Blue keycard", "piece": "keycard_blue", "key": "blue"},
	"keycard_green": {"name": "Green keycard", "piece": "keycard_green", "key": "green"},
	"logbook": {"name": "Bunker logbook", "piece": "logbook", "objective": true},
}

const KEY_COLORS := {
	"red": Color(1.0, 0.18, 0.12),
	"blue": Color(0.25, 0.45, 1.0),
	"green": Color(0.2, 0.95, 0.35),
}


static func display_name(id: String) -> String:
	return DB.get(id, {}).get("name", id)


static func piece(id: String) -> String:
	return DB.get(id, {}).get("piece", id)


static func is_rare(id: String) -> bool:
	return DB.get(id, {}).get("rare", false)


## "2 x Bandage, Battery"
static func describe(counts: Dictionary) -> String:
	var parts := []
	for id: String in counts:
		var n: int = counts[id]
		parts.append(display_name(id) if n == 1 else "%d x %s" % [n, display_name(id)])
	return ", ".join(parts)
