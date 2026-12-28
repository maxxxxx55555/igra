extends RefCounted
## Terminal screens retain physical readability after viewport/text scaling.
const PANEL_COLOR := Color(UnslopThemeStyler.SLATE, 0.96)
const FLASHLIGHT := "res://assets/textures/screens_v2/gameover_flashlight.webp"
const GRADE := preload("res://assets/shaders/terminal_art.gdshader")
const REVEAL_SECONDS := 0.18
const TOUCH_LAYOUT := preload("res://scripts/ui/hud_touch_layout.gd")


static func _kill_reveal(screen: Control) -> void:
	if not is_instance_valid(screen) or not screen.has_meta(&"_tls_reveal_tween"):
		return
	var active: Variant = screen.get_meta(&"_tls_reveal_tween")
	if active is Tween and (active as Tween).is_valid():
		(active as Tween).kill()
	screen.remove_meta(&"_tls_reveal_tween")


static func _on_screen_exiting(screen: Control) -> void:
	_kill_reveal(screen)
	if is_instance_valid(screen):
		screen.remove_meta(&"_tls_reveal_bound")


static func reveal(screen: Control) -> Tween:
	_kill_reveal(screen)
	if not screen.has_meta(&"_tls_reveal_bound"):
		screen.set_meta(&"_tls_reveal_bound", true)
		screen.tree_exiting.connect(_on_screen_exiting.bind(screen), Object.CONNECT_ONE_SHOT)
	if SettingsManager.get_setting("reduce_ui_motion", false):
		screen.modulate.a = 1.0
		return null
	var tween := screen.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_ignore_time_scale(true)
	screen.set_meta(&"_tls_reveal_tween", tween)
	screen.modulate.a = 0.0
	tween.tween_property(screen, "modulate:a", 1.0, REVEAL_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return tween


static func build(screen: Control, loss: bool = false) -> VBoxContainer:
	screen.theme = CraftThemeBridge.build()
	var art := TextureRect.new()
	art.name = "EndingArt"
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var grade := ShaderMaterial.new()
	grade.shader = GRADE
	grade.set_shader_parameter(&"dawn", 0.0 if loss else 1.0)
	art.material = grade
	screen.add_child(art)
	if loss:
		var fallback: String = FLASHLIGHT if ResourceLoader.exists(FLASHLIGHT) else ENDING_ART["dark"]
		art.texture = load(preload("res://scripts/ui/screens.gd").screen_art("Death", fallback)) as Texture2D
	else:
		set_ending(screen, &"light")
	var scroll := ScrollContainer.new()
	scroll.name = "EndingScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var panel := PanelContainer.new()
	panel.name = &"EndingCard"
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.border_color = ThemeProvider.COLOR_BORDER
	style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var content := VBoxContainer.new()
	panel.add_child(content)
	# An inner keyline belongs to the content, not to the graded photograph.
	var accent := ThemeProvider.COLOR_DANGER_TEXT if loss else ThemeProvider.COLOR_SODIUM
	content.draw.connect(func() -> void:
		var y := -roundf(style.content_margin_top * 0.5)
		content.draw_rect(Rect2(0, y, content.size.x, 1), Color(accent, 0.32))
		content.draw_rect(Rect2(0, y, minf(content.size.x, 64.0), 2), accent))
	UnslopThemeStyler.glass_surface(panel, PANEL_COLOR, 1.0)
	# Capture WeakRefs so a sheet closed on its opening frame never triggers freed-capture errors.
	var screen_ref: WeakRef = weakref(screen)
	var scroll_ref: WeakRef = weakref(scroll)
	var center_ref: WeakRef = weakref(center)
	var panel_ref: WeakRef = weakref(panel)
	var content_ref: WeakRef = weakref(content)
	var on_insets := func() -> void:
		var sc: Control = screen_ref.get_ref() as Control
		var sr: ScrollContainer = scroll_ref.get_ref() as ScrollContainer
		var ct: CenterContainer = center_ref.get_ref() as CenterContainer
		var pn: PanelContainer = panel_ref.get_ref() as PanelContainer
		var co: VBoxContainer = content_ref.get_ref() as VBoxContainer
		if sc != null and sc.is_inside_tree() and sr != null and ct != null and pn != null and co != null:
			_fit(sc, sr, ct, pn, co, style, loss)
	screen.resized.connect(on_insets)
	UniversalMobileViewport.insets_changed.connect(on_insets)
	screen.tree_exiting.connect(UniversalMobileViewport.insets_changed.disconnect.bind(on_insets), CONNECT_ONE_SHOT)
	screen.visibility_changed.connect(on_insets)
	on_insets.call_deferred()
	return content

const ENDING_ART: Dictionary = {
	"light": "res://assets/textures/screens/ending_light_bg.webp",
	"hope": "res://assets/textures/screens/ending_hope_bg.webp",
	"survivor": "res://assets/textures/screens/ending_survivor_bg.webp",
	"dark": "res://assets/textures/screens/ending_dark_bg.webp",
	"truth": "res://assets/textures/screens/ending_truth_bg.webp",
}

# Dawn mix, illuminated title and time between the art and the text.
const MOODS := {
	"light": [1.0, Color("#f0c46c"), 0.14],
	"hope": [0.72, Color("#7fc4d9"), 0.22],
	"survivor": [0.36, Color("#e2e6ea"), 0.28],
	"dark": [0.0, Color("#e8695a"), 0.42],
	"truth": [0.52, Color("#e6dfd1"), 0.32],
}

static func reveal_ending(screen: Control, id: StringName, title: Label, body: Label) -> Tween:
	set_ending(screen, id)
	var mood: Array = MOODS.get(String(id), MOODS.light)
	title.add_theme_color_override("font_color", mood[1])
	var tween := reveal(screen)
	title.modulate.a = 1.0
	body.modulate.a = 1.0
	if tween != null:
		title.modulate.a = 0.0
		body.modulate.a = 0.0
		tween.tween_property(title, "modulate:a", 1.0, 0.24).set_delay(mood[2])
		tween.tween_property(body, "modulate:a", 1.0, 0.28)
	return tween

static func set_ending(screen: Control, id: StringName) -> void:
	var art := screen.get_node_or_null("EndingArt") as TextureRect
	if art != null and ENDING_ART.has(String(id)):
		art.texture = load(ENDING_ART[String(id)]) as Texture2D
		(art.material as ShaderMaterial).set_shader_parameter(&"dawn", MOODS[String(id)][0])

## Lay out a sheet in device pixels when the expanded canvas would shrink it.
static func sheet_scale(viewport: Viewport) -> float:
	return 1.0 / minf(1.0, TOUCH_LAYOUT.pixel_ratio(viewport))


static func _fit(screen: Control, scroll: ScrollContainer, center: CenterContainer, panel: PanelContainer, content: VBoxContainer, style: StyleBoxFlat, loss: bool) -> void:
	if not is_instance_valid(screen) or not screen.is_inside_tree():
		return
	var ratio := TOUCH_LAYOUT.pixel_ratio(screen.get_viewport())
	var unit := sheet_scale(screen.get_viewport())
	var text_scale: float = SettingsManager.TEXT_SCALE[clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)]
	var compact := screen.size.y * ratio <= 440.0
	var margin := (8.0 if compact else 16.0) * unit
	var inset := UiScale.insets(screen.size)
	# Reserve the fallen flashlight on the left only when the remaining
	# space can carry the entire translated column at device scale.
	var reveal_art := screen.size.x * 0.43 if loss and screen.size.x * ratio >= 980.0 else 0.0
	scroll.offset_left = margin + reveal_art + inset.x
	scroll.offset_right = -margin - inset.z
	scroll.offset_top = margin + inset.y
	scroll.offset_bottom = -margin - inset.w
	center.custom_minimum_size.y = maxf(0.0, screen.size.y - inset.y - inset.w - 2.0 * margin)
	var available := screen.size.x - inset.x - inset.z - reveal_art - 2.0 * margin - 48.0
	var column := minf((540.0 if loss else 640.0) * unit, available)
	panel.custom_minimum_size.x = maxf(160.0, column)
	var inset_y := (12.0 if compact else 28.0) * unit
	style.content_margin_top = inset_y
	style.content_margin_bottom = inset_y
	style.content_margin_left = (16.0 if compact else 28.0) * unit
	style.content_margin_right = style.content_margin_left
	content.add_theme_constant_override("separation", 2 * roundi((3.0 if compact else 7.0) * unit))
	var actions := content.get_node_or_null("EndingActions") as BoxContainer
	if actions != null:
		actions.vertical = not compact or column / unit < 500.0
		for button: Button in actions.get_children():
			var primary := button.theme_type_variation == &"PrimaryAction"
			var px := (20.0 if primary else 16.0) if compact else (22.0 if primary else 18.0)
			button.add_theme_font_size_override("font_size", ThemeProvider.size_step(px * unit * text_scale))
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for child: Node in content.get_children():
		var control := child as Control
		if control is Label or control is Button:
			var font_px: float = 16.0 if compact else 18.0
			if child == content.get_child(0):
				font_px = 24.0 if compact else 36.0
			control.add_theme_font_size_override("font_size", ThemeProvider.size_step(font_px * text_scale * unit))
			control.custom_minimum_size.x = 0.0
		if control is Label:
			(control as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if control is Button:
			# C50-UI-11: Reserve >= 52 px pre-pulse so pressed Death/Ending buttons stay >= 48 physical px.
			control.custom_minimum_size.y = maxf(52.0 * unit, UiScale.min_touch())
	_wrap_nested(content, unit)

static func _wrap_nested(node: Node, unit: float) -> void:
	for child in node.get_children():
		if child is Label:
			var label := child as Label
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = 0.0
		elif child is Button:
			var button := child as Button
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var touch := 52.0 if button.theme_type_variation == &"PrimaryAction" else UISFX.pulse_touch_height()
			button.custom_minimum_size = Vector2(0, maxf(touch * unit, UiScale.min_touch()))
		_wrap_nested(child, unit)

static func style_stats(label: Label) -> void:
	var well := StyleBoxFlat.new()
	well.bg_color = Color(ThemeProvider.COLOR_BG_DARK, 0.44)
	well.border_color = Color(ThemeProvider.COLOR_TEXT_DIM, 0.34)
	well.border_width_top = 1
	well.border_width_bottom = 1
	well.set_content_margin_all(8.0)
	label.add_theme_stylebox_override(&"normal", well)
	label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	label.add_theme_constant_override(&"line_spacing", 4)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
