class_name GaugePanel
extends Node3D
## The systems panel: four needle gauges (generator fuel, water tank, air quality, battery)
## reading Systems, each with a red warning lamp above it that blinks while its reading is
## low. Needles chase their readings on a spring (a little overshoot), and quiver while the
## generator runs. The panel itself is part of the room mesh; this node owns the needles
## and the lamps.

const SCALE_FROM := -135.0   # degrees clockwise from 12 o'clock at a reading of 0
const SCALE_SPAN := 270.0
const STIFF := 30.0
const DAMP := 7.0

var needles: Array[Node3D] = []
var shown: Array[float] = []
var _vel: Array[float] = []
var _lens: Array[MeshInstance3D] = []
var _lit_mat: ShaderMaterial
var _halos: Array[ShaderMaterial] = []
var _t := 0.0


func setup(asm: KitAssembler, xf: Transform3D, room: int, variant: String) -> void:
	transform = xf
	_lit_mat = MaterialLib.emissive(Color(1.0, 0.18, 0.1), 1.0)
	for k in 4:
		var pivot := Node3D.new()
		pivot.position = KitLibrary.anchor("gauge_panel", "dial_%d" % k)
		add_child(pivot)
		pivot.add_child(asm.add_dynamic("gauge_needle", xf * Transform3D(Basis(), pivot.position), room, variant))
		needles.append(pivot)
		shown.append(0.0)
		_vel.append(0.0)
		var lamp_at := KitLibrary.anchor("gauge_panel", "lamp_%d" % k)
		var lens := asm.add_dynamic("warn_lens", xf * Transform3D(Basis(), lamp_at), room, variant)
		lens.position = lamp_at
		add_child(lens)
		_lens.append(lens)
		var glow := MeshInstance3D.new()
		glow.mesh = QuadMesh.new()
		var hm := MaterialLib.halo(Color(1.0, 0.2, 0.12), 0.0)
		hm.set_shader_parameter(&"pull", 0.05)
		glow.material_override = hm
		glow.position = lamp_at + Vector3(0, 0, 0.03)
		glow.scale = Vector3.ONE * 0.22
		add_child(glow)
		_halos.append(hm)


## The angle (radians, about the panel's normal) a needle points at for a reading.
static func needle_angle(value: float) -> float:
	return -deg_to_rad(SCALE_FROM + SCALE_SPAN * clampf(value, 0.0, 1.0))


## What needle k currently reads (0..1), from its angle.
func needle_reading(k: int) -> float:
	return (-rad_to_deg(needles[k].rotation.z) - SCALE_FROM) / SCALE_SPAN


func _process(delta: float) -> void:
	_t += delta
	var dt := minf(delta, 0.05)
	for k in 4:
		var name: String = Systems.NAMES[k]
		var target := Systems.reading(name)
		if Systems.generator_running:
			target += sin(_t * 23.0 + k * 1.7) * 0.004 + sin(_t * 7.3 + k) * 0.003
		_vel[k] += ((target - shown[k]) * STIFF - _vel[k] * DAMP) * dt
		shown[k] += _vel[k] * dt
		needles[k].rotation.z = needle_angle(shown[k])
		var lit := Systems.is_low(name) and fmod(_t + k * 0.13, 1.1) < 0.6
		_lens[k].material_override = _lit_mat if lit else null
		_halos[k].set_shader_parameter(&"intensity", 0.9 if lit else 0.0)
