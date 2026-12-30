extends Area2D

const _Guard := preload("res://scripts/inventory/interaction_guard.gd")
const REPEAT_MS := 450
@export var text: String = ""
var _next_inspect := 0

func _ready() -> void:
	add_to_group("interactable")
	monitorable = true

func can_interact() -> bool:
	return _Guard.live(self, GameManager.player) and not UIManager.is_hud_blocked() and not get_tree().has_group(&"onboarding_open")

func interact_prompt() -> String:
	return LocalizationManager.t("PROMPT_INTERACT") if can_interact() else ""

func interact(player: Node) -> bool:
	var now := Time.get_ticks_msec()
	if player != GameManager.player or now < _next_inspect or not can_interact():
		return false
	# Arm before dispatch: a synchronous listener can reenter or remove us.
	_next_inspect = now + REPEAT_MS
	var line := text.strip_edges()
	if line.is_empty():
		line = LocalizationManager.t("EXAMINE_DEFAULT")
	if AudioManager.has_voice_room():
		UISFX.click()
	_Guard.pulse(player, 8)
	EventBus.examine_text.emit(line)
	return true
