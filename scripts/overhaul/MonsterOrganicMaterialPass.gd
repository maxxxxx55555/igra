class_name MonsterOrganicMaterialPass
extends Node

## MonsterRig owns each reactive skin. Finish it once at construction;
## only legacy meshes without a rig share the cached fallback below.
const HIDE_MAP := "res://assets/textures/pbr/monster_hide_%s.webp"
const WET_MAP := "res://assets/textures/pbr/organic_wet_%s.webp"
const REST_RIM := 0.0
const BEAM_RIM := 0.095
const DRY := Vector2(0.78, 0.92)
const DAMP := Vector2(0.28, 0.42)
const TILE := 256

# Intrinsic reflectance is pigmented diffuse hide, not a bronze highlight.
# Third component controls only the legacy triplanar fallback mesh scale.
const FINISH := {
	&"rotter": [Color("#a8a093"), 0.72, 1.30],
	&"crawler": [Color("#74958d"), 0.78, 1.75],
	&"hound": [Color("#9c796e"), 0.76, 1.80],
	&"starukha": [Color("#8c8378"), 0.72, 1.50],
	&"hunter": [Color("#748391"), 0.74, 1.56],
	&"brute": [Color("#aaa194"), 0.89, 1.15],
	&"shadow": [Color("#465064"), 0.52, 1.20],
	&"watcher": [Color("#93998b"), 0.62, 1.44],
	&"burner": [Color("#aa8781"), 0.94, 1.38],
	&"sharpshooter": [Color("#829087"), 0.68, 1.66],
	&"tvar": [Color("#967285"), 0.87, 1.05],
	&"destroyer": [Color("#9a9d9c"), 0.90, 1.22],
	&"boss": [Color("#d6cebf"), 0.59, 0.96],
}
const DEFAULT_FINISH := [Color("#82807c"), 0.72, 1.50]

# Materials own the remap; no loaded district means no retained texture.
static var _rough_cache: WeakRef
static var _rough_key := ""
static var _pore_cache: WeakRef
static var _pore_key := ""
var _shared_mats: Dictionary = {}


static func _map(channel: String) -> Texture2D:
	for pattern: String in [HIDE_MAP, WET_MAP]:
		var path := pattern % channel
		if ResourceLoader.exists(path, "Texture2D"):
			var tex := ResourceLoader.load(path, "Texture2D") as Texture2D
			if tex != null:
				return tex
	return null


# A compact, prebuilt atlas: dry material fills the first three quarters;
# only UVs explicitly assigned to tendon, wet cracks or bone enter the last
# quarter. This keeps one shared opaque material and one skinned surface.
static func _response(src: Texture2D, rough: bool) -> Texture2D:
	if src == null:
		return null
	var key := _rough_key if rough else _pore_key
	var cache := _rough_cache if rough else _pore_cache
	if key == src.resource_path and cache != null:
		var cached := cache.get_ref() as Texture2D
		if cached != null:
			return cached
	var image := src.get_image()
	if image == null or image.is_empty() or (image.is_compressed() and image.decompress() != OK):
		return null
	image.clear_mipmaps()
	image.resize(TILE, TILE, Image.INTERPOLATE_BILINEAR)
	image.convert(Image.FORMAT_L8)
	var samples := image.get_data()
	var dry := PackedByteArray()
	var wet := PackedByteArray()
	dry.resize(256)
	wet.resize(256)
	for i in 256:
		# Normalize the stock pore maps' narrow encoded value ranges. Keep the
		# desaturated cavities, not the permanent orange hue of the original.
		var u := smoothstep(72.0, 130.0, float(i)) if rough else smoothstep(16.0, 107.0, float(i))
		var a := lerpf(DRY.x, DRY.y, u) if rough else lerpf(0.33, 0.83, u)
		dry[i] = roundi(255.0 * a)
		wet[i] = roundi(255.0 * lerpf(DAMP.x, DAMP.y, u)) if rough else dry[i]
	for y in TILE:
		var lut := wet if y >= TILE * 3 / 4 else dry
		for x in TILE:
			var i := y * TILE + x
			samples[i] = lut[samples[i]]
	image = Image.create_from_data(TILE, TILE, false, Image.FORMAT_R8 if rough else Image.FORMAT_L8, samples)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.resource_name = "anatomical_response" if rough else "neutral_hide_pores"
	if rough:
		_rough_key = src.resource_path
		_rough_cache = weakref(texture)
	else:
		_pore_key = src.resource_path
		_pore_cache = weakref(texture)
	return texture


static func _finish(mat: StandardMaterial3D, id: StringName, sculpted := true) -> void:
	var finish: Array = FINISH.get(id, DEFAULT_FINISH)
	mat.albedo_color = finish[0]
	var plated := id in [&"brute", &"destroyer", &"tvar"]
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.normal_scale = float(finish[1])
	mat.uv1_triplanar = not sculpted
	mat.uv1_scale = Vector3.ONE if sculpted else Vector3.ONE * float(finish[2])
	mat.metallic = 0.0
	mat.metallic_specular = 0.34 if plated else 0.30
	mat.albedo_texture = _response(_map("albedo"), false)
	mat.normal_texture = _map("normal")
	mat.normal_enabled = mat.normal_texture != null
	mat.roughness_texture = _response(_map("rough"), true) if sculpted else null
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.roughness = 1.0 if mat.roughness_texture != null else 0.85
	mat.emission_enabled = false
	mat.emission = Color.BLACK
	mat.emission_energy_multiplier = 0.0
	mat.rim_enabled = true
	mat.rim = REST_RIM
	mat.rim_tint = 0.38


static func finish_rig(_torso: Node3D, id: StringName, skin: StandardMaterial3D) -> void:
	# The same object reaches the articulated mesh, shell, limbs and LOD.
	# Replacing it would sever the rig's hit/fall feedback.
	if skin != null:
		_finish(skin, id)


func _ready() -> void:
	name = "MonsterOrganicMaterialPass"
	if not EventBus.enemy_spawned.is_connected(upgrade_monster):
		EventBus.enemy_spawned.connect(upgrade_monster)
	for mob: Node in get_tree().get_nodes_in_group(&"monsters"):
		if mob is Node3D:
			upgrade_monster(mob as Node3D)


func upgrade_monster(mob: Node3D) -> void:
	if not is_instance_valid(mob) or mob.has_node(^"MonsterRig"):
		return
	var key := StringName(mob.get("monster_id")) if "monster_id" in mob else &""
	if not FINISH.has(key):
		var label := String(mob.name).to_lower()
		key = &"default"
		for arch: StringName in FINISH:
			if String(arch) in label:
				key = arch
				break
	for child: Node in mob.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.material_override != null or "eye" in mi.name.to_lower() or "glint" in mi.name.to_lower():
			continue
		if mi.mesh != null and mi.mesh.get_surface_count() > 0 and mi.get_active_material(0) != null:
			continue
		mi.material_override = _get_shared_material(key)
		mi.set_meta(&"organic_pbr_applied", true)


func _get_shared_material(key: StringName) -> StandardMaterial3D:
	if _shared_mats.has(key):
		return _shared_mats[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.uv1_triplanar = true
	_finish(mat, key, false)
	_shared_mats[key] = mat
	return mat


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.enemy_spawned.is_connected(upgrade_monster):
		EventBus.enemy_spawned.disconnect(upgrade_monster)
	_shared_mats.clear()
