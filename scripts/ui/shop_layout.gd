extends RefCounted
## Quartermaster supply manifest layout: a three-tab terminal with compact
## horizontal rows, a docked restore footer and the close button below the card.

const ROW := 134.0
const GAP := 12.0
## Header bar + tab strip + restore footer: rows never scroll under either.
const TAB_H := 52.0
const FOOTER_H := 56.0
const CHROME := 156.0 + TAB_H + FOOTER_H


static func extent(viewport: Vector2) -> Vector2:
	var width: float = minf(1080.0, viewport.x - 48.0)
	var count: int = 0
	for kind in [ShopItem.Kind.UPGRADE, ShopItem.Kind.SKIN, ShopItem.Kind.BUNDLE]:
		count += ShopService.catalog_by_kind(kind).size()
	# The four support SKUs share one tab; the widest tab decides the row count.
	var widest: int = maxi(count, 2)
	var rows: int = maxi(1, ceili(widest / (2.0 if width - 48.0 >= 620.0 else 1.0)))
	var height: float = rows * ROW + (rows - 1) * GAP + CHROME
	return Vector2(width, minf(height, minf(820.0, viewport.y - 44.0)))


static func fit(data: Dictionary, viewport: Vector2) -> void:
	var size: Vector2 = extent(viewport)
	var card: ColorRect = data.card
	data.underlay.size = viewport
	card.size = size
	card.position = (viewport - size) * 0.5
	data.border.size = size + Vector2(2.0, 2.0)
	data.border.position = Vector2(-1.0, -1.0)
	data.inner.size = size
	data.inner.position = Vector2(1.0, 1.0)
	data.header_line.size = Vector2(size.x - 48.0, 1.0)
	data.header_line.position = Vector2(24.0, 56.0)
	data.title_lbl.position = Vector2(24.0, 12.0)
	data.title_lbl.size = Vector2(size.x * 0.52, 36.0)
	data.title_lbl.add_theme_font_size_override("font_size", 28)
	data.content.position = Vector2(24.0, 64.0)
	data.content.size = Vector2(size.x - 48.0, size.y - 132.0)
	var close_button: Button = data.close_btn
	close_button.size = Vector2(200.0, UiScale.min_touch())
	close_button.position = Vector2((size.x - close_button.size.x) * 0.5, size.y - 58.0)
	close_button.add_theme_font_size_override("font_size", 18)
