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
	pill.set_corner_radius_all(3)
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
	get_viewport().size_changed.connect(_fit)
	tree_exiting.connect(get_viewport().size_changed.disconnect.bind(_fit), CONNECT_ONE_SHOT)
	_fit()


## The sheet keeps its size in real pixels, like every other window. A short one docks Close beside the points.
func _fit() -> void:
	var view := get_viewport_rect().size
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var room := view / unit
	var compact := room.y <= 440.0
	var sheet := $MarginContainer as MarginContainer
	sheet.set_anchors_preset(Control.PRESET_TOP_LEFT)
	sheet.scale = Vector2.ONE * unit
	for side: StringName in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		sheet.add_theme_constant_override(side, 8 if compact and side in [&"margin_top", &"margin_bottom"] else 20)
	sheet.position = Vector2.ZERO
	# Columns first: the sheet cannot be narrower than the cards it held before.
	for tab: Node in tree_tabs.get_children():
		if tab is SkillTreeTab:
			(tab as SkillTreeTab).fit(room.x - 40.0, compact)
	sheet.size = room
	sheet.set_deferred("size", room)
	skill_points_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if compact else Control.SIZE_SHRINK_CENTER
	skill_points_label.add_theme_font_size_override("font_size", 15 if compact else 18)
	# Press and hover own a Button's scale, so outside the sheet its size and type are in canvas units.
	close_button.top_level = compact
	var grow := unit if compact else 1.0
	close_button.add_theme_font_size_override("font_size", roundi(18.0 * grow))
	close_button.custom_minimum_size = Vector2(120.0 if compact else 220.0, maxf(48.0, UISFX.pulse_touch_height())) * grow
	if compact:
		close_button.scale = Vector2.ONE
		close_button.size = close_button.custom_minimum_size
		close_button.position = Vector2(view.x - close_button.size.x - 16.0 * unit, 4.0 * unit)
	var chrome := get_node_or_null(^"SkillTreeChrome")
	if chrome != null:
		chrome.call(&"fit", unit, compact)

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
		var xp_label := "опыта" if LocalizationManager.current_lang == "ru" else "XP"
		var next_txt := "До уровня:" if LocalizationManager.current_lang == "ru" else (LocalizationManager.t("next_level") + ":")
		skill_points_label.text += "    ·    %s %d / %d %s" % [
			next_txt, XpManager.get_current_xp(),
			XpManager.save_data()["xp_to_next"], xp_label
		]

func _close() -> void:
	UIManager.close(&"skill_tree")
