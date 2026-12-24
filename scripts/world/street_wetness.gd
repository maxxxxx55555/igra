extends Node
## One weather binding per StreetBuilder. Reuse the district's batches;
## Native asphalt shares its mask lookup with rain. Only legacy materials use an overlay.

const _NATIVE := preload("res://assets/shaders/soviet_road.gdshader")
const _DISTANCE_CONE := preload("res://assets/shaders/lamp_cone.gdshader")
const MATERIAL: String = "res://assets/env/mat_wet_asphalt.tres"
const REFLECTION_BY_TIER: Array[float] = [0.0, 0.28, 0.44, 0.44]
const MIN_RAIN: float = 0.05
const MAX_PATCHES: int = 36
const COMFORT_KEYS: Array[String] = ["reduce_camera_motion", "reduce_ui_motion", "reduce_flash"]

var _road: MultiMeshInstance3D
var _mat: ShaderMaterial
var _native: ShaderMaterial
var _road_wetness := -1.0
var _road_relief := 0.0
var _route_paving: Dictionary[ShaderMaterial, Color] = {}
var _route_kerb: ShaderMaterial
var _moon_direction := Vector3(0.0, 1.0, 0.0)
var _pools: ShaderMaterial
var _district: StringName
var _rain: float
var _fog_material: ShaderMaterial
var _legacy_weather: CanvasItem
var _legacy_weather_alpha := 1.0

func _ready() -> void:
	_road = get_parent() as MultiMeshInstance3D
	_mat = (load(MATERIAL) as ShaderMaterial).duplicate() as ShaderMaterial
	_rain = WeatherSystem.rain_strength()
	EventBus.weather_changed.connect(_on_weather_changed)
	EventBus.settings_changed.connect(_on_setting_changed)
	EventBus.district_stage_changed.connect(_on_stage_changed)
	var street := _road.get_parent()
	if street.has_signal(&"streets_ready"):
		_district = street.get("district_id")
		# The street and its props are sibling deferred builds.
		street.connect(&"streets_ready", _bind_district, CONNECT_DEFERRED)
	_apply()

func _exit_tree() -> void:
	_restore_weather_overlay()
	if is_instance_valid(EventBus):
		if EventBus.weather_changed.is_connected(_on_weather_changed):
			EventBus.weather_changed.disconnect(_on_weather_changed)
		if EventBus.settings_changed.is_connected(_on_setting_changed):
			EventBus.settings_changed.disconnect(_on_setting_changed)
		if EventBus.district_stage_changed.is_connected(_on_stage_changed):
			EventBus.district_stage_changed.disconnect(_on_stage_changed)
	if is_instance_valid(_road) and _mat != null and _road.material_overlay == _mat:
		_road.material_overlay = null

func _bind_district() -> void:
	if not is_inside_tree():
		return
	var patches := _road.get_node_or_null(^"../../Props/DistrictDressing/Puddles") as MultiMeshInstance3D
	var lamps := _road.get_node_or_null(^"../../Props/StreetlightPolesBatched") as MultiMeshInstance3D
	if patches != null:
		_pools = patches.material_override as ShaderMaterial
		if _pools != null and lamps != null and lamps.multimesh.instance_count > 0:
			_pools.set_shader_parameter(&"lamp_heads", _nearest_heads(patches, lamps))
	var scene := get_tree().current_scene
	var moon := scene.get_node_or_null(^"Moon") as DirectionalLight3D if scene != null else null
	if moon != null:
		_moon_direction = moon.global_basis.z.normalized()
		if _pools != null:
			_pools.set_shader_parameter(&"moon_direction", _moon_direction)
	if _district == &"suburbs":
		# DistrictDressing sets the finished opaque film after the road mesh is made.
		_bind_road()
		if _native != null:
			_road_wetness = float(_native.get_shader_parameter(&"wetness"))
			_road_relief = float(_native.get_shader_parameter(&"normal_strength"))
	elif _district == &"power_station":
		for path: NodePath in [^"../SidewalkMM", ^"../CurbMM"]:
			var paving := _road.get_node_or_null(path) as MultiMeshInstance3D
			if paving != null and paving.material_override is ShaderMaterial:
				var mat := paving.material_override as ShaderMaterial
				_route_paving[mat] = mat.get_shader_parameter(&"paving_tint")
				if paving.name == &"CurbMM":
					_route_kerb = mat
	_apply()

