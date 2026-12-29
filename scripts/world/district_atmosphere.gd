extends Node

const _GRADE := preload("res://scripts/world/district_grading.gd")
var _front := WeatherVFX.Front.new()
const _RAIN_SCATTER := Color("#98b9d2")
const _FOG_RESPONSE := 2.5

var _env: Environment = null
var _target_fog: Color = _RAIN_SCATTER
var _current_fog: Color = _RAIN_SCATTER
var _district_id: StringName = &""

## Local details sit below the district bed. Each file keeps its mastering
## trim; the substation is deliberately absent from this rotation.
const DETAIL_FADE_SEC := 0.75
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
const _POWERED_DETAILS: Array[String] = [
	"hospital_monitor_beep", "hospital_pa_mumble", "hospital_elevator_distant",
	"school_bell_echo", "police_radio_static", "police_siren_tail",
	"power_station_hv_whine", "power_station_cooling_fan",
	"residential_tv_murmur", "warehouses_forklift_distant",
]
var _detail_player: AudioStreamPlayer
var _detail_tail: AudioStreamPlayer
var _detail_bag: Array = []
var _last_detail: String = ""
var _detail_gain := 0.0
var _tail_gain := 0.0
var _detail_started := false
var _detail_district: StringName = &""
## Wave 3: the damp night air of the owner's reference (drizzle on the roofs
## and the gutter) rides under every district bed on the Ambient bus.
const WET_NIGHT_PATH: String = "res://assets/audio/menu_canon/amb_wet_night_rain_loop.ogg"
const WET_NIGHT_DB: float = -26.0
var _wet_night: AudioStreamPlayer = null

func _ready() -> void:
	# Resolve the local tint after WorldEnvSetup meters stage energy.
	process_priority = 51
	_detail_player = _make_detail_deck("DistrictDetailBed")
	_detail_tail = _make_detail_deck("DistrictDetailTail")
	_build_wet_night()
	EventBus.weather_changed.connect(_on_weather)
	EventBus.district_stage_changed.connect(_on_power)
	EventBus.settings_changed.connect(_on_setting)
	EventBus.district_entered.connect(_on_district)
	EventBus.game_state_changed.connect(_on_state_changed)
	call_deferred("_bind_environment")

func _bind_environment() -> void:
	if not is_inside_tree():
		return
	var we := get_tree().root.get_node_or_null("Main3D/WorldEnvironment") as WorldEnvironment
	if we == null:
		if _env != null:
			_front.clear()
		_env = null
		return
	if we.environment != _env:
		_env = we.environment
		if _env == null:
			_front.clear()
		else:
			_front.bind(we)
			# Continue can mount the environment after the travel signal.
			_set_palette(StringName(DistrictManager.current_district))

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
	_front.settle()
	_set_palette(id)
	_update_detail_bed(id)

func _set_palette(id: StringName) -> void:
	_district_id = id
	DistrictThemes.activate(id)
	_on_weather(0, "", 0.0, WeatherSystem.rain_strength())
	_apply_airlight(1.0)

func _make_detail_deck(deck_name: String) -> AudioStreamPlayer:
	var deck := AudioStreamPlayer.new()
	deck.name = deck_name
	deck.bus = &"Ambient" if AudioServer.get_bus_index(&"Ambient") >= 0 else &"Master"
	add_child(deck)
	return deck

func _update_detail_bed(id: StringName) -> void:
	if id == _detail_district:
		return
	_detail_district = id
	_detail_bag.clear()
	_last_detail = ""
	_detail_started = false
	for deck: AudioStreamPlayer in [_detail_player, _detail_tail]:
		deck.stop()
		deck.stream = null
	if _load_next_detail(_detail_player):
		_sync_detail_bed()

func _load_next_detail(deck: AudioStreamPlayer, prefer_powered: bool = false) -> bool:
	var beds: Dictionary = DETAIL_BEDS.get(_detail_district, {})
	if beds.is_empty():
		return false
	var powered := PowerGrid.get_stage(_detail_district) > 0
	var eligible: Array = []
	for k in beds.keys():
		var is_pow := String(k) in _POWERED_DETAILS
		if prefer_powered and powered:
			if is_pow:
				eligible.append(k)
		elif powered or not is_pow:
			eligible.append(k)
	if eligible.is_empty() and prefer_powered and powered:
		for k in beds.keys():
			eligible.append(k)
	if eligible.is_empty():
		return false
	if _detail_bag.is_empty():
		_detail_bag = eligible
		_detail_bag.shuffle()
		if _detail_bag.size() > 1 and _detail_bag.back() == _last_detail:
			_detail_bag[-1] = _detail_bag[0]
			_detail_bag[0] = _last_detail
	_last_detail = _detail_bag.pop_back()
	if not beds.has(_last_detail):
		return false
	var path := "res://assets/audio/ambience/district_details/%s.ogg" % _last_detail
	deck.stream = load(path) as AudioStream if ResourceLoader.exists(path) else null
	deck.volume_db = DETAIL_BASE_DB + float(beds[_last_detail])
	return deck.stream != null

