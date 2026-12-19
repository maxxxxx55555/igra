
extends Area3D

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
@export
var heal_amount: int = 25

var _taken: bool = false

func _ready() -> void:
	add_to_group(&"pickups")
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if _taken or not _Guard.live(self, body):
		return
	if heal_amount <= 0:
		return
	var target := body if body.has_method("heal") else body.get_node_or_null("HealthComponent")
	if target == null or not target.has_method("heal"):
		return
	if "hp" in target and "stats" in target and target.stats != null and target.hp >= target.stats.max_hp:
		return
	_taken = true
	target.heal(heal_amount)
	_Guard.pickup(body)
	queue_free()
