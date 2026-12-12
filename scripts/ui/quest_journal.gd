extends Control
class_name QuestJournal

## Встроен во вкладку «Кодекса»: тогда экран не рисует свой затемняющий фон
## и кнопку закрытия — их даёт общая рамка, — а панель растягивается на всю
## вкладку вместо центрирования.
var embedded: bool = false

var _tab_bar: HBoxContainer
var _quest_list: VBoxContainer
var _detail_panel: VBoxContainer
var _current_tab: int = 0
var _selected_quest: StringName = ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	if not QuestManager.quest_started.is_connected(_on_quest_changed):
		QuestManager.quest_started.connect(_on_quest_changed)
	if not QuestManager.quest_completed.is_connected(_on_quest_changed):
		QuestManager.quest_completed.connect(_on_quest_changed)
	if not QuestManager.quest_progress.is_connected(_on_quest_progress):
		QuestManager.quest_progress.connect(_on_quest_progress)
	# PHASE 4 (live language switch): tab labels/detail title/close button
	# were only ever set in _build_ui() - same rebuild pattern as
	# settings_screen.gd (free children, rebuild; _build_ui() already
	# ends with _refresh_list()).
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)

func _exit_tree() -> void:
	if QuestManager != null and QuestManager.quest_started.is_connected(_on_quest_changed):
		QuestManager.quest_started.disconnect(_on_quest_changed)
	if QuestManager != null and QuestManager.quest_completed.is_connected(_on_quest_changed):
		QuestManager.quest_completed.disconnect(_on_quest_changed)
	if QuestManager != null and QuestManager.quest_progress.is_connected(_on_quest_progress):
		QuestManager.quest_progress.disconnect(_on_quest_progress)
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_language: String) -> void:
	for c: Node in get_children():
		c.queue_free()
	_build_ui()

func _build_ui() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()

	if not embedded:
		var bg := ColorRect.new()
		bg.color = Color(0.04, 0.05, 0.07, 0.94)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	var panel := PanelContainer.new()
	if embedded:
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH  # centre anchor + grow both = centred
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		panel.custom_minimum_size = Vector2(760, 520)
	add_child(panel)

	var main_hb := HBoxContainer.new()
	panel.add_child(main_hb)

	# Left side - tabs + list
	var left_vb := VBoxContainer.new()
	left_vb.custom_minimum_size = Vector2(360, 0)
	main_hb.add_child(left_vb)

	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 8)
	left_vb.add_child(_tab_bar)

	var tabs := [LocalizationManager.t("QUEST_TAB_ACTIVE"), LocalizationManager.t("QUEST_TAB_DONE"), LocalizationManager.t("QUEST_TAB_ALL")]
	for i in range(tabs.size()):
		var btn := Button.new()
		btn.text = tabs[i]
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(100, 48)
		btn.pressed.connect(_on_tab_pressed.bind(i))
		_tab_bar.add_child(btn)
	_sync_tab()

	_quest_list = VBoxContainer.new()
	_quest_list.add_theme_constant_override("separation", 8)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 320)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_quest_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_quest_list)
	left_vb.add_child(scroll)

	# Right side - detail panel
	var right_vb := VBoxContainer.new()
	right_vb.custom_minimum_size = Vector2(360, 0)
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_hb.add_child(right_vb)

	var detail_title := Label.new()
	detail_title.text = LocalizationManager.t("QUEST_DETAILS")
	detail_title.add_theme_font_size_override("font_size", 18)
	detail_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_vb.add_child(detail_title)

	_detail_panel = VBoxContainer.new()
	_detail_panel.add_theme_constant_override("separation", 8)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.custom_minimum_size = Vector2(0, 320)
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(_detail_panel)
	right_vb.add_child(detail_scroll)

	if not embedded:
		var close_btn := Button.new()
		close_btn.custom_minimum_size.y = 48.0
		close_btn.text = LocalizationManager.t("SCR_ZAKRYT")
		close_btn.focus_mode = Control.FOCUS_NONE
		close_btn.pressed.connect(func() -> void: UIManager.close(&"quest_journal"))
		right_vb.add_child(close_btn)

	_refresh_list()

func _sync_tab() -> void:
	for i in _tab_bar.get_child_count():
		var button := _tab_bar.get_child(i) as Button
		button.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM if i == _current_tab else ThemeProvider.COLOR_TEXT_DIM)
	CraftThemeBridge.follow_tab(_tab_bar.get_child(_current_tab) as Button)

