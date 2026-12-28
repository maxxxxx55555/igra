extends RefCounted
## Cuts real floor geometry and collision. The iron rim covers the square cut's corners.
const HALF := 0.435

static func subtract(source: Rect2, hole: Rect2) -> Array[Rect2]:
	var cut := source.intersection(hole)
	if not cut.has_area():
		return [source]
	var pieces: Array[Rect2] = [Rect2(source.position, Vector2(cut.position.x - source.position.x, source.size.y)),
		Rect2(Vector2(cut.end.x, source.position.y), Vector2(source.end.x - cut.end.x, source.size.y)),
		Rect2(Vector2(cut.position.x, source.position.y), Vector2(cut.size.x, cut.position.y - source.position.y)),
		Rect2(Vector2(cut.position.x, cut.end.y), Vector2(cut.size.x, source.end.y - cut.end.y))]
	return pieces.filter(func(piece: Rect2) -> bool: return piece.size.x > 0.001 and piece.size.y > 0.001)

static func carve(well: Node3D) -> void:
	var district := well.get_parent()
	while district != null and not district.has_node("StreetBuilder"):
		district = district.get_parent()
	if district == null:
		return
	var sb := district.get_node_or_null("StreetBuilder") as Node3D
	var skyline := district.get_node_or_null("Props/Skyline") as Node3D
	if sb != null:
		_cut_colliders(sb.get_node_or_null("StreetCollision"), sb.to_local(well.global_position))
		_cut_road(sb, well.global_position)
	if skyline != null:
		var at := skyline.to_local(well.global_position)
		_cut_colliders(skyline.get_node_or_null("GroundBody"), at)
		var plane := skyline.get_node_or_null("DarkGround") as MeshInstance3D
		if plane != null:
			var hole := Rect2(Vector2(at.x, at.z) - Vector2.ONE * HALF, Vector2.ONE * HALF * 2.0)
			var rectangles: Array = plane.get_meta("well_rectangles", [Rect2(-130, -130, 260, 260)])
			var remaining: Array[Rect2] = []
			for rect: Rect2 in rectangles:
				remaining.append_array(subtract(rect, hole))
			plane.set_meta("well_rectangles", remaining)
			plane.mesh = _surface(remaining, 0.0)

static func _cut_colliders(body: Node, at: Vector3) -> void:
	if body == null:
		return
	var hole := Rect2(Vector2(at.x, at.z) - Vector2.ONE * HALF, Vector2.ONE * HALF * 2.0)
	for child in body.get_children():
		var shape := child as CollisionShape3D
		if shape == null or not shape.shape is BoxShape3D or shape.shape.size.y > 1.0:
			continue
		var size: Vector3 = shape.shape.size
		var footprint := Rect2(Vector2(shape.position.x - size.x * 0.5, shape.position.z - size.z * 0.5), Vector2(size.x, size.z))
		if not footprint.intersects(hole):
			continue
		for part: Rect2 in subtract(footprint, hole):
			var cut := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(part.size.x, size.y, part.size.y)
			cut.shape = box
			cut.position = Vector3(part.get_center().x, shape.position.y, part.get_center().y)
			cut.set_meta(&"surface", shape.get_meta(&"surface", &"concrete"))
			body.add_child(cut)
		shape.free()

static func _cut_road(sb: Node3D, world: Vector3) -> void:
	var roads := sb.get("_road_mm") as MultiMeshInstance3D
	if roads == null or roads.multimesh == null:
		return
	var local := roads.to_local(world)
	var hole := Rect2(Vector2(local.x, local.z) - Vector2.ONE * HALF, Vector2.ONE * HALF * 2.0)
	var mm := roads.multimesh
	# P0-A3-02: Single organic ArrayMesh roads (e.g. D3 Park curved gravel paths) must clip ONLY
	# triangles intersecting the 0.87m cutout, never replace the entire 15,374 m^2 mesh AABB.
	if mm.instance_count == 1 and mm.mesh is ArrayMesh:
		var xf0 := mm.get_instance_transform(0)
		if xf0.origin.y > -10.0:
			var clipped := _clip_array_mesh_minus_hole(mm.mesh as ArrayMesh, xf0, hole)
			if clipped != null:
				mm.mesh = clipped
		return
	var patches: Array = roads.get_meta("well_patches", [])
	var remaining: Array[Rect2] = []
	for rect: Rect2 in patches:
		remaining.append_array(subtract(rect, hole))
	for index in mm.instance_count:
		var xf := mm.get_instance_transform(index)
		if xf.origin.y < -10.0:
			continue
		var aabb := xf * mm.mesh.get_aabb()
		var rect := Rect2(Vector2(aabb.position.x, aabb.position.z), Vector2(aabb.size.x, aabb.size.z))
		if rect.intersects(hole):
			remaining.append_array(subtract(rect, hole))
			xf.origin.y = -20.0
			mm.set_instance_transform(index, xf)
	roads.set_meta("well_patches", remaining)
	var surface := roads.get_node_or_null("WellRoadSurface") as MeshInstance3D
	if surface == null:
		surface = MeshInstance3D.new()
		surface.name = "WellRoadSurface"
		surface.material_override = roads.material_override if roads.material_override != null else mm.mesh.surface_get_material(0)
		surface.layers = roads.layers
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		roads.add_child(surface)
	surface.mesh = _surface(remaining, 0.06)

