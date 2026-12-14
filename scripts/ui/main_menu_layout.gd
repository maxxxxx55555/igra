extends RefCounted
## Editorial horror main-menu composition:
## Borderless typographic left rail over a soft nocturnal gradient scrim, leaving the
## interactive wet-night lantern artwork unobstructed across the right two-thirds.


class Filament extends ColorRect:
	var _breath: Tween

	func _ready() -> void:
		color = ThemeProvider.COLOR_SODIUM
		if SettingsManager.get_setting("reduce_ui_motion", false) or SettingsManager.get_setting("reduce_flash", false):
			return
		_breath = create_tween().set_loops().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_breath.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_breath.tween_property(self, "color", UnslopThemeStyler.GOLD_HOT, 1.65)
		_breath.tween_property(self, "color", ThemeProvider.COLOR_SODIUM, 2.05)

	func _draw() -> void:
		var line := Rect2(Vector2.ZERO, size)
		draw_rect(line.grow(3.0), Color(ThemeProvider.COLOR_SODIUM, 0.045))
		draw_rect(line.grow(1.0), Color(ThemeProvider.COLOR_SODIUM, 0.12))
		draw_rect(Rect2(0.0, 0.0, size.x, 1.0), Color(UnslopThemeStyler.GOLD_HOT, 0.68))

	func _exit_tree() -> void:
		if is_instance_valid(_breath):
			_breath.kill()


static func install(screen: Control, column: VBoxContainer) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.34, 0.68, 1.0])
	gradient.colors = PackedColorArray([
		Color(ThemeProvider.COLOR_BG_DARK, 0.88),
		Color(ThemeProvider.COLOR_BG_DARK, 0.56),
		Color(ThemeProvider.COLOR_BG_DARK, 0.14),
		Color(ThemeProvider.COLOR_BG_DARK, 0.02),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2.ZERO
	texture.fill_to = Vector2.RIGHT
	var scrim := TextureRect.new()
	scrim.name = "MenuScrim"
	scrim.texture = texture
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
		accent.custom_minimum_size = Vector2(46.0, 3.0)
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

	fit(screen, column)


static func fit(screen: Control, column: VBoxContainer) -> void:
	if not screen.is_inside_tree() or screen.is_queued_for_deletion():
		return
	var viewport: Vector2 = screen.get_viewport_rect().size
	var scale: float = clampf(viewport.y / 900.0, 0.68, 1.15)
	var text_scale: float = SettingsManager.TEXT_SCALE[clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)]
	var inset: Vector4 = UiScale.insets(viewport)
	var edge: float = maxf(36.0, viewport.x * 0.062)
	var margin: float = edge + inset.x
	var usable_width: float = viewport.x - margin - edge - inset.z
	var usable_height: float = viewport.y - inset.y - inset.w - 48.0
	# Give the two-line title and the longest RU daily task room to settle
	# before considering any scaling of the 48 px action rail.
	var width := minf(maxf(392.0 * scale, clampf(viewport.x * 0.265, 340.0, 390.0)), usable_width)
	column.set_anchors_preset(Control.PRESET_TOP_LEFT)
	column.add_theme_constant_override("separation", 12)

	# The final district shares the translated wordmark. Do not repeat the English title.
	var subtitle := column.get_node_or_null("MenuTitleRule/LocalizedTitle") as Label
	if subtitle != null:
		subtitle.text = LocalizationManager.t("MUT_D11")
		subtitle.visible = subtitle.text != LocalizationManager.t("GAME_TITLE")
		subtitle.add_theme_font_size_override("font_size", ThemeProvider.size_step(19.0 * scale * text_scale))
		var hairline := column.get_node("MenuTitleRule/Hairline") as ColorRect
		hairline.custom_minimum_size.x = 46.0 if subtitle.visible else 140.0

	var first_action_styled: bool = false
	for child: Node in column.get_children():
		if child is Button:
			var button := child as Button
			if button.visible and not first_action_styled:
				CraftThemeBridge.prepare_editorial(button, true)
				button.custom_minimum_size.y = maxf(52.0, 56.0 * scale)
				button.add_theme_font_size_override("font_size", ThemeProvider.size_step(25.0 * scale * text_scale))
				button.add_theme_font_override("font", ThemeProvider.heading_font())
				first_action_styled = true
			else:
				CraftThemeBridge.prepare_editorial(button, false)
				button.custom_minimum_size.y = maxf(48.0, 48.0 * scale)
				button.add_theme_font_size_override("font_size", ThemeProvider.size_step(21.0 * scale * text_scale))
		elif child is Label:
			var label := child as Label
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = 0.0
			if child.name == "Title":
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(64.0 * scale * text_scale))
				label.custom_minimum_size.y = 84.0 * scale
			else:
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(16.0 * scale * text_scale))

	var daily := column.get_node_or_null("DailyCard") as VBoxContainer
	if daily != null:
		daily.add_theme_constant_override("separation", 4)
		for child: Node in daily.get_children():
			if child is Label:
				var label := child as Label
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(14.0 * scale * text_scale))

	column.size = Vector2(width, column.get_combined_minimum_size().y)
	var fit_scale: float = minf(1.0, maxf(usable_height, 1.0) / maxf(column.size.y, 1.0))
	column.scale = Vector2.ONE * fit_scale
	column.position = Vector2(margin, inset.y + 24.0 + maxf(0.0, (usable_height - column.size.y * fit_scale) * 0.5)).round()
