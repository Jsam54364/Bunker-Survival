class_name KitLibrary
## The bunker kit made by tools/blender/kit_bunker.py: every piece's mesh surfaces, its
## manifest entry (kind, bounds, collision boxes, anchors) and the shared materials.
## One atlas per condition variant; a piece looks clean or rusted just by its material.

const GLB := "res://assets/kit/bunker/bunker_kit.glb"
const MANIFEST := "res://assets/kit/bunker/bunker_kit.json"
const ATLASES := {
	"clean": preload("res://assets/kit/bunker/kit_bunker_clean.png"),
	"rusted": preload("res://assets/kit/bunker/kit_bunker_rusted.png"),
}
const METAL_SHINE := 0.34

static var _pieces: Dictionary = {}
static var _meta: Dictionary = {}
static var _materials: Dictionary = {}


static func ensure_loaded() -> void:
	if not _pieces.is_empty():
		return
	var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	_meta = json.pieces
	var root: Node = (load(GLB) as PackedScene).instantiate()
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var surfaces := []
		var mesh := mi.mesh
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s)
			surfaces.append({
				"metal": mat != null and mat.resource_name == "kit_metal",
				"arrays": mesh.surface_get_arrays(s),
			})
		_pieces[String(mi.name)] = surfaces
	root.free()


static func has(piece: String) -> bool:
	ensure_loaded()
	return _pieces.has(piece)


static func names() -> Array:
	ensure_loaded()
	return _pieces.keys()


## [{metal: bool, arrays: Array}]
static func surfaces(piece: String) -> Array:
	ensure_loaded()
	assert(_pieces.has(piece), "kit piece missing: " + piece)
	return _pieces.get(piece, [])


static func meta(piece: String) -> Dictionary:
	ensure_loaded()
	return _meta.get(piece, {})


## Anchor point (piece space) by name, e.g. "bulb" or "lever".
static func anchor(piece: String, key: String) -> Vector3:
	var a: Array = meta(piece).get("anchors", {}).get(key, [0, 0, 0])
	return Vector3(a[0], a[1], a[2])


## Local bounds of a piece as an AABB.
static func bounds(piece: String) -> AABB:
	var b: Array = meta(piece).get("bounds", [0, 0, 0, 0, 0, 0])
	return AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))


static func material(metal: bool, variant: String) -> ShaderMaterial:
	var key := "%s|%s" % [metal, variant]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	if metal:
		m.shader = MaterialLib.METAL_SHADER
		m.set_shader_parameter(&"matcap_tex", MaterialLib.MATCAP)
		m.set_shader_parameter(&"shine", METAL_SHINE)
	else:
		m.shader = MaterialLib.WORLD_SHADER
	m.set_shader_parameter(&"albedo_tex", ATLASES.get(variant, ATLASES.clean))
	m.set_shader_parameter(&"tint", Color.WHITE)
	_materials[key] = m
	return m
