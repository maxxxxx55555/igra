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
	var patches: Array = roads.get_meta("well_patches", [])
	var remaining: Array[Rect2] = []
	for rect: Rect2 in patches:
		remaining.append_array(subtract(rect, hole))
	var mm := roads.multimesh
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
