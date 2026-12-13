class_name MonsterOrganicMaterialPass
extends Node

## MonsterRig owns each reactive skin. Finish it once at construction;
## only legacy meshes without a rig share the cached fallback below.
const ORG_ALB := "res://assets/textures/pbr/organic_wet_albedo.webp"
const ORG_NRM := "res://assets/textures/pbr/organic_wet_normal.webp"
const ORG_RGH := "res://assets/textures/pbr/organic_wet_rough.webp"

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

static var _iris: StandardMaterial3D
var _shared_mats: Dictionary = {}


static func _finish(mat: StandardMaterial3D, id: StringName) -> void:
	var finish: Array = FINISH.get(id, DEFAULT_FINISH)
	mat.albedo_color = finish[0]
	var plated := id in [&"brute", &"destroyer", &"tvar"]
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.normal_scale = float(finish[1]) + (0.10 if plated else 0.04)
	mat.uv1_scale = Vector3.ONE * float(finish[2]) * 0.86
	mat.metallic = 0.0
	mat.metallic_specular = 0.24 if plated else 0.18
	mat.roughness = 0.80
	if mat.roughness_texture != null:
		mat.roughness = 0.94 if plated else 1.0
	mat.rim_enabled = true
	mat.rim = 0.07
	mat.rim_tint = 0.38


static func finish_rig(torso: Node3D, id: StringName, skin: StandardMaterial3D) -> void:
	# The same object reaches the articulated mesh, shell, limbs and LOD.
	# Replacing it would sever the rig's hit/fall feedback.
	if skin != null:
		_finish(skin, id)
	# Only the always-present iris batch. The singular EyeGlint nodes
	# that respond to the player's beam are a different effect.
	var eyes := torso.get_node_or_null(^"HeadMesh/EyeGlints") as MultiMeshInstance3D
	if eyes == null:
		return
	if _iris == null:
		_iris = StandardMaterial3D.new()
		_iris.albedo_color = Color("#966537")
		_iris.roughness = 0.38
		_iris.metallic_specular = 0.25
	eyes.material_override = _iris


func _ready() -> void:
	name = "MonsterOrganicMaterialPass"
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
	if ResourceLoader.exists(ORG_ALB):
		mat.albedo_texture = load(ORG_ALB) as Texture2D
	if ResourceLoader.exists(ORG_NRM):
		mat.normal_enabled = true
		mat.normal_texture = load(ORG_NRM) as Texture2D
	if ResourceLoader.exists(ORG_RGH):
		mat.roughness_texture = load(ORG_RGH) as Texture2D
	mat.uv1_triplanar = true
	_finish(mat, key)
	_shared_mats[key] = mat
	return mat


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.enemy_spawned.is_connected(upgrade_monster):
		EventBus.enemy_spawned.disconnect(upgrade_monster)
	_shared_mats.clear()
