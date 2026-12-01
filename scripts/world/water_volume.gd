class_name WaterVolume
extends Area3D
## Standing water over a set of cells: wading through it slows you to a little over half
## speed. (The surface itself is a mesh built by the level.)

const WADE_SPEED := 0.55


func setup(cells: Array, level: float) -> void:
	collision_layer = 0
	collision_mask = 4   # the player
	monitorable = false
	for c: Vector2i in cells:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(GridLayout.CELL, level + 0.3, GridLayout.CELL)
		shape.shape = box
		shape.position = Vector3(c.x * GridLayout.CELL + 1.0, (level + 0.3) * 0.5 - 0.05, c.y * GridLayout.CELL + 1.0)
		add_child(shape)
	body_entered.connect(func(b: Node3D) -> void:
		if b is Player:
			(b as Player).speed_scale = WADE_SPEED)
	body_exited.connect(func(b: Node3D) -> void:
		if b is Player:
			(b as Player).speed_scale = 1.0)
