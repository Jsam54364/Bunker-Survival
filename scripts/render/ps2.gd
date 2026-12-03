class_name PS2
## Global shader uniforms read by every PS2-style material
## (declared in project.godot, used in shaders/ps2_common.gdshaderinc).
##
## Colours are given as you'd pick them (sRGB) and converted to the linear values the
## shaders work in.

const FLASH_OUTER_DEG := 30.0
const FLASH_INNER_DEG := 5.0
const FLASH_RANGE := 15.0
const FLASH_INTENSITY := 1.35


static func _v3(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


## Where the fog is total: nothing past it can be seen, so the camera's far plane goes
## there too (main.gd) and anything beyond is never drawn.
static var fog_end := 40.0


static func set_fog(color: Color, start: float, end: float) -> void:
	fog_end = end
	RenderingServer.global_shader_parameter_set(&"g_fog_color", _v3(color))
	RenderingServer.global_shader_parameter_set(&"g_fog_range", Vector2(start, end))


static var ambient := Color(0.1, 0.1, 0.1)


static func set_ambient(color: Color) -> void:
	ambient = color
	RenderingServer.global_shader_parameter_set(&"g_ambient", _v3(color))


static func set_lamp_power(power: float) -> void:
	RenderingServer.global_shader_parameter_set(&"g_lamp_power", power)


static func set_flashlight(pos: Vector3, dir: Vector3, on: bool, color := Color(1.0, 0.95, 0.86)) -> void:
	RenderingServer.global_shader_parameter_set(&"g_flash_pos", pos)
	RenderingServer.global_shader_parameter_set(&"g_flash_dir", dir.normalized())
	RenderingServer.global_shader_parameter_set(&"g_flash_cone", Vector4(
		cos(deg_to_rad(FLASH_OUTER_DEG)), cos(deg_to_rad(FLASH_INNER_DEG)),
		FLASH_RANGE, FLASH_INTENSITY if on else 0.0))
	RenderingServer.global_shader_parameter_set(&"g_flash_color", _v3(color))
