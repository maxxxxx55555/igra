extends Node
## CameraFollow owns the transform. This bounded offset impulse is aligned
## with the directional indicator, then corrects back through centre.

const _Indicator := preload("res://scripts/effects/damage_indicator.gd")
@export var shake_intensity: float = 0.016
@export var shake_decay := 5.0

var _trauma := 0.0
var _camera: Camera3D
var _axis := Vector2(0.45, 0.89)
var _frequency := 32.0
var _decay_scale := 1.0
var _phase := 0.0
var _thunder_armed := false
var _pending := Vector2.ZERO

## The kick runs along the blow; this share of it wanders across, out of step, so a hit reads as weight and not as a metronome.
const CROSS_SHARE: float = 0.22
const CROSS_RATE: float = 1.7


func _ready() -> void:
	EventBus.player_damaged.connect(_on_player_damaged)
	EventBus.player_damage_direction.connect(_on_direction)
	EventBus.game_state_changed.connect(_on_state)
	EventBus.settings_changed.connect(_on_setting)
	EventBus.district_entered.connect(_reset)


func _exit_tree() -> void:
	_reset()
	if not is_instance_valid(EventBus):
		return
	if EventBus.player_damaged.is_connected(_on_player_damaged):
		EventBus.player_damaged.disconnect(_on_player_damaged)
	if EventBus.player_damage_direction.is_connected(_on_direction):
		EventBus.player_damage_direction.disconnect(_on_direction)
	if EventBus.game_state_changed.is_connected(_on_state):
		EventBus.game_state_changed.disconnect(_on_state)
	if EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)
	if EventBus.district_entered.is_connected(_reset):
		EventBus.district_entered.disconnect(_reset)


func setup(camera: Camera3D) -> void:
	_reset()
	_camera = camera


func _reset(_district: StringName = &"") -> void:
	_thunder_armed = false
	_trauma = 0.0
	_pending = Vector2.ZERO
	if is_instance_valid(_camera):
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0


func _on_setting(key: String, value: Variant) -> void:
	if key in ["reduce_screen_shake", "reduce_camera_motion", "reduce_ui_motion", "reduce_flash"] and bool(value):
		_reset()


func add_trauma(amount: float) -> void:
	_impulse(amount, Vector2(0.32, 0.94), 32.0)


func blast() -> void:
	_impulse(0.26, Vector2(-0.12, 1.0), 67.0)


func _impulse(amount: float, axis: Vector2, frequency: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	if SettingsManager.get_setting("reduce_screen_shake", false) or SettingsManager.get_setting("reduce_camera_motion", false):
		return
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	_axis = (_axis * (_trauma * 0.45) + axis * amount).normalized()
	_decay_scale = clampf(frequency / 46.0, 0.5, 1.0)
	_frequency = frequency
	_trauma = minf(1.0, _trauma + amount)
	_phase = 0.0


func _process(delta: float) -> void:
	# The storm timer crosses zero on the audio frame, then rolls over.
	if WeatherSystem.current == WeatherSystem.Weather.STORM:
		var waiting := WeatherSystem._thunder_timer > 0.0
		if _thunder_armed and not waiting and _trauma <= 0.0 and GameManager.is_playing() and not AudioManager.is_suspended():
			_impulse(0.14, Vector2(0.18, 1.0), 24.0)
		_thunder_armed = waiting
	else:
		_thunder_armed = false
	if _trauma <= 0.0 or not is_instance_valid(_camera):
		return
	var envelope := _trauma * (0.72 + 0.28 * _trauma)
	var swing := _axis * cos(_phase) + _axis.orthogonal() * (sin(_phase * CROSS_RATE) * CROSS_SHARE)
	var dip := swing.limit_length(1.0) * (envelope * shake_intensity)
	_camera.h_offset = -dip.x
	_camera.v_offset = dip.y
	_phase += delta * _frequency
	_trauma = maxf(0.0, _trauma - shake_decay * delta * _decay_scale * (0.48 + 0.52 * _trauma))
	if _trauma <= 0.0:
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0


func _on_direction(_amount: float, src: Vector3) -> void:
	_pending = _Indicator.bearing(_camera, src)


func _on_player_damaged(amount: int) -> void:
	var axis := Vector2(0.45, 0.89) if _pending.is_zero_approx() else _pending
	_pending = Vector2.ZERO
	if amount > 0:
		_impulse(clampf(0.2 + amount * 0.012, 0.22, 0.74), axis, 46.0)


func _on_state(_state: int) -> void:
	_reset()


func impact_from(point: Vector3, amount: float) -> void:
	if not is_instance_valid(_camera) or not point.is_finite() or get_tree().paused:
		return
	# Recoil follows lateral contact, but never changes the camera's aim ray.
	var direction := (point - _camera.global_position).normalized()
	var side := clampf(direction.dot(_camera.global_basis.x) * 3.0, -0.75, 0.75)
	_impulse(amount, Vector2(side, 1.0).normalized(), 58.0)
