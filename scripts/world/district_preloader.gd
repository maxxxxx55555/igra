extends RefCounted
## Asks the loader thread for what the districts next to the current one (index +-1 in DISTRICTS) will load when they are
## built: their scene file and the street textures, so a first visit finds them cached instead of reading and parsing them on
## the main thread. The enemy, pickup and effect scenes need no request: they are `preload` constants, resident since their
## scripts compiled. Completed requests must be consumed with load_threaded_get; synchronous load() does not release their
## loader handles. The local cache then keeps those resources warm inside the active three-district window.

var _wanted: Array[String] = []
var _compiling: Dictionary = {}
var _pending: Array[String] = []
var _cache: Dictionary = {}

func request_around(district_id: StringName) -> void:
	var ids: Array[StringName] = DistrictSceneFactory.DISTRICTS
	var at: int = ids.find(district_id)
	if at < 0:
		return
	_wanted.clear()
	for idx in range(maxi(0, at - 1), mini(ids.size(), at + 2)):
		_wanted.append(DistrictSceneFactory.district_scene_path(ids[idx]))
	for texture in [StreetBuilder._TEX_ASPHALT, StreetBuilder._TEX_CONCRETE, CityStreetProps._TEX_BENCH]:
		_wanted.append(texture)
	for path in _cache.keys():
		if not _wanted.has(path):
			_cache.erase(path)
	collect_ready()
	for path in _wanted:
		_request(path)

## Bootstrap uses a separate short-lived owner, never the district window.
## Every sample uses the shipped shader and texture resources, not copies.
const _SHADERS := "res://assets/shaders/"
const _PBR := "res://assets/textures/pbr/"
const _ROAD_SET := StreetBuilder._PBR.ROOT + "wet_asphalt_"
const _MASK := "res://assets/textures/menu_canon_pbr/menu_asphalt_puddle_mask.webp"
const _SAMPLES := [
	["soviet_road", {&"albedo_tex": _ROAD_SET + "albedo.webp", &"normal_tex": _ROAD_SET + "normal.webp", &"puddle_mask_tex": _MASK}],
	["soviet_facade", {&"masonry_albedo": _PBR + "painted_brick_albedo.webp", &"masonry_normal": _PBR + "painted_brick_normal.webp", &"masonry_roughness": _PBR + "painted_brick_rough.webp"}],
	["wet_asphalt", {&"puddle_mask": _MASK}],
	["lamp_cone", {}],
	["viewmodel_tactical_pbr", {}],
	["viewmodel_gun", {&"albedo_map": _PBR + "rusted_metal_albedo.webp", &"normal_map": _PBR + "rusted_metal_normal.webp", &"rough_map": _PBR + "rusted_metal_rough.webp"}],
	["viewmodel_gun", {&"albedo_map": "res://assets/textures/surfaces/bench_wood_512.webp", &"normal_map": _PBR + "plywood_normal.webp", &"rough_map": _PBR + "plywood_rough.webp"}],
	["lamp_halo", {}],
	["lamp_mist", {}],
	["rain_streak", {}],
	["street_wire", {}],
	["muzzle_flare", {}],
	["soviet_window", {}],
	["monster_sculpt", {}],
]

## The player and the HUD compile these with themselves. One step each keeps the bar moving.
const _HELPERS: Array[String] = [
	"res://scripts/ui/quest_journal.gd", "res://scripts/overhaul/FirstPersonHandsRig.gd", "res://scripts/systems/footstep_system.gd",
	"res://scripts/ui/quick_slots.gd", "res://scripts/overhaul/RainLensWipeDirector.gd", "res://scripts/ui/pubg_touch_arc_layout.gd",
	"res://scripts/ui/hud_thermal_badge.gd", "res://scripts/player/flashlight.gd", "res://scripts/gameplay/noise_bomb.gd",
	"res://scripts/art/flashlight_viewmodel.gd",
]

static var _script_dep_cache: Dictionary = {}
var _preload_path := ""
var _preload_queue: Array[String] = []
var _preload_index := 0
var _preload_scripts: Array[Resource] = []

func request_material_samples() -> void:
	for sample: Array in _SAMPLES:
		var sources: Array = sample[1].values()
		sources.append(_SHADERS + String(sample[0]) + ".gdshader")
		for path: String in sources:
			if not _wanted.has(path):
				_wanted.append(path)
				_request(path)

func material_samples() -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	for sample: Array in _SAMPLES:
		var shader := _cache.get(_SHADERS + String(sample[0]) + ".gdshader") as Shader
		if shader == null:
			return []
		var material := ShaderMaterial.new()
		material.shader = shader
		for key: StringName in sample[1]:
			var texture := _cache.get(sample[1][key]) as Texture2D
			if texture == null:
				return []
			material.set_shader_parameter(key, texture)
		result.append(material)
	result[0].set_shader_parameter(&"district_road", true)
	result[0].set_shader_parameter(&"road_powered", true)
	result[2].set_shader_parameter(&"powered", true)
	result[6].set_shader_parameter(&"wood", 1.0)
	return result

func request_scene(path: String) -> bool:
	if path.is_empty() or not ResourceLoader.exists(path):
		return false
	var added := not _wanted.has(path)
	if added:
		_wanted.append(path)
	if _cache.has(path) or _pending.has(path):
		return true
	if _request(path):
		return true
	if added:
		_wanted.erase(path)
	return false

func scene_status(path: String, progress: Array = []) -> int:
	if _cache.has(path):
		return ResourceLoader.THREAD_LOAD_LOADED
	if not _pending.has(path):
		return ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	return ResourceLoader.load_threaded_get_status(path, progress)

