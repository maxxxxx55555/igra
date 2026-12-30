extends Area2D
const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
@export var item_id: StringName
@export var amount: int = 1
var _taken: bool = false

func _ready() -> void:
	add_to_group("interactable")
	monitorable = true

func interact(player: Node) -> bool:
	if _taken or not _Guard.live(self, player):
		return false
	_taken = true
	if not InventoryManager.try_add(item_id, amount):
		_taken = false
		return false
	_Guard.pickup(player)
	queue_free()
	return true
