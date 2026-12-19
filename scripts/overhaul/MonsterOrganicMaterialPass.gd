class_name MonsterOrganicMaterialPass
extends Node

## MonsterRig owns each reactive skin. Finish it once at construction;
## only legacy meshes without a rig share the cached fallback below.
const HIDE_MAP := "res://assets/textures/pbr/monster_hide_%s.webp"
const WET_MAP := "res://assets/textures/pbr/organic_wet_%s.webp"
const REST_RIM := 0.035
const BEAM_RIM := 0.15
const ROUGH_MAX := 0.72

# Pigment, normal strength, texel frequency. Damp cloth stays softer
# than chipped plates. No part of a resting skin emits light.
const FINISH := {
	&"rotter": [Color("#584e37"), 0.52, 1.30],
	&"crawler": [Color("#374944"), 0.56, 1.75],
	&"hound": [Color("#524236"), 0.39, 1.80],
	&"hunter": [Color("#38424e"), 0.37, 1.56],
	&"brute": [Color("#574338"), 0.54, 1.15],
	&"shadow": [Color("#212935"), 0.27, 1.20],
	&"watcher": [Color("#49504a"), 0.36, 1.44],
	&"burner": [Color("#633c2f"), 0.57, 1.38],
	&"sharpshooter": [Color("#3c483f"), 0.33, 1.66],
	&"tvar": [Color("#57393d"), 0.47, 1.05],
	&"destroyer": [Color("#3b4149"), 0.63, 1.22],
	&"boss": [Color("#423747"), 0.51, 0.96],
}
const DEFAULT_FINISH := [Color("#403d3b"), 0.42, 1.50]

# Materials own the remap; no loaded district means no retained texture.
static var _rough_cache: WeakRef
static var _rough_key := ""
var _shared_mats: Dictionary = {}


static func _map(channel: String) -> Texture2D:
	for pattern: String in [HIDE_MAP, WET_MAP]:
		var path := pattern % channel
		if ResourceLoader.exists(path, "Texture2D"):
			var tex := ResourceLoader.load(path, "Texture2D") as Texture2D
			if tex != null:
				return tex
	return null


static func _bounded_roughness(src: Texture2D) -> Texture2D:
	if src == null:
		return null
	if _rough_key == src.resource_path and _rough_cache != null:
		var cached := _rough_cache.get_ref() as Texture2D
		if cached != null:
			return cached
	var image := src.get_image()
	if image == null or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	# Composite a constant white veil once, not in every fragment:
	# 0.72 * (149/255 + (106/255) * map) = 0.421..0.72.
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	var veil := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
	veil.fill(Color(1.0, 1.0, 1.0, 149.0 / 255.0))
	image.blend_rect(veil, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	image.convert(Image.FORMAT_R8)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.resource_name = src.resource_path.get_file()
	_rough_key = src.resource_path
	_rough_cache = weakref(texture)
	return texture


static func _finish(mat: StandardMaterial3D, id: StringName) -> void:
	var finish: Array = FINISH.get(id, DEFAULT_FINISH)
	mat.albedo_color = finish[0]
	var plated := id in [&"brute", &"destroyer", &"tvar"]
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.normal_scale = float(finish[1]) + (0.10 if plated else 0.04)
	mat.uv1_scale = Vector3.ONE * float(finish[2]) * 0.86
	mat.metallic = 0.0
	mat.metallic_specular = 0.24 if plated else 0.18
	mat.albedo_texture = _map("albedo")
	mat.normal_texture = _map("normal")
	mat.normal_enabled = mat.normal_texture != null
	mat.roughness_texture = _bounded_roughness(_map("rough"))
	mat.roughness = ROUGH_MAX if mat.roughness_texture != null else 0.63
	mat.emission_enabled = false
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
	_finish(mat, key)
	_shared_mats[key] = mat
	return mat


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.enemy_spawned.is_connected(upgrade_monster):
		EventBus.enemy_spawned.disconnect(upgrade_monster)
	_shared_mats.clear()
