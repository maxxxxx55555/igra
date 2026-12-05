extends RefCounted
## CanvasLayer-owned cards need an explicit theme and cohesive smoked-iron editorial chrome.


static func apply(card: Control, border: ColorRect, rule: ColorRect) -> void:
	card.theme = CraftThemeBridge.build()
	border.color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.82)
	rule.color = Color(ThemeProvider.COLOR_BORDER, 0.45)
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
			var c := Color(ThemeProvider.COLOR_SODIUM, 0.88)
			var blen := 18.0
			# Four precision brass corner brackets + sodium header accent tick.
			corner_layer.draw_line(Vector2(0, 0), Vector2(blen, 0), c, 2.0)
			corner_layer.draw_line(Vector2(0, 0), Vector2(0, blen), c, 2.0)
			corner_layer.draw_line(Vector2(sz.x, 0), Vector2(sz.x - blen, 0), c, 2.0)
			corner_layer.draw_line(Vector2(sz.x, 0), Vector2(sz.x, blen), c, 2.0)
			corner_layer.draw_line(Vector2(0, sz.y), Vector2(blen, sz.y), c, 2.0)
			corner_layer.draw_line(Vector2(0, sz.y), Vector2(0, sz.y - blen), c, 2.0)
			corner_layer.draw_line(Vector2(sz.x, sz.y), Vector2(sz.x - blen, sz.y), c, 2.0)
			corner_layer.draw_line(Vector2(sz.x, sz.y), Vector2(sz.x, sz.y - blen), c, 2.0)
			corner_layer.draw_rect(Rect2(Vector2(24.0, 55.0), Vector2(52.0, 2.0)), c))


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
