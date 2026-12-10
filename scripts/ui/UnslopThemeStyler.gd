class_name UnslopThemeStyler
extends Node
## Apply style_tree_recursive(scene) after constructing a menu. For a standalone
## action Label, set its "ui_action" metadata to a Callable before styling.
## Set "translation_key" to opt into a catalog key separate from authored text.

const COAL := Color("#080b10")
const SLATE := Color("#10151c")
const ELEVATED := Color("#18202a")
const EDGE := Color("#27303c")
const CHECK_EDGE := Color("#586775")
const AMBER := Color("#d99b38")
const GOLD_HOT := Color("#f0c46c")
const INK := Color("#e8ecef")
const MUTED := Color("#8c96a3")
const EMERALD := Color("#4e8c6f")
const CRIMSON := Color("#c24848")
const WARMTH := Color("#d96b38")
const PANEL := SLATE
const PANEL_EDGE := EDGE

class UIWindowFrame:
	extends RefCounted

	const BACKDROP := Color(UnslopThemeStyler.COAL, 0.94)
	const SURFACE := UnslopThemeStyler.SLATE
	const BORDER := UnslopThemeStyler.EDGE
	const BRASS := UnslopThemeStyler.AMBER

	static func apply(panel: Control, title: Label) -> void:
		if panel is PanelContainer:
			panel.add_theme_stylebox_override("panel", UnslopThemeStyler._box(SURFACE, BORDER, 0, 22, 14))
		panel.draw.connect(func() -> void:
			var bounds := Rect2(Vector2.ZERO, panel.size)
			panel.draw_rect(bounds, SURFACE)
			panel.draw_rect(bounds.grow(-1), BORDER, false, 1.0)
			for direction: Vector2 in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
				var corner := bounds.get_center() - direction * (panel.size * 0.5 - Vector2.ONE)
				panel.draw_line(corner, corner + Vector2.RIGHT * direction.x * 14, BRASS, 2)
				panel.draw_line(corner, corner + Vector2.DOWN * direction.y * 14, BRASS, 2)
		)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.label_settings = null
		title.add_theme_font_override("font", ThemeProvider.heading_font())
		title.add_theme_font_size_override("font_size", 24)
		title.add_theme_color_override("font_color", UnslopThemeStyler.INK)
		title.add_theme_constant_override("outline_size", 0)
		title.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
		title.draw.connect(func() -> void:
			var y := title.size.y
			title.draw_rect(Rect2(0, y, title.size.x, 1), Color("#232b36"))
			title.draw_rect(Rect2(0, y, minf(48, title.size.x), 2), BRASS)
		)


class TextFit:
	extends RefCounted
	var maximum: int
	var locale: String
	var caption: String
	var font: Font
	var width: float = -1.0


static var _shared_theme: Theme
static var _checkbox_icons: Dictionary = {}


