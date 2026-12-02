extends Area2D
@export var text: String = ""  # пусто = EXAMINE_DEFAULT из локализации
var _interacting: bool = false
func _ready() -> void:
	add_to_group("interactable")
	monitorable = true
func interact(player: Node) -> void:
	if _interacting or not is_inside_tree() or not GameManager.is_playing() or get_tree().paused:
		return
	if not is_instance_valid(player) or bool(player.get_meta("inside_well", false)):
		return
	_interacting = true
	call_deferred("_release_interaction")
	EventBus.examine_text.emit(text if not text.is_empty() else LocalizationManager.t("EXAMINE_DEFAULT"))
func _release_interaction() -> void:
	_interacting = false