## Project one real lamp per pool, once at assembly. Freeze in world
## space, not camera space: walking changes the streak, never the source.
static func _nearest_heads(patches: MultiMeshInstance3D, lamps: MultiMeshInstance3D) -> PackedVector4Array:
	var heads := PackedVector3Array()
	# Use the builders' CPU placements. Reading instance transforms back
	# from a MultiMesh can stall the driver or yield the identity transform.
	for pole: Vector3 in lamps.get_meta(&"spots", []):
		heads.append(lamps.to_global(pole + CityStreetProps._LAMP_HEAD_OFFSET))
	var result := PackedVector4Array()
	result.resize(MAX_PATCHES)
	var spots: Array = patches.get_meta(&"spots", [])
	for i in mini(MAX_PATCHES, spots.size()):
		var at := patches.to_global((spots[i] as Transform3D).origin)
		var best := INF
		var nearest := Vector3.ZERO
		for head: Vector3 in heads:
			var distance := at.distance_squared_to(head)
			if distance < best:
				nearest = head
				best = distance
		result[i] = Vector4(nearest.x, nearest.y, nearest.z, 1.0 / (1.0 + best * 0.009))
	return result

## LampDetails still owns the material and writes the same stage uniforms.
## Replace the shader once, keeping its sorting priority and initial values.
func _bind_cones() -> void:
	var batch := _road.get_node_or_null(^"../../Props/DistrictDressing/LampDetails/LampCones") as MultiMeshInstance3D
	if batch == null or not batch.material_override is ShaderMaterial:
		return
	var material := batch.material_override as ShaderMaterial
	if material.shader == _DISTANCE_CONE:
		return
	var values: Dictionary = {}
	for key: StringName in [&"cone_color", &"intensity", &"fresnel_power", &"vertical_fade"]:
		values[key] = material.get_shader_parameter(key)
	material.shader = _DISTANCE_CONE
	for key: StringName in values:
		if values[key] != null:
			material.set_shader_parameter(key, values[key])


func _bind_road() -> void:
	var base := _road.material_override as ShaderMaterial
	if _road.material_override == null and _road.multimesh != null and _road.multimesh.mesh != null:
		base = _road.multimesh.mesh.surface_get_material(0) as ShaderMaterial
	_native = base if base != null and base.shader == _NATIVE and base.get_shader_parameter(&"district_road") == true else null


func _on_stage_changed(id: StringName, stage: int) -> void:
	if id != _district:
		return
	var powered_road := stage > DistrictData.Stage.DARK
	_mute_weather_overlay()
	if _fog_material != null:
		_fog_material.set_shader_parameter(&"air_light", [0.0, 0.0, 0.45, 0.70][clampi(stage, 0, 3)])
	for mat in _route_paving:
		var pigment := _route_paving[mat]
		if stage >= DistrictData.Stage.STREETS:
			# Pale precast kerb against coarser paving; both still require
			# real incident light. Leave the road, sky and DARK grade alone.
			pigment = pigment.lerp(Color("#72786c"), 0.68 if mat == _route_kerb else 0.32)
		mat.set_shader_parameter(&"paving_tint", pigment)
	if _native != null:
		_native.set_shader_parameter(&"road_powered", powered_road)
		if _district == &"suburbs" and _road_wetness >= 0.0:
			# The dark arrival has damp aggregate, not a polished coat.
			# After restoration use the authored film and its normal map.
			_native.set_shader_parameter(&"wetness", _road_wetness if powered_road else 0.0)
			_native.set_shader_parameter(&"normal_strength", _road_relief if powered_road else _road_relief * 0.59)
	else:
		_mat.set_shader_parameter(&"powered", powered_road)
	if _pools != null:
		var powered := stage >= DistrictData.Stage.STREETS
		var sodium := 1.0 if stage >= DistrictData.Stage.FULL else 0.68
		_pools.set_shader_parameter(&"sodium_power", sodium if powered else 0.0)

