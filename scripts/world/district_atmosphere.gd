extends Node

var _env: Environment = null
var _visual_district: StringName = &"suburbs"
var _target_fog: Color = Color.BLACK
var _target_sky: Color = Color.BLACK
var _target_ambient: Color = Color.BLACK
var _current_fog: Color = Color.BLACK
var _lerp_speed: float = 0.8

## BUGS_FOR_CLAUDE #4: docs/REPORT_AUDIO_DETAIL.md T2 delivered 40 per-district
## detail beds (30s seamless loops) documenting this script as the consumer,
## but nothing here ever loaded them. Layered under the main
## `<district>_dark.ogg` bed (owned by MusicManager) as a second, quieter
## accent loop; one random file per district switch, at DETAIL_BASE_DB plus
## that file's LUFS offset from the report (compensates files recorded
## quieter than the -18 LUFS ambience canon back toward it). v10 N027: the nine loops that were one steady low tone or rumble (the owner's rule is no hum beds;
## tools/qa_sim/hum_scan.py measures it) are not listed and their files are gone; the substation keeps none.
const DETAIL_BASE_DB: float = -20.0
const DETAIL_BEDS: Dictionary = {
	&"suburbs": {"suburbs_dog_bark": 2.8, "suburbs_porch_creak": 0.0, "suburbs_wind_leaves": 0.0},
	&"residential": {"residential_pipe_creak": 1.8, "residential_tv_murmur": 0.0, "residential_window_rattle": 3.6},
	&"park": {"park_leaves_skitter": 0.0, "park_branch_snap": 0.0, "park_bare_trees_wind": 0.0},
	&"school": {"school_bell_echo": 1.8, "school_locker_slam": 2.7, "school_chalk_scratch": 0.0, "school_desk_scrape": 0.0},
	&"hospital": {"hospital_monitor_beep": 4.6, "hospital_gurney_wheels": 0.0, "hospital_pa_mumble": 2.4, "hospital_elevator_distant": 0.0},
	&"gas_station": {"gas_station_gravel_crunch": 0.0, "gas_station_car_pass": 2.2},
	&"police": {"police_radio_static": 4.9, "police_siren_tail": 0.0, "police_boots_concrete": 2.4},
	&"warehouses": {"warehouses_metal_creak": 0.0, "warehouses_chain_rattle": 2.1, "warehouses_forklift_distant": 0.0, "warehouses_cargo_impact": 0.0},
	&"industrial": {"industrial_pipe_hiss": 0.0, "industrial_steam_vent": 0.0, "industrial_vent_rattle": 4.5},
	&"power_station": {"power_station_hv_whine": 0.0, "power_station_cooling_fan": 0.0},
}
var _detail_player: AudioStreamPlayer
var _detail_district: StringName = &""
## Wave 3: the damp night air of the owner's reference (drizzle on the roofs
## and the gutter) rides under every district bed on the Ambient bus.
const WET_NIGHT_PATH: String = "res://assets/audio/menu_canon/amb_wet_night_rain_loop.ogg"
const WET_NIGHT_DB: float = -26.0
var _wet_night: AudioStreamPlayer = null

func _ready() -> void:
	_detail_player = AudioStreamPlayer.new()
	_detail_player.name = "DistrictDetailBed"
	_detail_player.bus = "Ambient" if AudioServer.get_bus_index("Ambient") >= 0 else "Master"
	add_child(_detail_player)
	_build_wet_night()
	EventBus.weather_changed.connect(_on_weather)
	EventBus.district_entered.connect(_on_district)
	call_deferred("_bind_environment")

func _bind_environment() -> void:
	if not is_inside_tree():
		return
	var we := get_tree().root.get_node_or_null("Main3D/WorldEnvironment") as WorldEnvironment
	if we == null:
		_env = null
		return
	if we.environment != _env:
		_env = we.environment
		if _env != null:
			_current_fog = _env.fog_light_color
			_apply_night_palette(WeatherSystem.rain_strength())

## The wet-night bed: one loop, one player, on the Ambient bus under the
## district detail accents. It is silent until the first input, like the music.
func _build_wet_night() -> void:
	if not ResourceLoader.exists(WET_NIGHT_PATH):
		return
	var stream := load(WET_NIGHT_PATH) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	if stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	_wet_night = AudioStreamPlayer.new()
	_wet_night.name = "WetNightAmbience"
	_wet_night.bus = "Ambient" if AudioServer.get_bus_index("Ambient") >= 0 else "Master"
	_wet_night.stream = stream
	_wet_night.volume_db = WET_NIGHT_DB
	add_child(_wet_night)


func _on_district(id: StringName) -> void:
	_update_detail_bed(id)
	if DistrictThemes.has(id):
		_visual_district = id
		_apply_night_palette(WeatherSystem.rain_strength())


func _apply_night_palette(rain: float) -> void:
	var blueprint: Dictionary = DistrictArchitect11.blueprint(_visual_district)
	var fog := Color(String(blueprint.fog_hex))
	var ambient := Color(String(blueprint.ambient_hex))
	_target_sky = Color("#030609").lerp(fog, 0.18)
	_target_ambient = Color("#080c10").lerp(ambient, 0.30)
	_target_fog = fog.lerp(Color("#081018"), 0.68).lerp(Color("#0a0e12"), clampf(rain, 0.0, 1.0) * 0.35)


func _update_detail_bed(id: StringName) -> void:
	if id == _detail_district:
		return
	_detail_district = id
	var beds: Dictionary = DETAIL_BEDS.get(id, {})
	if beds.is_empty():
		_detail_player.stop()
		return
	var files: Array = beds.keys()
	var file: String = files[randi() % files.size()]
	var path: String = "res://assets/audio/ambience/district_details/%s.ogg" % file
	if not ResourceLoader.exists(path):
		_detail_player.stop()
		return
	var stream := load(path) as AudioStream
	if stream == null:
		_detail_player.stop()
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_detail_player.stream = stream
	_detail_player.volume_db = DETAIL_BASE_DB + float(beds[file])
	_detail_player.play()
	_detail_player.stream_paused = not GameManager.is_playing() or get_tree().paused

func _exit_tree() -> void:
	if EventBus.weather_changed.is_connected(_on_weather):
		EventBus.weather_changed.disconnect(_on_weather)
	if EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	_env = null
	for player: AudioStreamPlayer in [_wet_night, _detail_player]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null

func _on_weather(_id: int, _name: String, _fog: float, rain: float) -> void:
	_apply_night_palette(rain)
	_sync_wet_night()

func _sync_wet_night() -> void:
	if not is_instance_valid(_wet_night):
		return
	if WeatherSystem.rain_strength() == 0.0:
		_wet_night.stop()
		return
	var active := GameManager.is_playing() and not get_tree().paused
	_wet_night.stream_paused = not active
	if active and not _wet_night.playing:
		_wet_night.play()

func _process(delta: float) -> void:
	_bind_environment()
	_sync_wet_night()
	var active := GameManager.is_playing() and not get_tree().paused
	_detail_player.stream_paused = not active
	if _env == null or not active:
		return
	var k: float = 1.0 - exp(-maxf(delta, 0.0) * _lerp_speed)
	_current_fog = _current_fog.lerp(_target_fog, k)
	_env.fog_light_color = _current_fog
	_env.background_color = _env.background_color.lerp(_target_sky, k)
	_env.ambient_light_color = _env.ambient_light_color.lerp(_target_ambient, k)
