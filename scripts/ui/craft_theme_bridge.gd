class_name CraftThemeBridge
extends RefCounted
## Anti-Slop Editorial Survival-Horror Theme Bridge (v2.1 Final).
## - Photographic chamfered dark-iron 9-slice panels when present; quiet smoked slate fallback.
## - Restrained borderless buttons at rest; warm sodium-amber 3px left bar on primary/hover/focus.
## - Slim 6px bronze/iron scrollbars (eliminates thick bright-yellow scrollbar blocks).
## - Zero box wrappers around CheckBoxes; sleek bottom-underlined OptionButtons & TabBars.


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


static func _panel_box() -> StyleBox:
	var plate := AntiSlopThemeDirector.COL_SHADOW_MID
	var iron := AntiSlopThemeDirector.COL_IRON_EDGE
	var path := AntiSlopThemeDirector.TEX_ROOT + "menu_ui_panel_9slice.webp"
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			var sbt := StyleBoxTexture.new()
			sbt.texture = tex
			sbt.texture_margin_left = 12.0
			sbt.texture_margin_right = 12.0
			sbt.texture_margin_top = 12.0
			sbt.texture_margin_bottom = 12.0
			sbt.content_margin_left = 24.0
			sbt.content_margin_right = 24.0
			sbt.content_margin_top = 18.0
			sbt.content_margin_bottom = 18.0
			sbt.modulate_color = Color(0.92, 0.92, 0.92, 0.96)
			return sbt
	var sb := _flat(Color(plate, 0.94), Color(iron, 0.85), 1, 1, 1, 1, 2, 24.0, 18.0)
	sb.shadow_color = Color(AntiSlopThemeDirector.COL_SHADOW_DEEP, 0.55)
	sb.shadow_size = 10
	return sb


