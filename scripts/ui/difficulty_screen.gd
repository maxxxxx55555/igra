extends Control
## The three picks (V.2 5.6): each says what it changes. The pick is the SettingsManager's difficulty, which scales
## every monster's health and damage (base_monster.gd).

const PICKS: Array[String] = ["Easy", "Normal", "Hard"]
const DESC_KEYS: Array[String] = ["DIFF_EASY_DESC", "DIFF_NORMAL_DESC", "DIFF_HARD_DESC"]

func _ready() -> void:
	theme = CraftThemeBridge.build()
	UnslopThemeStyler.UIWindowFrame.apply($Panel, $Panel/Title)
	CraftThemeBridge.reveal_sheet($Panel)
	CraftThemeBridge.prepare_editorial($Panel/Back)
	var selected := PICKS[clampi(int(SettingsManager.get_setting("difficulty", 1)), 0, PICKS.size() - 1)]
	for pick in PICKS:
		var button := get_node("Panel/" + pick) as Button
		CraftThemeBridge.prepare_editorial(button, pick == selected)
		if pick == selected:
			ThemeProvider.style_control(button, &"primary")
			button.add_theme_font_override("font", ThemeProvider.heading_font())
		var desc := Label.new()
		desc.name = pick + "Desc"
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		desc.add_theme_constant_override("line_spacing", 2)
		desc.add_theme_font_size_override("font_size", 16)
		desc.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT if pick == selected else ThemeProvider.COLOR_CAPTION_WHITE)
		desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		$Panel.add_child(desc)
	get_viewport().size_changed.connect(_fit)
	# Give wrapped descriptions a width before Godot measures translated text.
	_fit()
	_apply_localization()
	if is_visible_in_tree():
		($Panel.get_node(selected) as Button).grab_focus()
	if not LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.connect(_apply_localization)

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.disconnect(_apply_localization)

## language_changed передаёт код языка — см. confirm_quit.gd: без параметра
## обработчик не вызывается вообще.
func _apply_localization(_lang: Variant = null) -> void:
	$Panel/Title.text = LocalizationManager.t("difficulty")
	$Panel/Easy.text = LocalizationManager.t("diff_easy")
	$Panel/Normal.text = LocalizationManager.t("diff_normal")
	$Panel/Hard.text = LocalizationManager.t("diff_hard")
	$Panel/Back.text = LocalizationManager.t("ui_close")
	for i in PICKS.size():
		($Panel.get_node(PICKS[i] + "Desc") as Label).text = LocalizationManager.t(DESC_KEYS[i])
	_fit()


func _fit() -> void:
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var available := get_viewport_rect().size / unit
	var compact := available.y < 520.0
	var panel := $Panel as Panel
	panel.size = (available - Vector2(32, 16)).min(Vector2(720, 496))
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2.ONE * unit
	panel.position = (get_viewport_rect().size - panel.size) * 0.5
	var width := panel.size.x
	$Panel/Title.position = Vector2(16, 8)
	$Panel/Title.size = Vector2(width - 32, 36)
	$Panel/Back.size = Vector2(208, 48)
	$Panel/Back.position = Vector2((width - 208) * 0.5, panel.size.y - 60)
	var step := (panel.size.y - 116.0) / PICKS.size()
	for i in PICKS.size():
		var button := panel.get_node(PICKS[i]) as Button
		var desc := panel.get_node(PICKS[i] + "Desc") as Label
		var y := 48.0 + i * step
		button.position = Vector2(20, y + (step - 48) * 0.5 if compact else y)
		button.size = Vector2(168.0 if compact else width - 40, 48)
		desc.position = Vector2(204, y) if compact else Vector2(30, y + 48)
		desc.size = Vector2(width - 224, step) if compact else Vector2(width - 60, step - 48)

## A pick is a setting: it used to start a new game, which wiped the save with no question (only Play asks).
func _pick(level: int = 0) -> void:
	SettingsManager.set_difficulty(level)
	SettingsManager.save_to_cfg()
	Routes.to_menu()

func _on_back() -> void:
	Routes.to_menu()
