extends Area3D
## G25 (GDD §18): a box of rounds (DistrictLoot.AMMO_PER_PICKUP) for the shared reserve, whatever gun is drawn.
## C3 (v1.0.0-ship): it is a box on the ground (scripts/art/pickup_meshes.gd), not a floating cube.

const _Meshes := preload("res://scripts/art/pickup_meshes.gd")

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
@export var ammo_amount: int = 12
## Where this box sits in its district's loot list (DistrictLoot): a taken key is not spawned again.
var loot_key: String = ""

var _taken: bool = false

func _ready() -> void:
	add_to_group(&"pickups")
	body_entered.connect(_on_body_entered)
	var piece := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if piece != null:
		_Meshes.dress(self, piece, &"ammo")

func _on_body_entered(body: Node3D) -> void:
	if _taken or not _Guard.live(self, body):
		return
	if ammo_amount <= 0 or (not loot_key.is_empty() and ProgressTracker.is_loot_taken(loot_key)):
		return
	var manager := body.get_node_or_null("WeaponManager") as WeaponManager
	if manager == null:
		return
	var accepted := mini(ammo_amount, ProgressTracker.MAX_AMMO_RESERVE - manager.reserve())
	if accepted <= 0:
		return
	_taken = true
	if not loot_key.is_empty():
		ProgressTracker.mark_loot_taken(loot_key)
	manager.add_ammo(accepted)
	EventBus.inventory_notice.emit(LocalizationManager.tf("AMMO_FOUND", [accepted]))
	_Guard.pickup(body)
	queue_free()
