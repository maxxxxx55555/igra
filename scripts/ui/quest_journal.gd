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
	QuestManager.quest_updated.connect(_queue_refresh)
	QuestManager.quest_completed.connect(_on_quest_changed)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)

func _exit_tree() -> void:
	if is_instance_valid(QuestManager):
		if QuestManager.quest_updated.is_connected(_queue_refresh):
			QuestManager.quest_updated.disconnect(_queue_refresh)
		if QuestManager.quest_completed.is_connected(_on_quest_changed):
			QuestManager.quest_completed.disconnect(_on_quest_changed)
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_language: String) -> void:
	var offset := (_quest_list.get_parent() as ScrollContainer).scroll_vertical
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	_build_ui()
	_quest_list.get_parent().set_deferred("scroll_vertical", offset)

func _build_ui() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()

	if not embedded:
		var bg := ColorRect.new()
		bg.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	var panel := PanelContainer.new()
	if embedded:
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH  # centre anchor + grow both = centred
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		panel.custom_minimum_size = Vector2(760, minf(520, size.y - 24))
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
		btn.focus_mode = Control.FOCUS_ALL
		btn.custom_minimum_size = Vector2(100, 48)
		btn.pressed.connect(_on_tab_pressed.bind(i))
		_tab_bar.add_child(btn)
	_sync_tab()

	_quest_list = VBoxContainer.new()
	_quest_list.add_theme_constant_override("separation", 4)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 48)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_quest_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_quest_list)
	var slot := Control.new()
	slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(slot)
	slot.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slot.resized.connect(_fit_rows.bind(slot, scroll))

	# Right side - detail panel
	var right_vb := VBoxContainer.new()
	right_vb.custom_minimum_size = Vector2(240, 0)
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_hb.add_child(right_vb)

	var detail_title := Label.new()
	detail_title.text = LocalizationManager.t("QUEST_DETAILS")
	detail_title.add_theme_font_size_override("font_size", 18)
	detail_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	right_vb.add_child(detail_title)

	_detail_panel = VBoxContainer.new()
	_detail_panel.add_theme_constant_override("separation", 8)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.follow_focus = true
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.custom_minimum_size = Vector2(0, 48)
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(_detail_panel)
	right_vb.add_child(detail_scroll)

	if not embedded:
		var close_btn := Button.new()
		close_btn.custom_minimum_size.y = 48.0
		close_btn.text = LocalizationManager.t("SCR_ZAKRYT")
		close_btn.focus_mode = Control.FOCUS_ALL
		close_btn.pressed.connect(func() -> void: UIManager.close(&"quest_journal"))
		right_vb.add_child(close_btn)

	_refresh_list()

func _fit_rows(slot: Control, scroll: ScrollContainer) -> void:
	const GAP := 4.0
	var count := maxi(1, floori((slot.size.y + GAP) / (48.0 + GAP)))
	var height := maxf(48.0, floorf((slot.size.y + GAP) / count) - GAP)
	scroll.offset_bottom = count * (height + GAP) - GAP - slot.size.y
	for row: Button in _quest_list.get_children():
		row.custom_minimum_size.y = height

func _sync_tab() -> void:
	for i in _tab_bar.get_child_count():
		var button := _tab_bar.get_child(i) as Button
		button.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM if i == _current_tab else ThemeProvider.COLOR_TEXT_DIM)
	CraftThemeBridge.follow_tab(_tab_bar.get_child(_current_tab) as Button)

func _on_tab_pressed(index: int) -> void:
	_current_tab = index
	_sync_tab()
	_refresh_list()

var _pending: bool = false

func _on_quest_changed(_quest_id: StringName) -> void:
	_queue_refresh()

# One redraw after both progress and completion; never show the previous
# slot's objective after load, or a completed selection on the active tab.
func _queue_refresh() -> void:
	if not _pending:
		_pending = true
		_refresh_list.call_deferred()

