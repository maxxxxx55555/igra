extends Node3D
## GDD achievement "Midsummer Night's Dream" (ach_19): a bed in the first district. Sleeping fades out and in,
## restores the player's health and counts for the achievement (AchievementManager listens to EventBus.slept).

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const SIZE := Vector3(2.0, 0.5, 1.0)
const _Props := preload("res://scripts/art/prop_meshes.gd")

var _sleeping: bool = false
var _fade: Tween

func _ready() -> void:
	add_to_group("interactable")
	var mattress := MeshInstance3D.new()
	_Props.dress(mattress, "bed")
	add_child(mattress)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = SIZE
	shape.shape = box_shape
	shape.position = Vector3(0.0, SIZE.y * 0.5, 0.0)
	body.add_child(shape)
	add_child(body)
	_clear_shelter.call_deferred()

## DistrictLoot assigns the sidewalk pose after add_child. Its independent
## hiding seed can put the whole bed inside the car, blocking every aim ray.
## Slide along the same curb, toward the block centre, only on overlap.
func _clear_shelter() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	for spot in get_tree().get_nodes_in_group(&"hiding_spot"):
		if not spot is HidingSpot or spot.get_parent() != get_parent():
			continue
		var span: Vector3 = HidingSpot.TYPE_SIZES.get(spot.spot_type, Vector3.ZERO)
		var local: Vector3 = spot.to_local(global_position)
		var half := (SIZE + span) * 0.5
		if absf(local.x) >= half.x or absf(local.y) >= half.y or absf(local.z) >= half.z:
			continue
		var along: Vector3 = spot.transform.basis.x
		var direction := -1.0 if along.dot(spot.position) > 0.0 else 1.0
		position += along * (direction * (half.x + 1.8) - local.x)
		return

func _fade_busy() -> bool:
	if FadeTransition.has_method(&"is_busy"):
		return bool(FadeTransition.call(&"is_busy"))
	return bool(FadeTransition.get("_busy"))

func can_interact() -> bool:
	# fade_in/out can replace a running fade without emitting finished.
	var busy := _fade_busy()
	if _sleeping and (not busy or (_fade != null and not _fade.is_valid())):
		_cancel_sleep()
	return not _sleeping and not busy and _Guard.live(self, GameManager.player)

func interact(player: Node) -> bool:
	if not can_interact() or player != GameManager.player or not player.has_method("heal"):
		return false
	_sleeping = true
	FadeTransition.fade_to(_restore.bind(player.get_instance_id(), DistrictManager.current_district))
	var raw_tween: Variant = FadeTransition.get("_tween")
	_fade = raw_tween as Tween if raw_tween is Tween else null
	if not _fade_busy():
		_cancel_sleep()
		return false
	if _fade != null:
		_fade.finished.connect(_cancel_sleep, CONNECT_ONE_SHOT)
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.game_state_changed.connect(_on_state_changed)
	_Guard.pulse(player)
	return true

func _restore(actor_id: int, district: String) -> void:
	var actor := GameManager.player
	if not _sleeping or district != DistrictManager.current_district or not _Guard.live(self, actor):
		return
	if actor.get_instance_id() != actor_id:
		return
	actor.heal(1000.0)
	EventBus.slept.emit()
	EventBus.inventory_notice.emit(LocalizationManager.t("SLEPT"))
	if _fade == null:
		_cancel_sleep()

func _on_district_entered(_id: StringName) -> void:
	_cancel_sleep()

func _on_state_changed(_state: int) -> void:
	if not GameManager.is_playing():
		_cancel_sleep()

func _cancel_sleep() -> void:
	_sleeping = false
	if _fade != null and _fade.finished.is_connected(_cancel_sleep):
		_fade.finished.disconnect(_cancel_sleep)
	_fade = null
	if EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.disconnect(_on_district_entered)
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)

func _exit_tree() -> void:
	_cancel_sleep()

func interact_prompt() -> String:
	return LocalizationManager.t("PROMPT_SLEEP")
