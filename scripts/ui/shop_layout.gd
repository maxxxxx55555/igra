extends RefCounted
## Quartermaster supply manifest layout: a three-tab terminal with compact
## horizontal rows. Short windows dock Close in the header to leave room for purchases.

const TERMINAL_LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const ROW := 154.0
const RESTORE_WIDTH := 240.0
const SCROLL_PADDING := 10
const GAP := 12.0
## Header bar + tab strip + restore footer: rows never scroll under either.
const COMPACT_HEIGHT := 440.0
const COMPACT_CLOSE_WIDTH := 128.0
const TAB_H := 52.0
const FOOTER_H := 84.0
const CHROME := 144.0 + TAB_H + FOOTER_H


## A short window (see fit()) gets a lower row and footer, so a whole offer shows and the next one looks in.
static func is_compact(node: Control) -> bool:
	var unit := TERMINAL_LAYOUT.sheet_scale(node.get_viewport())
	return node.get_viewport_rect().size.y / unit <= COMPACT_HEIGHT


static func row_height(node: Control) -> float:
	return 104.0 if is_compact(node) else ROW


static func footer_height(node: Control) -> float:
	return 60.0 if is_compact(node) else FOOTER_H


static func columns(width: float, support: bool) -> int:
	# Both permanent offers have a full row for the benefits in either language.
	return 1 if support or width < 880.0 else 2


static func extent(viewport: Vector2) -> Vector2:
	var width: float = minf(1080.0, viewport.x - 48.0)
	var count: int = 0
	for kind in [ShopItem.Kind.UPGRADE, ShopItem.Kind.SKIN, ShopItem.Kind.BUNDLE]:
		count += ShopService.catalog_by_kind(kind).size()
	var rows: int = maxi(2, ceili(float(count) / columns(width - 48.0, false)))
	var height: float = rows * ROW + (rows - 1) * GAP + CHROME + SCROLL_PADDING
	return Vector2(width, minf(height, minf(820.0, viewport.y - 44.0)))


static func fit(data: Dictionary, viewport: Vector2) -> void:
	var card: ColorRect = data.card
	var unit := TERMINAL_LAYOUT.sheet_scale(card.get_viewport())
	var available := viewport / unit
	var compact := available.y <= COMPACT_HEIGHT
	var size := available - Vector2(32, 16) if compact else extent(available)
	card.scale = Vector2.ONE * unit
	data.underlay.size = viewport
	card.size = size
	data.border.size = size + Vector2(4, 4)
	data.inner.size = size
	card.pivot_offset = size * 0.5
	card.position = (viewport - size) * 0.5
	data.title_lbl.position = Vector2(24.0, 12.0)
	data.title_lbl.size = Vector2(size.x * 0.52, 36.0)
	data.content.position = Vector2(24.0, 64.0)
	data.content.size = Vector2(size.x - 48.0, size.y - (72.0 if compact else 132.0))
	var close_button: Button = data.close_btn
	close_button.size = Vector2(COMPACT_CLOSE_WIDTH if compact else 200.0, UISFX.pulse_touch_height())
	if compact:
		close_button.position = Vector2(size.x - close_button.size.x - 16, 6)
	else:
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
	var strip := content.get_node_or_null(^"ShopTabs") as HBoxContainer
	if strip != null:
		strip.size = Vector2(content.size.x, TAB_H)


static func _on_shop_child(child: Node) -> void:
	if child is HBoxContainer and child.name == &"ShopTabs":
		ThemeSetup.reserve_focus_gap(child)
	elif child is Button and child.name == &"ShopRestore":
		child.custom_minimum_size.y = UISFX.pulse_touch_height()
	elif child.name == &"ShopScroll":
		_finish_grid.call_deferred(child.get_instance_id())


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
	var action := row.get_child(-1) as Button
	var reset_light := func() -> void:
		var engaged := (action != null and action.has_focus()) or card.get_global_rect().has_point(card.get_global_mouse_position())
		card.add_theme_stylebox_override(&"panel", lit if engaged else resting)
	card.mouse_entered.connect(card.add_theme_stylebox_override.bind(&"panel", lit))
	card.mouse_exited.connect(reset_light)
	if action != null:
		action.custom_minimum_size.y = maxf(action.custom_minimum_size.y, UISFX.pulse_touch_height())
		action.focus_entered.connect(card.add_theme_stylebox_override.bind(&"panel", lit))
		action.focus_exited.connect(reset_light)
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
			price.add_theme_font_override("font", ThemeProvider.mono_font())
			price.add_theme_constant_override("outline_size", 0)
			price.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			price.custom_minimum_size.y = 28
			# Keep the live insufficient-funds colour; the inset is paint only.
			price.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(
				price.get_theme_stylebox(&"normal"), UnslopThemeStyler.Finish.PRICE))
	var badge := row.get_node_or_null(^"OwnedBadge") as Label
	if badge != null:
		badge.custom_minimum_size = Vector2(104, 36)
		badge.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(
			badge.get_theme_stylebox(&"normal"), UnslopThemeStyler.Finish.SEAL))
		var owned_ring := resting.duplicate() as StyleBoxTexture
		if owned_ring != null:
			owned_ring.modulate_color = Color(0.86, 1.0, 0.92, 1.0)
			card.add_theme_stylebox_override(&"panel", owned_ring)
	if info != null and info.get_child_count() >= 3:
		var price_lbl := info.get_child(2) as Label
		if price_lbl != null:
			price_lbl.add_theme_font_size_override("font_size", 14)
			var pbox := price_lbl.get_theme_stylebox(&"normal")
			if pbox != null:
				var padded := pbox.duplicate() as StyleBox
				padded.content_margin_left = 6.0
				padded.content_margin_right = 6.0
				padded.content_margin_top = 3.0
				padded.content_margin_bottom = 3.0
				price_lbl.add_theme_stylebox_override(&"normal", padded)
