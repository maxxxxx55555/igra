extends Control
## Full-screen field archive with top editorial underline navigation; pages remain lazy.
const TABS: Array[Dictionary] = [
	{"id": &"journal", "label": "JOURNAL_TITLE", "script": "res://scripts/ui/journal_ui.gd"},
	{"id": &"quests", "label": "CODEX_TAB_QUESTS", "script": "res://scripts/ui/quest_journal.gd"},
	{"id": &"achievements", "label": "ACHIEVEMENTS_TITLE", "script": "res://scripts/ui/achievements_ui.gd"},
	{"id": &"stats", "label": "STATS_TITLE", "script": "res://scripts/ui/stats_ui.gd"},
	{"id": &"bestiary", "label": "BESTIARY_TITLE", "script": "res://scripts/ui/encyclopedia_ui.gd"},
	{"id": &"help", "label": "Help", "script": "res://scripts/ui/help_ui.gd"},
	{"id": &"collection", "label": "COLLECTION_TITLE", "script": "res://scripts/ui/collection_ui.gd"},
	{"id": &"photos", "label": "PHOTO_ALBUM_TITLE", "script": "res://scripts/ui/photo_album_ui.gd"},
]

var _content: Control
var _buttons: Array[Button] = []
var _pages: Dictionary = {}
var _current: int = -1
var _title_label: Label
var _close_btn: Button
var _nav_scroll: ScrollContainer
var _nav: HFlowContainer
var _compact := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = CraftThemeBridge.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = UnslopThemeStyler.COAL
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var root := VBoxContainer.new()
	add_child(root)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root.add_child(header)

	_title_label = Label.new()
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	var frame := Control.new()
	background.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 24
	frame.offset_right = -24
	frame.offset_top = 16
	frame.offset_bottom = -16
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UnslopThemeStyler.UIWindowFrame.apply(frame, _title_label)
	var binding := frame.material as ShaderMaterial
	binding.set_shader_parameter(&"panel_color", UnslopThemeStyler.SLATE.lerp(ThemeProvider.COLOR_AMBER, 0.045))
	binding.set_shader_parameter(&"paper_fiber", 0.8)

	_close_btn = Button.new()
	_close_btn.text = LocalizationManager.t("ui_close")
	CraftThemeBridge.prepare_action(_close_btn, false)
	ThemeProvider.style_control(_close_btn, &"secondary")
	_close_btn.custom_minimum_size = Vector2(144.0, UISFX.pulse_touch_height())
	_close_btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	_close_btn.pressed.connect(_close)
	header.add_child(_close_btn)

	# Every tab stays readable: a row that is too long for the window wraps instead of running under Close.
	_nav_scroll = ScrollContainer.new()
	_nav_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_nav_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(_nav_scroll)
	_nav = HFlowContainer.new()
	_nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nav_scroll.add_child(_nav)
	CraftThemeBridge.add_rule(root)

	for i: int in TABS.size():
		var button := Button.new()
		button.text = LocalizationManager.t(String(TABS[i]["label"]))
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = Vector2.ONE * UISFX.pulse_touch_height()
		button.pressed.connect(_show_tab.bind(i))
		_nav.add_child(button)
		_buttons.append(button)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 36)
	root.add_child(body)
	_content = Control.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.resized.connect(_fit_pages)
	body.add_child(_content)

	var fit := _fit_chrome.bind(root, header)
	get_viewport().size_changed.connect(fit)
	root.tree_exiting.connect(get_viewport().size_changed.disconnect.bind(fit), CONNECT_ONE_SHOT)
	fit.call()
	_show_tab(0)
	EventBus.ui_screen_opened.connect(_on_screen_opened)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)


func _fit_chrome(root: VBoxContainer, header: HBoxContainer) -> void:
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var available := get_viewport_rect().size / unit
	var compact := available.y <= 440.0
	_compact = compact
	for axis: StringName in [&"h_separation", &"v_separation"]:
		_nav.add_theme_constant_override(axis, 4 if compact else 8)
	for i: int in _buttons.size():
		_buttons[i].add_theme_font_size_override("font_size", 14 if compact else 16)
		_buttons[i].size_flags_horizontal = Control.SIZE_EXPAND_FILL if compact else Control.SIZE_FILL
		_style_tab_button(_buttons[i], i == _current)
	var margin := Vector2(18, 10) if compact else Vector2(48, 32)
	root.scale = Vector2.ONE * unit
	root.position = margin * unit
	root.size = available - 2.0 * margin
	root.add_theme_constant_override("separation", 4 if compact else 12)
	_title_label.visible = not compact
	var host: Container = header as Container if compact else root as Container
	if _nav_scroll.get_parent() != host:
		_nav_scroll.reparent(host, false)
		host.move_child(_nav_scroll, 1)
	_close_btn.custom_minimum_size.x = 88.0 if compact else 144.0
	header.add_theme_constant_override("separation", 16 if compact else 12)
	_nav_scroll.custom_minimum_size.y = UISFX.pulse_touch_height()


func _exit_tree() -> void:
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)


