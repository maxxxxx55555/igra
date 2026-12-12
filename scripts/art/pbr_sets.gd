extends RefCounted
## Keep a material's three maps together. A missing or damaged export uses
## the shipped fallback, never a mix of two unrelated normal/height fields.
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
	if blocks == null:
		return
	var material := blocks.material_override as ShaderMaterial
	if material == null:
		return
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
