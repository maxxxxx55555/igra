extends Node
## ScreenShake: set up with the camera, it listens to EventBus. Use: screen_shake.setup(camera); screen_shake.add_trauma(0.5)

## Metres the camera moves at full trauma, in proportion to the trauma below it: 0.016 m is 3.9 px of a 1080p frame at 5 m with the 48 degree view of an interior, the narrowest the camera uses.
@export var shake_intensity: float = 0.016
@export var shake_decay: float = 5.0

var _trauma: float = 0.0
var _camera: Camera3D = null
var _direction: Vector2 = Vector2.ZERO

func _ready() -> void:
	EventBus.player_damage_direction.connect(_on_damage_direction)
	if not EventBus.player_damaged.is_connected(_on_player_damaged):
		EventBus.player_damaged.connect(_on_player_damaged)
	if not EventBus.enemy_died.is_connected(_on_enemy_died):
		EventBus.enemy_died.connect(_on_enemy_died)

func _exit_tree() -> void:
	if is_instance_valid(_camera):
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0
	if is_instance_valid(EventBus):
		if EventBus.player_damage_direction.is_connected(_on_damage_direction):
			EventBus.player_damage_direction.disconnect(_on_damage_direction)
		if EventBus.player_damaged.is_connected(_on_player_damaged):
			EventBus.player_damaged.disconnect(_on_player_damaged)
		if EventBus.enemy_died.is_connected(_on_enemy_died):
			EventBus.enemy_died.disconnect(_on_enemy_died)

func setup(camera: Camera3D) -> void:
	_camera = camera

func add_trauma(amount: float) -> void:
	if _reduce_motion() or not is_finite(amount):
		return
	_trauma = clampf(_trauma + amount, 0.0, 1.0)

## Shakes through h_offset/v_offset, never position: camera_follow_3d.gd owns
## the position, and writing it here every frame (even at zero trauma) pinned
## the FPS camera where the scene placed it, (0, 1.7, 0), while the player
## walked away (rc14 final frames).
func _reduce_motion() -> bool:
	return bool(SettingsManager.get_setting("reduce_ui_motion", false)) \
		or bool(SettingsManager.get_setting("reduce_screen_shake", false)) \
		or bool(SettingsManager.get_setting("reduce_camera_motion", false))

func _process(delta: float) -> void:
	if not is_instance_valid(_camera):
		return
	if _reduce_motion():
		_trauma = 0.0
		_direction = Vector2.ZERO
	_camera.h_offset = (randf_range(-0.6, 0.6) + _direction.x) * _trauma * shake_intensity
	_camera.v_offset = (randf_range(-0.6, 0.6) + _direction.y) * _trauma * shake_intensity
	_trauma = maxf(0.0, _trauma - shake_decay * AntiTunnelCollisionGuard.safe_delta(delta))
	_direction = _direction.move_toward(Vector2.ZERO, 6.0 * AntiTunnelCollisionGuard.safe_delta(delta))

func _on_damage_direction(_amount: float, source: Vector3) -> void:
	if not is_instance_valid(_camera) or not source.is_finite() or _reduce_motion():
		return
	var relative: Vector3 = _camera.global_basis.inverse() * (source - _camera.global_position)
	_direction = Vector2(-relative.x, -relative.y).normalized() * 0.4

func _on_player_damaged(_amount: float) -> void:
	add_trauma(0.3)

func _on_enemy_died(_pos: Vector3) -> void:
	add_trauma(0.15)
