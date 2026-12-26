extends Node3D
class_name WeatherVFX

const NIGHT_SKY := preload("res://scripts/world/night_sky.gd")

# Main3D already owns the weather particles and world environment. Reuse
# them instead of spawning a second set, a flash light, or a screen pass.
class Front:
	var _rain: GPUParticles3D
	var _sky: NIGHT_SKY
	var _horizon: Color
	var _time := 0.0
	var _sample := 0.0
	var _flashing := false
	var _armed := false
	var _still := false
	var _share := 1.0

	func bind(world: WorldEnvironment) -> void:
		clear()
		if world.environment.sky != null:
			_sky = world.environment.sky.sky_material as NIGHT_SKY
		_rain = world.get_node_or_null(^"../WorldEnvSetup/WeatherParticles/Rain") as GPUParticles3D
		configure()

	func configure() -> void:
		_still = bool(SettingsManager.get_setting("reduce_flash", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false))
		_still = _still or int(SettingsManager.get_setting("graphics_tier", 2)) == 0
		_share = clampf(SettingsManager._particle_ratio(), 0.0, 1.0)
		_sample = 0.0
		if _still:
			settle()

	func settle() -> void:
		_armed = false
		if _flashing and _sky != null:
			_sky.sky_horizon_color = _horizon
		_flashing = false
		if is_instance_valid(_rain):
			_rain.amount_ratio = _share * WeatherSystem.rain_strength()

	func clear() -> void:
		settle()
		_rain = null
		_sky = null
		_time = 0.0

	func advance(delta: float) -> void:
		var wet := WeatherSystem.rain_strength()
		if wet <= 0.0 or _still:
			# WeatherParticles can receive the same signal after this autoload.
			if _sample <= 0.0:
				settle()
				_sample = 0.1
			return
		_time += delta
		_sample -= delta
		if _sample <= 0.0 and is_instance_valid(_rain) and _rain.emitting:
			_sample = 0.10
			var gust := 0.5 + sin(_time * 0.82) * 0.33 + sin(_time * 1.77) * 0.17
			_rain.amount_ratio = _share * wet * lerpf(0.68, 1.0, gust)
		# Follow the one existing thunder clock. A single distant bank
		# lights before the sound. No second strike on unpause or travel.
		if _sky == null or WeatherSystem.current != WeatherSystem.Weather.STORM or AudioManager.is_suspended():
			if _armed or _flashing:
				settle()
			return
		var left := WeatherSystem._thunder_timer
		if left > 1.70:
			_armed = true
		elif left <= 0.55:
			if _armed or _flashing:
				settle()
		elif _armed:
			if not _flashing:
				_horizon = _sky.sky_horizon_color
				_flashing = true
			var fall := smoothstep(0.55, 1.43, left)
			var rise := 1.0 - smoothstep(1.43, 1.70, left)
			_sky.sky_horizon_color = _horizon.lerp(Color("#7287a6"), 0.18 * rise * fall)


enum Weather { CLEAR, OVERCAST, RAIN, SNOW, FOG }

@export var district_id: StringName = &""
@export var initial: Weather = Weather.CLEAR
@export var auto: bool = true

var current: Weather = Weather.CLEAR

@onready var _rain := get_node_or_null(^"Rain") as GPUParticles3D
@onready var _snow := get_node_or_null(^"Snow") as GPUParticles3D
@onready var _fog := get_node_or_null(^"FogDrops") as GPUParticles3D
@onready var _env: WorldEnvironment = get_tree().root.get_node_or_null("WorldEnvironment") as WorldEnvironment

func _ready() -> void:
	if auto:
		set_weather(random_for(district_id))
	else:
		set_weather(initial)

func set_weather(w: Weather) -> void:
	if current == w:
		return
	_apply(current, false)
	current = w
	_apply(current, true)

func _apply(w: Weather, on: bool) -> void:
	match w:
		Weather.RAIN:
			if _rain: _rain.emitting = on
		Weather.SNOW:
			if _snow: _snow.emitting = on
		Weather.FOG:
			if _fog: _fog.emitting = on
	if on and _env and _env.environment:
		_apply_env(w)

func _apply_env(w: Weather) -> void:
	var e := _env.environment
	var theme: Dictionary = DistrictThemes.get_theme(district_id) if DistrictThemes.has(district_id) else {}
	var fog_color: Color = theme.get("fog", Color("#cccccc"))
	match w:
		Weather.CLEAR:
			e.fog_enabled = false
			e.fog_density = 0.0
		Weather.OVERCAST:
			e.fog_enabled = false
		Weather.RAIN:
			e.fog_enabled = true
			e.fog_density = 0.01
			e.fog_light_color = fog_color.darkened(0.1)
		Weather.SNOW:
			e.fog_enabled = true
			e.fog_density = 0.015
			e.fog_light_color = Color("#e8eef4")
		Weather.FOG:
			e.fog_enabled = true
			e.fog_density = 0.04
			e.fog_light_color = fog_color

static func random_for(target_district: StringName) -> Weather:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(target_district)) + Time.get_ticks_msec()
	var roll := rng.randf()
	if roll < 0.5: return Weather.CLEAR
	if roll < 0.7: return Weather.OVERCAST
	if roll < 0.85: return Weather.RAIN
	if roll < 0.95: return Weather.SNOW
	return Weather.FOG