func _refresh_list() -> void:
	_pending = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var next_selection: StringName = &""
	for c in _quest_list.get_children():
		_quest_list.remove_child(c)
		c.queue_free()

	var filter_active = _current_tab == 0
	var filter_completed = _current_tab == 1

	for quest_id in QuestManager.quests:
		var quest: Dictionary = QuestManager.quests[quest_id]
		var status := QuestManager.get_status(quest)
		if filter_active and status != QuestManager.STATUS_ACTIVE:
			continue
		if filter_completed and status != QuestManager.STATUS_COMPLETED:
			continue

		if next_selection == &"" or quest_id == _selected_quest:
			next_selection = quest_id
		var btn := Button.new()
		btn.set_meta(&"quest_id", quest_id)
		btn.text = QuestManager.get_title(quest)
		btn.focus_mode = Control.FOCUS_ALL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.tooltip_text = btn.text
		btn.custom_minimum_size = Vector2(0, 48)
		if status == QuestManager.STATUS_ACTIVE:
			btn.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		elif status == QuestManager.STATUS_COMPLETED:
			btn.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
		for state: StringName in [&"pressed", &"hover_pressed"]:
			btn.add_theme_stylebox_override(state, ThemeProvider.button_style(state, &"row", true))
		btn.add_theme_color_override("font_pressed_color", ThemeProvider.COLOR_SODIUM)
		btn.pressed.connect(_show_quest_detail.bind(quest_id))
		_quest_list.add_child(btn)
	var scroll := _quest_list.get_parent() as ScrollContainer
	_fit_rows(scroll.get_parent_control(), scroll)
	_show_quest_detail(next_selection)

func _show_quest_detail(quest_id: StringName) -> void:
	if _selected_quest != quest_id:
		(_detail_panel.get_parent() as ScrollContainer).scroll_vertical = 0
	_selected_quest = quest_id
	for button: Button in _quest_list.get_children():
		button.toggle_mode = true
		var selected: bool = button.get_meta(&"quest_id") == quest_id
		button.set_pressed_no_signal(selected)
	for c in _detail_panel.get_children():
		_detail_panel.remove_child(c)
		c.queue_free()

	var quest: Dictionary = QuestManager.quests.get(String(quest_id), {})
	if quest.is_empty():
		if _current_tab == 0:
			var empty := Label.new()
			empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			empty.text = LocalizationManager.t("QUEST_NONE_ACTIVE")
			_detail_panel.add_child(empty)
		return

	var title := Label.new()
	title.text = QuestManager.get_title(quest)
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(title)

	var desc := Label.new()
	desc.text = QuestManager.get_desc(quest)
	desc.add_theme_font_size_override("font_size", 16)
	desc.add_theme_constant_override("line_spacing", 4)
	desc.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var status_lbl := Label.new()
	var status_text := LocalizationManager.t("QUEST_STATUS_NEW")
	match QuestManager.get_status(quest):
		QuestManager.STATUS_ACTIVE:
			status_text = LocalizationManager.t("QUEST_STATUS_ACTIVE")
		QuestManager.STATUS_COMPLETED:
			status_text = LocalizationManager.t("QUEST_STATUS_DONE")
	status_lbl.text = LocalizationManager.t("QUEST_STATUS") + ": " + status_text
	status_lbl.add_theme_font_size_override("font_size", 14)
	status_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	_detail_panel.add_child(status_lbl)

	var sep := HSeparator.new()
	_detail_panel.add_child(sep)

	var obj_title := Label.new()
	obj_title.text = LocalizationManager.t("QUEST_OBJECTIVES")
	obj_title.add_theme_font_size_override("font_size", 16)
	obj_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_detail_panel.add_child(obj_title)
	_detail_panel.add_child(desc)

	var current := int(quest.get("progress", 0))
	var target := int(quest.get("target_count", 1))
	obj_title.text += "   %d / %d" % [current, target]
	var meter := ProgressBar.new()
	meter.show_percentage = false
	var track := StyleBoxFlat.new()
	track.bg_color = ThemeProvider.COLOR_BORDER
	track.set_corner_radius_all(4)
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = ThemeProvider.COLOR_SODIUM
	meter.add_theme_stylebox_override("background", track)
	meter.add_theme_stylebox_override("fill", fill)
	meter.custom_minimum_size.y = 8.0
	meter.max_value = target
	meter.value = current
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_panel.add_child(meter)

	var rewards: Dictionary = {}
	if int(quest.get("reward_coins", 0)) > 0:
		rewards[LocalizationManager.t("SCR_MONETY")] = int(quest["reward_coins"])
	for ri in quest.get("reward_items", []):
		rewards[LocalizationManager.name_for("ITEM_", StringName(ri[0]))] = int(ri[1])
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
			r_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			r_lbl.text = "  %s: %s" % [key, str(rewards[key])]
			r_lbl.add_theme_font_size_override("font_size", 14)
			r_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
			_detail_panel.add_child(r_lbl)
