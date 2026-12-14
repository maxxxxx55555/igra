extends RefCounted
## Terminal screens retain physical readability after viewport/text scaling.
const PANEL_COLOR := Color(UnslopThemeStyler.SLATE, 0.96)
const FLASHLIGHT := "res://assets/textures/screens_v2/gameover_flashlight.webp"
const GRADE := preload("res://assets/shaders/terminal_art.gdshader")
const REVEAL_SECONDS := 0.18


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
	var tween := screen.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_ignore_time_scale(true)
	screen.set_meta(&"_tls_reveal_tween", tween)
	var seconds := 0.0 if SettingsManager.get_setting("reduce_ui_motion", false) else REVEAL_SECONDS
	screen.modulate.a = 0.0 if seconds > 0.0 else 1.0
	tween.tween_property(screen, "modulate:a", 1.0, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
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
		art.texture = load(FLASHLIGHT if ResourceLoader.exists(FLASHLIGHT) else ENDING_ART["dark"]) as Texture2D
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
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.border_color = UnslopThemeStyler.AMBER.darkened(0.20)
	style.border_width_top = 2
	style.border_width_bottom = 1
	style.shadow_color = Color(UnslopThemeStyler.COAL, 0.65)
	style.shadow_size = 9
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var content := VBoxContainer.new()
	panel.add_child(content)
	UnslopThemeStyler.glass_surface(panel, PANEL_COLOR, 1.0)
	var fit: Callable = _fit.bind(screen, scroll, center, panel, content, style, loss)
	screen.resized.connect(fit)
	# A bound static method compares equal across screens. Give each sheet its own listener.
	var on_insets := func() -> void: fit.call()
	UniversalMobileViewport.insets_changed.connect(on_insets)
	screen.tree_exiting.connect(UniversalMobileViewport.insets_changed.disconnect.bind(on_insets), CONNECT_ONE_SHOT)
	screen.visibility_changed.connect(fit)
	fit.call_deferred()
	return content

## Each ending stands on the Gemini art a screen already ships, so no picture ships twice (Session 39f; the files of
## assets/store/endings/ were flat procedural skylines and are no longer read).
const ENDING_ART: Dictionary = {
	"light": "res://assets/textures/screens_v2/menu_hero.webp",
	"hope": "res://assets/textures/screens_v2/loading_street.webp",
	"survivor": "res://assets/textures/screens_v2/character_dim.webp",
	"dark": "res://assets/textures/screens_v2/death_loom.webp",
	"truth": "res://assets/textures/screens_v2/journal_paper.webp",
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
	if not SettingsManager.get_setting("reduce_ui_motion", false):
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

static func _fit(screen: Control, scroll: ScrollContainer, center: CenterContainer, panel: PanelContainer, content: VBoxContainer, style: StyleBoxFlat, loss: bool) -> void:
	if not is_instance_valid(screen) or not screen.is_inside_tree():
		return
	var ratio := preload("res://scripts/ui/hud_touch_layout.gd").pixel_ratio(screen.get_viewport())
	var text_scale: float = SettingsManager.TEXT_SCALE[clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)]
	var margin: float = 16.0 / ratio
	var inset := UiScale.insets(screen.size)
	# Reserve the fallen flashlight on the left, keeping the text centred
	# within its own column. On narrow screens the card reclaims that space.
	var reveal_art := screen.size.x * 0.43 if loss and screen.size.x >= 980.0 else 0.0
	scroll.offset_left = margin + reveal_art + inset.x
	scroll.offset_right = -margin - inset.z
	scroll.offset_top = margin + inset.y
	scroll.offset_bottom = -margin - inset.w
	center.custom_minimum_size.y = maxf(0.0, screen.size.y - inset.y - inset.w - 2.0 * margin)
	var column := minf(516.0 if loss else 640.0, screen.size.x - inset.x - inset.z - reveal_art - 2.0 * margin - 48.0)
	panel.custom_minimum_size.x = maxf(160.0, column)
	for side: String in ["left", "right", "top", "bottom"]:
		style.set("content_margin_" + side, 2.0 * roundf(12.0 / ratio))
	content.add_theme_constant_override("separation", 2 * roundi(7.0 / ratio))
	for child: Node in content.get_children():
		var control := child as Control
		if control is Label or control is Button:
			var font_px: float = 36.0 if child == content.get_child(0) else 18.0
			control.add_theme_font_size_override("font_size", ThemeProvider.size_step(font_px * text_scale / minf(1.0, ratio)))
			control.custom_minimum_size.x = 0.0
		if control is Label:
			(control as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if control is Button:
			control.custom_minimum_size.y = maxf(48.0, UiScale.min_touch())
	_wrap_nested(content)

static func _wrap_nested(node: Node) -> void:
	for child in node.get_children():
		if child is Label:
			var label := child as Label
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = 0.0
		elif child is Button:
			var button := child as Button
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.custom_minimum_size = Vector2(0, maxf(48.0, UiScale.min_touch()))
		_wrap_nested(child)

static func style_stats(label: Label) -> void:
	var well := StyleBoxFlat.new()
	well.bg_color = UnslopThemeStyler.COAL
	well.border_color = UnslopThemeStyler.EDGE
	well.set_border_width_all(1)
	well.set_content_margin_all(12.0)
	label.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(well, UnslopThemeStyler.Finish.BAY))
	label.add_theme_color_override(&"font_color", UnslopThemeStyler.INK)
	label.add_theme_constant_override(&"line_spacing", 5)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
