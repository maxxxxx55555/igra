extends Node

const _SKY_NIGHT := Color("#05070c")
const _AMBIENT_SLATE := Color("#0b111a")
const _FOG_CLEAR := Color("#0a1018")
const _FOG_RAIN := Color("#0d1520")
const _MOON_COLOR := Color(0.56, 0.68, 0.88, 1.0)
const _AMBIENT_ENERGY_BY_STAGE: Array[float] = [0.012, 0.012, 0.082, 0.118]
const _MOON_ENERGY_BY_STAGE: Array[float] = [0.022, 0.022, 0.580, 0.720]
const _FOG_ENERGY_BY_STAGE: Array[float] = [0.05, 0.05, 3.50, 3.85]

var _env: Environment = null
var _moon: DirectionalLight3D = null
var _target_fog: Color = _FOG_CLEAR
var _target_sky: Color = _SKY_NIGHT
var _target_ambient: Color = _AMBIENT_SLATE
var _current_fog: Color = _FOG_CLEAR
var _district_id: StringName = &""
var _lerp_speed: float = 1.4
var _lock_tier_fog: bool = false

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
	EventBus.game_state_changed.connect(_on_state_changed)
	if not EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.connect(_on_settings_changed)
	call_deferred("_bind_environment")

func _on_settings_changed(key: String, _value: Variant) -> void:
	if key == "graphics_tier":
		_lock_tier_fog = true

func _bind_environment() -> void:
	if not is_inside_tree():
		return
	_moon = get_tree().root.get_node_or_null("Main3D/Moon") as DirectionalLight3D
	var we := get_tree().root.get_node_or_null("Main3D/WorldEnvironment") as WorldEnvironment
	if we == null:
		_env = null
		return
	if we.environment != _env:
		_env = we.environment
		if _env != null:
			_lock_tier_fog = false
			_current_fog = _FOG_CLEAR
			_target_sky = _SKY_NIGHT
			_target_ambient = _AMBIENT_SLATE
			_env.fog_density = 0.017
			_on_weather(0, "", 0.0, WeatherSystem.rain_strength())
			_apply_lighting_balance(1.0)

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
	_district_id = id
	_update_detail_bed(id)
	if _env == null:
		return
	_on_weather(0, "", 0.0, WeatherSystem.rain_strength())
	var theme_amb := _AMBIENT_SLATE
	var theme_sky := _SKY_NIGHT
	if DistrictThemes.has(id):
		var dt := DistrictThemes.get_theme(id)
		theme_amb = _AMBIENT_SLATE.lerp(dt.get("ambient", _AMBIENT_SLATE) as Color, 0.14)
		theme_sky = _SKY_NIGHT.lerp(dt.get("sky", _SKY_NIGHT) as Color, 0.18)
	_target_sky = theme_sky
	_target_ambient = theme_amb
	_lock_tier_fog = false
	_env.fog_density = 0.017
	_apply_lighting_balance(1.0)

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
	_sync_detail_bed()

func _sync_detail_bed() -> void:
	# Loading a checkpoint can emit district_entered from the menu, before
	# the first input. Do not create a paused mixer voice with no owner.
	if _detail_player.stream == null or not MusicManager._audio_unlocked:
		return
	var active := GameManager.is_playing() and not get_tree().paused
	if active and not _detail_player.playing:
		_detail_player.play()
	if _detail_player.stream_paused == active:
		_detail_player.stream_paused = not active

func _on_state_changed(state: int) -> void:
	if state == GameManager.GameState.MENU:
		_detail_player.stop()
		_detail_player.stream = null
		_detail_district = &""
		if is_instance_valid(_wet_night):
			_wet_night.stop()

func _exit_tree() -> void:
	if EventBus.weather_changed.is_connected(_on_weather):
		EventBus.weather_changed.disconnect(_on_weather)
	if EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)
	_env = null
	_moon = null
	for player: AudioStreamPlayer in [_wet_night, _detail_player]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null

func _on_weather(_id: int, _name: String, _fog: float, rain: float) -> void:
	_target_fog = _FOG_CLEAR.lerp(_FOG_RAIN, clampf(rain, 0.0, 1.0))
	_sync_wet_night()

func _sync_wet_night() -> void:
	if not is_instance_valid(_wet_night):
		return
	if not MusicManager._audio_unlocked or WeatherSystem.rain_strength() == 0.0:
		_wet_night.stop()
		return
	var active := GameManager.is_playing() and not get_tree().paused
	_wet_night.stream_paused = not active
	if active and not _wet_night.playing:
		_wet_night.play()

func _current_stage_index() -> int:
	if _district_id != &"":
		return clampi(int(PowerGrid.get_stage(_district_id)), 0, 3)
	return 0

func _apply_lighting_balance(k: float) -> void:
	if _env == null:
		return
	var st: int = _current_stage_index()
	_current_fog = _current_fog.lerp(_target_fog, k)
	_env.fog_light_color = _current_fog
	_env.background_color = _env.background_color.lerp(_target_sky, k)
	_env.background_energy_multiplier = 0.14
	_env.ambient_light_color = _env.ambient_light_color.lerp(_target_ambient, k)
	_env.ambient_light_energy = lerpf(_env.ambient_light_energy, _AMBIENT_ENERGY_BY_STAGE[st], k)
	_env.fog_light_energy = lerpf(_env.fog_light_energy, _FOG_ENERGY_BY_STAGE[st], k)
	if not _lock_tier_fog:
		_env.fog_density = lerpf(_env.fog_density, 0.017, maxf(k, 0.35))
	_env.fog_sky_affect = 0.85
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_exposure = 0.96
	_env.tonemap_white = 4.2
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.02
	_env.adjustment_saturation = 0.90
	_env.glow_enabled = true
	_env.glow_hdr_threshold = 1.95
	_env.glow_intensity = 0.10
	_env.glow_bloom = 0.02
	if OS.has_feature("mobile") or int(SettingsManager.get_setting("graphics_tier", 2)) <= 1:
		_env.ssao_enabled = false
		_env.ssr_enabled = false
		_env.volumetric_fog_enabled = false
	if _moon != null and is_instance_valid(_moon):
		_moon.light_color = _MOON_COLOR
		_moon.light_energy = lerpf(_moon.light_energy, _MOON_ENERGY_BY_STAGE[st], k)

func _process(delta: float) -> void:
	_bind_environment()
	_sync_wet_night()
	var active := GameManager.is_playing() and not get_tree().paused
	_sync_detail_bed()
	if _env == null or not active:
		return
	var k: float = 1.0 - exp(-maxf(delta, 0.0) * _lerp_speed)
	_apply_lighting_balance(k)
