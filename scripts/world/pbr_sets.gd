extends RefCounted
## Shared triplanar material setup for district props.

const DIR: String = "res://assets/textures/pbr/"
# Repeats per metre, then relief strength. Keep aggregate finer than panel joints.
const SURFACE_SCALE := {
	"wet_asphalt": Vector2(0.56, 0.66),
	"cracked_concrete": Vector2(0.48, 0.66),
	"panel_facade": Vector2(0.32, 0.54),
	"painted_brick": Vector2(0.58, 0.61),
	"well_brick": Vector2(0.68, 0.58),
	"ceramic_tile": Vector2(0.80, 0.48),
	"dead_grass": Vector2(0.67, 0.64),
	"plywood": Vector2(0.73, 0.52),
	"rusted_metal": Vector2(0.82, 0.59),
	"manhole_cast_iron": Vector2(1.0, 0.69),
	"organic_wet": Vector2(1.24, 0.55),
	"cloth": Vector2(2.2, 0.80),
	"wood_siding": Vector2(0.42, 0.62),
	"red_brick_school": Vector2(0.40, 0.68),
	"mint_hospital_tile": Vector2(0.34, 0.54),
	"slate_stone": Vector2(0.34, 0.72),
	"corrugated_steel": Vector2(0.38, 0.78),
	"factory_soot_brick": Vector2(0.36, 0.68),
	"ribbed_concrete": Vector2(0.30, 0.66),
	"concrete_slabs": Vector2(0.28, 0.64),
	"ballast_gravel": Vector2(0.65, 0.78),
	"photo_wood_slats": Vector2(0.56, 1.0),
	"photo_birch_bark": Vector2(0.52, 1.0),
	"photo_alder_bark": Vector2(0.48, 1.0),
	"photo_wet_brick": Vector2(0.80, 1.0),
	"photo_sage_siding": Vector2(0.42, 1.0),
	"photo_cream_plaster": Vector2(0.38, 1.0),
	"photo_red_enamel_metal": Vector2(0.62, 1.0),
	"photo_cast_iron": Vector2(0.68, 1.0),
}
# Depth of the baked height in hundredths of a tile. The engine skips it on triplanar materials.
const PARALLAX := {"photo_wet_brick": 1.9, "photo_birch_bark": 0.9, "photo_alder_bark": 1.1}

# What the close relief of a set is made of; these are the surfaces a player stands against.
const _GRAIN := preload("res://assets/textures/pbr/detail_wood_bark_normal.webp")
const _SAND := preload("res://assets/textures/pbr/detail_plaster_brick_normal.webp")
const DETAIL := {
	"photo_wood_slats": _GRAIN,
	"photo_birch_bark": _GRAIN,
	"photo_alder_bark": _GRAIN,
	"photo_cream_plaster": _SAND,
	"cracked_concrete": _SAND,
}
const _CLOSE := preload("res://assets/shaders/prop_detail.gdshader")

static func _resolve_tex(base_no_ext: String) -> String:
	var wp: String = base_no_ext + ".webp"
	if ResourceLoader.exists(wp):
		return wp
	var pp: String = base_no_ext + ".png"
	if ResourceLoader.exists(pp):
		return pp
	return ""

static func allow_parallax() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var settings := tree.root.get_node_or_null("SettingsManager") if tree != null else null
	if settings != null:
		return int(settings.call("get_setting", "graphics_tier", 2)) >= 2
	return not OS.has_feature("android")

