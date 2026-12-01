class_name MaterialLib
## Shared PS2-style shaders and the small special materials: self-lit bulbs, glow sprites
## and blob shadows. Kit materials (atlas + world/metal shader) live in KitLibrary.

const WORLD_SHADER := preload("res://shaders/ps2_world.gdshader")
const METAL_SHADER := preload("res://shaders/ps2_metal.gdshader")
const EMISSIVE_SHADER := preload("res://shaders/ps2_emissive.gdshader")
const HALO_SHADER := preload("res://shaders/halo.gdshader")
const BLOB_SHADER := preload("res://shaders/blob_shadow.gdshader")
const MATCAP := preload("res://assets/textures/matcap_steel.png")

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
