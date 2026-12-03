class_name MeshBuilder
extends RefCounted
## Collects triangles (kit pieces merged by the assembler, or simple shapes built in code)
## and bakes PS2-style vertex lighting into them.
##
## Per vertex it keeps a local AO value (baked per piece in Blender) and the room the
## geometry belongs to. bake() adds lamp light by light group and room-level AO:
##   COLOR.rgb = main group's lamp light at half scale, COLOR.a = AO
##   UV2.x     = main group id, UV2.y = second group id + its light (fraction, half scale)
##   CUSTOM0.xy = atlas pixels per metre along u and v, so the shader can draw every
##                surface with the same size of texel (see ps2_texel)
## See shaders/ps2_common.gdshaderinc.

const BOUNCE := 0.09      # faked bounce light so undersides aren't pitch black
const MAX_GROUPS := 8
const ATLAS_PX := 1024.0

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var uv2s := PackedVector2Array()
var local_ao := PackedFloat32Array()
var rooms := PackedInt32Array()
var indices := PackedInt32Array()
var density := PackedVector2Array()   # atlas px per metre (u, v); zero = work it out at commit


func _add(p: Vector3, n: Vector3, uv: Vector2, room := 0) -> int:
	verts.append(p)
	normals.append(n)
	uvs.append(uv)
	colors.append(Color(0, 0, 0, 1))
	uv2s.append(Vector2.ZERO)
	local_ao.append(1.0)
	rooms.append(room)
	density.append(Vector2.ZERO)
	return verts.size() - 1


## Append a mesh surface (Mesh.surface_get_arrays) placed by `xf` (rotation, translation,
## uniform scale). The surface's UV2.x is its baked per-piece AO. `dens` is its texel
## density per vertex (KitLibrary works it out once per piece).
func append(arrays: Array, xf: Transform3D, room: int, dens := PackedVector2Array()) -> void:
	var src_v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var src_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var src_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var src_ao = arrays[Mesh.ARRAY_TEX_UV2]
	var src_i = arrays[Mesh.ARRAY_INDEX]
	var base := verts.size()
	var basis := xf.basis
	var inv_scale := 1.0 / basis.get_scale().x
	var has_dens := dens.size() == src_v.size()
	for i in src_v.size():
		verts.append(xf * src_v[i])
		normals.append((basis * src_n[i]).normalized())
		uvs.append(src_uv[i])
		colors.append(Color(0, 0, 0, 1))
		uv2s.append(Vector2.ZERO)
		local_ao.append(src_ao[i].x if src_ao != null else 1.0)
		rooms.append(room)
		density.append(dens[i] * inv_scale if has_dens else Vector2.ZERO)
	if src_i == null:
		for i in src_v.size():
			indices.append(base + i)
	else:
		for i: int in src_i:
			indices.append(base + i)


## Triangle facing the side its vertex normals point to (Godot front faces are clockwise).
func _tri(a: int, b: int, c: int) -> void:
	var g := (verts[b] - verts[a]).cross(verts[c] - verts[a])
	if g.dot(normals[a] + normals[b] + normals[c]) > 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])


## Axis-aligned box with every face showing the whole of `uv_rect` (atlas space).
func box(center: Vector3, size: Vector3, uv_rect := Rect2(0, 0, 1, 1), room := 0) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3(-h.x, h.y, h.z), Vector3(size.x, 0, 0), Vector3(0, -size.y, 0), Vector3.BACK],
		[Vector3(h.x, h.y, -h.z), Vector3(-size.x, 0, 0), Vector3(0, -size.y, 0), Vector3.FORWARD],
		[Vector3(h.x, h.y, h.z), Vector3(0, 0, -size.z), Vector3(0, -size.y, 0), Vector3.RIGHT],
		[Vector3(-h.x, h.y, -h.z), Vector3(0, 0, size.z), Vector3(0, -size.y, 0), Vector3.LEFT],
		[Vector3(-h.x, h.y, -h.z), Vector3(size.x, 0, 0), Vector3(0, 0, size.z), Vector3.UP],
	]
	for f in faces:
		var o: Vector3 = center + f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var n: Vector3 = f[3]
		var a := _add(o, n, uv_rect.position, room)
		var b := _add(o + u, n, uv_rect.position + Vector2(uv_rect.size.x, 0), room)
		var c := _add(o + u + v, n, uv_rect.end, room)
		var d := _add(o + v, n, uv_rect.position + Vector2(0, uv_rect.size.y), room)
		_tri(a, d, b)
		_tri(b, d, c)


