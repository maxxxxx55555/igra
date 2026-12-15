
extends Area3D

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
@export
var key_id: String = "key_red"

var _taken: bool = false

func _ready() -> void:
	add_to_group(&"pickups")
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if _taken or not _Guard.live(self, body):
		return
	if key_id.is_empty():
		return
	_taken = true
	var inv := body.get_node_or_null("InventoryManager")
	if inv != null and inv.has_method("add_key"):
		var accepted: Variant = inv.call("add_key", key_id)
		if accepted is bool and not accepted:
			_taken = false
			return
	else:
		# The authored red key predates the shared key stack.
		var id := &"key" if key_id == "key_red" else StringName(key_id)
		if not InventoryManager.try_add(id, 1):
			_taken = false
			return
	_Guard.pickup(body, true)
	queue_free()