static func apply(mat: StandardMaterial3D, set_name: String) -> StandardMaterial3D:
	if set_name.is_empty():
		return mat
	var alb_path: String = _resolve_tex(DIR + set_name + "_albedo")
	if alb_path.is_empty():
		return mat
	var profile: Vector2 = SURFACE_SCALE.get(set_name, Vector2(0.5, 0.5))
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.metallic = 0.0
	mat.metallic_specular = 0.21
	if set_name == "manhole_cast_iron":
		mat.metallic = 0.58
		mat.metallic_specular = 0.32
	elif set_name == "photo_cast_iron":
		mat.metallic = 0.48
		mat.metallic_specular = 0.30
	elif set_name == "photo_red_enamel_metal":
		mat.metallic = 0.24
		mat.metallic_specular = 0.34
	elif set_name == "rusted_metal":
		mat.metallic = 0.17
		mat.metallic_specular = 0.26
	mat.albedo_texture = load(alb_path)
	if not mat.vertex_color_use_as_albedo:
		mat.albedo_color = Color.WHITE
	var nrm_path: String = _resolve_tex(DIR + set_name + "_normal")
	if not nrm_path.is_empty():
		mat.normal_enabled = true
		mat.normal_scale = minf(mat.normal_scale, profile.y)
		mat.normal_texture = load(nrm_path)
	var orm_path: String = _resolve_tex(DIR + set_name + "_orm")
	if not orm_path.is_empty():
		var orm_tex := load(orm_path) as Texture2D
		mat.ao_enabled = true
		mat.ao_light_affect = 0.45
		mat.ao_texture = orm_tex
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.roughness = 1.0
		mat.roughness_texture = orm_tex
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.metallic = 1.0
		mat.metallic_texture = orm_tex
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	else:
		var rgh_path: String = _resolve_tex(DIR + set_name + "_rough")
		if not rgh_path.is_empty():
			mat.roughness = 1.0
			mat.roughness_texture = load(rgh_path)
	if PARALLAX.has(set_name):
		mat.heightmap_texture = load(DIR + set_name + "_height.webp")
		mat.heightmap_deep_parallax = true
		mat.heightmap_min_layers = 4
		mat.heightmap_max_layers = 4
		mat.heightmap_scale = PARALLAX[set_name]
		mat.heightmap_enabled = allow_parallax()
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * profile.x
	return mat

## The same surface with pores, sand or grain on it at arm's length. Call it last: it copies what the caller has set. The shader drops the
## small relief and the parallax by itself where `mobile_fast` is on, so a change of the graphics tier needs nothing from here.
static func detailed(mat: StandardMaterial3D, set_name: String) -> Material:
	if not DETAIL.has(set_name) or mat.albedo_texture == null:
		return mat
	var close := ShaderMaterial.new()
	close.shader = _CLOSE
	close.set_shader_parameter(&"tint", mat.albedo_color)
	close.set_shader_parameter(&"albedo_tex", mat.albedo_texture)
	close.set_shader_parameter(&"normal_tex", mat.normal_texture)
	close.set_shader_parameter(&"normal_scale", mat.normal_scale)
	close.set_shader_parameter(&"scale", mat.uv1_scale.x)
	close.set_shader_parameter(&"own_uv", not mat.uv1_triplanar)
	close.set_shader_parameter(&"specular", 0.0 if mat.specular_mode == BaseMaterial3D.SPECULAR_DISABLED else mat.metallic_specular)
	close.set_shader_parameter(&"detail_normal", DETAIL[set_name])
	if set_name == "photo_birch_bark":
		# The palest bark in the game: an arm away the torch left it no grain.
		close.set_shader_parameter(&"tint", mat.albedo_color * Color(0.86, 0.85, 0.84))
		close.set_shader_parameter(&"detail_across", true)
		close.set_shader_parameter(&"detail_depth", 0.55)
	if mat.ao_texture != null:
		close.set_shader_parameter(&"orm_tex", mat.ao_texture)
	else:
		close.set_shader_parameter(&"rough_tex", mat.roughness_texture)
		close.set_shader_parameter(&"rough", mat.roughness)
		close.set_shader_parameter(&"metal", mat.metallic)
		close.set_shader_parameter(&"packed", false)
	if mat.heightmap_texture != null:
		close.set_shader_parameter(&"height_tex", mat.heightmap_texture)
		close.set_shader_parameter(&"height_scale", mat.heightmap_scale * 0.01)
	return close