func _on_tab_pressed(index: int) -> void:
	_current_tab = index
	_sync_tab()
	_refresh_list()

func _on_quest_changed(quest_id: StringName) -> void:
	_refresh_list()

func _on_quest_progress(quest_id: StringName, current: int, target: int) -> void:
	if _selected_quest == quest_id:
		_show_quest_detail(quest_id)

func _refresh_list() -> void:
	for c in _quest_list.get_children():
		c.queue_free()

	var filter_active = _current_tab == 0
	var filter_completed = _current_tab == 1

	for quest_id in QuestManager.quests:
		var quest: Dictionary = QuestManager.quests[quest_id]
		var status := QuestManager.get_status(quest)
		if filter_active and status == QuestManager.STATUS_COMPLETED:
			continue
		if filter_completed and status != QuestManager.STATUS_COMPLETED:
			continue

		var btn := Button.new()
		btn.text = QuestManager.get_title(quest)
		btn.focus_mode = Control.FOCUS_NONE
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size = Vector2(0, 48)
		if status == QuestManager.STATUS_ACTIVE:
			btn.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		elif status == QuestManager.STATUS_COMPLETED:
			btn.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
		btn.pressed.connect(_show_quest_detail.bind(quest_id))
		_quest_list.add_child(btn)

func _show_quest_detail(quest_id: StringName) -> void:
	_selected_quest = quest_id
	for c in _detail_panel.get_children():
		c.queue_free()

	var quest: Dictionary = QuestManager.quests.get(String(quest_id), {})
	if quest.is_empty():
		return

	var title := Label.new()
	title.text = QuestManager.get_title(quest)
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(title)

	var desc := Label.new()
	desc.text = QuestManager.get_desc(quest)
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(desc)

	var status_lbl := Label.new()
	var status_text := LocalizationManager.t("QUEST_STATUS_NEW")
	match QuestManager.get_status(quest):
		QuestManager.STATUS_ACTIVE:
			status_text = LocalizationManager.t("QUEST_STATUS_ACTIVE")
		QuestManager.STATUS_COMPLETED:
			status_text = LocalizationManager.t("QUEST_STATUS_DONE")
	status_lbl.text = LocalizationManager.t("QUEST_STATUS") + ": " + status_text
	status_lbl.add_theme_font_size_override("font_size", 14)
	status_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.4))
	_detail_panel.add_child(status_lbl)

	var sep := HSeparator.new()
	_detail_panel.add_child(sep)

	var obj_title := Label.new()
	obj_title.text = LocalizationManager.t("QUEST_OBJECTIVES")
	obj_title.add_theme_font_size_override("font_size", 16)
	obj_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_detail_panel.add_child(obj_title)

	var current := int(quest.get("progress", 0))
	var target := int(quest.get("target_count", 1))
	for _i in 1:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)

		var checkbox := CheckBox.new()
		checkbox.disabled = true
		checkbox.button_pressed = current >= target
		hb.add_child(checkbox)

		var obj_lbl := Label.new()
		obj_lbl.text = "%s (%d/%d)" % [QuestManager.get_desc(quest), current, target]
		obj_lbl.add_theme_font_size_override("font_size", 14)
		obj_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
		obj_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hb.add_child(obj_lbl)

		_detail_panel.add_child(hb)

	var rewards: Dictionary = {}
	if int(quest.get("reward_coins", 0)) > 0:
		rewards[LocalizationManager.t("SCR_MONETY")] = int(quest["reward_coins"])
	for ri in quest.get("reward_items", []):
		rewards[String(ri[0])] = int(ri[1])
	if not rewards.is_empty():
		var r_sep := HSeparator.new()
		_detail_panel.add_child(r_sep)

		var r_title := Label.new()
		r_title.text = LocalizationManager.t("QUEST_REWARDS")
		r_title.add_theme_font_size_override("font_size", 16)
		r_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		_detail_panel.add_child(r_title)

		for key in rewards:
			var r_lbl := Label.new()
			r_lbl.text = "  %s: %s" % [key, str(rewards[key])]
			r_lbl.add_theme_font_size_override("font_size", 14)
			r_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
			_detail_panel.add_child(r_lbl)