## Legacy screen-space streaks cannot receive scene lighting, and on a long
## phone they gather in the corner over the battery. The street has rain of
## its own that burns in the lamps, so this layer is mute at every stage;
## weather and audio stay. Canvas self modulation keeps UI/tier visibility
## ownership with WeatherOverlay and restores it on travel.
func _mute_weather_overlay() -> void:
	var scene := get_tree().current_scene
	if _district != StringName(DistrictManager.current_district) or scene == null or scene.scene_file_path != Routes.GAME or not scene.is_ancestor_of(self):
		return
	if not is_instance_valid(_legacy_weather):
		var found_weather := UIManager.find_children("WeatherOverlay", "CanvasItem", true, false)
		_legacy_weather = found_weather[0] as CanvasItem if not found_weather.is_empty() else null
		if _legacy_weather == null:
			return
		_legacy_weather_alpha = _legacy_weather.self_modulate.a
	_legacy_weather.self_modulate.a = 0.0


func _restore_weather_overlay() -> void:
	if is_instance_valid(_legacy_weather):
		_legacy_weather.self_modulate.a = _legacy_weather_alpha
	_legacy_weather = null


func _on_weather_changed(_weather: int, _name: String, _fog: float, rain: float) -> void:
	_rain = clampf(rain, 0.0, 1.0)
	_apply()

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "graphics_tier" or key in COMFORT_KEYS:
		_apply()
		if key == "graphics_tier":
			# High can create fog cards after this signal reaches RoadMM.
			_apply.call_deferred()

func _apply() -> void:
	if not is_inside_tree():
		return
	var tier := clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, REFLECTION_BY_TIER.size() - 1)
	var moving := true
	for key in COMFORT_KEYS:
		if bool(SettingsManager.get_setting(key, false)):
			moving = false
			break
	var ripples := _rain if tier > 0 and moving and _rain > MIN_RAIN else 0.0
	_bind_road()
	var wet := _rain if _rain > MIN_RAIN else 0.0
	var target := _native if _native != null else _mat
	target.set_shader_parameter(&"rain_amount" if _native != null else &"wetness", wet)
	target.set_shader_parameter(&"reflection_strength", REFLECTION_BY_TIER[tier])
	target.set_shader_parameter(&"rain_motion", ripples)
	target.set_shader_parameter(&"moon_direction", _moon_direction)
	_road.material_overlay = _mat if _native == null and wet > 0.0 else null
	_on_stage_changed(_district, PowerGrid.get_stage(_district))
	_bind_cones()
	if _pools != null:
		_pools.set_shader_parameter(&"rain_motion", ripples)
		_pools.set_shader_parameter(&"film_density", (0.29 if _district == &"park" else 0.48) + wet * 0.16)
	# All three fog cards share a material. Weather alone cannot reveal it.
	var fog := _road.get_node_or_null(^"../../Props/DistrictDressing/FogCard0") as GeometryInstance3D
	_fog_material = fog.material_override as ShaderMaterial if fog != null else null
	if _fog_material != null:
		_fog_material.set_shader_parameter(&"weather_motion", moving)
		_fog_material.set_shader_parameter(&"wet_air", wet)
		_fog_material.set_shader_parameter(&"air_light", [0.0, 0.0, 0.45, 0.70][clampi(PowerGrid.get_stage(_district), 0, 3)])
	for path: NodePath in [^"../../Props/TreeLeavesBatched", ^"../../Props/Skyline/DeadGrass", ^"../../Props/DistrictDressing/LampPools", ^"../../Props/DistrictDressing/LampDetails/LampCones"]:
		var batch := _road.get_node_or_null(path) as GeometryInstance3D
		if batch != null and batch.material_override is ShaderMaterial:
			(batch.material_override as ShaderMaterial).set_shader_parameter(&"weather_motion", moving)
