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

	# P2 (FINAL INTEGRATION wave): real branch header banner above the
	# skill grid, ids grep-locked against SKILL_TREES keys (combat/
	# survival/utility) - delivered mid-session (REPORT_UNBLOCK_V2.md).
	var header_path := "res://assets/textures/icons_v2/branches/%s_header_256x64.png" % String(tree_id)
	if ResourceLoader.exists(header_path):
		var header := TextureRect.new()
		header.texture = load(header_path) as Texture2D
		header.custom_minimum_size = Vector2(0, 48)
		header.name = &"BranchHeader"
		header.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		header.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var host := skill_grid.get_parent()
		host.add_child(header)
		host.move_child(header, 0)
		var rule := ColorRect.new()
		rule.color = Color(ThemeProvider.COLOR_AMBER_DIM, 0.45)
		rule.custom_minimum_size.y = 1.0
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host.add_child(rule)
		host.move_child(rule, 1)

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

## A short window gives the cards the height of the branch banner.
func fit(width: float, compact: bool) -> void:
	skill_grid.columns = 3 if width >= 740.0 else 2
	for gap: StringName in [&"h_separation", &"v_separation"]:
		skill_grid.add_theme_constant_override(gap, 10 if compact else 16)
	var header := skill_grid.get_parent().get_node_or_null(^"BranchHeader") as Control
	if header != null:
		header.visible = not compact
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