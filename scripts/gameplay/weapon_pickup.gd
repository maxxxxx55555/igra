extends Area3D
## G25 (GDD §18): a firearm lying in a street (DistrictLoot.WEAPON_FINDS). Touching it unlocks the weapon
## for the run and puts a magazine's worth of rounds in the shared reserve. C3 (v1.0.0-ship): the gun lies on the ground on
## its side (scripts/art/weapon_meshes.gd) and turns slowly; it does not bob.

const _Meshes := preload("res://scripts/art/pickup_meshes.gd")

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
@export var weapon_name: String = "pistol"  # pistol, rifle, shotgun
@export var ammo_amount: int = 12

@onready var mesh: MeshInstance3D = $MeshInstance3D

var _taken: bool = false

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	_Meshes.dress(self, mesh, StringName(weapon_name))

func _on_body_entered(body: Node3D) -> void:
	if _taken or not _Guard.live(self, body):
		return
	var manager := body.get_node_or_null("WeaponManager") as WeaponManager
	var id := StringName(weapon_name)
	if manager == null or not ProgressTracker.WEAPON_IDS.has(weapon_name) or ammo_amount < 0:
		return
	_taken = true
	var unlocked := manager.unlock(id)
	var accepted := mini(ammo_amount, ProgressTracker.MAX_AMMO_RESERVE - manager.reserve())
	if not unlocked and accepted <= 0:
		_taken = false
		return
	if accepted > 0:
		manager.add_ammo(accepted)
	_Guard.pickup(body, unlocked)
	queue_free()
