extends RefCounted
## Keep a material's three maps together. A missing or damaged export uses
## the shipped fallback, never a mix of two unrelated normal/height fields.
const _GRADE := preload("res://scripts/world/district_grading.gd")
const ROOT := "res://assets/textures/pbr_trillion/"
const BRICK_DISTRICTS: Array[StringName] = [&"suburbs", &"residential", &"park", &"warehouses"]


static func _triplet(id: String) -> Array[Texture2D]:
	var textures: Array[Texture2D] = []
	for channel: String in ["albedo", "normal", "roughness"]:
		var path := ROOT + id + "_" + channel + ".webp"
		if not ResourceLoader.exists(path, "Texture2D"):
			return []
		var texture := load(path) as Texture2D
		if texture == null or texture.get_size() != Vector2(1024, 1024):
			return []
		textures.append(texture)
	return textures


static func asphalt(material: ShaderMaterial) -> bool:
	var maps := _triplet("wet_asphalt")
	if maps.is_empty():
		return false
	material.set_shader_parameter(&"albedo_tex", maps[0])
	material.set_shader_parameter(&"normal_tex", maps[1])
	material.set_shader_parameter(&"roughness_tex", maps[2])
	return true


static func facade(blocks: MultiMeshInstance3D, district: StringName) -> void:
	if not is_instance_valid(blocks):
		return
	# Called after both builders finish, including when travel mounted the
	# street after the district's initial stage notification.
	if blocks.is_inside_tree():
		var street := blocks.get_node_or_null(^"../../../StreetBuilder")
		if street != null:
			dress_street(street, PowerGrid.get_stage(district), district)
	var material := blocks.material_override as ShaderMaterial
	if material == null:
		return
	_GRADE.grade_skyline(blocks, district)
	var brick := BRICK_DISTRICTS.has(district)
	var maps := _triplet("aged_brick" if brick else "soviet_panel")
	if maps.is_empty():
		return
	# Reuse the district's material so the power stage and tier setters
	# continue to drive the same batch, including its balcony reveals.
	material.set_shader_parameter(&"facade_tex", maps[0])
	material.set_shader_parameter(&"facade_nrm", maps[1])
	material.set_shader_parameter(&"facade_roughness", maps[2])
	material.set_shader_parameter(&"tex_scale", 0.38 if brick else 0.23)
	material.set_shader_parameter(&"grain_gain", 0.84 if brick else 0.57)


## Tune only the wet lobe of the existing MultiMesh materials. No duplicate
## instances or extra passes; low-tier asphalt has no sodium uniform.
static func dress_street(street: Node, stage: int, district: StringName = &"") -> void:
	var lit := stage >= DistrictData.Stage.STREETS
	var curb := street.get_node_or_null(^"CurbMM") as MultiMeshInstance3D
	if curb != null and curb.material_override is ShaderMaterial:
		var stone := curb.material_override as ShaderMaterial
		stone.set_shader_parameter(&"edge_bevel_ao", 0.20)
		stone.set_shader_parameter(&"wet_roughness", 0.41 if lit else 0.43)
	var road := street.get_node_or_null(^"RoadMM") as MultiMeshInstance3D
	if road == null or road.multimesh == null or road.multimesh.mesh == null:
		return
	var asphalt_mat := road.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	if asphalt_mat != null and asphalt_mat.get_shader_parameter(&"sodium_bounce_energy") != null:
		asphalt_mat.set_shader_parameter(&"sodium_bounce_energy", 0.035 if lit else 0.031)
		var id := DistrictThemes.current_id if district == &"" else district
		var mist: Color = DistrictThemes.get_theme(id)["fog"]
		asphalt_mat.set_shader_parameter(&"mist_sky_tint", Vector3(mist.r, mist.g, mist.b) * 0.125)