static func _box(fill: Color, edge: Color, radius: int, x: float, y: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.corner_detail = 3
	box.content_margin_left = x
	box.content_margin_right = x
	box.content_margin_top = y
	box.content_margin_bottom = y
	return box


## Draw an explicit steel rim and brass check at native resolution.
static func checkbox_icon(checked: bool, disabled: bool = false) -> Texture2D:
	var state: String = ("checked" if checked else "unchecked") + ("_disabled" if disabled else "")
	if _checkbox_icons.has(state):
		return _checkbox_icons[state] as Texture2D
	var img := Image.create(18, 18, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rim: Color = CHECK_EDGE * Color(1, 1, 1, 0.72) if disabled else CHECK_EDGE
	for x in range(2, 16):
		for y in range(2, 16):
			img.set_pixel(x, y, SLATE if not disabled else Color("#111419"))
	for x in range(2, 16):
		img.set_pixel(x, 2, rim)
		img.set_pixel(x, 15, rim)
	for y in range(2, 16):
		img.set_pixel(2, y, rim)
		img.set_pixel(15, y, rim)
	if checked:
		var tick: Color = MUTED if disabled else AMBER
		for point: Vector2i in [Vector2i(5, 9), Vector2i(6, 10), Vector2i(7, 11), Vector2i(8, 10), Vector2i(9, 9), Vector2i(10, 8), Vector2i(11, 7), Vector2i(12, 6)]:
			img.set_pixelv(point, tick)
			img.set_pixelv(point + Vector2i.DOWN, tick)
	var tex := ImageTexture.create_from_image(img)
	_checkbox_icons[state] = tex
	return tex


static func build_release_theme() -> Theme:
	var skin := Theme.new()
	skin.default_font_size = 16
	var panel := _box(PANEL, PANEL_EDGE, 6, 12.0, 10.0)
	panel.shadow_size = 3
	panel.shadow_offset = Vector2(0.0, 2.0)
	panel.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	var normal := _box(SLATE, EDGE, 4, 10.0, 5.0)
	var hover := _box(Color("#232322"), AMBER, 4, 10.0, 5.0)
	hover.shadow_color = Color(AMBER, 0.22)
	hover.shadow_size = 2
	var down := _box(Color("#30261a"), PANEL_EDGE, 4, 10.0, 5.0)
	var locked := _box(Color("#111419"), Color("#30353a"), 4, 10.0, 5.0)
	var focus := _box(Color.TRANSPARENT, INK, 4, 0.0, 0.0)
	focus.draw_center = false
	skin.set_stylebox(&"panel", &"PanelContainer", panel)
	skin.set_stylebox(&"panel", &"Panel", panel)
	skin.set_stylebox(&"normal", &"Button", normal)
	skin.set_stylebox(&"hover", &"Button", hover)
	skin.set_stylebox(&"pressed", &"Button", down)
	skin.set_stylebox(&"hover_pressed", &"Button", down)
	skin.set_stylebox(&"disabled", &"Button", locked)
	skin.set_stylebox(&"focus", &"Button", focus)
	# Explicit check indicators keep a visible rim over #10151c cards.
	skin.set_icon(&"unchecked", &"CheckBox", checkbox_icon(false))
	skin.set_icon(&"checked", &"CheckBox", checkbox_icon(true))
	skin.set_icon(&"unchecked_disabled", &"CheckBox", checkbox_icon(false, true))
	skin.set_icon(&"checked_disabled", &"CheckBox", checkbox_icon(true, true))
	skin.set_color(&"checkbox_unchecked_color", &"CheckBox", Color.WHITE)
	skin.set_color(&"checkbox_checked_color", &"CheckBox", Color.WHITE)
	skin.set_color(&"font_color", &"Label", INK)
	skin.set_color(&"font_color", &"Button", INK)
	skin.set_color(&"font_hover_color", &"Button", AMBER)
	skin.set_color(&"font_pressed_color", &"Button", INK)
	skin.set_color(&"font_disabled_color", &"Button", MUTED)
	skin.set_constant(&"h_separation", &"Button", 6)
	skin.set_type_variation(&"ShopActionLabel", &"Label")
	skin.set_stylebox(&"normal", &"ShopActionLabel", normal)
	skin.set_type_variation(&"WarmthBar", &"ProgressBar")
	skin.set_stylebox(&"background", &"ProgressBar", _box(COAL, EDGE, 3, 1, 1))
	skin.set_stylebox(&"fill", &"ProgressBar", _box(AMBER, AMBER, 3, 0, 0))
	skin.set_stylebox(&"fill", &"WarmthBar", _box(WARMTH, WARMTH, 3, 0, 0))
	skin.set_color(&"font_color", &"ProgressBar", INK)
	skin.set_color(&"font_outline_color", &"ProgressBar", COAL)
	skin.set_constant(&"outline_size", &"ProgressBar", 3)
	for tab_type: StringName in [&"TabBar", &"TabContainer"]:
		skin.set_stylebox(&"tab_unselected", tab_type, normal)
		skin.set_stylebox(&"tab_selected", tab_type, down)
		skin.set_stylebox(&"tab_hovered", tab_type, hover)
		skin.set_stylebox(&"tab_disabled", tab_type, locked)
		skin.set_stylebox(&"tab_focus", tab_type, focus)
		skin.set_color(&"font_selected_color", tab_type, AMBER)
		skin.set_color(&"font_unselected_color", tab_type, INK)
		skin.set_color(&"font_disabled_color", tab_type, MUTED)
	skin.set_stylebox(&"panel", &"TabContainer", panel)
	return skin


static func style_tree_recursive(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if _shared_theme == null:
		_shared_theme = build_release_theme()
	_style_branch(root, false)


static func _style_branch(node: Node, inherited: bool) -> void:
	var control := node as Control
	if control != null:
		if not inherited or control.theme != null:
			control.theme = _shared_theme
		if control is Button or control is Label:
			_style_text(control)
		elif control is ProgressBar:
			if control.is_in_group(&"warmth") or "warmth" in String(control.name).to_lower():
				control.theme_type_variation = &"WarmthBar"
	for child: Node in node.get_children():
		_style_branch(child, control != null)


static func _style_text(control: Control) -> void:
	var button := control as Button
	var label := control as Label
	var key := String(control.get_meta(&"translation_key", ""))
	if button != null:
		if not key.is_empty():
			button.text = key
		if control.has_meta(&"locked"):
			button.disabled = bool(control.get_meta(&"locked"))
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if button.get_class() == "Button":
			button.flat = false
		button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, 36.0)
	else:
		if not key.is_empty():
			label.text = key
		# Wrapped descriptions retain their full vertical minimum size.
		if label.autowrap_mode != TextServer.AUTOWRAP_OFF:
			return
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var binding: Variant = label.get_meta(&"ui_action") if label.has_meta(&"ui_action") else null
		if binding is Callable and (binding as Callable).is_valid():
			_bind_label_action(label, binding as Callable)
		elif label.text.strip_edges().to_upper() in ["BUY", "КУПИТЬ", "UNLOCK", "РАЗБЛОКИРОВАТЬ"]:
			if not label.get_parent() is BaseButton:
				label.theme_type_variation = &"ShopActionLabel"
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.custom_minimum_size.y = maxf(label.custom_minimum_size.y, 36.0)
	# Source keys stay on controls so a locale switch can retranslate them.
	if not control.has_meta(&"_sodium_fit"):
		var base_size := control.get_theme_font_size(&"font_size")
		if label != null and label.label_settings != null:
			base_size = label.label_settings.font_size
			label.label_settings = label.label_settings.duplicate() as LabelSettings
		var cache := TextFit.new()
		cache.maximum = base_size
		control.set_meta(&"_sodium_fit", cache)
	var fit: Callable = _fit_text.bind(control)
	if not control.draw.is_connected(fit):
		control.draw.connect(fit, CONNECT_DEFERRED)
		fit.call_deferred()


static func _bind_label_action(label: Label, action: Callable) -> void:
	var button := label.get_node_or_null(^"_SodiumAction") as Button
	if button == null:
		button = Button.new()
		button.name = &"_SodiumAction"
		button.clip_text = true
		label.add_child(button)
		label.self_modulate.a = 0.0
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if button.has_meta(&"_sodium_binding"):
		var previous: Callable = button.get_meta(&"_sodium_binding")
		if previous.is_valid() and button.pressed.is_connected(previous):
			button.pressed.disconnect(previous)
	button.pressed.connect(action)
	button.set_meta(&"_sodium_binding", action)
	button.text = label.text
	button.disabled = bool(label.get_meta(&"locked", false))
	label.custom_minimum_size = label.custom_minimum_size.max(Vector2(48.0, 36.0))
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func _fit_text(control: Control) -> void:
	if not is_instance_valid(control) or not control.is_inside_tree() or control.size.x < 1.0:
		return
	var button := control as Button
	var label := control as Label
	var font := control.get_theme_font(&"font")
	var bounds: StyleBox = control.get_theme_stylebox(&"normal")
	var available := control.size.x - bounds.get_minimum_size().x
	var source: String
	if button != null:
		source = button.text
		if button.icon != null:
			available -= button.icon.get_width() + button.get_theme_constant(&"h_separation")
	else:
		source = label.text
		var action_button := label.get_node_or_null(^"_SodiumAction") as Button
		if action_button != null:
			if action_button.text != source:
				action_button.text = source
			return
		if label.label_settings != null and label.label_settings.font != null:
			font = label.label_settings.font
	if control.can_auto_translate():
		source = control.tr(source)
	var cache := control.get_meta(&"_sodium_fit") as TextFit
	var locale := TranslationServer.get_locale()
	if cache.caption == source and cache.locale == locale and cache.font == font and cache.width == available:
		return
	cache.caption = source
	cache.locale = locale
	cache.font = font
	cache.width = available
	var size_px := cache.maximum
	var min_px := mini(size_px, 12)
	while size_px > min_px and font.get_string_size(source, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > available:
		size_px -= 1
	if label != null and label.label_settings != null:
		if label.label_settings.font_size != size_px:
			label.label_settings.font_size = size_px
	elif control.get_theme_font_size(&"font_size") != size_px:
		control.add_theme_font_size_override(&"font_size", size_px)