func _on_language_changed(_language: String) -> void:
	if is_instance_valid(_title_label):
		_title_label.text = LocalizationManager.t(String(TABS[_current]["label"]))
	if is_instance_valid(_close_btn):
		_close_btn.text = LocalizationManager.t("ui_close")
	for i: int in TABS.size():
		if is_instance_valid(_buttons[i]):
			_buttons[i].text = LocalizationManager.t(String(TABS[i]["label"]))


func _style_tab_button(btn: Button, active: bool) -> void:
	var norm := StyleBoxFlat.new()
	norm.bg_color = ThemeProvider.COLOR_IRON if active else UnslopThemeStyler.COAL
	norm.border_color = ThemeProvider.COLOR_SODIUM if active else ThemeProvider.COLOR_BORDER
	norm.border_width_bottom = 3 if active else 1
	norm.content_margin_left = 5.0 if _compact else 10.0
	norm.content_margin_right = norm.content_margin_left
	norm.content_margin_top = 8.0
	norm.content_margin_bottom = 8.0
	var hov := norm.duplicate() as StyleBoxFlat
	hov.bg_color = ThemeProvider.COLOR_IRON
	hov.border_color = ThemeProvider.COLOR_AMBER
	hov.border_width_bottom = 3 if active else 2
	var resting: StyleBox = norm
	if active:
		resting = UnslopThemeStyler.finish_box(norm, UnslopThemeStyler.Finish.SELECTED)
	btn.add_theme_stylebox_override(&"normal", resting)
	btn.add_theme_stylebox_override(&"hover", UnslopThemeStyler.finish_box(hov, UnslopThemeStyler.Finish.LIFT))
	var pressed := UnslopThemeStyler.finish_box(hov, UnslopThemeStyler.Finish.DOWN)
	btn.add_theme_stylebox_override(&"pressed", pressed)
	btn.add_theme_stylebox_override(&"hover_pressed", pressed)
	btn.add_theme_stylebox_override(&"focus", UnslopThemeStyler.finish_box(hov, UnslopThemeStyler.Finish.FOCUS))
	btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_LIGHT if active else ThemeProvider.COLOR_TEXT_DIM)
	btn.add_theme_color_override(&"font_hover_color", ThemeProvider.COLOR_TEXT_LIGHT)


func _on_screen_opened(screen: String) -> void:
	if screen == "codex":
		_refresh_journal()


func _refresh_journal() -> void:
	if not is_visible_in_tree() or current_tab() != &"journal":
		return
	# A slot load can replace the document set without emitting an unlock.
	# Let the journal choose the first catalogued entry, or its own empty state.
	var journal: Control = _pages[&"journal"]
	var rows := journal.get("_list") as VBoxContainer
	var current: Array[String] = []
	for row: Button in rows.get_children():
		if not row.is_queued_for_deletion():
			current.append(row.get_meta(&"document_id"))
	var unlocked: Array[String] = []
	for id: String in journal.get("_catalog"):
		if ProgressTracker.is_doc_unlocked(id):
			unlocked.append(id)
	unlocked.sort()
	if current != unlocked:
		for row: Button in rows.get_children():
			row.hide()
		journal.set("_selected", "")
		journal.call("_refresh")
	elif not unlocked.is_empty():
		journal.call("_open", unlocked.front())
	var scroll := rows.get_parent() as ScrollContainer
	scroll.scroll_vertical = 0


func _show_tab(index: int) -> void:
	if index < 0 or index >= TABS.size() or index == _current:
		return
	_current = index
	_title_label.text = LocalizationManager.t(String(TABS[index]["label"]))
	for page: Control in _pages.values():
		page.hide()
	var id: StringName = TABS[index]["id"]
	var page: Control = _pages.get(id)
	if page == null:
		page = load(String(TABS[index]["script"])).new()
		page.set("embedded", true)
		_pages[id] = page
		if id in [&"stats", &"bestiary", &"achievements"]:
			page.child_entered_tree.connect(_fit_embedded_panel, CONNECT_DEFERRED)
		_content.add_child(page)
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_fit_pages()
	elif id == &"journal":
		_refresh_journal()
	page.show()
	for i: int in _buttons.size():
		_style_tab_button(_buttons[i], i == index)
	CraftThemeBridge.follow_tab(_buttons[index])


# These pages recreate their standalone panel on a language change. Let the
# embedded scroll area shrink to the remaining space below the Codex tabs.
func _fit_embedded_panel(panel: Node) -> void:
	if not is_instance_valid(panel) or not panel is PanelContainer:
		return
	panel.custom_minimum_size = Vector2.ZERO
	for scroll: ScrollContainer in panel.find_children("*", "ScrollContainer", true, false):
		scroll.custom_minimum_size = Vector2.ZERO
		if scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _fit_pages() -> void:
	for id: StringName in _pages:
		var page: Control = _pages[id]
		var full_width := id == &"journal" or id == &"achievements"
		var margin: float = 0.0 if full_width else maxf((_content.size.x - 1080.0) * 0.5, 0.0)
		page.offset_left = margin
		page.offset_right = -margin


func current_tab() -> StringName:
	return TABS[_current]["id"] if _current >= 0 else &""


func open_tab(id: StringName) -> void:
	for i: int in TABS.size():
		if TABS[i]["id"] == id:
			_show_tab(i)
			return


func _close() -> void:
	UIManager.close(&"codex")
