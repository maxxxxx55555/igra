extends ScrollContainer
class_name SkillTreeTab

@onready var skill_grid: GridContainer = $MarginContainer/VBoxContainer/SkillGrid

var _tree_id: StringName
var _tree_data: Dictionary
var _skill_buttons: Dictionary = {}

const SkillButtonScene := preload("res://scenes/ui/skill_button.tscn")

func setup(tree_id: StringName, tree_data: Dictionary) -> void:
	_tree_id = tree_id
	_tree_data = tree_data

	var skills = tree_data.skills
	var wide := skill_grid.get_viewport().get_visible_rect().size.x >= 900.0
	skill_grid.columns = 3 if wide else 2
	skill_grid.add_theme_constant_override("h_separation", 16 if wide else 12)
	skill_grid.add_theme_constant_override("v_separation", 16 if wide else 12)
	preload("res://scripts/ui/scroll_cue.gd").attach(self)
	for skill_id in skills:
		var skill = skills[skill_id]
		var btn = SkillButtonScene.instantiate()
		skill_grid.add_child(btn)
		btn.setup(skill_id, skill)
		_skill_buttons[skill_id] = btn

		# Connect unlock signal
		btn.unlock_requested.connect(_on_unlock_requested)

func fit(width: float, compact: bool) -> void:
	skill_grid.columns = 3 if width >= (740.0 if compact else 1130.0) else 2  # the large card needs 366 for its picture and an unbroken word
	for gap: StringName in [&"h_separation", &"v_separation"]:
		skill_grid.add_theme_constant_override(gap, 10 if compact else 16)
	for card: SkillButton in _skill_buttons.values():
		card.fit(compact)


func refresh() -> void:
	for skill_id in _skill_buttons:
		var btn = _skill_buttons[skill_id]
		btn.refresh()

func _on_unlock_requested(skill_id: StringName) -> void:
	if not preload("res://scripts/core/input_service.gd").accept_action(self, &"upgrade"):
		return
	if SkillTreeManager.unlock_skill(skill_id):
		refresh()
		# Show notification
		var skill = _tree_data.skills[skill_id]
		UIManager.show_notification(LocalizationManager.tf("Unlocked: %s", [LocalizationManager.t(skill.name)]))