extends Node
## The skyline builder grades its shared material once; the theme signal
## also handles older scenes with a standalone Ground tile.
## The Environment branch that used to live here was dead (its world_environment_path export was never set by
## world_bootstrap.gd); the live stage fog/ambient owner is scripts/world_env_setup.gd, the single writer.

# Cool scatter in the distance; the mercury/leaf tint remains visible
# through the sodium spill as power returns. Never raise the dark exposure.
const AIR := {
	&"suburbs": Color("#8996aa"),
	&"residential": Color("#a49294"),
	&"park": Color("#79967d"),
	&"school": Color("#948ca5"),
	&"hospital": Color("#9cb5a8"),
	&"gas_station": Color("#aa9383"),
	&"police": Color("#788aa5"),
	&"warehouses": Color("#889693"),
	&"industrial": Color("#6585a4"),
	&"substation": Color("#739bbc"),
	&"power_station": Color("#8b839a"),
}
const SODIUM := Color("#edb562")
const SPILL: Array[float] = [0.0, 0.055, 0.34, 0.46]
const BOUNCE: Array[float] = [0.0, 0.009, 0.032, 0.035]

@export var district_root_path: NodePath

var _root: Node3D
var _ready_done: bool = false

func _ready() -> void:
	_root = get_node_or_null(district_root_path) as Node3D
	if not DistrictThemes.theme_changed.is_connected(_apply):
		DistrictThemes.theme_changed.connect(_apply)
	if not EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.connect(_on_settings_changed)
	if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)
	_ready_done = true
	call_deferred("_apply", DistrictThemes.current_id)

func _exit_tree() -> void:
	if is_instance_valid(DistrictThemes) and DistrictThemes.theme_changed.is_connected(_apply):
		DistrictThemes.theme_changed.disconnect(_apply)
	if not is_instance_valid(EventBus):
		return
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)

func _on_settings_changed(key: String, _value: Variant) -> void:
	if key == "graphics_tier":
		_apply(DistrictThemes.current_id)

## «Тьма → зажглись фонари» (GDD §11.1) — раньше ambient менялся только при
## входе в район и никогда при восстановлении питания в уже загруженном.
func _on_stage_changed(district_id: StringName, _stage: int) -> void:
	if district_id == DistrictThemes.current_id:
		_apply(district_id)

func _apply(district_id: StringName) -> void:
	if not _ready_done:
		return
	var theme: Dictionary = DistrictThemes.get_theme(district_id)
	if _root != null:
		_apply_ground(_root, Color(theme.get("primary", Color.GRAY)), district_id)

## The live floor is a textureless shader on Skyline/DarkGround, not
## the fallback mesh called Ground. Always start from the linear palette
## so rebuilding a street or returning to it cannot compound a tint.
static func grade_skyline(blocks: MultiMeshInstance3D, district_id: StringName) -> void:
	var street := blocks.get_node_or_null(^"../../../StreetBuilder")
	if street != null:
		grade_asphalt(street, PowerGrid.get_stage(district_id), district_id)
	var theme := DistrictThemes.get_theme(district_id)
	var wall := blocks.material_override as ShaderMaterial
	if wall != null:
		var oxide: Color = theme["oxide"]
		wall.set_shader_parameter(&"wick_height", float(theme["wick"]))
		wall.set_shader_parameter(&"rust", Vector3(oxide.r, oxide.g, oxide.b))
	var ground := blocks.get_node_or_null(^"../DarkGround") as MeshInstance3D
	if ground == null or not ground.material_override is ShaderMaterial:
		return
	var mat := ground.material_override as ShaderMaterial
	var pigment: Color = theme["primary"]
	var earth := Vector3(pigment.r, pigment.g, pigment.b) * 0.12
	mat.set_shader_parameter(&"tint", earth)
	mat.set_shader_parameter(&"tint_b", earth * Vector3(0.82, 0.97, 0.76))

static func scattered_light(id: StringName, stage: int) -> Color:
	var sky: Color = AIR.get(id, AIR[&"suburbs"])
	return sky.lerp(SODIUM, SPILL[clampi(stage, 0, 3)])


## The base asphalt also carries its own emissive mist and lamp bounce.
## Meter it after the art pass on both initial build and live stage changes.
## Low has a simpler shader with no bounce uniforms.
static func grade_asphalt(street: Node, stage: int, district_id: StringName = &"") -> void:
	var road := street.get_node_or_null(^"RoadMM") as MultiMeshInstance3D
	if road == null or road.multimesh == null or road.multimesh.mesh == null:
		return
	var asphalt := road.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	if asphalt != null and asphalt.get_shader_parameter(&"sodium_bounce_energy") != null:
		# The shader adds the mist term to EMISSION, even at zero bounce.
		var mist := Vector3.ZERO
		if stage == DistrictData.Stage.PARTIAL:
			mist = Vector3(0.004, 0.006, 0.009)
		elif stage >= DistrictData.Stage.STREETS:
			var id := district_id if district_id != &"" else DistrictThemes.current_id
			var air := scattered_light(id, stage)
			mist = Vector3(air.r, air.g, air.b) * 0.125
		asphalt.set_shader_parameter(&"sodium_bounce_energy", BOUNCE[clampi(stage, 0, 3)])
		asphalt.set_shader_parameter(&"mist_sky_tint", mist)


## District floor tileset if the art pass generated one for this district;
## flat albedo_color tint always applies underneath/alongside it, so a
## district with no tileset yet still reads correctly (procedural fallback).
func _apply_ground(root: Node3D, c: Color, district_id: StringName) -> void:
	for child in root.get_children():
		if child is MeshInstance3D and String((child as MeshInstance3D).name) == "Ground":
			var mi: MeshInstance3D = child
			var m := StandardMaterial3D.new()
			m.albedo_color = c
			m.roughness = 0.95
			var tex_path := "res://assets/textures/tiles/%s_floor.webp" % String(district_id)
			if ResourceLoader.exists(tex_path):
				m.albedo_texture = load(tex_path)
				m.uv1_scale = Vector3(4.0, 4.0, 1.0)
			mi.material_override = m
