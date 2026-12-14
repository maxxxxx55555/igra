extends Node
enum Weather { CLEAR, RAIN, FOG, STORM, WIND }
const WEATHER_COUNT: int = 5
## Названия погоды уходят в сигнал weather_changed и показываются игроку —
## поэтому используются ключи локализации для en и ru.
const NAME_KEYS := ["WEATHER_CLEAR", "WEATHER_RAIN", "WEATHER_FOG", "WEATHER_STORM", "WEATHER_WIND"]
const FOG_STRENGTH := { Weather.CLEAR: 0.0, Weather.RAIN: 0.25, Weather.FOG: 0.7, Weather.STORM: 0.55, Weather.WIND: 0.1 }
const RAIN_STRENGTH := { Weather.CLEAR: 0.0, Weather.RAIN: 0.7, Weather.FOG: 0.0, Weather.STORM: 1.0, Weather.WIND: 0.0 }
var current: int = Weather.FOG
var _district: StringName = &""
var _timer: float = 0.0
var _thunder_timer := 0.0
var _weather_rng := RandomNumberGenerator.new()
var _lang_connected: bool = false
@export var change_interval: float = 45.0
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer = change_interval
	# Static audit 2026-09-08: WeatherSystem is an earlier autoload than
	# LocalizationManager (project.godot order), so this first _emit()
	# used to run before any language was loaded - t() fell through to
	# the raw key. Harmless today (no listener displays the name), but
	# deferring costs nothing and removes the trap for future listeners.
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.game_started.connect(_on_game_started)
	call_deferred("_on_game_started")
	# Re-emit on locale switch so any future/mod listener that displays
	# weather_name gets the translated string instead of holding the
	# pre-switch language (edge case: switching language mid-run during
	# a non-CLEAR weather left the HUD label in the old locale until the
	# next random weather change, up to 45s later).
	call_deferred("_connect_lang")

func _exit_tree() -> void:
	if is_instance_valid(EventBus):
		if EventBus.district_entered.is_connected(_on_district_entered):
			EventBus.district_entered.disconnect(_on_district_entered)
		if EventBus.game_started.is_connected(_on_game_started):
			EventBus.game_started.disconnect(_on_game_started)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	_lang_connected = false

func _connect_lang() -> void:
	if _lang_connected or not is_inside_tree():
		return
	var lm := get_node_or_null("/root/LocalizationManager")
	if lm != null and lm.has_signal("language_changed"):
		if not lm.language_changed.is_connected(_on_language_changed):
			lm.language_changed.connect(_on_language_changed)
		_lang_connected = true

func _on_language_changed(_lang: String) -> void:
	_emit()

func _on_game_started() -> void:
	_on_district_entered(StringName(DistrictManager.current_district))

func _on_district_entered(district_id: StringName) -> void:
	_district = district_id
	_cycle_weather()

func _cycle_weather() -> void:
	_timer = change_interval
	var roll := randf()
	if DistrictManager.DISTRICTS.find(String(_district)) >= 5:
		current = Weather.RAIN if roll < 0.7 else Weather.STORM
	else:
		current = Weather.FOG if roll < 0.7 else Weather.WIND
	_emit()

func _process(delta: float) -> void:
	# SaveSystem can restore/reset the district pointer without emitting an event.
	# Synchronize even while paused so New Game cannot retain the previous rain.
	if _district != StringName(DistrictManager.current_district):
		_on_game_started()
	if not GameManager.is_playing() or get_tree().paused:
		return
	if AudioManager.is_suspended():
		return
	if current == Weather.STORM:
		if _thunder_timer <= 0.0:
			_thunder_timer = _weather_rng.randf_range(25.0, 50.0)
		_thunder_timer -= delta
		if _thunder_timer <= 0.0:
			AudioManager.play_thunder()
	else:
		_thunder_timer = 0.0
	_timer -= delta
	if _timer <= 0.0:
		_cycle_weather()
func _emit() -> void:
	EventBus.weather_changed.emit(current, LocalizationManager.t(NAME_KEYS[current]), FOG_STRENGTH[current], RAIN_STRENGTH[current])
func fog_strength() -> float:
	return FOG_STRENGTH[current]
func rain_strength() -> float:
	return RAIN_STRENGTH[current]
