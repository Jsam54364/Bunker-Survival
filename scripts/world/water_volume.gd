class_name WaterVolume
extends Area3D
## Standing water over a set of cells, from the (sunken) floor up to the surface: wading
## through it slows you down, and the surface shows rings spreading from where you walk.
## (The surface mesh itself is built by the level.)

const WADE_SPEED := 0.62

var surface: ShaderMaterial
var _wader: Player
var _wake := 0.0


func setup(cells: Array, level: float, bottom: float, surface_material: ShaderMaterial = null) -> void:
	surface = surface_material
	collision_layer = 0
	collision_mask = 4   # the player
	monitorable = false
	var height := level - bottom + 0.3
	for c: Vector2i in cells:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(GridLayout.CELL - 0.3, height, GridLayout.CELL - 0.3)
		shape.shape = box
		shape.position = Vector3(c.x * GridLayout.CELL + 1.0, bottom + height * 0.5 - 0.05, c.y * GridLayout.CELL + 1.0)
		add_child(shape)
	body_entered.connect(func(b: Node3D) -> void:
		if b is Player:
			_wader = b
			(b as Player).speed_scale = WADE_SPEED)
	body_exited.connect(func(b: Node3D) -> void:
		if b is Player:
			_wader = null
			(b as Player).speed_scale = 1.0)


func _physics_process(delta: float) -> void:
	if surface == null:
		return
	var target := 0.0
	if _wader and is_instance_valid(_wader):
		target = clampf(Vector2(_wader.velocity.x, _wader.velocity.z).length() / 1.5, 0.0, 1.0)
		var p := _wader.global_position
		surface.set_shader_parameter(&"wake", Vector3(p.x, p.z, _wake))
	_wake = move_toward(_wake, target, delta * (2.0 if target > _wake else 0.6))
	if not _wader and _wake > 0.0:
		var w: Vector3 = surface.get_shader_parameter(&"wake")
		surface.set_shader_parameter(&"wake", Vector3(w.x, w.y, _wake))