static func _clip_poly_plane(poly: Array, axis: int, val: float, keep_less: bool) -> Array:
	var out: Array = []
	var n := poly.size()
	if n == 0:
		return out
	for i in n:
		var a: Dictionary = poly[i]
		var b: Dictionary = poly[(i + 1) % n]
		var ap: Vector3 = a["p"]
		var bp: Vector3 = b["p"]
		var av := ap.x if axis == 0 else ap.z
		var bv := bp.x if axis == 0 else bp.z
		var a_in := (av <= val) if keep_less else (av >= val)
		var b_in := (bv <= val) if keep_less else (bv >= val)
		if a_in:
			out.append(a)
		if a_in != b_in:
			var denom := bv - av
			var t := 0.0 if absf(denom) < 0.000001 else clampf((val - av) / denom, 0.0, 1.0)
			out.append({
				"p": ap.lerp(bp, t),
				"n": (a["n"] as Vector3).lerp(b["n"] as Vector3, t).normalized(),
				"uv": (a["uv"] as Vector2).lerp(b["uv"] as Vector2, t),
			})
	return out

static func _clip_tri_minus_hole(tri: Array, hole: Rect2) -> Array:
	# Partition the triangle against the 4 lines of `hole`, keeping outside pieces verbatim.
	var rem := tri
	var pieces: Array = []
	var cuts := [
		[0, hole.position.x, true],
		[0, hole.end.x, false],
		[1, hole.position.y, true],
		[1, hole.end.y, false],
	]
	for cut: Array in cuts:
		var axis: int = cut[0]
		var val: float = cut[1]
		var keep_less: bool = cut[2]
		var outside := _clip_poly_plane(rem, axis, val, keep_less)
		if outside.size() >= 3:
			pieces.append(outside)
		rem = _clip_poly_plane(rem, axis, val, not keep_less)
		if rem.size() < 3:
			break
	return pieces

static func _clip_array_mesh_minus_hole(src: ArrayMesh, xf: Transform3D, hole: Rect2) -> ArrayMesh:
	var xf_inv := xf.affine_inverse()
	var n_basis := xf.basis.orthonormalized()
	var out_mesh := ArrayMesh.new()
	var changed := false
	for surf in src.get_surface_count():
		var arrays := src.surface_get_arrays(surf)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var tri_count := (indices.size() / 3) if not indices.is_empty() else (verts.size() / 3)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for t in tri_count:
			var ia := indices[t * 3] if not indices.is_empty() else t * 3
			var ib := indices[t * 3 + 1] if not indices.is_empty() else t * 3 + 1
			var ic := indices[t * 3 + 2] if not indices.is_empty() else t * 3 + 2
			var pa := xf * verts[ia]
			var pb := xf * verts[ib]
			var pc := xf * verts[ic]
			var min_x := minf(pa.x, minf(pb.x, pc.x))
			var max_x := maxf(pa.x, maxf(pb.x, pc.x))
			var min_z := minf(pa.z, minf(pb.z, pc.z))
			var max_z := maxf(pa.z, maxf(pb.z, pc.z))
			var tri_rect := Rect2(min_x, min_z, maxf(0.0001, max_x - min_x), maxf(0.0001, max_z - min_z))
			var na := (n_basis * normals[ia]).normalized() if ia < normals.size() else Vector3.UP
			var nb := (n_basis * normals[ib]).normalized() if ib < normals.size() else Vector3.UP
			var nc := (n_basis * normals[ic]).normalized() if ic < normals.size() else Vector3.UP
			var uva := uvs[ia] if ia < uvs.size() else Vector2(pa.x, pa.z)
			var uvb := uvs[ib] if ib < uvs.size() else Vector2(pb.x, pb.z)
			var uvc := uvs[ic] if ic < uvs.size() else Vector2(pc.x, pc.z)
			if not tri_rect.intersects(hole):
				for item: Array in [[verts[ia], normals[ia] if ia < normals.size() else Vector3.UP, uva], [verts[ib], normals[ib] if ib < normals.size() else Vector3.UP, uvb], [verts[ic], normals[ic] if ic < normals.size() else Vector3.UP, uvc]]:
					st.set_normal(item[1] as Vector3)
					st.set_uv(item[2] as Vector2)
					st.add_vertex(item[0] as Vector3)
				continue
			changed = true
			var poly := [{"p": pa, "n": na, "uv": uva}, {"p": pb, "n": nb, "uv": uvb}, {"p": pc, "n": nc, "uv": uvc}]
			for piece: Array in _clip_tri_minus_hole(poly, hole):
				var v0: Dictionary = piece[0]
				for k in range(1, piece.size() - 1):
					var v1: Dictionary = piece[k]
					var v2: Dictionary = piece[k + 1]
					for v: Dictionary in [v0, v1, v2]:
						st.set_normal((n_basis.inverse() * (v["n"] as Vector3)).normalized())
						st.set_uv(v["uv"] as Vector2)
						st.add_vertex(xf_inv * (v["p"] as Vector3))
		st.generate_tangents()
		var built := st.commit()
		if built != null and built.get_surface_count() > 0:
			var sa := built.surface_get_arrays(0)
			out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sa)
			out_mesh.surface_set_material(out_mesh.get_surface_count() - 1, src.surface_get_material(surf))
	return out_mesh if changed and out_mesh.get_surface_count() > 0 else null

static func _surface(rectangles: Array, height: float) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for rect: Rect2 in rectangles:
		var a: Vector2 = rect.position
		var b := Vector2(rect.end.x, a.y)
		var c: Vector2 = rect.end
		var d := Vector2(a.x, c.y)
		for point: Vector2 in [a, b, c, a, c, d]:
			tool.set_normal(Vector3.UP)
			tool.set_uv(point * 0.25)
			tool.add_vertex(Vector3(point.x, height, point.y))
	if not rectangles.is_empty():
		tool.generate_tangents()
	return tool.commit()
