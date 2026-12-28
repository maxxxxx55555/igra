extends RefCounted
## The wordmark and one stack of large buttons stand in the middle of the wet-night street, on a soft pool of dark; the lit lamp
## stays clear on their right. (Cycle 49: on a phone the left rail read as a tiny list in the corner.)
const STACK_WIDTH: float = 400.0
const WIDE_STACK: float = 560.0
const ROW_GAP: float = 6.0
const PRIMARY_H: float = 56.0
const ROW_H: float = 52.0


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
	scrim.texture = _pool()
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
		rule_wrap.add_theme_constant_override("separation", 10)
		rule_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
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
		hairline.color = ThemeProvider.COLOR_SODIUM
		hairline.custom_minimum_size = Vector2(46.0, 2.0)
		hairline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hairline.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule_wrap.add_child(hairline)
		column.add_child(rule_wrap)
		column.move_child(rule_wrap, title.get_index() + 1)
	# The buttons keep their paths under the column and are laid over this empty cell, in rows of one, two or four.
	var stack := Control.new()
	stack.name = "MenuStack"
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(stack)
	var card := column.get_node_or_null("DailyCard")
	if card != null:
		column.move_child(stack, card.get_index())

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


## A pool of dark behind the stack, clear at the edges, so that captions stay readable over the lit rain.
static func _pool() -> GradientTexture2D:
	var ink := ThemeProvider.COLOR_BG_DARK
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	gradient.colors = PackedColorArray([Color(ink, 0.80), Color(ink, 0.62), Color(ink, 0.10)])
	var pool := GradientTexture2D.new()
	pool.width = 128
	pool.height = 128
	pool.gradient = gradient
	pool.fill = GradientTexture2D.FILL_RADIAL
	pool.fill_from = Vector2(0.5, 0.5)
	pool.fill_to = Vector2(1.02, 0.5)
	return pool


static func _arrange(screen: Control, column: VBoxContainer) -> void:
	var stack := column.get_node_or_null("MenuStack") as Control
	if stack == null:
		return
	var viewport := screen.get_viewport_rect().size
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(screen.get_viewport())
	var inset := UiScale.insets(viewport)
	var space := (viewport - Vector2(inset.x + inset.z, inset.y + inset.w)) / unit
	var text_scale: float = SettingsManager.TEXT_SCALE[clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)]
	var usable := space - Vector2(32.0, 16.0)
	var actions: Array[Button] = []
	for child in column.get_children():
		if child is Button:
			(child as Button).top_level = true
			if (child as Button).visible:
				actions.append(child as Button)
	if actions.is_empty():
		return
	column.update_minimum_size()
	# The largest wordmark with the fewest buttons to a row that the height allows.
	var height := 0.0
	var plan := [44.0, 4]
	for candidate: Array in [[64.0, 1], [44.0, 1], [64.0, 2], [44.0, 2], [64.0, 4], [44.0, 4]]:
		plan = candidate
		var width := minf(STACK_WIDTH if candidate[1] < 4 else WIDE_STACK, usable.x)
		stack.custom_minimum_size.y = _rows(actions.size(), candidate[1]).size() * (ROW_H + ROW_GAP) + PRIMARY_H - ROW_H - ROW_GAP
		_style(column, candidate[0], text_scale, actions.front())
		column.size.x = maxf(width, minf(WIDE_STACK, usable.x))
		height = column.get_combined_minimum_size().y
		if height <= usable.y:
			break
	var fit_scale := unit * minf(1.0, usable.y / height)
	var wide := minf(WIDE_STACK, usable.x)
	column.scale = Vector2.ONE * fit_scale
	column.size = Vector2(wide, height)
	var middle := Vector2(inset.x + space.x * unit * 0.5, inset.y + space.y * unit * 0.5)
	column.position = (middle - column.size * fit_scale * 0.5).round()
	var above := column.get_theme_constant(&"separation")
	var y := 0.0
	for child: Control in column.find_children("*", "Control", false, false):
		if child == stack:
			break
		if child.visible and not child is Button:
			y += child.get_combined_minimum_size().y + above
	var stack_width := minf(STACK_WIDTH if plan[1] < 4 else WIDE_STACK, usable.x)
	var left := (wide - stack_width) * 0.5
	var at := 0
	for row: int in _rows(actions.size(), plan[1]):
		var tall := PRIMARY_H if at == 0 else ROW_H
		var cell := (stack_width - ROW_GAP * (row - 1)) / row
		for i in row:
			var button := actions[at]
			_dress(button, at == 0, cell, text_scale, fit_scale)
			# Hover, focus and press own Button.scale: the finger target and the type are given in canvas pixels, so no effect shrinks them.
			button.custom_minimum_size = Vector2(0.0, ceilf(tall * fit_scale))
			button.size = Vector2(cell, tall) * fit_scale
			button.global_position = (screen.get_global_transform() * (column.position + Vector2(left + i * (cell + ROW_GAP), y) * fit_scale)).round()
			at += 1
		y += tall + ROW_GAP