func take_scene(path: String) -> PackedScene:
	collect_ready()
	if not _cache.has(path):
		return null
	var scene := _cache[path] as PackedScene
	_cache.erase(path)
	_wanted.erase(path)
	return scene

func begin_scene_preload(path: String) -> bool:
	if path.is_empty() or not ResourceLoader.exists(path):
		return false
	if _cache.has(path) or _pending.has(path):
		_preload_path = ""
		_preload_queue.clear()
		_preload_index = 0
		return true
	var deps: Array[String] = []
	_collect_script_deps(path, deps, {})
	_preload_path = path
	_preload_queue = _HELPERS.duplicate()
	_preload_queue.append_array(deps)
	_preload_index = 0
	_preload_scripts.clear()
	return true

func step_scene_preload(budget_ms: float = 16.0) -> float:
	if _preload_path.is_empty():
		return 1.0
	var total := _preload_queue.size()
	if total == 0:
		return 1.0
	var start_usec := Time.get_ticks_usec()
	while _preload_index < total:
		var dep_path := _preload_queue[_preload_index]
		_preload_index += 1
		var res := load(dep_path)
		if res != null:
			_preload_scripts.append(res)
		if float(Time.get_ticks_usec() - start_usec) / 1000.0 >= budget_ms:
			break
	return clampf(float(_preload_index) / float(total), 0.0, 1.0)

func finish_scene_request(path: String) -> bool:
	if path.is_empty() or not ResourceLoader.exists(path):
		return false
	var added := not _wanted.has(path)
	if added:
		_wanted.append(path)
	if _cache.has(path) or _pending.has(path):
		_preload_path = ""
		_preload_queue.clear()
		_preload_index = 0
		_preload_scripts.clear()
		return true
	while _preload_index < _preload_queue.size():
		var dep_path := _preload_queue[_preload_index]
		_preload_index += 1
		var res := load(dep_path)
		if res != null:
			_preload_scripts.append(res)
	if ResourceLoader.load_threaded_request(path, "", false) == OK:
		var kept: Array[Resource] = []
		kept.assign(_preload_scripts)
		_compiling[path] = kept
		_pending.append(path)
		_preload_path = ""
		_preload_queue.clear()
		_preload_index = 0
		_preload_scripts.clear()
		return true
	_preload_path = ""
	_preload_queue.clear()
	_preload_index = 0
	_preload_scripts.clear()
	if added:
		_wanted.erase(path)
	return false

func _collect_script_deps(path: String, out: Array[String], seen: Dictionary) -> void:
	if seen.has(path):
		return
	seen[path] = true
	if _script_dep_cache.has(path):
		for cached_dep: String in _script_dep_cache[path]:
			if not seen.has(cached_dep):
				seen[cached_dep] = true
				out.append(cached_dep)
		return
	var local_deps: Array[String] = []
	for dependency in ResourceLoader.get_dependencies(path):
		var dep_path := dependency.get_slice("::", dependency.get_slice_count("::") - 1)
		if dep_path.ends_with(".gd"):
			if not local_deps.has(dep_path):
				local_deps.append(dep_path)
			if not seen.has(dep_path):
				seen[dep_path] = true
				out.append(dep_path)
		elif dep_path.ends_with(".tscn") and ResourceLoader.exists(dep_path):
			_collect_script_deps(dep_path, out, seen)
	if not local_deps.is_empty():
		_script_dep_cache[path] = local_deps

func _preload_scene_scripts(path: String, scripts: Array[Resource], seen: Dictionary) -> void:
	var deps: Array[String] = []
	_collect_script_deps(path, deps, seen)
	for dep_path: String in deps:
		var res := load(dep_path)
		if res != null:
			scripts.append(res)

func _request(path: String) -> bool:
	if _cache.has(path) or _pending.has(path) or not ResourceLoader.exists(path):
		return false
	var scripts: Array[Resource] = []
	# Compile script dependencies on the main thread. On Godot 4.7 the first
	# background compile of a district script leaves a loader token at exit.
	if path.ends_with(".tscn"):
		_preload_scene_scripts(path, scripts, {})
	if ResourceLoader.load_threaded_request(path, "", false) == OK:
		_compiling[path] = scripts
		_pending.append(path)
		return true
	return false

## Poll only completed requests during play, so a background prefetch cannot stall a frame.
func collect_ready() -> void:
	if _pending.is_empty():
		return
	for i in range(_pending.size() - 1, -1, -1):
		var path := _pending[i]
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var resource := ResourceLoader.load_threaded_get(path)
			if resource != null and _wanted.has(path):
				_cache[path] = resource
		_compiling.erase(path)
		_pending.remove_at(i)

## Drop packed scenes immediately. During a route change the next frame can
## collect late results without ever installing them in the departed cache.
func retire() -> void:
	_wanted.clear()
	_cache.clear()
	collect_ready()

func has_pending() -> bool:
	return not _pending.is_empty()

func wanted_count() -> int:
	return _wanted.size()

func pending_count() -> int:
	return _pending.size()

## At engine shutdown there may be no further process_frame to poll.
func clear() -> void:
	retire()
	_preload_path = ""
	_preload_queue.clear()
	_preload_index = 0
	_preload_scripts.clear()
	while not _pending.is_empty():
		var path: String = _pending.pop_back()
		if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_get(path)
		_compiling.erase(path)

## Current requests and warm resources, excluding obsolete drains.
func requested_paths() -> Array[String]:
	var paths: Array[String] = []
	for path in _wanted:
		if _pending.has(path) or _cache.has(path):
			paths.append(path)
	return paths
