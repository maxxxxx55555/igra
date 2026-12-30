
extends StaticBody3D

@export
var required_key: String = "key_red"

@export
var is_open: bool = false

@onready
var mesh: MeshInstance3D = $MeshInstance3D

@onready
var collision: CollisionShape3D = $CollisionShape3D

var _movement: Tween
var _angle := 0.0
@onready var _closed := mesh.transform
@onready var _hinge := Vector3(mesh.mesh.get_aabb().position.x, 0, 0)

const _OPEN_SFX := preload("res://assets/audio/sfx/interact/door_open_wood.ogg")
const _LOCKED_SFX := preload("res://assets/audio/sfx/interact/door_close_wood.ogg")

func interact(player: Node3D) -> bool:
	if is_open or not is_instance_valid(player):
		return false

	var key := &"key" if required_key == "key_red" else StringName(required_key)
	if key == &"" or InventoryManager.has(key):
		_open()
	else:
		_show_locked()
	return is_open

func _open() -> void:
	if not is_instance_valid(mesh) or not is_instance_valid(collision):
		return
	is_open = true
	AudioManager.play_sound_3d(_OPEN_SFX, global_position, -6.0, &"Environment")

	_stop_movement()
	_movement = create_tween()
	_movement.tween_method(_swing, _angle, 1.71, 0.57).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_movement.tween_method(_swing, 1.71, PI * 0.5, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	collision.disabled = true

func _show_locked() -> void:
	if not is_instance_valid(mesh):
		return
	AudioManager.play_sound_3d(_LOCKED_SFX, global_position, -8.0, &"Environment")

	_stop_movement()
	_movement = create_tween()
	_movement.tween_method(_swing, _angle, 0.043, 0.07).set_trans(Tween.TRANS_SINE)
	_movement.tween_method(_swing, 0.043, 0.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _swing(angle: float) -> void:
	if not is_instance_valid(mesh):
		return
	_angle = angle
	var turn := Basis(Vector3.UP, angle)
	mesh.transform = _closed * Transform3D(turn, _hinge - turn * _hinge)


func _stop_movement() -> void:
	if _movement != null:
		_movement.kill()
		_movement = null


func _exit_tree() -> void:
	_stop_movement()
