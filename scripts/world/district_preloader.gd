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

func _request(path: String) -> void:
	if _cache.has(path) or _pending.has(path) or not ResourceLoader.exists(path):
		return
	var scripts: Array[Resource] = []
	# Compile script dependencies on the main thread. On Godot 4.7 the first
	# background compile of a district script leaves a loader token at exit.
	if path.ends_with(".tscn"):
		for dependency in ResourceLoader.get_dependencies(path):
			var script_path := dependency.get_slice("::", dependency.get_slice_count("::") - 1)
			if script_path.ends_with(".gd"):
				scripts.append(load(script_path))
	if ResourceLoader.load_threaded_request(path, "", false) == OK:
		_compiling[path] = scripts
		_pending.append(path)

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

## At engine shutdown there may be no further process_frame to poll.
func clear() -> void:
	retire()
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