## Flat rectangle facing up, subdivided every `cell` metres (water surfaces).
func flat_grid(rect: Rect2, y: float, uv_rect: Rect2, room := 0, cell := 0.5) -> void:
	var nu := maxi(1, ceili(rect.size.x / cell))
	var nv := maxi(1, ceili(rect.size.y / cell))
	var base := verts.size()
	for j in nv + 1:
		for i in nu + 1:
			var f := Vector2(float(i) / nu, float(j) / nv)
			_add(Vector3(rect.position.x + rect.size.x * f.x, y, rect.position.y + rect.size.y * f.y), Vector3.UP,
				uv_rect.position + uv_rect.size * f, room)
	for j in nv:
		for i in nu:
			var a := base + j * (nu + 1) + i
			var c := a + nu + 1
			_tri(a, c, a + 1)
			_tri(a + 1, c, c + 1)


## Bake lamps and AO into the vertex colours.
## lamps: [{pos: Vector3, color: Color, energy, range, group: int, room: int}]
## ao: func(pos, normal, room) -> 0..1, room-level occlusion (walls, floor, furniture).
## sees: func(lamp_room, vertex_room) -> null if the lamp can't light that room, else an
##   Array of AABBs that can block it (empty when they're in the same room).
## `xf` places the geometry in the world when it sits under a moved node.
func bake(lamps: Array, ao: Callable, sees: Callable, xf := Transform3D.IDENTITY) -> void:
	var group_light: Array[Color] = []
	group_light.resize(MAX_GROUPS)
	var per_room := {}   # room -> [[lamp, occluders]] for lamps that can reach it at all
	for i in verts.size():
		var p := xf * verts[i]
		var n := (xf.basis * normals[i]).normalized()
		var room := rooms[i]
		for g in MAX_GROUPS:
			group_light[g] = Color(0, 0, 0)
		var from := p + n * 0.03
		if not per_room.has(room):
			var list := []
			for lamp: Dictionary in lamps:
				var occ: Variant = sees.call(lamp.room, room)
				if occ != null:
					list.append([lamp, occ])
			per_room[room] = list
		for entry: Array in per_room[room]:
			var lamp: Dictionary = entry[0]
			var occluders: Array = entry[1]
			var lpos: Vector3 = lamp.pos
			var lrange: float = lamp.range
			var to_l := lpos - p
			var d2 := to_l.length_squared()
			if d2 >= lrange * lrange:
				continue
			var d := sqrt(d2)
			var energy: float = lamp.energy
			var fall := 1.0 - d / lrange
			var ndl := maxf((n.dot(to_l / d) + 0.2) / 1.2, 0.0)
			var amount := energy * fall * fall * (ndl / (1.0 + 0.08 * d2) + BOUNCE)
			if amount < 0.002:
				continue
			var blocked := false
			for box: AABB in occluders:
				if box.intersects_segment(from, lpos) != null:
					blocked = true
					break
			if blocked:
				continue
			var g: int = lamp.group
			var lc: Color = lamp.color
			group_light[g] += lc * amount
		# Strongest group goes in COLOR, the runner-up in UV2.y.
		var best := 0
		var second := -1
		var best_l := -1.0
		var second_l := -1.0
		for g in MAX_GROUPS:
			var c := group_light[g]
			var l := c.r + c.g + c.b
			if l > best_l:
				second = best
				second_l = best_l
				best = g
				best_l = l
			elif l > second_l:
				second = g
				second_l = l
		var a: Color = group_light[best]
		var occ: float = local_ao[i] * float(ao.call(p, n, room))
		colors[i] = Color(minf(a.r * 0.5, 1.0), minf(a.g * 0.5, 1.0), minf(a.b * 0.5, 1.0), clampf(occ, 0.12, 1.0))
		var b_lum := 0.0
		if second >= 0 and second_l > 0.0:
			b_lum = clampf(second_l / 3.0 * 0.5, 0.0, 0.999)
		uv2s[i] = Vector2(best, maxf(second, 0) + b_lum)


