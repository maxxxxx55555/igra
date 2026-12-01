class_name CraftThemeBridge
extends RefCounted
## Anti-Slop Editorial Survival-Horror Theme Bridge (v2.0).
## Replaces 1px yellow-bordered box spam with restrained Nordic/post-Soviet UI craft:
##  - Borderless smoked-slate glass surfaces separated by spacing & subtle hairlines.
##  - Quiet matte buttons at rest; warm sodium-amber 2px left bar ONLY on hover/focus/primary.
##  - Zero boxes around CheckBoxes (explicit StyleBoxEmpty overrides).
##  - Sleek bottom-underlined OptionButtons and borderless underline TabContainers.
##  - Strictly canonical ThemeProvider palette tokens and bundled fonts.


static func _flat(bg: Color, border: Color, bw_l: int, bw_t: int, bw_r: int, bw_b: int, radius: int, pad_x: float, pad_y: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = bw_l
	sb.border_width_top = bw_t
	sb.border_width_right = bw_r
	sb.border_width_bottom = bw_b
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func build() -> Theme:
	var theme := ThemeProvider.build_theme()

	var plate := AntiSlopThemeDirector.COL_SHADOW_MID
	var iron := AntiSlopThemeDirector.COL_IRON_EDGE
	var panel_sb := _flat(Color(plate, 0.95), iron, 1, 1, 1, 1, 2, 24.0, 16.0)
	theme.set_stylebox(&"panel", &"Panel", panel_sb)
	theme.set_stylebox(&"panel", &"PanelContainer", panel_sb)
	var btn_norm := _flat(plate, iron, 1, 1, 1, 1, 2, 16.0, 8.0)
	var btn_hov := _flat(AntiSlopThemeDirector.COL_IRON_DARK, iron.lightened(0.15), 1, 1, 1, 1, 2, 16.0, 8.0)
	var btn_prs := _flat(AntiSlopThemeDirector.COL_SHADOW_DEEP, ThemeProvider.COLOR_SODIUM, 2, 0, 0, 0, 2, 16.0, 8.0)
	var btn_dis := _flat(Color(plate, 0.60), iron, 0, 0, 0, 1, 2, 16.0, 8.0)
	var btn_foc := _flat(Color.TRANSPARENT, ThemeProvider.COLOR_SODIUM, 2, 0, 0, 0, 0, 16.0, 8.0)
	btn_foc.draw_center = false
	theme.set_type_variation(&"PrimaryAction", &"Button")
	theme.set_stylebox(&"normal", &"PrimaryAction", _flat(plate, ThemeProvider.COLOR_SODIUM, 2, 0, 0, 0, 2, 16.0, 8.0))

	theme.set_stylebox(&"normal", &"Button", btn_norm)
	theme.set_stylebox(&"hover", &"Button", btn_hov)
	theme.set_stylebox(&"pressed", &"Button", btn_prs)
	theme.set_stylebox(&"hover_pressed", &"Button", btn_prs)
	theme.set_stylebox(&"disabled", &"Button", btn_dis)
	theme.set_stylebox(&"focus", &"Button", btn_foc)
	theme.set_color(&"font_color", &"Button", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_hover_color", &"Button", ThemeProvider.COLOR_SODIUM)
	theme.set_color(&"font_focus_color", &"Button", ThemeProvider.COLOR_SODIUM)
	theme.set_color(&"font_pressed_color", &"Button", ThemeProvider.COLOR_AMBER)
	theme.set_color(&"font_disabled_color", &"Button", ThemeProvider.COLOR_TEXT_DIM)

	# 3. CheckBox: ZERO box wrapper (kills the #1 Settings AI-slop artifact!)
	var cb_empty := StyleBoxEmpty.new()
	cb_empty.content_margin_left = 4.0
	cb_empty.content_margin_right = 4.0
	cb_empty.content_margin_top = 4.0
	cb_empty.content_margin_bottom = 4.0
	for st: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		theme.set_stylebox(st, &"CheckBox", cb_empty)
	theme.set_color(&"font_color", &"CheckBox", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_pressed_color", &"CheckBox", ThemeProvider.COLOR_SODIUM)
	theme.set_color(&"font_hover_color", &"CheckBox", ThemeProvider.COLOR_SODIUM)
	theme.set_color(&"font_disabled_color", &"CheckBox", ThemeProvider.COLOR_TEXT_DIM)

	# 4. OptionButton: sleek recessed charcoal dropdown with quiet bottom rule (zero 4-sided yellow box)
	var opt_norm := _flat(Color(ThemeProvider.COLOR_BG_DARK, 0.78), Color(ThemeProvider.COLOR_BORDER, 0.55), 0, 0, 0, 1, 1, 12.0, 8.0)
	var opt_hov := _flat(Color(ThemeProvider.COLOR_IRON, 0.90), ThemeProvider.COLOR_SODIUM, 0, 0, 0, 2, 1, 12.0, 8.0)
	theme.set_stylebox(&"normal", &"OptionButton", opt_norm)
	theme.set_stylebox(&"hover", &"OptionButton", opt_hov)
	theme.set_stylebox(&"pressed", &"OptionButton", opt_hov)
	theme.set_stylebox(&"hover_pressed", &"OptionButton", opt_hov)
	theme.set_stylebox(&"disabled", &"OptionButton", btn_dis)
	theme.set_stylebox(&"focus", &"OptionButton", opt_hov)

	# 5. Borderless typographic underline TabContainer / TabBar (zero tab boxes, compact padding so all 5 RU tabs fit!)
	var tab_sel := _flat(Color(ThemeProvider.COLOR_BG_PANEL2, 0.55), ThemeProvider.COLOR_SODIUM, 0, 0, 0, 2, 0, 10.0, 7.0)
	var tab_unsel := _flat(Color.TRANSPARENT, Color(ThemeProvider.COLOR_BORDER, 0.18), 0, 0, 0, 1, 0, 10.0, 7.0)
	var tab_hov := _flat(Color(ThemeProvider.COLOR_IRON, 0.45), ThemeProvider.COLOR_AMBER, 0, 0, 0, 1, 0, 10.0, 7.0)
	var tab_panel := _flat(Color(ThemeProvider.COLOR_BG_DARK, 0.48), Color(ThemeProvider.COLOR_BORDER, 0.20), 0, 1, 0, 0, 0, 14.0, 12.0)
	for ttype: StringName in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", ttype, tab_sel)
		theme.set_stylebox(&"tab_unselected", ttype, tab_unsel)
		theme.set_stylebox(&"tab_disabled", ttype, tab_unsel)
		theme.set_stylebox(&"tab_hovered", ttype, tab_hov)
		theme.set_color(&"font_selected_color", ttype, ThemeProvider.COLOR_SODIUM)
		theme.set_color(&"font_unselected_color", ttype, ThemeProvider.COLOR_TEXT_DIM)
		theme.set_color(&"font_hovered_color", ttype, ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_stylebox(&"panel", &"TabContainer", tab_panel)

	# 6. Slim HSlider track + warm amber progress fill
	var sl_track := _flat(Color(ThemeProvider.COLOR_BG_DARK, 0.90), Color(ThemeProvider.COLOR_BORDER, 0.35), 0, 0, 0, 1, 2, 0.0, 3.0)
	var sl_fill := _flat(ThemeProvider.COLOR_SODIUM, ThemeProvider.COLOR_SODIUM, 0, 0, 0, 0, 2, 0.0, 3.0)
	var sl_hi := _flat(ThemeProvider.COLOR_AMBER, ThemeProvider.COLOR_SODIUM, 0, 0, 0, 0, 2, 0.0, 3.0)
	theme.set_stylebox(&"slider", &"HSlider", sl_track)
	theme.set_stylebox(&"grabber_area", &"HSlider", sl_fill)
	theme.set_stylebox(&"grabber_area_highlight", &"HSlider", sl_hi)

	# 7. Crisp label readability shadow over dark atmospheric art
	theme.set_color(&"font_color", &"Label", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_shadow_color", &"Label", Color(ThemeProvider.COLOR_BG_DARK, 0.85))
	theme.set_constant(&"shadow_offset_x", &"Label", 1)
	theme.set_constant(&"shadow_offset_y", &"Label", 2)
	return theme


static func prepare_action(button: Button, primary: bool = false) -> void:
	button.custom_minimum_size.y = 48.0
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.focus_mode = Control.FOCUS_ALL
	if primary:
		button.theme_type_variation = &"PrimaryAction"


static func add_rule(parent: Container) -> void:
	var line := ColorRect.new()
	line.color = AntiSlopThemeDirector.COL_IRON_EDGE
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
