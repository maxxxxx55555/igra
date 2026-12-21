extends RefCounted
## Editorial horror main-menu composition:
## Borderless typographic left rail over a soft nocturnal gradient scrim, leaving the
## interactive wet-night lantern artwork unobstructed across the right two-thirds.


class Filament extends ColorRect:
	var _breath: Tween

	func _ready() -> void:
		EventBus.settings_changed.connect(_on_accessibility)
		_restart()

	func _on_accessibility(key: String, _value: Variant) -> void:
		if key in ["reduce_ui_motion", "reduce_flash"]:
			_restart()

	func _restart() -> void:
		if is_instance_valid(_breath):
			_breath.kill()
			_breath = null
		color = ThemeProvider.COLOR_SODIUM
		if SettingsManager.get_setting("reduce_ui_motion", false) or SettingsManager.get_setting("reduce_flash", false):
			return
		_breath = create_tween().set_loops().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_breath.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_breath.tween_property(self, "color", UnslopThemeStyler.GOLD_HOT, 1.65)
		_breath.tween_property(self, "color", ThemeProvider.COLOR_SODIUM, 2.05)

	func _draw() -> void:
		draw_rect(Rect2(0.0, 0.0, size.x, 1.0), Color(UnslopThemeStyler.GOLD_HOT, 0.68))

	func _exit_tree() -> void:
		if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_accessibility):
			EventBus.settings_changed.disconnect(_on_accessibility)
		if is_instance_valid(_breath):
			_breath.kill()


static func install(screen: Control, column: VBoxContainer) -> void:
	var scrim := TextureRect.new()
	scrim.name = "MenuScrim"
	scrim.texture = CraftThemeBridge.rail_scrim(0.32)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.move_child(scrim, column.get_index())

	# Crisp 46px sodium-amber rule directly under the wordmark for editorial anchoring.
	var title := column.get_node_or_null("Title")
	if title != null and column.get_node_or_null("MenuTitleRule") == null:
		var rule_wrap := HBoxContainer.new()
		rule_wrap.name = "MenuTitleRule"
		rule_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule_wrap.add_theme_constant_override("separation", 8)
		var accent := Filament.new()
		accent.name = &"Filament"
		accent.custom_minimum_size = Vector2(46.0, 2.0)
		accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
		accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rule_wrap.add_child(accent)
		var subtitle := Label.new()
		subtitle.name = &"LocalizedTitle"
		subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		subtitle.add_theme_font_override("font", ThemeProvider.heading_font())
		subtitle.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
		rule_wrap.add_child(subtitle)
		var hairline := ColorRect.new()
		hairline.name = &"Hairline"
		hairline.color = Color(ThemeProvider.COLOR_BORDER, 0.65)
		hairline.custom_minimum_size = Vector2(140.0, 1.0)
		hairline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hairline.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule_wrap.add_child(hairline)
		column.add_child(rule_wrap)
		column.move_child(rule_wrap, title.get_index() + 1)

	column.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var viewport := screen.get_viewport()
	var on_window := func() -> void:
		fit(screen, column)
	viewport.size_changed.connect(on_window)
	screen.tree_exiting.connect(viewport.size_changed.disconnect.bind(on_window), CONNECT_ONE_SHOT)
	fit(screen, column)


static func fit(screen: Control, column: VBoxContainer) -> void:
	if not screen.is_inside_tree() or screen.is_queued_for_deletion() or column.has_meta(&"_fitting_menu"):
		return
	column.set_meta(&"_fitting_menu", true)
	_arrange(screen, column)
	column.remove_meta(&"_fitting_menu")


