class_name KitLibrary
## The kits made by tools/blender/kit_*.py: every piece's mesh surfaces, its manifest entry
## (kind, bounds, collision boxes, anchors) and the shared materials. Piece names are
## unique across kits. Each kit has one atlas per condition variant (clean, rusted,
## water); a piece changes condition just by its material.

const KITS := ["bunker", "derelict", "items", "fixtures"]
const VARIANTS := ["clean", "rusted", "water"]
const METAL_SHINE := 0.34

static var _pieces: Dictionary = {}   # name -> [{metal, kit, arrays}]
static var _meta: Dictionary = {}     # name -> manifest entry
static var _kit_of: Dictionary = {}   # name -> kit
static var _materials: Dictionary = {}
static var _atlases: Dictionary = {}
static var _cells: Dictionary = {}    # kit -> Vector2(cell px, gutter px) of its atlas grid


static func ensure_loaded() -> void:
	if not _pieces.is_empty():
		return
	for kit: String in KITS:
		var base := "res://assets/kit/%s/%s_kit" % [kit, kit]
		var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		_cells[kit] = Vector2(json.get("cell_px", 256), json.get("gutter_px", 8))
		var fine: Array = json.get("fine", [])
		var root: Node = (load(base + ".glb") as PackedScene).instantiate()
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			var name := String(mi.name)
			var surfaces := []
			for s in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(s)
				var arrays := mi.mesh.surface_get_arrays(s)
				var dens := MeshBuilder.uv_density(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_TEX_UV], arrays[Mesh.ARRAY_INDEX])
				fine_detail(dens, arrays[Mesh.ARRAY_TEX_UV], fine)
				surfaces.append({
					"metal": mat != null and mat.resource_name == "kit_metal",
					"kit": kit,
					"arrays": arrays,
					"density": dens,
				})
			_pieces[name] = surfaces
			_kit_of[name] = kit
			_meta[name] = json.pieces.get(name, {})
		root.free()


static func has(piece: String) -> bool:
	ensure_loaded()
	return _pieces.has(piece)


static func names() -> Array:
	ensure_loaded()
	return _pieces.keys()


static func kit_of(piece: String) -> String:
	ensure_loaded()
	return _kit_of.get(piece, "")


## [{metal: bool, kit: String, arrays: Array, density: PackedVector2Array}]
static func surfaces(piece: String) -> Array:
	ensure_loaded()
	assert(_pieces.has(piece), "kit piece missing: " + piece)
	return _pieces.get(piece, [])


static func meta(piece: String) -> Dictionary:
	ensure_loaded()
	return _meta.get(piece, {})


## Anchor point (piece space) by name, e.g. "bulb", "lever", "lid".
static func anchor(piece: String, key: String) -> Vector3:
	var a: Array = meta(piece).get("anchors", {}).get(key, [0, 0, 0])
	return Vector3(a[0], a[1], a[2])


## Local bounds of a piece as an AABB.
static func bounds(piece: String) -> AABB:
	var b: Array = meta(piece).get("bounds", [0, 0, 0, 0, 0, 0])
	return AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))


## Instrument faces (dials, the watch) are drawn with finer texels than the world so they
## can be read: the kit lists their atlas cells with a factor k, and their density is
## divided by it (the shader then makes k x as many texels per metre there).
static func fine_detail(dens: PackedVector2Array, uv: PackedVector2Array, fine: Array) -> void:
	if fine.is_empty():
		return
	for i in dens.size():
		var px := uv[i] * MeshBuilder.ATLAS_PX
		for f: Dictionary in fine:
			var r: Array = f.rect
			if px.x >= r[0] and px.x <= r[2] and px.y >= r[1] and px.y <= r[3]:
				dens[i] /= float(f.k)
				break


static func atlas(kit: String, variant: String) -> Texture2D:
	var key := kit + "|" + variant
	if not _atlases.has(key):
		_atlases[key] = load("res://assets/kit/%s/kit_%s_%s.png" % [kit, kit, variant])
	return _atlases[key]


static func material(kit: String, metal: bool, variant: String) -> ShaderMaterial:
	var key := "%s|%s|%s" % [kit, metal, variant]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	if metal:
		m.shader = MaterialLib.METAL_SHADER
		m.set_shader_parameter(&"matcap_tex", MaterialLib.MATCAP)
		m.set_shader_parameter(&"shine", METAL_SHINE)
	else:
		m.shader = MaterialLib.WORLD_SHADER
	m.set_shader_parameter(&"albedo_tex", atlas(kit, variant))
	m.set_shader_parameter(&"tint", Color.WHITE)
	m.set_shader_parameter(&"atlas_cells", _cells.get(kit, Vector2(256, 8)))
	_materials[key] = m
	return m