## How many buttons each row takes: the first stands alone, and so does New Game beside a save; the rest go `across` to a row.
static func _rows(count: int, across: int) -> Array[int]:
	var rows: Array[int] = [1]
	var rest := count - 1
	if across > 1 and rest % 2 == 1:
		rows.append(1)
		rest -= 1
	while rest > 0:
		rows.append(mini(across, rest))
		rest -= across
	return rows


static func _dress(button: Button, primary: bool, width: float, text_scale: float, unit: float) -> void:
	CraftThemeBridge.prepare_editorial(button, primary)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.autowrap_mode = TextServer.AUTOWRAP_OFF
	button.add_theme_font_override("font", ThemeProvider.heading_font())
	button.add_theme_font_size_override("font_size", ceili(ThemeProvider.size_step((26.0 if primary else (20.0 if width > 150.0 else 16.0)) * text_scale) * unit))
	if primary:
		return
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed"]:
		var plate := StyleBoxFlat.new()
		var hot := state != &"normal"
		plate.bg_color = Color(ThemeProvider.COLOR_BG_PANEL2 if hot else ThemeProvider.COLOR_BG_PANEL, 0.86 if hot else 0.66)
		plate.border_color = ThemeProvider.COLOR_SODIUM if hot else Color(ThemeProvider.COLOR_AMBER_DIM, 0.46)
		plate.set_border_width_all(ceili(unit))
		plate.set_corner_radius_all(ceili(3.0 * unit))
		button.add_theme_stylebox_override(state, plate)


static func _style(column: VBoxContainer, title_px: float, text_scale: float, primary: Button) -> void:
	var key := [title_px, text_scale, column.get_child_count(), primary, LocalizationManager.current_lang]
	if column.get_meta(&"_menu_style", []) == key:
		return
	column.set_meta(&"_menu_style", key)
	column.add_theme_constant_override("separation", 6)
	# The final district shares the translated wordmark. Do not repeat the English title.
	var subtitle := column.get_node_or_null("MenuTitleRule/LocalizedTitle") as Label
	if subtitle != null:
		subtitle.text = LocalizationManager.t("MUT_D11")
		subtitle.visible = subtitle.text != LocalizationManager.t("GAME_TITLE")
		(column.get_node("MenuTitleRule/Hairline") as Control).visible = subtitle.visible  # with no name between them the two rules are one
		subtitle.add_theme_font_size_override("font_size", ThemeProvider.size_step((22.0 if title_px > 44.0 else 18.0) * text_scale))

	for child: Node in column.get_children():
		if child is Label:
			var label := child as Label
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.custom_minimum_size.x = 0.0
			if child.name == "Title":
				label.autowrap_mode = TextServer.AUTOWRAP_OFF
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(title_px))
				label.custom_minimum_size.y = title_px
			else:
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(15.0 * text_scale))

	var daily := column.get_node_or_null("DailyCard") as VBoxContainer
	if daily != null:
		daily.add_theme_constant_override("separation", 2)
		for child: Node in daily.get_children():
			if child is Label:
				var label := child as Label
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				var step := 16.0 if label.name == &"Body" else 15.0
				label.add_theme_font_size_override("font_size", ThemeProvider.size_step(step * text_scale))
