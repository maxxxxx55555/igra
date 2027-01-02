class_name PeriodGlbKit
extends RefCounted
## Blender-baked 1980s hero props (tools/blender/build_hero_1980s.py, and build_district_heroes_c58.py for the architecture of D4-D11). A GLB carries named
## material slots and no pictures; the maps that lie beside it are bound here, once per game.
## `mesh(MAILBOX)` is ready to place: front towards +Z, foot at y = 0, no light of its own.

const MAILBOX := &"mailbox_pochta_1980s"
const FUEL_PUMP := &"fuel_pump_1980s"
const SPRUCE_PLANTER := &"spruce_planter_1980s"
const VALVE_WHEEL := &"valve_wheel_1980s"
const SCHOOL_PORTICO := &"school_portico_1980s"
const HOSPITAL_CANOPY := &"hospital_canopy_1980s"
const MILITIA_CHECKPOINT := &"militia_checkpoint_1980s"
const WAREHOUSE_SHUTTER := &"warehouse_shutter_1980s"
const PIPE_BRIDGE := &"industrial_pipe_bridge_1980s"
const TRANSFORMER := &"substation_transformer_1980s"
const TURBINE_DUCT := &"power_turbine_duct_1980s"
const _DIR := "res://assets/models/period_1980s/"

static var _meshes := {}


static func clear_cache() -> void:
	_meshes.clear()


static func mesh(prop: StringName) -> ArrayMesh:
	if not _meshes.has(prop):
		_meshes[prop] = build(prop)
	return _meshes[prop]


## A copy of its own, without the slots in `leave_out`. `paint` colours the `paint` slot under its baked dirt.
static func build(prop: StringName, paint := Color.WHITE, leave_out: Array[StringName] = []) -> ArrayMesh:
	var scene := (load(_DIR + prop + ".glb") as PackedScene).instantiate()
	var model := scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var built := model.mesh.duplicate() as ArrayMesh
	scene.free()
	built.shadow_mesh = null # It pairs with the surfaces by number, and some of them go.
	for i in range(built.get_surface_count() - 1, -1, -1):
		var slot := StringName(built.surface_get_material(i).resource_name)
		if slot in leave_out:
			built.surface_remove(i)
		else:
			built.surface_set_material(i, _skin(prop, slot, paint))
	return built


static func _skin(prop: StringName, slot: StringName, paint: Color) -> StandardMaterial3D:
	var skin := StandardMaterial3D.new()
	skin.resource_name = slot
	var albedo := load(_DIR + prop + "_albedo.webp") as Texture2D
	var normal := load(_DIR + prop + "_normal.webp") as Texture2D
	var orm := load(_DIR + prop + "_orm.webp") as Texture2D
	skin.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	skin.normal_enabled = true
	skin.normal_texture = normal
	skin.ao_enabled = true
	skin.ao_light_affect = 0.45
	skin.ao_texture = orm
	skin.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	skin.roughness_texture = orm
	skin.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	skin.metallic = 1.0
	skin.metallic_texture = orm
	skin.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	skin.metallic_specular = 0.25
	if slot == &"paint":
		# The map holds mud, rust and primer with their cover in alpha, so any colour can lie below.
		skin.albedo_color = paint
		skin.detail_enabled = true
		skin.detail_albedo = albedo
		skin.detail_normal = normal
		return skin
	skin.albedo_texture = albedo
	if slot == &"glass":
		skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	elif slot == &"boughs":
		skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		skin.alpha_scissor_threshold = 0.5
		skin.albedo_color = Color(0.66, 0.80, 0.84) # Sodium lamps turn a plain green into yellow leaves.
		skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	return skin
