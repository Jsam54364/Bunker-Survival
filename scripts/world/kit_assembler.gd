class_name KitAssembler
extends RefCounted
## Collects placed kit pieces and turns them into a few big meshes: static pieces are merged
## per room, material and condition (a handful of draw calls per room), lamp light and AO
## are baked into the vertices, and collision boxes come from the kit manifest.
## Moving parts (levers, door leaves, wheels) get their own nodes, baked the same way.

var _static := {}        # "room|kit|metal|variant" -> MeshBuilder
var _dynamic: Array = [] # [{node: MeshInstance3D, xf: Transform3D, builders: {kit|metal|variant: MeshBuilder}}]
var _boxes: Array = []   # [Transform3D, size: Vector3]
var triangles := 0
var draw_calls := 0


## Place a static piece. Returns the piece's world AABB (for AO and blockers).
func add(piece: String, xf: Transform3D, room: int, variant := "clean", collide := true) -> AABB:
	for surf: Dictionary in KitLibrary.surfaces(piece):
		var key := "%d|%s|%s|%s" % [room, surf.kit, surf.metal, variant]
		if not _static.has(key):
			_static[key] = MeshBuilder.new()
		(_static[key] as MeshBuilder).append(surf.arrays, xf, room, surf.density)
	if collide:
		add_collision(piece, xf)
	return xf * KitLibrary.bounds(piece)


func add_collision(piece: String, xf: Transform3D) -> void:
	for c: Array in KitLibrary.meta(piece).get("collide", []):
		var local := Transform3D(
			Basis.from_euler(Vector3(deg_to_rad(c[6]), deg_to_rad(c[7]), deg_to_rad(c[8]))),
			Vector3(c[0], c[1], c[2]))
		_boxes.append([xf * local, Vector3(c[3], c[4], c[5])])


## World AABBs of a piece's collision boxes (axis-aligned placements only).
func collision_aabbs(piece: String, xf: Transform3D) -> Array:
	var out := []
	for c: Array in KitLibrary.meta(piece).get("collide", []):
		var s := Vector3(c[3], c[4], c[5])
		out.append(xf * AABB(Vector3(c[0], c[1], c[2]) - s * 0.5, s))
	return out


## A moving part: returns its MeshInstance3D now (mesh arrives in build()). Place the node
## yourself; `world_xf` is where it sits in the world for the light bake.
func add_dynamic(piece: String, world_xf: Transform3D, room: int, variant := "clean") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = piece.to_pascal_case()
	var builders := {}
	for surf: Dictionary in KitLibrary.surfaces(piece):
		var key := "%s|%s|%s" % [surf.kit, surf.metal, variant]
		if not builders.has(key):
			builders[key] = MeshBuilder.new()
		(builders[key] as MeshBuilder).append(surf.arrays, Transform3D.IDENTITY, room, surf.density)
	_dynamic.append({"node": mi, "xf": world_xf, "builders": builders})
	return mi


## Bake everything and add the meshes and collision under `parent`.
## One piece's mesh, lit for where it stands (furniture you've just moved).
static func bake_piece(piece: String, xf: Transform3D, room: int, variant: String, lamps: Array, ao: Callable,
		sees: Callable) -> ArrayMesh:
	var builders := {}
	for surf: Dictionary in KitLibrary.surfaces(piece):
		var key := "%s|%s|%s" % [surf.kit, surf.metal, variant]
		if not builders.has(key):
			builders[key] = MeshBuilder.new()
		(builders[key] as MeshBuilder).append(surf.arrays, Transform3D.IDENTITY, room, surf.density)
	var mesh := ArrayMesh.new()
	for key: String in builders:
		var mb: MeshBuilder = builders[key]
		var parts := key.split("|")
		mb.bake(lamps, ao, sees, xf)
		mb.commit(KitLibrary.material(parts[0], parts[1] == "true", parts[2]), mesh)
	return mesh


## Only the moving pieces added since: something made after the level was built (an item
## put back in your hand), lit like the rest.
func build_loose(lamps: Array, ao: Callable, sees: Callable) -> void:
	for d: Dictionary in _dynamic:
		var mesh := ArrayMesh.new()
		for key: String in d.builders:
			var mb: MeshBuilder = d.builders[key]
			var parts := key.split("|")
			mb.bake(lamps, ao, sees, d.xf)
			mb.commit(KitLibrary.material(parts[0], parts[1] == "true", parts[2]), mesh)
		var node: MeshInstance3D = d.node
		node.mesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dynamic.clear()


func build(parent: Node3D, lamps: Array, ao: Callable, sees: Callable) -> void:
	for key: String in _static:
		var mb: MeshBuilder = _static[key]
		var parts := key.split("|")
		mb.bake(lamps, ao, sees)
		var mi := MeshInstance3D.new()
		mi.name = "Room%s_%s_%s_%s" % [parts[0], parts[1], "metal" if parts[2] == "true" else "matte", parts[3]]
		mi.mesh = mb.commit(KitLibrary.material(parts[1], parts[2] == "true", parts[3]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("room", int(parts[0]))   # for RoomCuller
		parent.add_child(mi)
		triangles += mb.triangle_count()
		draw_calls += 1
	for d: Dictionary in _dynamic:
		var mesh := ArrayMesh.new()
		for key: String in d.builders:
			var mb: MeshBuilder = d.builders[key]
			var parts := key.split("|")
			mb.bake(lamps, ao, sees, d.xf)
			mb.commit(KitLibrary.material(parts[0], parts[1] == "true", parts[2]), mesh)
			triangles += mb.triangle_count()
			draw_calls += 1
		var node: MeshInstance3D = d.node
		node.mesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = 1
	body.collision_mask = 0
	for b: Array in _boxes:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[1]
		cs.shape = shape
		cs.transform = b[0]
		body.add_child(cs)
	parent.add_child(body)
	_static.clear()
	_dynamic.clear()
	_boxes.clear()
