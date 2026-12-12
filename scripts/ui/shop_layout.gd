extends RefCounted
## Quartermaster supply manifest layout: a three-tab terminal with compact
## horizontal rows, a docked restore footer and the close button below the card.

const ROW := 196.0
const SCROLL_PADDING := 10
const GAP := 12.0
## Header bar + tab strip + restore footer: rows never scroll under either.
const TAB_H := 52.0
const FOOTER_H := 66.0
const CHROME := 144.0 + TAB_H + FOOTER_H


static func extent(viewport: Vector2) -> Vector2:
	var width: float = minf(1080.0, viewport.x - 48.0)
	var count: int = 0
	for kind in [ShopItem.Kind.UPGRADE, ShopItem.Kind.SKIN, ShopItem.Kind.BUNDLE]:
		count += ShopService.catalog_by_kind(kind).size()
	# The four support SKUs share one tab; the widest tab decides the row count.
	var widest: int = maxi(count, 2)
	var rows: int = maxi(1, ceili(widest / (2.0 if width - 48.0 >= 880.0 else 1.0)))
	var height: float = rows * ROW + (rows - 1) * GAP + CHROME + SCROLL_PADDING
	return Vector2(width, minf(height, minf(820.0, viewport.y - 44.0)))


static func fit(data: Dictionary, viewport: Vector2) -> void:
	var size: Vector2 = extent(viewport)
	var card: ColorRect = data.card
	data.underlay.size = viewport
	card.size = size
	card.pivot_offset = size * 0.5
	card.position = (viewport - size) * 0.5
	data.title_lbl.position = Vector2(24.0, 12.0)
	data.title_lbl.size = Vector2(size.x * 0.52, 36.0)
	data.content.position = Vector2(24.0, 64.0)
	data.content.size = Vector2(size.x - 48.0, size.y - 132.0)
	var close_button: Button = data.close_btn
	close_button.size = Vector2(200.0, 48.0)
	close_button.position = Vector2((size.x - close_button.size.x) * 0.5, size.y - 58.0)
	close_button.add_theme_font_size_override("font_size", 18)


	# Rows are built after fit() and rebuilt on tab/wallet changes. Observe only
	# the shop scroll/grid lifecycle, never the catalog or purchase signals.
	var content := data.content as Control
	if not content.child_entered_tree.is_connected(_on_shop_child):
		content.child_entered_tree.connect(_on_shop_child)
	var scroll := content.get_node_or_null(^"ShopScroll")
	if scroll != null:
		_on_shop_child(scroll)


static func _on_shop_child(child: Node) -> void:
	if child.name == &"ShopScroll":
		_finish_grid.call_deferred(child.get_instance_id())
	elif child.name == &"ShopTabs":
		_finish_tabs.call_deferred(child.get_instance_id())



static func _finish_tabs(strip_id: int) -> void:
	if not is_instance_id_valid(strip_id):
		return
	var strip := instance_from_id(strip_id) as HBoxContainer
	if strip == null or not strip.is_inside_tree():
		return
	for tab in strip.get_children():
		if tab.get_child_count() < 2:
			continue
		var rule := tab.get_child(1) as ColorRect
		if rule == null or rule.has_meta(&"_brass_rule"):
			continue
		rule.set_meta(&"_brass_rule", true)
		rule.color = Color.TRANSPARENT
		rule.draw.connect(_draw_live_rule.bind(rule))


static func _draw_live_rule(rule: ColorRect) -> void:
	var w := rule.size.x
	if w < 2.0:
		return
	rule.draw_polygon(PackedVector2Array([Vector2(0, -1.4), Vector2(w, -1.4),
		Vector2(w, 1), Vector2(0, 1)]), PackedColorArray([
		Color(UnslopThemeStyler.AMBER, 0.10), Color(UnslopThemeStyler.EDGE, 0.0),
		UnslopThemeStyler.EDGE, UnslopThemeStyler.GOLD_HOT]))


static func _finish_grid(scroll_id: int) -> void:
	if not is_instance_id_valid(scroll_id):
		return
	var scroll := instance_from_id(scroll_id) as ScrollContainer
	if scroll == null or not scroll.is_inside_tree() or scroll.is_queued_for_deletion():
		return
	var grid := scroll.find_child("ShopGrid", true, false) as GridContainer
	if grid == null or grid.child_entered_tree.is_connected(_on_card_entered):
		return
	grid.child_entered_tree.connect(_on_card_entered)
	for row in grid.get_children():
		_on_card_entered(row)


static func _on_card_entered(node: Node) -> void:
	if node is PanelContainer:
		_finish_card.call_deferred(node.get_instance_id())


static func _finish_card(card_id: int) -> void:
	if not is_instance_id_valid(card_id):
		return
	var card := instance_from_id(card_id) as PanelContainer
	if card == null or not card.is_inside_tree() or card.get_child_count() == 0 or card.has_meta(&"_glass_card"):
		return
	var row := card.get_child(0) as HBoxContainer
	if row == null or row.get_child_count() < 2:
		return
	card.set_meta(&"_glass_card", true)
	var stock := card.get_theme_stylebox(&"panel")
	var resting := UnslopThemeStyler.finish_box(stock, UnslopThemeStyler.Finish.CARD)
	var lit := UnslopThemeStyler.finish_box(stock, UnslopThemeStyler.Finish.CARD_LIT)
	card.add_theme_stylebox_override(&"panel", resting)
	card.mouse_entered.connect(card.add_theme_stylebox_override.bind(&"panel", lit))
	card.mouse_exited.connect(card.add_theme_stylebox_override.bind(&"panel", resting))
	var bay := row.get_child(0) as PanelContainer
	if bay != null:
		bay.add_theme_stylebox_override(&"panel", UnslopThemeStyler.finish_box(
			bay.get_theme_stylebox(&"panel"), UnslopThemeStyler.Finish.BAY))
	var info := row.get_child(1) as VBoxContainer
	if info != null and info.get_child_count() >= 3:
		var title := info.get_child(0) as Label
		var benefit := info.get_child(1) as Label
		var price := info.get_child(2) as Label
		if title != null:
			title.add_theme_color_override(&"font_color", UnslopThemeStyler.INK)
			title.add_theme_color_override(&"font_shadow_color", Color.TRANSPARENT)
		if benefit != null:
			benefit.add_theme_color_override(&"font_color", UnslopThemeStyler.INK.lerp(UnslopThemeStyler.MUTED, 0.4))
		if price != null:
			# Keep the live insufficient-funds colour; the inset is paint only.
			price.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(
				price.get_theme_stylebox(&"normal"), UnslopThemeStyler.Finish.PRICE))
	var badge := row.get_node_or_null(^"OwnedBadge") as Label
	if badge != null:
		badge.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(
			badge.get_theme_stylebox(&"normal"), UnslopThemeStyler.Finish.SEAL))
