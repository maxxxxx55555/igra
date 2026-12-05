extends RefCounted
## CanvasLayer-owned cards need an explicit theme; Window inheritance stops here.


static func apply(card: Control, border: ColorRect, rule: ColorRect) -> void:
	card.theme = CraftThemeBridge.build()
	border.color = Color(ThemeProvider.COLOR_BORDER, 0.65)
	rule.color = Color(ThemeProvider.COLOR_BORDER, 0.45)


static func item_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(AntiSlopThemeDirector.COL_IRON_DARK, 0.88)
	style.border_color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.85)
	style.border_width_left = 2
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.set_corner_radius_all(2)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	return style
