extends RefCounted
## Editorial horror menu composition: compact left typographic rail over soft gradient scrim,
## leaving the live interactive lantern & wet puddle street artwork unobstructed.


static func install(screen: Control, column: VBoxContainer) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	gradient.colors = PackedColorArray([
		Color(0.0235294, 0.0588235, 0.0745098, 0.90),
		Color(0.0235294, 0.0588235, 0.0745098, 0.42),
		Color(0.0235294, 0.0588235, 0.0745098, 0.04),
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
	fit(screen, column)


static func fit(screen: Control, column: VBoxContainer) -> void:
	if not screen.is_inside_tree() or screen.is_queued_for_deletion():
		return
	var viewport: Vector2 = screen.get_viewport_rect().size
	var scale: float = clampf(viewport.y / 900.0, 0.65, 1.15)
	var text_scale: float = SettingsManager.TEXT_SCALE[clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)]
	var inset: Vector4 = UiScale.insets(viewport)
	var edge: float = maxf(28.0, viewport.x * 0.055)
	var margin: float = edge + inset.x
	var usable_width: float = viewport.x - margin - edge - inset.z
	var usable_height: float = viewport.y - inset.y - inset.w - 40.0
	# Sleek left-third editorial column (~340px scaled, never wide blocky bars eating the lantern!)
	var width: float = minf(360.0 * scale, usable_width)
	column.set_anchors_preset(Control.PRESET_TOP_LEFT)
	column.add_theme_constant_override("separation", ceili(8.0 * scale))
	var first_action_styled: bool = false
	for child: Node in column.get_children():
		if child is Button:
			var button := child as Button
			if button.visible and not first_action_styled:
				ThemeProvider.style_control(button, &"primary")
				first_action_styled = true
			button.custom_minimum_size.y = maxf(48.0, 50.0 * scale)
			button.add_theme_font_size_override("font_size", ceili(22.0 * scale * text_scale))
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		elif child is Label:
			var label := child as Label
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = 0.0
			label.add_theme_font_size_override("font_size", ceili((56.0 if child.name == "Title" else 16.0) * scale * text_scale))
			if child.name == "Title":
				label.custom_minimum_size.y = 88.0 * scale
	var daily := column.get_node_or_null("DailyCard") as VBoxContainer
	if daily != null:
		daily.add_theme_constant_override("separation", ceili(3.0 * scale))
		for child: Node in daily.get_children():
			if child is Label:
				var label := child as Label
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				label.add_theme_font_size_override("font_size", ceili(15.0 * scale * text_scale))
	column.size = Vector2(width, column.get_combined_minimum_size().y)
	var fit_scale: float = minf(1.0, maxf(usable_height, 1.0) / maxf(column.size.y, 1.0))
	column.scale = Vector2.ONE * fit_scale
	column.position = Vector2(margin, maxf(inset.y + 20.0, inset.y + (usable_height - column.size.y * fit_scale) * 0.5))