## Atlas pixels per metre along u and v for every vertex of an indexed triangle list, from
## each triangle's UV-to-position mapping (averaged where triangles share a vertex; they
## agree, since a UV island is mapped with one scale). Vertices whose `only` entry is
## non-zero are left alone.
static func uv_density(v: PackedVector3Array, uv: PackedVector2Array, idx: PackedInt32Array,
		only := PackedVector2Array()) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(v.size())
	var count := PackedInt32Array()
	count.resize(v.size())
	var skip := only.size() == v.size()
	for t in range(0, idx.size() - 2, 3):
		var a := idx[t]
		var b := idx[t + 1]
		var c := idx[t + 2]
		if skip and only[a] != Vector2.ZERO and only[b] != Vector2.ZERO and only[c] != Vector2.ZERO:
			continue
		var e1 := v[b] - v[a]
		var e2 := v[c] - v[a]
		var d1 := (uv[b] - uv[a]) * ATLAS_PX
		var d2 := (uv[c] - uv[a]) * ATLAS_PX
		var det := d1.x * d2.y - d2.x * d1.y
		if absf(det) < 1e-5:
			continue
		var lu := ((e1 * d2.y - e2 * d1.y) / det).length()
		var lv := ((e2 * d1.x - e1 * d2.x) / det).length()
		if lu < 1e-7 or lv < 1e-7:
			continue
		var ppm := Vector2(1.0 / lu, 1.0 / lv)
		for k in [a, b, c]:
			out[k] += ppm
			count[k] += 1
	for i in out.size():
		if count[i] > 0:
			out[i] /= float(count[i])
	return out


## Light arriving at a point (not a surface): ambient plus every lamp that reaches the
## room, with the same falloff as the bake, scaled by its group's power right now. For
## things that move, like your hands.
static func light_probe(lamps: Array, p: Vector3, room: int, sees: Callable, lights: LightGroups) -> Color:
	var total := PS2.ambient
	if room < 0:
		return total
	for lamp: Dictionary in lamps:
		var occ: Variant = sees.call(lamp.room, room)
		if occ == null:
			continue
		var lpos: Vector3 = lamp.pos
		var lrange: float = lamp.range
		var d2 := p.distance_squared_to(lpos)
		if d2 >= lrange * lrange:
			continue
		var blocked := false
		for box: AABB in occ:
			if box.intersects_segment(p, lpos) != null:
				blocked = true
				break
		if blocked:
			continue
		var fall := 1.0 - sqrt(d2) / lrange
		var amount: float = float(lamp.energy) * fall * fall * (0.8 / (1.0 + 0.08 * d2) + BOUNCE)
		var power := lights.power_of(lamp.group) if lights else 1.0
		total += (lamp.color as Color) * amount * power
	return total


func is_empty() -> bool:
	return indices.is_empty()


## Add this geometry as a surface of `mesh` (a new ArrayMesh if null) and return it.
func commit(material: Material = null, mesh: ArrayMesh = null) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	# Code-built shapes (and anything else without a density yet) get theirs from the mesh.
	var missing := density.find(Vector2.ZERO) != -1
	if missing:
		var filled := uv_density(verts, uvs, indices, density)
		for i in density.size():
			if density[i] == Vector2.ZERO:
				density[i] = filled[i]
	var custom := PackedFloat32Array()
	custom.resize(density.size() * 2)
	for i in density.size():
		custom[i * 2] = density[i].x
		custom[i * 2 + 1] = density[i].y
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	if mesh == null:
		mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	if material:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh


func triangle_count() -> int:
	return indices.size() / 3
