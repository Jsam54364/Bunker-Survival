class_name MeshBuilder
extends RefCounted
## Builds UV-mapped geometry in code and bakes PS2-style vertex lighting into it.
##
## One builder per material. Big flat surfaces are subdivided (default 0.4 m, five cells
## per 2 m grid step) so vertex lighting and per-vertex fog look smooth, which is how PS2
## games lit their levels. Vertex colour: rgb = baked lamp light at half scale, a = AO.
## Stage 2 replaces most of this with the Blender kit; the lamp/AO bake stays.

const BOUNCE := 0.09

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


func _add(p: Vector3, n: Vector3, uv: Vector2) -> int:
	verts.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(Color(0.0, 0.0, 0.0, 1.0))
	return verts.size() - 1


## Triangle facing the side its vertex normals point to. Godot's front faces are clockwise,
## so the geometric cross product of a front face points against the normal.
func _tri(a: int, b: int, c: int) -> void:
	var g := (verts[b] - verts[a]).cross(verts[c] - verts[a])
	if g.dot(normals[a] + normals[b] + normals[c]) > 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])


## A grid of quads from corner `o` along edge vectors `u` and `v` (metres), facing `n`.
## UVs advance 1.0 every `tile` metres along u and v, starting at `uv0`.
func grid(o: Vector3, u: Vector3, v: Vector3, n: Vector3, tile := Vector2(2.0, 2.0),
		uv0 := Vector2.ZERO, cell := 0.4) -> void:
	var nu := maxi(1, ceili(u.length() / cell - 0.001))
	var nv := maxi(1, ceili(v.length() / cell - 0.001))
	var base := verts.size()
	for j in nv + 1:
		for i in nu + 1:
			var fu := float(i) / nu
			var fv := float(j) / nv
			_add(o + u * fu + v * fv, n, uv0 + Vector2(fu * u.length() / tile.x, fv * v.length() / tile.y))
	for j in nv:
		for i in nu:
			var a := base + j * (nu + 1) + i
			var c := a + nu + 1
			_tri(a, c, a + 1)
			_tri(a + 1, c, c + 1)


## Floor (n = up) or ceiling (n = down) rectangle with world-aligned UVs.
func flat(x0: float, z0: float, x1: float, z1: float, y: float, n: Vector3, tile := 2.0, cell := 0.4) -> void:
	grid(Vector3(x0, y, z0), Vector3(x1 - x0, 0, 0), Vector3(0, 0, z1 - z0), n,
		Vector2(tile, tile), Vector2(x0 / tile, z0 / tile), cell)


## Vertical wall from (x0, z0) to (x1, z1), y0..y1, facing `n`. U follows the wall,
## V = 1 - height / tex_h so a texture's bottom edge sits on the floor.
func wall(x0: float, z0: float, x1: float, z1: float, y0: float, y1: float, n: Vector3,
		tile_u := 2.0, tex_h := 3.0, u_start := 0.0, cell := 0.4) -> void:
	grid(Vector3(x0, y1, z0), Vector3(x1 - x0, 0, z1 - z0), Vector3(0, y0 - y1, 0), n,
		Vector2(tile_u, tex_h), Vector2(u_start / tile_u, 1.0 - y1 / tex_h), cell)


