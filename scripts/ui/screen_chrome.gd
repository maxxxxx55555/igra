extends RefCounted
## CanvasLayer-owned cards need an explicit theme and cohesive smoked-iron editorial chrome.


static func apply(card: Control, border: ColorRect, rule: ColorRect) -> void:
	card.theme = CraftThemeBridge.build()
	border.color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.82)
	rule.color = Color(ThemeProvider.COLOR_TEXT_DIM, 0.32)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.offset_bottom = rule.offset_top + 1.0
	if not rule.has_meta(&"_brass_lead"):
		rule.set_meta(&"_brass_lead", true)
		rule.draw.connect(func() -> void:
			var lead := minf(48.0, rule.size.x * 0.2)
			rule.draw_rect(Rect2(0.0, 0.0, lead, 1.0), ThemeProvider.COLOR_SODIUM))
	if card is ColorRect:
		(card as ColorRect).color = Color(ThemeProvider.COLOR_BG_DARK, 0.90)
	for ch: Node in border.get_children():
		if ch is ColorRect:
			(ch as ColorRect).color = Color(ThemeProvider.COLOR_BG_DARK, 0.88)
			break
	if not card.has_meta(&"_editorial_corners"):
		card.set_meta(&"_editorial_corners", true)
		var corner_layer := Control.new()
		corner_layer.name = "EditorialCorners"
		corner_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(corner_layer)
		corner_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		corner_layer.draw.connect(func() -> void:
			var sz := corner_layer.size
			if sz.x < 40.0 or sz.y < 40.0:
				return
			var c := Color(ThemeProvider.COLOR_SODIUM, 0.68)
			# Keep hairlines inside the card, even when a parent clips its contents.
			for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
				corner_layer.draw_rect(Rect2((sz - Vector2(12, 1)) * corner, Vector2(12, 1)), c)
				corner_layer.draw_rect(Rect2((sz - Vector2(1, 8)) * corner, Vector2(1, 8)), c))


static func item_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(AntiSlopThemeDirector.COL_IRON_DARK, 0.86)
	style.border_color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.78)
	style.border_width_left = 2
	style.border_width_top = 0
	style.border_width_right = 0
	style.border_width_bottom = 1
	style.set_corner_radius_all(2)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	return style
