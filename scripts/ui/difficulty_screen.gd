extends Control
## Both selectors use one preset catalogue; choosing a level never starts or clears a run.

const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const _PICK_NODES: Array[NodePath] = [^"Easy", ^"Normal", ^"Hard"]
const TOUCH_HEIGHT: float = 52.0

var _picks: Array[Button] = []
var _descriptions: Array[Label] = []


static func selected_level() -> int:
	return clampi(int(SettingsManager.get_setting("difficulty", 1)), 0, SettingsManager.DIFFICULTY_NAME_KEYS.size() - 1)


static func preset_details(level: int) -> String:
	var limits: Vector2i = SettingsManager.DIFFICULTY_ENEMY_LIMITS[level]
	var count := "%s %d–%d" % [LocalizationManager.t("PHOTO_CAT_CREATURES"), limits.x, limits.y]
	return LocalizationManager.t(SettingsManager.DIFFICULTY_DESC_KEYS[level]) + "\n" + count


func _ready() -> void:
	theme = CraftThemeBridge.build()
	UnslopThemeStyler.UIWindowFrame.apply($Panel, $Panel/Title)
	($Panel as Panel).set_anchors_preset(Control.PRESET_TOP_LEFT)
	CraftThemeBridge.reveal_sheet($Panel)
	CraftThemeBridge.prepare_editorial($Panel/Back)
	$Panel/Back.alignment = HORIZONTAL_ALIGNMENT_CENTER
	for path in _PICK_NODES:
		var button := $Panel.get_node(path) as Button
		CraftThemeBridge.prepare_editorial(button)
		button.custom_minimum_size.y = TOUCH_HEIGHT
		_picks.append(button)
		var desc := Label.new()
		desc.name = button.name + "Desc"
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# A wrapped label asks for the height it needed at its old width, 0: a tower of letters with its middle off the panel.
		desc.clip_text = true
		desc.add_theme_constant_override(&"line_spacing", 2)
		desc.add_theme_font_size_override(&"font_size", 16)
		desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		$Panel.add_child(desc)
		_descriptions.append(desc)
	get_viewport().size_changed.connect(_fit)
	_apply_localization()
	_sync_selection()
	if is_visible_in_tree():
		_picks[selected_level()].grab_focus()
	LocalizationManager.language_changed.connect(_apply_localization)
	EventBus.settings_changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.disconnect(_apply_localization)
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)


func _apply_localization(_lang: String = "") -> void:
	$Panel/Title.text = LocalizationManager.t("difficulty")
	$Panel/Back.text = LocalizationManager.t("ui_close")
	for i in _picks.size():
		_picks[i].text = LocalizationManager.t(SettingsManager.DIFFICULTY_NAME_KEYS[i])
		_descriptions[i].text = preset_details(i)
	_fit()


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "difficulty":
		_sync_selection()


func _sync_selection() -> void:
	var selected := selected_level()
	for i in _picks.size():
		var active := i == selected
		_picks[i].theme_type_variation = &"PrimaryAction" if active else &"EditorialLink"
		_descriptions[i].add_theme_color_override(&"font_color",
			ThemeProvider.COLOR_TEXT if active else ThemeProvider.COLOR_CAPTION_WHITE)


func _fit() -> void:
	var unit := _LAYOUT.sheet_scale(get_viewport())
	var screen := get_viewport_rect().size
	var inset := UiScale.insets(screen)
	var available := (screen - Vector2(inset.x + inset.z, inset.y + inset.w)) / unit
	var panel := $Panel as Panel
	panel.size = (available - Vector2(32, 16)).min(Vector2(720, 496))
	panel.scale = Vector2.ONE * unit
	panel.position = Vector2(inset.x, inset.y) + (available - panel.size) * (0.5 * unit)
	var width := panel.size.x
	var compact := panel.size.y < 460.0
	var back_top := panel.size.y - TOUCH_HEIGHT - 12.0
	var step := (back_top - 56.0) / float(_picks.size())
	var button_width := minf(168.0, width * 0.32) if compact else width - 40.0
	$Panel/Title.position = Vector2(16, 8)
	$Panel/Title.size = Vector2(width - 32, 36)
	$Panel/Back.size = Vector2(208, TOUCH_HEIGHT)
	$Panel/Back.position = Vector2((width - 208) * 0.5, back_top)
	for i in _picks.size():
		var button := _picks[i]
		var desc := _descriptions[i]
		var row_height := step - 8.0
		var y := 48.0 + i * step
		button.position = Vector2(20.0, y + (row_height - TOUCH_HEIGHT) * 0.5 if compact else y)
		button.size = Vector2(button_width, TOUCH_HEIGHT)
		if compact:
			desc.position = Vector2(button_width + 36.0, y)
			desc.size = Vector2(width - button_width - 56.0, row_height)
		else:
			desc.position = Vector2(30, y + TOUCH_HEIGHT + 4.0)
			desc.size = Vector2(width - 60.0, row_height - TOUCH_HEIGHT - 4.0)


func _pick(level: int = 0) -> void:
	SettingsManager.set_difficulty(level, true)
	SettingsManager.flush_pending_settings()
	Routes.to_menu()


func _on_back() -> void:
	Routes.to_menu()
