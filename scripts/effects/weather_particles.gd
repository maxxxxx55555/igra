extends Node3D
## W7 of docs/VISUAL_PASS.md section 8: the weather you see. One rain emitter (scenes/vfx/vfx_rain.tscn, a box of falling streaks) HEIGHT_M over the camera and one of drifting drops (scenes/vfx/vfx_dust.tscn, the droplets of fog)
## around it, both following the camera, switched by the weather of WeatherSystem: rain while it rains (the share of the emitter follows the strength of the rain, a storm is the whole of it), the drops while it is foggy.
## The amount of each emitter is scaled by the graphics tier on its own (SettingsManager, particle_ratio). The dust of a room stays with the districts.

const RAIN := preload("res://scenes/vfx/vfx_rain.tscn")
const DROPS := preload("res://scenes/vfx/vfx_dust.tscn")
const HEIGHT_M: float = 12.0
const MIN_RAIN: float = 0.05
const MIN_SHARE: float = 0.3

var _rain: GPUParticles3D = RAIN.instantiate() as GPUParticles3D
var _drops: GPUParticles3D = DROPS.instantiate() as GPUParticles3D
var _weather_kind: int = 0
var _rain_level: float = 0.0
var _shelter_timer: float = 0.0
var _sheltered: bool = false

func _ready() -> void:
	name = "WeatherParticles"
	_rain.name = "Rain"
	_drops.name = "FogDrops"
	add_child(_rain)
	add_child(_drops)
	EventBus.weather_changed.connect(_on_weather_changed)
	_apply(WeatherSystem.current, WeatherSystem.rain_strength())

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.weather_changed.is_connected(_on_weather_changed):
		EventBus.weather_changed.disconnect(_on_weather_changed)

func _on_weather_changed(weather: int, _name: String, _fog: float, rain: float) -> void:
	_apply(weather, rain)

func _apply(weather: int, rain: float) -> void:
	_weather_kind = weather
	_rain_level = rain
	var show_rain := rain > MIN_RAIN and not _sheltered
	_rain.emitting = show_rain
	_rain.visible = show_rain
	_rain.amount_ratio = clampf(rain, MIN_SHARE, 1.0)
	_drops.emitting = weather == WeatherSystem.Weather.FOG and not _sheltered
	_drops.visible = _drops.emitting

static func check_overhead_shelter(node: Node3D, probe_pos: Vector3, exclude_rid: RID = RID()) -> bool:
	if node == null or not node.is_inside_tree():
		return false
	if probe_pos.y < -0.5:
		return true
	if bool(node.get_meta("inside_district_building", false)):
		return true
	var w3d := node.get_world_3d()
	if w3d == null:
		return false
	var q := PhysicsRayQueryParameters3D.create(probe_pos + Vector3(0.0, 0.15, 0.0), probe_pos + Vector3(0.0, 9.0, 0.0))
	q.collision_mask = 1
	if exclude_rid.is_valid():
		q.exclude = [exclude_rid]
	return not w3d.direct_space_state.intersect_ray(q).is_empty()

func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var at: Vector3 = camera.global_position
	_rain.global_position = Vector3(at.x, at.y + HEIGHT_M, at.z)
	_drops.global_position = at
	# VIS-P1-02 / W13: Cache one overhead shelter probe per ~0.18s (shared with RainLensWipeDirector).
	_shelter_timer -= delta
	if _shelter_timer <= 0.0:
		_shelter_timer = 0.18
		var player := get_tree().get_first_node_in_group("player") as Node3D
		var now_ms := Time.get_ticks_msec()
		var inside := false
		if player != null and is_instance_valid(player) and player.has_meta(&"tls_sheltered_ms") and now_ms - int(player.get_meta(&"tls_sheltered_ms", 0)) < 350:
			inside = bool(player.get_meta(&"tls_sheltered", false))
		else:
			var excl := (player as CollisionObject3D).get_rid() if player is CollisionObject3D else RID()
			var probe_node: Node3D = player if player != null and is_instance_valid(player) else self
			inside = check_overhead_shelter(probe_node, at, excl)
			if player != null and is_instance_valid(player):
				player.set_meta(&"tls_sheltered", inside)
				player.set_meta(&"tls_sheltered_ms", now_ms)
		if inside != _sheltered:
			_sheltered = inside
			_apply(_weather_kind, _rain_level)
