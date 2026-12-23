class_name CraftThemeBridge
extends RefCounted
## Anti-Slop Editorial Survival-Horror Theme Bridge (v2.1 Final).
## - Smoked iron, one-pixel framing and a shared canvas finish.
## - Restrained borderless buttons at rest; warm sodium-amber 3px left bar on primary/hover/focus.
## - Six-pixel brass/iron scroll rails in full-width touch lanes.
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
		var next := Rect2(roundf(cell.position.x) + 4.0, roundf(cell.end.y) - 2.0, roundf(cell.size.x) - 8.0, 2.0)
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
			draw_rect(_edge, AntiSlopThemeDirector.COL_SODIUM_DIM)
			# A short polished nose, not a second glowing underline across long translations.
			var glint := minf(24.0, _edge.size.x * 0.35)
			draw_rect(Rect2(_edge.position, Vector2(glint, 1.0)), UnslopThemeStyler.GOLD_HOT)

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


static func panel_skin(finish := UnslopThemeStyler.Finish.PLATE, padding := 0.0) -> StyleBoxTexture:
	var insets := StyleBoxEmpty.new()
	insets.set_content_margin_all(padding)
	return UnslopThemeStyler.finish_box(insets, finish)


## Paint behind the actual row bounds so wrapped captions and translated
## values share one baseline without introducing another layout container.
static func inset_rows(rows: Container) -> void:
	var well := panel_skin(UnslopThemeStyler.Finish.BAY)
	rows.sort_children.connect(rows.queue_redraw)
	rows.draw.connect(func() -> void:
		rows.draw_style_box(well, Rect2(Vector2.ZERO, rows.size).grow_individual(5, 2, 5, 2))
		if rows is GridContainer:
			for i in range(rows.columns, rows.get_child_count(), rows.columns):
				var y := (rows.get_child(i) as Control).position.y - 1.0
				rows.draw_line(Vector2(0, y), Vector2(rows.size.x, y), Color(UnslopThemeStyler.CHECK_EDGE, 0.36))
	)


static func archive_surface(panel: Control, tint: Color) -> void:
	UnslopThemeStyler.glass_surface(panel, tint, 0.75)
	var mat := panel.material as ShaderMaterial
	mat.set_shader_parameter(&"paper_fiber", 1.0)
	mat.set_shader_parameter(&"grain_amount", 0.038)
	mat.set_shader_parameter(&"border_color", AntiSlopThemeDirector.COL_SODIUM_DIM)


