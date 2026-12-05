class_name StatusLamp
extends Node3D
## A machine's little status lamp: off, green (working), amber (needs you: a spent filter
## or cartridge blinks it), lit from inside when on.

var state := "off"   # "off", "ok", "warn" (amber, blinking), "idle" (amber, steady)
var lens: MeshInstance3D
var _mat: ShaderMaterial
var _halo: ShaderMaterial
var _t := 0.0

const GREEN := Color(0.35, 1.0, 0.4)
const AMBER := Color(1.0, 0.62, 0.12)


## `xf`: where the lens sits, facing +z.
func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String) -> void:
	transform = xf
	lens = asm.add_dynamic("lamp_green", xf, room, variant)
	add_child(lens)
	_mat = MaterialLib.emissive(GREEN, 1.0)
	var glow := MeshInstance3D.new()
	glow.mesh = QuadMesh.new()
	_halo = MaterialLib.halo(GREEN, 0.0)
	_halo.set_shader_parameter(&"pull", 0.04)
	glow.material_override = _halo
	glow.position = Vector3(0, 0, 0.03)
	glow.scale = Vector3.ONE * 0.12
	add_child(glow)


func _process(delta: float) -> void:
	_t += delta
	var lit := 0.0
	var c := GREEN
	match state:
		"ok":
			lit = 1.0
		"warn":
			c = AMBER
			lit = 1.0 if fmod(_t, 1.0) < 0.5 else 0.0
		"idle":
			c = AMBER
			lit = 0.8
	if lit > 0.0:
		lens.material_override = _mat
		_mat.set_shader_parameter(&"color", c)
		_mat.set_shader_parameter(&"power", lit)
	else:
		lens.material_override = null
	_halo.set_shader_parameter(&"color", c)
	_halo.set_shader_parameter(&"intensity", lit * 0.6)
