extends Node
## CameraFollow owns the transform. This bounded offset impulse is aligned
## with the directional indicator, then corrects back through centre.

const _Indicator := preload("res://scripts/effects/damage_indicator.gd")
@export var shake_intensity := 0.016
@export var shake_decay := 5.0

var _trauma := 0.0
var _camera: Camera3D
var _axis := Vector2(0.45, 0.89)
var _phase := 0.0
var _pending := Vector2.ZERO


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
	_trauma = 0.0
	_pending = Vector2.ZERO
	if is_instance_valid(_camera):
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0


func _on_setting(key: String, value: Variant) -> void:
	if key in ["reduce_screen_shake", "reduce_camera_motion", "reduce_ui_motion", "reduce_flash"] and bool(value):
		_reset()


func add_trauma(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	if bool(SettingsManager.get_setting("reduce_screen_shake", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false)):
		return
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	_trauma = minf(1.0, _trauma + amount)
	_phase = 0.0


func _process(delta: float) -> void:
	if _trauma <= 0.0 or not is_instance_valid(_camera):
		return
	var dip := _axis * (cos(_phase) * _trauma * shake_intensity)
	_camera.h_offset = -dip.x
	_camera.v_offset = dip.y
	_phase += delta * 54.0
	_trauma = maxf(0.0, _trauma - shake_decay * delta)
	if _trauma <= 0.0:
		_reset()


func _on_direction(_amount: float, src: Vector3) -> void:
	_pending = _Indicator.bearing(_camera, src)


func _on_player_damaged(_amount: int) -> void:
	_axis = Vector2(0.45, 0.89) if _pending.is_zero_approx() else _pending
	_pending = Vector2.ZERO
	add_trauma(0.3)


func _on_state(_state: int) -> void:
	_reset()


func impact_from(point: Vector3, amount: float) -> void:
	if not is_instance_valid(_camera) or not point.is_finite() or get_tree().paused:
		return
	# Recoil follows lateral contact, but never changes the camera's aim ray.
	var direction := (point - _camera.global_position).normalized()
	var side := clampf(direction.dot(_camera.global_basis.x) * 3.0, -0.75, 0.75)
	_axis = Vector2(side, 1.0).normalized()
	add_trauma(amount)
