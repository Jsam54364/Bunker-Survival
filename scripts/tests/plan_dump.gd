extends Node
## Debug: write the home bunker's floor plan (cells, placed boxes, door zones) to JSON.

func _ready() -> void:
	var h := HomeBunker.new()
	add_child(h)
	await get_tree().process_frame
	var lay: GridLayout = h.layout
	var out := {"cells": [], "placed": [], "zones": []}
	for c: Vector2i in lay.cells:
		out.cells.append([c.x, c.y, lay.cells[c].room])
	for p: Dictionary in lay.placed:
		var b: AABB = p.box
		out.placed.append([p.name, p.kind, b.position.x, b.position.z, b.size.x, b.size.z, b.position.y, b.size.y])
	for z: Dictionary in lay.door_zones():
		var b: AABB = z.box
		out.zones.append([z.label, b.position.x, b.position.z, b.size.x, b.size.z])
	for piece: String in ["fuel_barrel", "crate", "crate_small", "crate_open", "cot", "sink", "med_cart", "shelf", "shelf_empty",
			"workbench", "mirror", "shower", "toilet", "pallet", "rack", "bunk", "fuse_box", "pipe_drop", "locker_open",
			"iv_stand", "med_cabinet", "table", "chair", "gauge_panel", "rollup_door", "hangar_truck", "water_tank"]:
		var b := KitLibrary.bounds(piece)
		print("B %-12s pos(%.2f %.2f %.2f) size(%.2f %.2f %.2f)" % [piece, b.position.x, b.position.y, b.position.z, b.size.x, b.size.y, b.size.z])
	for pr: String in lay.validate():
		print("P ", pr)
	var f := FileAccess.open("user://plan.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("PLAN ", ProjectSettings.globalize_path("user://plan.json"))
	get_tree().quit()
