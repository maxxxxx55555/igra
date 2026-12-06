class_name MonsterOrganicMaterialPass
extends Node

## Realistic Wet Organic PBR Material Pass for Monsters (Pack 2A Extra).
## Uses dedicated seamless organic_wet_{albedo,normal,rough}.webp maps with per-archetype cached
## materials so monsters look damp, grounded, and non-plastic under rain/flashlight with 0 extra draw calls.

const ORG_ALB: String = "res://assets/textures/pbr/organic_wet_albedo.webp"
const ORG_NRM: String = "res://assets/textures/pbr/organic_wet_normal.webp"
const ORG_RGH: String = "res://assets/textures/pbr/organic_wet_rough.webp"

const ARCHETYPE_TINTS: Dictionary = {
	"shadow":  Color(0.14, 0.16, 0.18),
	"watcher": Color(0.26, 0.27, 0.24),
	"hunter":  Color(0.28, 0.24, 0.22),
	"brute":   Color(0.25, 0.23, 0.21),
	"crawler": Color(0.22, 0.24, 0.21),
	"rotter":  Color(0.26, 0.25, 0.20),
	"default": Color(0.25, 0.24, 0.23),
}

var _scan_timer: float = 0.2
var _processed: Dictionary = {}
var _shared_mats: Dictionary = {}


func _ready() -> void:
	name = "MonsterOrganicMaterialPass"


func _process(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return
	_scan_timer = 1.0
	for id: int in _processed.keys():
		if not is_instance_id_valid(id):
			_processed.erase(id)
	for m: Node in get_tree().get_nodes_in_group("monsters"):
		if not (m is Node3D) or not is_instance_valid(m):
			continue
		var id: int = m.get_instance_id()
		if _processed.has(id):
			continue
		_processed[id] = true
		upgrade_monster(m as Node3D)


func upgrade_monster(mob: Node3D) -> void:
	if mob == null or not is_instance_valid(mob):
		return
	var low := String(mob.name).to_lower()
	var key := "default"
	for arch: String in ARCHETYPE_TINTS.keys():
		if arch != "default" and arch in low:
			key = arch
			break
	for child: Node in mob.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or "eye" in mi.name.to_lower() or "glint" in mi.name.to_lower():
			continue
		if mi.material_override == null:
			mi.material_override = _get_shared_material(key)
		var skin := mi.material_override as StandardMaterial3D
		if skin != null and skin.albedo_texture != null and skin.albedo_texture.resource_path == ORG_ALB:
			mi.set_meta(&"organic_pbr_applied", true)


func _get_shared_material(key: String) -> StandardMaterial3D:
	if _shared_mats.has(key):
		return _shared_mats[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = ARCHETYPE_TINTS.get(key, ARCHETYPE_TINTS["default"]) as Color
	mat.roughness = 0.46
	mat.metallic = 0.04
	mat.rim_enabled = true
	mat.rim = 0.24
	mat.rim_tint = 0.30
	if ResourceLoader.exists(ORG_ALB):
		mat.albedo_texture = load(ORG_ALB) as Texture2D
	if ResourceLoader.exists(ORG_NRM):
		mat.normal_enabled = true
		mat.normal_texture = load(ORG_NRM) as Texture2D
		mat.normal_scale = 0.85
	if ResourceLoader.exists(ORG_RGH):
		mat.roughness = 1.0
		mat.roughness_texture = load(ORG_RGH) as Texture2D
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(1.6, 1.6, 1.6)
	_shared_mats[key] = mat
	return mat

func _exit_tree() -> void:
	_processed.clear()
	_shared_mats.clear()
