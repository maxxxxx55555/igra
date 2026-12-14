class_name CraftThemeBridge
extends RefCounted
## Anti-Slop Editorial Survival-Horror Theme Bridge (v2.1 Final).
## - Photographic chamfered dark-iron 9-slice panels when present; quiet smoked slate fallback.
## - Restrained borderless buttons at rest; warm sodium-amber 3px left bar on primary/hover/focus.
## - Shared two-state brass/iron scroll rails and instrument readouts.
## - Zero box wrappers around CheckBoxes; sleek bottom-underlined OptionButtons & TabBars.


## A single rule follows the active button or native tab. An internal
## Node2D neither changes container spacing nor captures a swipe or click.
class BrassRule extends Node2D:
	var target: Control
	var _bar: TabBar
	var _edge := Rect2()
	var _destination := Rect2()
	var _slide: Tween

	func watch(bar: TabBar) -> void:
		_bar = bar
		bar.tab_changed.connect(_selected)
		bar.draw.connect(_layout)
		_layout()

	func follow(button: Control) -> void:
		if target == button:
			return
		if is_instance_valid(target):
			target.item_rect_changed.disconnect(_layout)
		target = button
		target.item_rect_changed.connect(_layout)
		_align(true)

	func _selected(_index: int) -> void:
		_align(true)

	func _layout() -> void:
		_align(false)

	func _align(animate: bool) -> void:
		if not is_inside_tree():
			return
		var cell: Rect2
		if is_instance_valid(_bar):
			if _bar.current_tab < 0:
				return
			cell = _bar.get_tab_rect(_bar.current_tab)
		elif is_instance_valid(target) and target.is_inside_tree():
			var host := get_parent() as Control
			cell = (host.get_global_transform().affine_inverse() * target.get_global_transform()) * Rect2(Vector2.ZERO, target.size)
		if cell.size.x < 10.0:
			return
		var next := Rect2(roundf(cell.position.x) + 4.0, roundf(cell.end.y) - 3.0, roundf(cell.size.x) - 8.0, 2.0)
		if next == _destination:
			return
		_destination = next
		_stop()
		if not animate or not _edge.has_area() or not is_visible_in_tree() or SettingsManager.get_setting("reduce_ui_motion", false):
			_place(next)
			return
		# A wrapped navigation row must never draw across intervening text.
		if not is_equal_approx(_edge.position.y, next.position.y):
			_place(Rect2(next.get_center().x, next.position.y, 0.0, next.size.y))
		_slide = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_slide.set_ignore_time_scale(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_slide.tween_method(_place, _edge, next, 0.16)

	func _place(rect: Rect2) -> void:
		_edge = rect
		queue_redraw()

	func _draw() -> void:
		if _edge.has_area():
			draw_rect(_edge, ThemeProvider.COLOR_SODIUM)
			draw_rect(Rect2(_edge.position, Vector2(_edge.size.x * 0.35, 1.0)), UnslopThemeStyler.GOLD_HOT)

	func _stop() -> void:
		if is_instance_valid(_slide):
			_slide.kill()
			_slide = null

	func _exit_tree() -> void:
		_stop()


static func follow_tab(button: Button, row: Control = null) -> void:
	if row == null:
		row = button.get_parent_control()
	var rule := row.get_node_or_null(^"ActiveBrassRule") as BrassRule
	if rule == null:
		rule = BrassRule.new()
		rule.name = &"ActiveBrassRule"
		row.add_child(rule, false, Node.INTERNAL_MODE_BACK)
	rule.follow(button)


static func follow_native_tabs(tabs: TabContainer) -> void:
	var bar := tabs.get_tab_bar()
	var rule := BrassRule.new()
	rule.name = &"ActiveBrassRule"
	bar.add_child(rule, false, Node.INTERNAL_MODE_BACK)
	rule.watch(bar)


## Direct Routes screens do not pass through UIManager._slide_in().
static func reveal_sheet(panel: Control) -> void:
	if SettingsManager.get_setting("reduce_ui_motion", false):
		return
	var reveal := panel.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	reveal.set_ignore_time_scale(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	reveal.tween_property(panel, "modulate:a", 1.0, 0.16).from(0.0)
	panel.tree_exiting.connect(reveal.kill, Object.CONNECT_ONE_SHOT)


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


static func build(quiet_actions: bool = false) -> Theme:
	var theme := ThemeProvider.build_theme()

	var plate := AntiSlopThemeDirector.COL_SHADOW_MID
	var iron_dark := AntiSlopThemeDirector.COL_IRON_DARK
	var iron := AntiSlopThemeDirector.COL_IRON_EDGE
	var deep := AntiSlopThemeDirector.COL_SHADOW_DEEP
	var sodium := ThemeProvider.COLOR_SODIUM

	var panel_sb := _panel_box()
	theme.set_stylebox(&"panel", &"Panel", panel_sb)
	theme.set_stylebox(&"panel", &"PanelContainer", panel_sb)

	# Quiet editorial action buttons: NO 4-sided gray boxes at rest.
	var btn_norm := _flat(Color(UnslopThemeStyler.ELEVATED, 0.78), UnslopThemeStyler.EDGE, 0, 0, 0, 1, 0, 18.0, 10.0)
	var btn_hov := _flat(Color(iron_dark, 0.92), sodium, 3, 0, 0, 1, 1, 18.0, 10.0)
	var btn_prs := _flat(Color(deep, 0.96), ThemeProvider.COLOR_AMBER, 3, 0, 0, 1, 1, 18.0, 10.0)
	var btn_dis := _flat(Color(plate, 0.34), Color(iron, 0.38), 1, 0, 0, 1, 1, 18.0, 10.0)
	# Focus is drawn over the current state. Never paint over the press or
	# turn a checked/selected control back into a normal one.
	var btn_foc := _flat(Color(ThemeProvider.COLOR_BG_DARK, 0.0), ThemeProvider.COLOR_AMBER_HI, 2, 1, 1, 1, 1, 0.0, 0.0)
	btn_foc.draw_center = false

	theme.set_type_variation(&"PrimaryAction", &"Button")
	var pri_norm := _flat(Color(ThemeProvider.COLOR_IRON, 0.92), sodium, 3, 0, 0, 1, 1, 18.0, 10.0)
	var pri_hov := _flat(Color(ThemeProvider.COLOR_BG_PANEL2, 0.96), ThemeProvider.COLOR_AMBER_HI, 4, 0, 0, 1, 1, 18.0, 10.0)
	theme.set_stylebox(&"normal", &"PrimaryAction", pri_norm)
	theme.set_stylebox(&"hover", &"PrimaryAction", pri_hov)
	theme.set_stylebox(&"pressed", &"PrimaryAction", btn_prs)
	theme.set_stylebox(&"hover_pressed", &"PrimaryAction", btn_prs)
	theme.set_stylebox(&"focus", &"PrimaryAction", btn_foc)
	theme.set_stylebox(&"disabled", &"PrimaryAction", btn_dis)

	# Editorial borderless text-only variation (Main Menu & Pause navigation).
	theme.set_type_variation(&"EditorialLink", &"Button")
	var ed_norm := _flat(Color(deep, 0.0), Color(deep, 0.0), 0, 0, 0, 0, 0, 14.0, 10.0)
	var ed_hov := _flat(Color(iron_dark, 0.52), sodium, 3, 0, 0, 0, 0, 14.0, 10.0)
	var ed_prs := _flat(Color(deep, 0.68), ThemeProvider.COLOR_AMBER, 3, 0, 0, 0, 0, 14.0, 10.0)
	theme.set_stylebox(&"normal", &"EditorialLink", ed_norm)
	theme.set_stylebox(&"hover", &"EditorialLink", ed_hov)
	theme.set_stylebox(&"pressed", &"EditorialLink", ed_prs)
	theme.set_stylebox(&"hover_pressed", &"EditorialLink", ed_prs)
	theme.set_stylebox(&"focus", &"EditorialLink", btn_foc)
	theme.set_stylebox(&"disabled", &"EditorialLink", ed_norm)

	# Resting Shop tabs, purchase actions, Restore and Close inherit this
	# quiet rule. Keep the inset atlas on raised/pressed states only.
	var resting: StyleBox = btn_norm
	if not quiet_actions:
		resting = UnslopThemeStyler.finish_box(btn_norm, UnslopThemeStyler.Finish.SMOKE)
	theme.set_stylebox(&"normal", &"Button", resting)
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
	theme.set_color(&"font_hover_pressed_color", &"Button", ThemeProvider.COLOR_AMBER_HI)

	# CheckBox: zero box wrapper.
	var cb_empty := StyleBoxEmpty.new()
	cb_empty.content_margin_left = 4.0
	cb_empty.content_margin_right = 4.0
	cb_empty.content_margin_top = 4.0
	cb_empty.content_margin_bottom = 4.0
	for st: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		theme.set_stylebox(st, &"CheckBox", cb_empty)
	theme.set_stylebox(&"focus", &"CheckBox", btn_foc)
	theme.set_color(&"font_focus_color", &"CheckBox", ThemeProvider.COLOR_AMBER_HI)
	theme.set_color(&"font_hover_pressed_color", &"CheckBox", ThemeProvider.COLOR_AMBER_HI)
	theme.set_color(&"font_color", &"CheckBox", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_pressed_color", &"CheckBox", sodium)
	theme.set_color(&"font_hover_color", &"CheckBox", sodium)
	theme.set_color(&"font_disabled_color", &"CheckBox", ThemeProvider.COLOR_TEXT_DIM)

	# OptionButton: recessed charcoal dropdown with quiet bottom rule.
	var opt_norm := _flat(Color(deep, 0.80), Color(ThemeProvider.COLOR_BORDER, 0.58), 0, 0, 0, 1, 1, 12.0, 8.0)
	var opt_hov := _flat(Color(iron_dark, 0.92), sodium, 0, 0, 0, 2, 1, 12.0, 8.0)
	theme.set_stylebox(&"normal", &"OptionButton", UnslopThemeStyler.finish_box(opt_norm, UnslopThemeStyler.Finish.SMOKE))
	theme.set_stylebox(&"hover", &"OptionButton", opt_hov)
	theme.set_stylebox(&"pressed", &"OptionButton", opt_hov)
	theme.set_stylebox(&"hover_pressed", &"OptionButton", opt_hov)
	theme.set_stylebox(&"disabled", &"OptionButton", _flat(Color(ThemeProvider.COLOR_BG_DARK, 0.48), ThemeProvider.COLOR_BORDER, 0, 0, 0, 1, 1, 12.0, 8.0))
	theme.set_stylebox(&"focus", &"OptionButton", btn_foc)
	theme.set_color(&"font_disabled_color", &"OptionButton", ThemeProvider.COLOR_TEXT_DIM)
	theme.set_color(&"font_focus_color", &"OptionButton", ThemeProvider.COLOR_AMBER_HI)
	theme.set_color(&"font_hover_color", &"OptionButton", ThemeProvider.COLOR_AMBER_HI)
	theme.set_color(&"font_hover_pressed_color", &"OptionButton", ThemeProvider.COLOR_AMBER)

	# Borderless typographic underline TabContainer / TabBar.
	var tab_sel := _flat(Color(ThemeProvider.COLOR_BG_PANEL2, 0.42), sodium, 0, 0, 0, 2, 0, 14.0, 16.0)
	var tab_unsel := _flat(Color.TRANSPARENT, Color(iron, 0.28), 0, 0, 0, 1, 0, 14.0, 16.0)
	var tab_hov := _flat(Color(iron_dark, 0.48), ThemeProvider.COLOR_AMBER, 0, 0, 0, 1, 0, 14.0, 16.0)
	var tab_panel := _flat(Color(deep, 0.48), Color(ThemeProvider.COLOR_BORDER, 0.22), 0, 1, 0, 0, 0, 16.0, 14.0)
	for ttype: StringName in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", ttype, UnslopThemeStyler.finish_box(tab_sel, UnslopThemeStyler.Finish.SELECTED))
		theme.set_stylebox(&"tab_unselected", ttype, UnslopThemeStyler.finish_box(tab_unsel, UnslopThemeStyler.Finish.SMOKE))
		theme.set_stylebox(&"tab_focus", ttype, btn_foc)
		theme.set_stylebox(&"tab_disabled", ttype, tab_unsel)
		theme.set_stylebox(&"tab_hovered", ttype, tab_hov)
		theme.set_color(&"font_selected_color", ttype, sodium)
		theme.set_color(&"font_unselected_color", ttype, ThemeProvider.COLOR_TEXT_DIM)
		theme.set_color(&"font_hovered_color", ttype, ThemeProvider.COLOR_TEXT_LIGHT)
		theme.set_color(&"font_disabled_color", ttype, ThemeProvider.COLOR_TEXT_DIM)
	theme.set_stylebox(&"panel", &"TabContainer", tab_panel)

	# Keep the rails in the same glass/brass family on hover, focus and drag.
	var rail_focus := _flat(Color(deep, 0.94), Color(sodium, 0.50), 1, 1, 1, 1, 0, 3.0, 3.0)
	var grip_hover := _flat(sodium, UnslopThemeStyler.GOLD_HOT, 0, 1, 0, 0, 1, 3.0, 3.0)
	var grip_down := _flat(UnslopThemeStyler.GOLD_HOT, sodium, 0, 0, 0, 1, 1, 3.0, 3.0)
	for kind: StringName in [&"HScrollBar", &"VScrollBar"]:
		# Keep the drag lane thumb-sized while the visible rail stays slim.
		var states := {
			&"scroll": _flat(UnslopThemeStyler.SLATE, iron, 0, 0, 0, 0, 0, 3, 3),
			&"scroll_focus": rail_focus.duplicate(),
			&"grabber": UnslopThemeStyler.finish_box(grip_hover, UnslopThemeStyler.Finish.BRASS).duplicate(),
			&"grabber_highlight": grip_hover.duplicate(),
			&"grabber_pressed": grip_down.duplicate(),
		}
		for state: StringName in states:
			var box: StyleBox = states[state]
			if kind == &"VScrollBar":
				box.set("expand_margin_left", -15.0)
				box.set("expand_margin_right", -15.0)
				box.content_margin_left = 24
				box.content_margin_right = 24
			else:
				box.set("expand_margin_top", -15.0)
				box.set("expand_margin_bottom", -15.0)
				box.content_margin_top = 24
				box.content_margin_bottom = 24
			theme.set_stylebox(state, kind, box)

	# Slim HSlider track + warm amber progress fill.
	var sl_track := _flat(Color(deep, 0.90), Color(ThemeProvider.COLOR_BORDER, 0.35), 0, 0, 0, 1, 2, 0.0, 3.0)
	var sl_fill := _flat(sodium, sodium, 0, 0, 0, 0, 2, 0.0, 3.0)
	var sl_hi := _flat(ThemeProvider.COLOR_AMBER, sodium, 0, 0, 0, 0, 2, 0.0, 3.0)
	theme.set_stylebox(&"slider", &"HSlider", sl_track)
	theme.set_stylebox(&"grabber_area", &"HSlider", UnslopThemeStyler.finish_box(sl_fill, UnslopThemeStyler.Finish.BRASS))
	theme.set_stylebox(&"grabber_area_highlight", &"HSlider", sl_hi)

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


## Reserve space inside the scrollable area, not inside the thumb's hit box.
static func rail_list(scroll: ScrollContainer) -> VBoxContainer:
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var gutter := MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 18)
	scroll.add_child(gutter)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	gutter.add_child(rows)
	return rows


## The badge is a readout, not a button. Tint the type, hairline and wash
## together with self_modulate without rebuilding the style on every update.
static func status_pill(min_width: float) -> Label:
	var pill := Label.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.custom_minimum_size = Vector2(min_width, 30)
	pill.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pill.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill.add_theme_font_size_override("font_size", 15)
	pill.add_theme_color_override("font_color", Color.WHITE)
	pill.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	pill.add_theme_stylebox_override("normal", _flat(Color(Color.WHITE, 0.08),
		Color(Color.WHITE, 0.38), 1, 1, 1, 1, 15, 12.0, 4.0))
	return pill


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