func _sync_detail_bed() -> void:
	if _detail_player.stream == null or not MusicManager._audio_unlocked:
		return
	var active := GameManager.is_playing() and not get_tree().paused and not AudioManager.is_suspended()
	_detail_player.stream_paused = not active
	if _detail_tail.stream != null:
		_detail_tail.stream_paused = not active
	if not active:
		return
	if not _detail_player.playing:
		# Advance at natural EOF in idle, not inside the mixer's finished signal.
		if not AudioManager.has_voice_room():
			return
		if _detail_started and not _load_next_detail(_detail_player):
			return
		_detail_player.play()
		_detail_started = true
	var position := _detail_player.get_playback_position()
	if _detail_tail.stream != null:
		# The incoming playback cursor freezes on pause, unlike a wall timer.
		var angle := clampf(position / DETAIL_FADE_SEC, 0.0, 1.0) * PI * 0.5
		_detail_player.volume_linear = _detail_gain * sin(angle)
		_detail_tail.volume_linear = _tail_gain * cos(angle)
		if position >= DETAIL_FADE_SEC or not _detail_tail.playing:
			_detail_tail.stop()
			_detail_tail.stream = null
			_detail_player.volume_linear = _detail_gain
	elif position >= _detail_player.stream.get_length() - DETAIL_FADE_SEC and AudioManager.has_voice_room():
		if not _load_next_detail(_detail_tail):
			return
		var outgoing := _detail_player
		_detail_player = _detail_tail
		_detail_tail = outgoing
		_tail_gain = outgoing.volume_linear
		_detail_gain = _detail_player.volume_linear
		_detail_player.volume_linear = 0.0
		_detail_player.play()

func _on_state_changed(state: int) -> void:
	if not GameManager.is_playing():
		_front.settle()
	if state == GameManager.GameState.MENU:
		_update_detail_bed(&"")
		if is_instance_valid(_wet_night):
			_wet_night.stop()

func _exit_tree() -> void:
	_front.clear()
	if EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	if EventBus.district_stage_changed.is_connected(_on_power):
		EventBus.district_stage_changed.disconnect(_on_power)
	if EventBus.weather_changed.is_connected(_on_weather):
		EventBus.weather_changed.disconnect(_on_weather)
	if EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)
	_env = null
	for player: AudioStreamPlayer in [_wet_night, _detail_player, _detail_tail]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null

func _on_weather(_id: int, _name: String, _fog: float, rain: float) -> void:
	if WeatherSystem.current != WeatherSystem.Weather.STORM:
		_front.settle()
	_front.configure()
	_target_air(PowerGrid.get_stage(_district_id), rain)
	if is_instance_valid(_wet_night):
		_wet_night.volume_db = WET_NIGHT_DB + (rain - 0.7) * 8.0
	_sync_wet_night()


func _on_setting(key: String, _value: Variant) -> void:
	if key in ["reduce_flash", "reduce_ui_motion", "graphics_tier"]:
		_front.configure()


func _on_power(id: StringName, stage: int) -> void:
	if id == _district_id:
		_target_air(stage, WeatherSystem.rain_strength())
		# B-AUD-04: Rebuild operational detail bed synchronously when power stage changes.
		if id == _detail_district:
			var powered := stage > 0
			_detail_bag.clear()
			var current_powered := String(_last_detail) in _POWERED_DETAILS
			if (not powered and current_powered) or (powered and not _detail_player.playing):
				for deck: AudioStreamPlayer in [_detail_player, _detail_tail]:
					deck.stop()
					deck.stream = null
				_detail_started = false
				if _load_next_detail(_detail_player):
					_sync_detail_bed()
			elif powered and not current_powered:
				# Switch smoothly to a newly unlocked powered operational detail on live power-up.
				for deck: AudioStreamPlayer in [_detail_player, _detail_tail]:
					deck.stop()
					deck.stream = null
				_detail_started = false
				if _load_next_detail(_detail_player, true):
					_sync_detail_bed()


func _target_air(stage: int, rain: float) -> void:
	var local := _GRADE.scattered_light(_district_id, stage)
	_target_fog = local.lerp(_RAIN_SCATTER, 0.13 * clampf(rain, 0.0, 1.0))
	if stage == DistrictData.Stage.DARK:
		_current_fog = _target_fog


func _sync_wet_night() -> void:
	if not is_instance_valid(_wet_night):
		return
	if not MusicManager._audio_unlocked or WeatherSystem.rain_strength() == 0.0:
		_wet_night.stop()
		return
	var active := GameManager.is_playing() and not get_tree().paused
	_wet_night.stream_paused = not active
	# AUD-P2-04: Coordinate wet-night ambience under shelter trim.
	_wet_night.volume_db = WET_NIGHT_DB + (WeatherSystem.rain_strength() - 0.7) * 8.0 + AudioManager.weather_trim_db
	if active and not _wet_night.playing and AudioManager.has_voice_room():
		_wet_night.play()

## Keep the district hue, not its daytime brightness. The lower stage
## energies must darken the air too, not be compensated by auto-exposure.
func _apply_airlight(k: float) -> void:
	if _env == null:
		return
	_current_fog = _current_fog.lerp(_target_fog, k)
	var lit := smoothstep(0.008, 0.30, _env.fog_light_energy)
	var scale := lerpf(0.10, 0.43, lit)
	var fog := Color(_current_fog.r * scale, _current_fog.g * scale, _current_fog.b * scale)
	if not _env.fog_light_color.is_equal_approx(fog):
		_env.fog_light_color = fog

func _process(delta: float) -> void:
	_bind_environment()
	_sync_wet_night()
	var active := GameManager.is_playing() and not get_tree().paused
	_sync_detail_bed()
	if _env == null or not active:
		return
	_front.advance(delta)
	var k: float = 1.0 - exp(-maxf(delta, 0.0) * _FOG_RESPONSE)
	_apply_airlight(k)
