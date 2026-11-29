class_name CraftThemeBridge
extends RefCounted
## Unified North-Star Sheet 3 Charcoal & Weathered Bronze Theme Bridge.
## Keeps canonical ThemeProvider fonts/type scale/palette tokens while styling
## Panels, Buttons, OptionButtons, TabContainers, HSliders, and CheckBoxes cohesively.


static func _flat(bg: Color, border: Color, bw: int = 1, radius: int = 2, pad_x: float = 12.0, pad_y: float = 8.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func build() -> Theme:
	var theme := ThemeProvider.build_theme()
	var craft := AntiSlopThemeDirector.build_theme()
	for node_type: StringName in [&"Panel", &"PanelContainer", &"Button"]:
		var states: Array[StringName]
		if node_type == &"Button":
			states = [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]
		else:
			states = [&"panel"]
		for state: StringName in states:
			var sb: StyleBox = craft.get_stylebox(state, node_type)
			if sb != null:
				theme.set_stylebox(state, node_type, sb)
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		var sb: StyleBox = theme.get_stylebox(state, &"Button")
		if sb != null:
			theme.set_stylebox(state, &"OptionButton", sb)

	# Sheet 3 Settings / Codex TabContainer: dark charcoal tabs + warm amber active underline
	var tab_sel := _flat(ThemeProvider.COLOR_BG_PANEL2, ThemeProvider.COLOR_BORDER, 1, 2, 16.0, 10.0)
	tab_sel.border_width_bottom = 2
	tab_sel.border_color = ThemeProvider.COLOR_SODIUM
	var tab_unsel := _flat(ThemeProvider.COLOR_BG_PANEL, ThemeProvider.COLOR_BORDER, 1, 2, 16.0, 10.0)
	var tab_hov := _flat(ThemeProvider.COLOR_IRON, ThemeProvider.COLOR_AMBER, 1, 2, 16.0, 10.0)
	var tab_panel := _flat(ThemeProvider.COLOR_BG_PANEL, ThemeProvider.COLOR_BORDER, 1, 2, 16.0, 14.0)
	theme.set_stylebox(&"tab_selected", &"TabContainer", tab_sel)
	theme.set_stylebox(&"tab_unselected", &"TabContainer", tab_unsel)
	theme.set_stylebox(&"tab_hovered", &"TabContainer", tab_hov)
	theme.set_stylebox(&"panel", &"TabContainer", tab_panel)
	theme.set_color(&"font_selected_color", &"TabContainer", ThemeProvider.COLOR_SODIUM)
	theme.set_color(&"font_unselected_color", &"TabContainer", ThemeProvider.COLOR_TEXT_DIM)
	theme.set_color(&"font_hovered_color", &"TabContainer", ThemeProvider.COLOR_TEXT_LIGHT)

	# Sheet 3 HSlider: deep iron track + warm sodium-amber fill
	var slider_track := _flat(ThemeProvider.COLOR_BG_DARK, ThemeProvider.COLOR_BORDER, 1, 2, 0.0, 4.0)
	var slider_fill := _flat(ThemeProvider.COLOR_SODIUM, ThemeProvider.COLOR_SODIUM, 0, 2, 0.0, 4.0)
	var slider_hi := _flat(ThemeProvider.COLOR_AMBER, ThemeProvider.COLOR_SODIUM, 1, 2, 0.0, 4.0)
	theme.set_stylebox(&"slider", &"HSlider", slider_track)
	theme.set_stylebox(&"grabber_area", &"HSlider", slider_fill)
	theme.set_stylebox(&"grabber_area_highlight", &"HSlider", slider_hi)

	# Sheet 3 CheckBox: crisp ivory text + amber active highlight
	theme.set_color(&"font_color", &"CheckBox", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_pressed_color", &"CheckBox", ThemeProvider.COLOR_SODIUM)
	theme.set_color(&"font_hover_color", &"CheckBox", ThemeProvider.COLOR_SODIUM)
	return theme
