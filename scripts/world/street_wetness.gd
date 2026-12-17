extends Node
## One weather binding per StreetBuilder. Reuse the district's batches;
## RoadMM's existing overlay still leaves the render list when it's dry.

const MATERIAL: String = "res://assets/env/mat_wet_asphalt.tres"
const REFLECTION_BY_TIER: Array[float] = [0.0, 0.5, 0.85, 0.85]
const MIN_RAIN: float = 0.05
const MAX_PATCHES: int = 36
const COMFORT_KEYS: Array[String] = ["reduce_camera_motion", "reduce_ui_motion", "reduce_flash"]

var _road: MultiMeshInstance3D
var _mat: ShaderMaterial
var _pools: ShaderMaterial
var _district: StringName
var _rain: float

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
	if is_instance_valid(EventBus):
		if EventBus.weather_changed.is_connected(_on_weather_changed):
			EventBus.weather_changed.disconnect(_on_weather_changed)
		if EventBus.settings_changed.is_connected(_on_setting_changed):
			EventBus.settings_changed.disconnect(_on_setting_changed)
		if EventBus.district_stage_changed.is_connected(_on_stage_changed):
			EventBus.district_stage_changed.disconnect(_on_stage_changed)
	if is_instance_valid(_road) and _road.material_overlay == _mat:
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
		var direction := moon.global_basis.z.normalized()
		_mat.set_shader_parameter(&"moon_direction", direction)
		if _pools != null:
			_pools.set_shader_parameter(&"moon_direction", direction)
	_on_stage_changed(_district, PowerGrid.get_stage(_district))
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

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id != _district:
		return
	_mat.set_shader_parameter(&"powered", stage > DistrictData.Stage.DARK)
	if _pools != null:
		var powered := stage >= DistrictData.Stage.STREETS
		var sodium := 1.0 if stage >= DistrictData.Stage.FULL else 0.68
		_pools.set_shader_parameter(&"sodium_power", sodium if powered else 0.0)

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
	var ripples := _rain if moving and _rain > MIN_RAIN else 0.0
	_mat.set_shader_parameter(&"wetness", _rain)
	_mat.set_shader_parameter(&"reflection_strength", REFLECTION_BY_TIER[tier])
	_mat.set_shader_parameter(&"rain_motion", ripples if tier > 0 else 0.0)
	_road.material_overlay = _mat if _rain > MIN_RAIN else null
	if _pools != null:
		_pools.set_shader_parameter(&"rain_motion", ripples)
	# All three fog cards share a single material.
	for path: NodePath in [^"../../Props/DistrictDressing/FogCard0", ^"../../Props/TreeLeavesBatched", ^"../../Props/Skyline/DeadGrass"]:
		var batch := _road.get_node_or_null(path) as GeometryInstance3D
		if batch != null and batch.material_override is ShaderMaterial:
			(batch.material_override as ShaderMaterial).set_shader_parameter(&"weather_motion", moving)
