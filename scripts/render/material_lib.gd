class_name MaterialLib
## Turns a texture name (assets/textures/<name>.png) into a shared PS2-style material.
## Names listed in SHINE get the metal shader with a matcap reflection of that strength.

const WORLD_SHADER := preload("res://shaders/ps2_world.gdshader")
const METAL_SHADER := preload("res://shaders/ps2_metal.gdshader")
const EMISSIVE_SHADER := preload("res://shaders/ps2_emissive.gdshader")
const HALO_SHADER := preload("res://shaders/halo.gdshader")
const BLOB_SHADER := preload("res://shaders/blob_shadow.gdshader")
const MATCAP := preload("res://assets/textures/matcap_steel.png")

const SHINE := {
	"metal_olive": 0.32,
	"pipe_steel": 0.55,
	"door_blast": 0.3,
	"paint_yellow": 0.22,
}

static var _cache: Dictionary = {}


static func get_material(tex_name: String, tint := Color.WHITE) -> ShaderMaterial:
	var key := "%s|%s" % [tex_name, tint.to_html()]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	if SHINE.has(tex_name):
		m.shader = METAL_SHADER
		m.set_shader_parameter(&"matcap_tex", MATCAP)
		m.set_shader_parameter(&"shine", SHINE[tex_name])
	else:
		m.shader = WORLD_SHADER
	m.set_shader_parameter(&"albedo_tex", load("res://assets/textures/%s.png" % tex_name))
	m.set_shader_parameter(&"tint", tint)
	_cache[key] = m
	return m


static func emissive(color: Color, power := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = EMISSIVE_SHADER
	m.set_shader_parameter(&"color", color)
	m.set_shader_parameter(&"power", power)
	return m


static func halo(color: Color, intensity := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = HALO_SHADER
	m.set_shader_parameter(&"color", color)
	m.set_shader_parameter(&"intensity", intensity)
	return m


## A soft blob shadow lying on the floor under something `size` wide (x) and deep (z).
static func blob_shadow(size: Vector2, boxy := false, strength := 0.55) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = size * 1.5 + Vector2(0.2, 0.2)
	var m := ShaderMaterial.new()
	m.shader = BLOB_SHADER
	m.set_shader_parameter(&"strength", strength)
	m.set_shader_parameter(&"inner", 0.45 if boxy else 0.0)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.012
	return mi