static func build(quiet_actions: bool = false) -> Theme:
	var theme := ThemeProvider.build_theme()
	var iron_dark := AntiSlopThemeDirector.COL_IRON_DARK
	var iron := AntiSlopThemeDirector.COL_IRON_EDGE
	var deep := AntiSlopThemeDirector.COL_SHADOW_DEEP
	var sodium := ThemeProvider.COLOR_SODIUM

	var plate := theme.get_stylebox(&"panel", &"Panel") as StyleBoxFlat
	plate.bg_color = Color(AntiSlopThemeDirector.COL_SHADOW_MID, 0.96)
	plate.content_margin_left = 24
	plate.content_margin_right = 24
	plate.content_margin_top = 18
	plate.content_margin_bottom = 18
	var btn_foc := theme.get_stylebox(&"focus", &"Button")
	# All three action families share one set of focus and press metrics.
	for variation: StringName in [&"PrimaryAction", &"EditorialLink"]:
		theme.set_type_variation(variation, &"Button")
		var kind: StringName = &"primary" if variation == &"PrimaryAction" else &"ghost"
		for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			var box := ThemeProvider.button_style(state, kind)
			if kind == &"primary":
				box.set_corner_radius_all(4)
			theme.set_stylebox(state, variation, box)
	theme.set_font(&"font", &"PrimaryAction", ThemeProvider.heading_font())
	if quiet_actions:
		theme.set_stylebox(&"hover", &"Button", _flat(Color(iron_dark, 0.56), sodium, 0, 0, 0, 2, 0, 18.0, 10.0))
	for family: StringName in [&"Button", &"PrimaryAction", &"EditorialLink"]:
		for state: StringName in [&"hover", &"pressed", &"hover_pressed", &"disabled"]:
			var skin := theme.get_stylebox(state, family) as StyleBoxFlat
			if skin != null:
				AntiSlopThemeDirector.field_finish(skin, state)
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
	theme.set_stylebox(&"normal", &"OptionButton", opt_norm)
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
	var tab_sel := _flat(Color.TRANSPARENT, sodium, 0, 0, 0, 2, 0, 14.0, 16.0)
	var tab_unsel := _flat(Color.TRANSPARENT, Color(iron, 0.28), 0, 0, 0, 1, 0, 14.0, 16.0)
	var tab_hov := _flat(Color(iron_dark, 0.48), ThemeProvider.COLOR_AMBER, 0, 0, 0, 1, 0, 14.0, 16.0)
	var tab_panel := _flat(Color(deep, 0.48), Color(ThemeProvider.COLOR_BORDER, 0.22), 0, 1, 0, 0, 0, 16.0, 14.0)
	for ttype: StringName in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", ttype, tab_sel)
		theme.set_stylebox(&"tab_unselected", ttype, tab_unsel)
		theme.set_stylebox(&"tab_focus", ttype, btn_foc)
		theme.set_stylebox(&"tab_disabled", ttype, tab_unsel)
		theme.set_stylebox(&"tab_hovered", ttype, tab_hov)
		theme.set_color(&"font_selected_color", ttype, sodium)
		theme.set_color(&"font_unselected_color", ttype, ThemeProvider.COLOR_TEXT_DIM)
		theme.set_color(&"font_hovered_color", ttype, ThemeProvider.COLOR_TEXT_LIGHT)
		theme.set_color(&"font_disabled_color", ttype, ThemeProvider.COLOR_TEXT_DIM)
	theme.set_stylebox(&"panel", &"TabContainer", tab_panel)

	# Crisp label readability shadow over dark atmospheric art.
	theme.set_color(&"font_color", &"Label", ThemeProvider.COLOR_TEXT_LIGHT)
	theme.set_color(&"font_shadow_color", &"Label", Color(deep, 0.88))
	theme.set_constant(&"shadow_offset_x", &"Label", 1)
	theme.set_constant(&"shadow_offset_y", &"Label", 2)
	return theme


## A one-row lookup keeps the photograph clear beyond the text rail.
static func rail_scrim(width_fraction: float, floor_alpha: float = 0.0) -> GradientTexture2D:
	var ink := ThemeProvider.COLOR_BG_DARK
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, width_fraction, minf(0.96, width_fraction + 0.26), 1.0])
	gradient.colors = PackedColorArray([Color(ink, 0.94), Color(ink, 0.72), Color(ink, floor_alpha), Color(ink, floor_alpha)])
	gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_LINEAR
	var strip := GradientTexture2D.new()
	strip.width = 256
	strip.height = 1
	strip.gradient = gradient
	strip.fill_to = Vector2.RIGHT
	return strip


static func prepare_action(button: Button, primary: bool = false) -> void:
	button.custom_minimum_size.y = maxf(48.0, button.custom_minimum_size.y)
	AntiSlopThemeDirector.apply_button_micro_feel(button)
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
		Color(Color.WHITE, 0.38), 1, 1, 1, 1, 2, 12.0, 4.0))
	return pill


static func prepare_editorial(button: Button, primary: bool = false) -> void:
	button.custom_minimum_size.y = maxf(48.0, button.custom_minimum_size.y)
	AntiSlopThemeDirector.apply_button_micro_feel(button)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.focus_mode = Control.FOCUS_ALL
	button.theme_type_variation = &"PrimaryAction" if primary else &"EditorialLink"
	var sync := _sync_primary.bind(button)
	if primary and not button.theme_changed.is_connected(sync):
		button.theme_changed.connect(sync)
		_sync_primary(button)


static func _sync_primary(button: Button) -> void:
	# Localization can promote an action after layout, installing local square styles.
	if button.theme_type_variation != &"PrimaryAction":
		return
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
		if button.has_theme_stylebox_override(state):
			var box := button.get_theme_stylebox(state) as StyleBoxFlat
			if box != null and box.corner_radius_top_left == 0:
				box.set_corner_radius_all(4)


## `lead` is the length of the worn-brass strip that opens the rule under a heading.
static func add_rule(parent: Container, lead := 0.0) -> void:
	var line := ColorRect.new()
	line.color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.72)
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if lead > 0.0:
		var strip := ColorRect.new()
		strip.color = ThemeProvider.COLOR_AMBER_DIM
		strip.position.y = -1.0
		strip.size = Vector2(lead, 3.0)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(strip)
	parent.add_child(line)
