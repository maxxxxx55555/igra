extends Control
class_name SkillTreeUI

@onready var scrim: ColorRect = $Scrim
@onready var tree_tabs: TabContainer = $MarginContainer/VBoxContainer/TreeTabs
@onready var skill_points_label: Label = $MarginContainer/VBoxContainer/SkillPointsLabel
@onready var close_button: Button = $MarginContainer/VBoxContainer/CloseButton

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = CraftThemeBridge.build()
	var chrome: Node = (load("res://scripts/ui/skill_tree_chrome.gd") as GDScript).new() as Node
	chrome.name = "SkillTreeChrome"
	add_child(chrome)
	scrim.color = Color(ThemeProvider.COLOR_BG_DARK, 0.6)
	skill_points_label.add_theme_font_override("font", ThemeProvider.heading_font())
	skill_points_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var pill := StyleBoxFlat.new()
	pill.bg_color = ThemeProvider.COLOR_IRON
	pill.border_color = ThemeProvider.COLOR_AMBER_DIM
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(20)
	pill.set_content_margin_all(6)
	pill.content_margin_left = 20
	pill.content_margin_right = 20
	skill_points_label.add_theme_stylebox_override("normal", pill)
	var bar := tree_tabs.get_tab_bar()
	bar.add_theme_font_override("font", ThemeProvider.heading_font())
	bar.add_theme_color_override("font_selected_color", ThemeProvider.COLOR_SODIUM)
	bar.add_theme_color_override("font_unselected_color", ThemeProvider.COLOR_CAPTION_WHITE)
	if not SkillTreeManager.skill_unlocked.is_connected(_refresh):
		SkillTreeManager.skill_unlocked.connect(_refresh)
	if not EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.connect(_on_settings_changed)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)

	close_button.custom_minimum_size = Vector2(220, 48)
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(_close)
	_build_trees()
	CraftThemeBridge.follow_native_tabs(tree_tabs)
	_refresh()

func _exit_tree() -> void:
	if SkillTreeManager != null and SkillTreeManager.skill_unlocked.is_connected(_refresh):
		SkillTreeManager.skill_unlocked.disconnect(_refresh)
	if EventBus != null and EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

## PHASE 4 (live language switch): tab titles and skill_points_label are
## plain LocalizationManager.t() calls made once in _build_trees()/_refresh()
## - button name/desc/cost already retranslate via _refresh() -> tab.refresh()
## -> btn.refresh(). Just needs re-running on a live switch, plus tab titles.
func _on_language_changed(_lang: String) -> void:
	for i in tree_tabs.get_child_count():
		var tree_id: StringName = SkillTreeManager.get_all_trees().keys()[i]
		var tree_data = SkillTreeManager.get_tree_data(tree_id)
		tree_tabs.set_tab_title(i, LocalizationManager.t(tree_data.name))
	_refresh()

func _on_settings_changed(setting: String, value: Variant) -> void:
	if setting == "xp":
		_refresh_progress()
	elif setting == "skill_points":
		_refresh()

func _build_trees() -> void:
	const SkillTreeTabScene := preload("res://scenes/ui/skill_tree_tab.tscn")
	for tree_id in SkillTreeManager.get_all_trees():
		var tree_data = SkillTreeManager.get_tree_data(tree_id)
		var tab := SkillTreeTabScene.instantiate() as SkillTreeTab
		tab.follow_focus = true
		tab.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tree_tabs.add_child(tab)
		tab.skill_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.setup(tree_id, tree_data)
		tree_tabs.set_tab_title(tree_tabs.get_child_count() - 1, LocalizationManager.t(tree_data.name))

## skill_unlocked эмитит id навыка — без параметра дерево не перерисовывалось
## после покупки.
func _refresh(_skill_id: Variant = null) -> void:
	close_button.text = LocalizationManager.t("BTN_CLOSE")
	_refresh_progress()
	for tab in tree_tabs.get_children():
		if tab is SkillTreeTab:
			tab.refresh()

func _refresh_progress() -> void:
	skill_points_label.text = "%s: %d" % [LocalizationManager.t("SKILL POINTS"), SkillTreeManager.get_skill_points()]
	if XpManager.get_level() < XpManager.MAX_LEVEL:
		var unit := LocalizationManager.tf("NG_PLUS_STAT_XP", [1.0]).get_slice(":", 0)
		skill_points_label.text += "    ·    %s   %d / %d %s" % [
			LocalizationManager.t("next_level"), XpManager.get_current_xp(),
			XpManager.save_data()["xp_to_next"], unit
		]

func _close() -> void:
	UIManager.close(&"skill_tree")
