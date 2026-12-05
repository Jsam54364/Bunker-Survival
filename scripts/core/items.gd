class_name Items
## Every loot item: display name and the kit piece it looks like. Rare items get more
## common the deeper into a derelict you go. "use": what it does for you when you use it
## on yourself (Vitals.use); "machine": the home machine it goes into (fuel, cartridges,
## filters, tablets).

const DB := {
	# food & water
	"can_food": {"name": "Canned food", "piece": "can_food", "kind": "food", "use": {"eat": 0.45}},
	"water_bottle": {"name": "Bottled water", "piece": "water_bottle", "kind": "water", "use": {"drink": 0.45}},
	"ration_bar": {"name": "Ration bar", "piece": "ration_bar", "kind": "food", "use": {"eat": 0.3}},
	"preserves_jar": {"name": "Jar of preserves", "piece": "preserves_jar", "kind": "food", "use": {"eat": 0.35, "drink": 0.05}},
	"canteen": {"name": "Canteen", "piece": "canteen", "kind": "water", "use": {"drink": 0.6}},
	"purification_tabs": {"name": "Purification tablets", "piece": "purification_tabs", "kind": "water", "machine": "purifier"},
	# medical
	"bandage": {"name": "Bandage", "piece": "bandage", "kind": "medical", "use": {"bandage": true}},
	"pills": {"name": "Painkillers", "piece": "pills", "kind": "medical", "use": {"painkiller": 8.0}},
	"medkit": {"name": "First-aid kit", "piece": "medkit", "kind": "medical", "rare": true, "use": {"heal": 0.35, "bandage": true}},
	"antiseptic": {"name": "Antiseptic", "piece": "antiseptic", "kind": "medical", "use": {"heal": 0.12}},
	"iodine_tablets": {"name": "Iodine tablets", "piece": "iodine_tablets", "kind": "medical", "use": {"iodine": 24.0}},
	"filter_cartridge": {"name": "Gas mask filter", "piece": "filter_cartridge", "kind": "medical", "rare": true, "use": {"mask_filter": true}},
	"gas_mask": {"name": "Gas mask", "piece": "gas_mask", "kind": "medical", "rare": true, "use": {"mask": true, "filter": 0.6}},
	# power & light
	"battery": {"name": "Battery", "piece": "battery", "kind": "power"},
	"light_bulb": {"name": "Light bulb", "piece": "light_bulb", "kind": "power"},
	"fuse": {"name": "Fuse", "piece": "fuse", "kind": "power"},
	"candle": {"name": "Candle", "piece": "candle", "kind": "power"},
	"matches": {"name": "Matches", "piece": "matches", "kind": "power"},
	"radio_valve": {"name": "Radio valve", "piece": "radio_valve", "kind": "power", "rare": true},
	"scrubber_cartridge": {"name": "Scrubber cartridge", "piece": "scrubber_cartridge", "kind": "power", "machine": "scrubber"},
	"purifier_filter": {"name": "Purifier filter", "piece": "purifier_filter", "kind": "water", "machine": "purifier"},
	"fuel_can": {"name": "Fuel can", "piece": "fuel_can", "kind": "power", "machine": "generator"},
	"fuel_can_empty": {"name": "Empty fuel can", "piece": "fuel_can", "kind": "power", "machine": "barrel"},
	# tools & materials
	"scrap": {"name": "Scrap metal", "piece": "scrap", "kind": "material"},
	"parts": {"name": "Electrical parts", "piece": "parts", "kind": "material"},
	"duct_tape": {"name": "Duct tape", "piece": "duct_tape", "kind": "material"},
	"wire_spool": {"name": "Copper wire", "piece": "wire_spool", "kind": "material"},
	"rope": {"name": "Rope", "piece": "rope", "kind": "material"},
	"rags": {"name": "Cloth rags", "piece": "rags", "kind": "material"},
	"wrench": {"name": "Wrench", "piece": "wrench", "kind": "tool"},
	"screwdriver": {"name": "Screwdriver", "piece": "screwdriver", "kind": "tool"},
	"ammo_box": {"name": "Ammunition", "piece": "ammo_box", "kind": "material", "rare": true},
	# keys & objective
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


static func use_of(id: String) -> Dictionary:
	return DB.get(id, {}).get("use", {})


static func machine_of(id: String) -> String:
	return DB.get(id, {}).get("machine", "")
