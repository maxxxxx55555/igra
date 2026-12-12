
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

const _OPEN_SFX := preload("res://assets/audio/sfx/interact/door_open_wood.ogg")
const _LOCKED_SFX := preload("res://assets/audio/sfx/interact/door_close_wood.ogg")

func interact(player: Node3D) -> void:
	if is_open or not is_instance_valid(player):
		return

	var inv := player.get_node_or_null("InventoryManager")
	if inv and inv.has_item(required_key):
		_open()
	else:
		_show_locked()

func _open() -> void:
	if not is_instance_valid(mesh) or not is_instance_valid(collision):
		return
	is_open = true
	AudioManager.play_sound_3d(_OPEN_SFX, global_position, -6.0, &"Environment")

	_stop_movement()
	_movement = create_tween()
	_movement.tween_property(mesh, "position:y", -2.0, 1.0).set_trans(Tween.TRANS_QUAD)
	collision.disabled = true

func _show_locked() -> void:
	if not is_instance_valid(mesh):
		return
	AudioManager.play_sound_3d(_LOCKED_SFX, global_position, -8.0, &"Environment")

	_stop_movement()
	_movement = create_tween()
	_movement.tween_property(mesh, "position:z", 0.2, 0.1)
	_movement.tween_property(mesh, "position:z", 0.0, 0.1)


func _stop_movement() -> void:
	if _movement != null:
		_movement.kill()
		_movement = null


func _exit_tree() -> void:
	_stop_movement()
