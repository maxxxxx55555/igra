extends RefCounted
## Shared by world pickups, the bench and shelters. A queued district is still
## in the scene tree for the rest of the frame, as are its interaction areas.

const _PICKUP := preload("res://assets/audio/sfx/interact/loot_pickup_generic.ogg")
const _RARE := preload("res://assets/audio/sfx/interact/loot_pickup_rare.ogg")

static func live(source: Node, actor: Node, in_well: bool = false) -> bool:
	if not source.is_inside_tree() or not GameManager.is_playing() or source.get_tree().paused:
		return false
	if not is_instance_valid(actor) or actor != GameManager.player or not actor.is_inside_tree():
		return false
	if actor.is_queued_for_deletion() or ("hp" in actor and actor.hp <= 0.0):
		return false
	if actor.get("_in_hiding") == true and actor.get("_hiding_spot") != source:
		return false
	if bool(actor.get_meta(&"inside_well", false)) != in_well:
		return false
	var branch := source
	while branch != null:
		if branch.is_queued_for_deletion():
			return false
		branch = branch.get_parent()
	return true

static func pulse(actor: Node, duration: int = 12) -> void:
	if is_instance_valid(actor) and actor.has_method("_pulse"):
		actor.call("_pulse", duration)

static func pickup(actor: Node, rare: bool = false) -> void:
	AudioManager.play_sfx(_RARE if rare else _PICKUP, -6.0, &"UI")
	pulse(actor)