static func build() -> Theme:
	var theme := ThemeProvider.build_theme()

	var plate := AntiSlopThemeDirector.COL_SHADOW_MID
	var iron_dark := AntiSlopThemeDirector.COL_IRON_DARK
	var iron := AntiSlopThemeDirector.COL_IRON_EDGE
	var deep := AntiSlopThemeDirector.COL_SHADOW_DEEP
	var sodium := ThemeProvider.COLOR_SODIUM
	var brass_dim := AntiSlopThemeDirector.COL_SODIUM_DIM

	var panel_sb := _panel_box()
	theme.set_stylebox(&"panel", &"Panel", panel_sb)
	theme.set_stylebox(&"panel", &"PanelContainer", panel_sb)

	# Quiet editorial action buttons: NO 4-sided gray boxes at rest.
	var btn_norm := _flat(Color(plate, 0.56), Color(iron, 0.72), 2, 0, 0, 1, 1, 18.0, 10.0)
	var btn_hov := _flat(Color(iron_dark, 0.92), sodium, 3, 0, 0, 1, 1, 18.0, 10.0)
	var btn_prs := _flat(Color(deep, 0.96), ThemeProvider.COLOR_AMBER, 3, 0, 0, 1, 1, 18.0, 10.0)
	var btn_dis := _flat(Color(plate, 0.34), Color(iron, 0.38), 1, 0, 0, 1, 1, 18.0, 10.0)
	var btn_foc := _flat(Color(iron_dark, 0.32), sodium, 3, 0, 0, 0, 1, 18.0, 10.0)

	theme.set_type_variation(&"PrimaryAction", &"Button")
	var pri_norm := _flat(Color(iron_dark, 0.92), sodium, 3, 0, 0, 1, 1, 20.0, 11.0)
	var pri_hov := _flat(Color(ThemeProvider.COLOR_BG_PANEL2, 0.96), AntiSlopThemeDirector.COL_SODIUM_HOT, 4, 0, 0, 1, 1, 20.0, 11.0)
	theme.set_stylebox(&"normal", &"PrimaryAction", pri_norm)
	theme.set_stylebox(&"hover", &"PrimaryAction", pri_hov)
	theme.set_stylebox(&"pressed", &"PrimaryAction", btn_prs)
	theme.set_stylebox(&"hover_pressed", &"PrimaryAction", btn_prs)
	theme.set_stylebox(&"focus", &"PrimaryAction", pri_hov)

	# Editorial borderless text-only variation (Main Menu & Pause navigation).
	theme.set_type_variation(&"EditorialLink", &"Button")
	var ed_norm := _flat(Color(deep, 0.0), Color(deep, 0.0), 0, 0, 0, 0, 0, 14.0, 9.0)
	var ed_hov := _flat(Color(iron_dark, 0.52), sodium, 3, 0, 0, 0, 0, 14.0, 9.0)
	var ed_prs := _flat(Color(deep, 0.68), ThemeProvider.COLOR_AMBER, 3, 0, 0, 0, 0, 14.0, 9.0)
	theme.set_stylebox(&"normal", &"EditorialLink", ed_norm)
	theme.set_stylebox(&"hover", &"EditorialLink", ed_hov)
	theme.set_stylebox(&"pressed", &"EditorialLink", ed_prs)
	theme.set_stylebox(&"hover_pressed", &"EditorialLink", ed_prs)
	theme.set_stylebox(&"focus", &"EditorialLink", ed_hov)
	theme.set_stylebox(&"disabled", &"EditorialLink", ed_norm)

	theme.set_stylebox(&"normal", &"Button", btn_norm)
	theme.set_stylebox(&"hover", &"Button", btn_hov)
	theme.set_stylebox(&"pressed", &"Button", btn_prs)
	theme.set_stylebox(&"hover_pressed", &"Button", btn_prs)
	theme.set_stylebox(&"disabled", &"Button", btn_dis)
	theme.set_stylebox(&"focus", &"Button", btn_foc)
	theme.set_color(&"font_color", &"Button", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_hover_color", &"Button", AntiSlopThemeDirector.COL_SODIUM_HOT)
	theme.set_color(&"font_focus_color", &"Button", AntiSlopThemeDirector.COL_SODIUM_HOT)
	theme.set_color(&"font_pressed_color", &"Button", ThemeProvider.COLOR_AMBER)
	theme.set_color(&"font_disabled_color", &"Button", ThemeProvider.COLOR_TEXT_DIM)

	# CheckBox: zero box wrapper.
	var cb_empty := StyleBoxEmpty.new()
	cb_empty.content_margin_left = 4.0
	cb_empty.content_margin_right = 4.0
	cb_empty.content_margin_top = 4.0
	cb_empty.content_margin_bottom = 4.0
	for st: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		theme.set_stylebox(st, &"CheckBox", cb_empty)
	theme.set_color(&"font_color", &"CheckBox", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_pressed_color", &"CheckBox", sodium)
	theme.set_color(&"font_hover_color", &"CheckBox", sodium)
	theme.set_color(&"font_disabled_color", &"CheckBox", ThemeProvider.COLOR_TEXT_DIM)

	# OptionButton: recessed charcoal dropdown with quiet bottom rule.
	var opt_norm := _flat(Color(deep, 0.80), Color(ThemeProvider.COLOR_BORDER, 0.58), 0, 0, 0, 1, 1, 12.0, 8.0)
	var opt_hov := _flat(Color(iron_dark, 0.92), sodium, 0, 0, 0, 2, 1, 12.0, 8.0)
	theme.set_stylebox(&"normal", &"OptionButton", opt_norm)
	theme.set_stylebox(&"hover", &"OptionButton", opt_hov)
	theme.set_stylebox(&"pressed", &"OptionButton", opt_hov)
	theme.set_stylebox(&"hover_pressed", &"OptionButton", opt_hov)
	theme.set_stylebox(&"disabled", &"OptionButton", btn_dis)
	theme.set_stylebox(&"focus", &"OptionButton", opt_hov)

	# Borderless typographic underline TabContainer / TabBar.
	var tab_sel := _flat(Color(ThemeProvider.COLOR_BG_PANEL2, 0.42), sodium, 0, 0, 0, 2, 0, 12.0, 8.0)
	var tab_unsel := _flat(Color.TRANSPARENT, Color(iron, 0.28), 0, 0, 0, 1, 0, 12.0, 8.0)
	var tab_hov := _flat(Color(iron_dark, 0.48), ThemeProvider.COLOR_AMBER, 0, 0, 0, 1, 0, 12.0, 8.0)
	var tab_panel := _flat(Color(deep, 0.48), Color(ThemeProvider.COLOR_BORDER, 0.22), 0, 1, 0, 0, 0, 16.0, 14.0)
	for ttype: StringName in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", ttype, tab_sel)
		theme.set_stylebox(&"tab_unselected", ttype, tab_unsel)
		theme.set_stylebox(&"tab_disabled", ttype, tab_unsel)
		theme.set_stylebox(&"tab_hovered", ttype, tab_hov)
		theme.set_color(&"font_selected_color", ttype, sodium)
		theme.set_color(&"font_unselected_color", ttype, ThemeProvider.COLOR_TEXT_DIM)
		theme.set_color(&"font_hovered_color", ttype, ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_stylebox(&"panel", &"TabContainer", tab_panel)

	# Slim HSlider track + warm amber progress fill.
	var sl_track := _flat(Color(deep, 0.90), Color(ThemeProvider.COLOR_BORDER, 0.35), 0, 0, 0, 1, 2, 0.0, 3.0)
	var sl_fill := _flat(sodium, sodium, 0, 0, 0, 0, 2, 0.0, 3.0)
	var sl_hi := _flat(ThemeProvider.COLOR_AMBER, sodium, 0, 0, 0, 0, 2, 0.0, 3.0)
	theme.set_stylebox(&"slider", &"HSlider", sl_track)
	theme.set_stylebox(&"grabber_area", &"HSlider", sl_fill)
	theme.set_stylebox(&"grabber_area_highlight", &"HSlider", sl_hi)

	# Slim 6px bronze/iron scrollbars (kills thick bright-yellow scrollbar slabs).
	var sc_track := _flat(Color(deep, 0.55), Color(iron, 0.25), 0, 0, 0, 0, 3, 2.0, 2.0)
	var sc_grab := _flat(Color(brass_dim, 0.65), Color(brass_dim, 0.0), 0, 0, 0, 0, 3, 3.0, 3.0)
	var sc_grab_hi := _flat(Color(sodium, 0.92), Color(sodium, 0.0), 0, 0, 0, 0, 3, 3.0, 3.0)
	for sbar: StringName in [&"VScrollBar", &"HScrollBar"]:
		theme.set_stylebox(&"scroll", sbar, sc_track)
		theme.set_stylebox(&"scroll_focus", sbar, sc_track)
		theme.set_stylebox(&"grabber", sbar, sc_grab)
		theme.set_stylebox(&"grabber_highlight", sbar, sc_grab_hi)
		theme.set_stylebox(&"grabber_pressed", sbar, sc_grab_hi)

	# Crisp label readability shadow over dark atmospheric art.
	theme.set_color(&"font_color", &"Label", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_shadow_color", &"Label", Color(deep, 0.88))
	theme.set_constant(&"shadow_offset_x", &"Label", 1)
	theme.set_constant(&"shadow_offset_y", &"Label", 2)
	return theme


static func prepare_action(button: Button, primary: bool = false) -> void:
	button.custom_minimum_size.y = 48.0
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.focus_mode = Control.FOCUS_ALL
	if primary:
		button.theme_type_variation = &"PrimaryAction"


static func prepare_editorial(button: Button, primary: bool = false) -> void:
	button.custom_minimum_size.y = 48.0
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.focus_mode = Control.FOCUS_ALL
	button.theme_type_variation = &"PrimaryAction" if primary else &"EditorialLink"


static func add_rule(parent: Container) -> void:
	var line := ColorRect.new()
	line.color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.72)
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
