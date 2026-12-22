class_name GlbAssetLibrary
extends RefCounted

## Static scenery only. Fit the longest dimension in metres, preserving proportions.
const SPAN := {
	&"tree_pine": 8.0, &"tree_oak": 7.0, &"tree_dead": 5.0,
	&"bench_park": 1.8, &"bench_wood": 1.7, &"car_sedan": 4.6,
	&"car_van": 5.2, &"crate_wood": 1.0, &"barrel_metal": 0.9,
	&"trash_bin": 1.1, &"hydrant": 0.8, &"fence_wood": 2.4,
	&"fence_iron": 2.4, &"container_cargo": 6.1, &"gas_pump": 2.1,
	&"transformer": 2.0, &"pipe_rack": 4.0, &"lamp_park": 3.6,
	&"lamp_industrial": 6.0, &"house_suburb": 11.0, &"shed_suburb": 3.5,
}
const ROOTS := ["world_glb", "kenney"]
static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}


static func clear_cache() -> void:
	_meshes.clear()
	_materials.clear()


static func get_mesh(key: StringName, fallback: Mesh = null) -> Mesh:
	if not SPAN.has(key):
		return fallback
	if _meshes.has(key):
		return _meshes[key]
	for folder: String in ROOTS:
		var path := "res://assets/models/%s/%s.glb" % [folder, key]
		if not ResourceLoader.exists(path, "PackedScene"):
			continue
		var scene := ResourceLoader.load(path, "PackedScene") as PackedScene
		if scene == null or not scene.can_instantiate():
			continue
		var root := scene.instantiate()
		if root == null:
			continue
		var parts: Array[Dictionary] = []
		_collect(root, Transform3D.IDENTITY, parts)
		root.free()
		var result := _merge(parts, SPAN[key])
		if result != null:
			if key in [&"bench_wood", &"bench_park"]:
				_weather_timber(result)
			_meshes[key] = result
			_materials[key] = result.surface_get_material(0)
			return result
	return fallback


## For single-material consumers. Leave multi-material instances unoverridden.
static func get_material_override(key: StringName) -> StandardMaterial3D:
	if not _materials.has(key):
		get_mesh(key)
	return _materials.get(key)


static func _night(source: Material) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	if source is StandardMaterial3D:
		mat = source.duplicate() as StandardMaterial3D
	elif source is BaseMaterial3D:
		var base := source as BaseMaterial3D
		mat.albedo_texture = base.albedo_texture
		mat.albedo_color = base.albedo_color
		mat.roughness = base.roughness
		mat.metallic = base.metallic
	mat.albedo_color *= Color(0.76, 0.80, 0.86, 1.0)
	mat.roughness = clampf(mat.roughness * 0.82, 0.38, 0.78)
	mat.metallic = minf(mat.metallic, 0.65)
	return mat


## The scan is a red painted bench, salmon under a lamp: here it is bare grey timber, dark with rain.
static func _weather_timber(mesh: ArrayMesh) -> void:
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		mat.albedo_texture = preload("res://assets/textures/pbr/plywood_albedo.webp")
		mat.albedo_color = Color("#625c53")
		mat.roughness = 0.62
		mat.metallic = 0.0


static func _collect(node: Node, parent: Transform3D, parts: Array[Dictionary]) -> void:
	var pose := parent
	if node is Node3D:
		var spatial := node as Node3D
		if not spatial.visible:
			return
		pose = parent * spatial.transform
	if node is MeshInstance3D:
		var instance := node as MeshInstance3D
		var mesh := instance.mesh
		if mesh != null and pose.is_finite() and pose.basis.determinant() != 0.0:
			for i in mesh.get_surface_count():
				if mesh is ArrayMesh and mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var arrays := mesh.surface_get_arrays(i)
				if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
					continue
				_bake(arrays, pose)
				parts.append({"arrays": arrays, "material": _night(instance.get_active_material(i))})
	for child in node.get_children():
		_collect(child, pose, parts)


static func _bake(arrays: Array, pose: Transform3D) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	arrays[Mesh.ARRAY_VERTEX] = pose * vertices
	arrays[Mesh.ARRAY_BONES] = null
	arrays[Mesh.ARRAY_WEIGHTS] = null
	var mirrored := pose.basis.determinant() < 0.0
	if arrays[Mesh.ARRAY_NORMAL] != null:
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var normal_basis := pose.basis.inverse().transposed()
		for i in normals.size():
			normals[i] = (normal_basis * normals[i]).normalized()
		arrays[Mesh.ARRAY_NORMAL] = normals
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		for i in range(0, tangents.size(), 4):
			var axis := Vector3(tangents[i], tangents[i + 1], tangents[i + 2])
			axis = (pose.basis * axis).normalized()
			tangents[i] = axis.x
			tangents[i + 1] = axis.y
			tangents[i + 2] = axis.z
			if mirrored:
				tangents[i + 3] *= -1.0
		arrays[Mesh.ARRAY_TANGENT] = tangents
	if mirrored:
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] == null:
			indices = PackedInt32Array(range(vertices.size()))
		else:
			indices = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var first := indices[i]
			indices[i] = indices[i + 1]
			indices[i + 1] = first
		arrays[Mesh.ARRAY_INDEX] = indices


static func _merge(parts: Array[Dictionary], span: float) -> ArrayMesh:
	var low := Vector3.INF
	var high := -Vector3.INF
	for part in parts:
		var points: PackedVector3Array = part.arrays[Mesh.ARRAY_VERTEX]
		for point in points:
			low = low.min(point)
			high = high.max(point)
	var size := high - low
	var longest := size[size.max_axis_index()]
	if not size.is_finite() or longest <= 0.0:
		return null
	var pivot := low + size * Vector3(0.5, 0.0, 0.5)
	var result := ArrayMesh.new()
	for part in parts:
		var arrays: Array = part.arrays
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			vertices[i] = (vertices[i] - pivot) * (span / longest)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(result.get_surface_count() - 1, part.material)
	return result