## Axis-aligned box (optionally turned `yaw` radians about its centre). With `face_uv`
## every face shows the whole texture; otherwise UVs repeat every `tile` metres.
func box(center: Vector3, size: Vector3, yaw := 0.0, face_uv := true, tile := 1.0,
		bottom := false, cell := 10.0) -> void:
	var h := size * 0.5
	var faces := [
		# corner (top-left seen from outside), u (right), v (down), normal
		[Vector3(-h.x, h.y, h.z), Vector3(size.x, 0, 0), Vector3(0, -size.y, 0), Vector3.BACK],
		[Vector3(h.x, h.y, -h.z), Vector3(-size.x, 0, 0), Vector3(0, -size.y, 0), Vector3.FORWARD],
		[Vector3(h.x, h.y, h.z), Vector3(0, 0, -size.z), Vector3(0, -size.y, 0), Vector3.RIGHT],
		[Vector3(-h.x, h.y, -h.z), Vector3(0, 0, size.z), Vector3(0, -size.y, 0), Vector3.LEFT],
		[Vector3(-h.x, h.y, -h.z), Vector3(size.x, 0, 0), Vector3(0, 0, size.z), Vector3.UP],
	]
	if bottom:
		faces.append([Vector3(-h.x, -h.y, h.z), Vector3(size.x, 0, 0), Vector3(0, 0, -size.z), Vector3.DOWN])
	var rot := Basis(Vector3.UP, yaw)
	for f in faces:
		var u: Vector3 = rot * f[1]
		var v: Vector3 = rot * f[2]
		var t := Vector2(u.length(), v.length()) if face_uv else Vector2(tile, tile)
		grid(center + rot * f[0], u, v, rot * f[3], t, Vector2.ZERO, cell)


## Round tube from a to b. U wraps around, V runs along the length every `tile` metres.
func tube(a: Vector3, b: Vector3, radius: float, sides := 8, tile := 1.0, caps := false) -> void:
	var axis := b - a
	var length := axis.length()
	var dir := axis / length
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.1:
		side = dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(dir)
	var base := verts.size()
	for i in sides + 1:
		var ang := TAU * float(i) / sides
		var n := side * cos(ang) + up * sin(ang)
		_add(a + n * radius, n, Vector2(float(i) / sides, 0.0))
		_add(b + n * radius, n, Vector2(float(i) / sides, length / tile))
	for i in sides:
		var p := base + i * 2
		_tri(p, p + 1, p + 2)
		_tri(p + 2, p + 1, p + 3)
	if caps:
		for end in [[a, -dir], [b, dir]]:
			var c: Vector3 = end[0]
			var cn: Vector3 = end[1]
			var centre := _add(c, cn, Vector2(0.5, 0.5))
			var ring := []
			for i in sides:
				var ang := TAU * float(i) / sides
				ring.append(_add(c + (side * cos(ang) + up * sin(ang)) * radius, cn,
					Vector2(0.5 + cos(ang) * 0.5, 0.5 + sin(ang) * 0.5)))
			for i in sides:
				_tri(centre, ring[i], ring[(i + 1) % sides])


## Bake lamps and ambient occlusion into vertex colours.
## lamps: [{pos: Vector3, color: Color, energy: float, range: float}]
## occluders: [AABB] that block lamp light (walls). ao: func(pos, normal) -> 0..1.
## `xf` places the mesh in the world when it will sit under a moved node.
func bake(lamps: Array, occluders: Array, ao: Callable, xf := Transform3D.IDENTITY) -> void:
	for i in verts.size():
		var p := xf * verts[i]
		var n := (xf.basis * normals[i]).normalized()
		var lit := Color(0, 0, 0)
		var from := p + n * 0.03
		for lamp: Dictionary in lamps:
			var lpos: Vector3 = lamp.pos
			var lrange: float = lamp.range
			var energy: float = lamp.energy
			var to_l := lpos - p
			var d := to_l.length()
			if d >= lrange:
				continue
			var ndl := maxf((n.dot(to_l / d) + 0.2) / 1.2, 0.0)
			var fall := 1.0 - d / lrange
			var amount := energy * ndl * fall * fall / (1.0 + 0.08 * d * d)
			amount += energy * fall * fall * BOUNCE  # faked bounce so undersides aren't pitch black
			if amount < 0.002:
				continue
			var blocked := false
			for box: AABB in occluders:
				if box.intersects_segment(from, lpos) != null:
					blocked = true
					break
			if not blocked:
				var lcol: Color = lamp.color
				lit += lcol * amount
		var occ: float = ao.call(p, n)
		colors[i] = Color(minf(lit.r * 0.5, 1.0), minf(lit.g * 0.5, 1.0), minf(lit.b * 0.5, 1.0), occ)


func is_empty() -> bool:
	return indices.is_empty()


func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func triangle_count() -> int:
	return indices.size() / 3