static func _arrange(screen: Control, column: VBoxContainer) -> void:
	var viewport := screen.get_viewport_rect().size
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(screen.get_viewport())
	var inset := UiScale.insets(viewport)
	var space := (viewport - Vector2(inset.x + inset.z, inset.y + inset.w)) / unit
	var text_scale: float = SettingsManager.TEXT_SCALE[clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)]
	var packed := column.has_node("NGPStatus") or text_scale > 1.0
	var compact := space.x >= 520.0 and (unit > 1.0 or (packed and space.y < 760.0))
	var edge := 16.0 if compact else maxf(32.0, space.x * 0.05)
	var top := 8.0 if compact else 20.0
	var usable := space - Vector2(edge * 2.0, top * 2.0)
	var width := (usable.x - 24.0) * 0.5 if compact else minf(clampf(space.x * 0.28, 360.0, 440.0), usable.x)
	var scale_y := clampf(space.y / 900.0, 0.68, 1.15)
	var actions: Array[Button] = []
	var changed_owner := false
	for child in column.get_children():
		if child is Button:
			var button := child as Button
			if button.top_level != compact:
				button.top_level = compact
				button.scale = Vector2.ONE
				changed_owner = true
			if button.visible:
				actions.append(button)
	if changed_owner:
		column.update_minimum_size()
	var primary: Button = actions.front() if not actions.is_empty() else null
	var button_unit := unit if compact else 1.0
	var style_key := [width >= 420.0, text_scale, scale_y, button_unit, column.get_child_count(), primary, LocalizationManager.current_lang, packed]
	if column.get_meta(&"_menu_style", []) != style_key:
		column.set_meta(&"_menu_style", style_key)
		_style(column, width, text_scale, scale_y, button_unit, packed, primary)
	# Native VBox is the only writer of DailyCard's width. Compact actions
	# keep their original paths and input callbacks, outside native sorting.
	column.scale = Vector2.ONE * unit
	var origin := Vector2(inset.x, inset.y) + Vector2(edge, top) * unit
	var height := column.get_combined_minimum_size().y
	column.size = Vector2(width, height)
	column.position = (origin + Vector2.DOWN * maxf(0.0, (usable.y - column.size.y) * 0.5) * unit).round()
	if not compact:
		return
	var total := 0.0
	# Hover/focus/press owns each Button.scale. Express the finger target
	# and type in local units so that those effects cannot shrink it back.
	for button in actions:
		button.size = Vector2(width * unit, button.get_combined_minimum_size().y)
		total += button.size.y / unit + 4.0
	var y := maxf(0.0, (usable.y - total + 4.0) * 0.5)
	for button in actions:
		button.position = (screen.get_global_transform() * (origin + Vector2(width + 24.0, y) * unit)).round()
		y += button.size.y / unit + 4.0


static func _style(column: VBoxContainer, width: float, text_scale: float, scale_y: float, button_unit: float, packed: bool, primary: Button) -> void:
	column.add_theme_constant_override("separation", 6 if packed else 10)

	# The final district shares the translated wordmark. Do not repeat the English title.
	var subtitle := column.get_node_or_null("MenuTitleRule/LocalizedTitle") as Label
	if subtitle != null:
		subtitle.text = LocalizationManager.t("MUT_D11")
		subtitle.visible = subtitle.text != LocalizationManager.t("GAME_TITLE")
		subtitle.add_theme_font_size_override("font_size", ThemeProvider.size_step(16.0 * text_scale))
		var hairline := column.get_node("MenuTitleRule/Hairline") as ColorRect
		hairline.visible = subtitle.visible
		hairline.custom_minimum_size.x = 46.0
		var filament := column.get_node("MenuTitleRule/Filament") as ColorRect
		filament.size_flags_horizontal = Control.SIZE_FILL if subtitle.visible else Control.SIZE_EXPAND_FILL

	for child: Node in column.get_children():
		if child is Button:
			var button := child as Button
			if button == primary:
				CraftThemeBridge.prepare_editorial(button, true)
				button.custom_minimum_size.y = ceilf(maxf(56.0, 56.0 * scale_y) * button_unit)
				button.add_theme_font_size_override("font_size", ceili(ThemeProvider.size_step(24.0 * text_scale) * button_unit))
				button.add_theme_font_override("font", ThemeProvider.heading_font())
			else:
				CraftThemeBridge.prepare_editorial(button, false)
				button.custom_minimum_size.y = ceilf(maxf(51.0, 48.0 * scale_y) * button_unit)
				button.add_theme_font_size_override("font_size", ceili(ThemeProvider.size_step(18.0 * text_scale) * button_unit))
		elif child is Label:
			var label := child as Label
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = 0.0
			if child.name == "Title":
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(64.0 if width >= 420.0 else 44.0))
				label.custom_minimum_size.y = 64.0
			else:
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(14.0 * text_scale))

	var daily := column.get_node_or_null("DailyCard") as VBoxContainer
	if daily != null:
		daily.add_theme_constant_override("separation", 2)
		for child: Node in daily.get_children():
			if child is Label:
				var label := child as Label
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				var step := 16.0 if label.name == &"Body" else 14.0
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(step * text_scale))
