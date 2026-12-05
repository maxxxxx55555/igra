extends Control
## Editorial left-docked Pause overlay: smooth nocturnal gradient scrim over the live scene,
## prominent Resume CTA, borderless typographic navigation, and quiet footer actions.


func _ready() -> void:
	_build()
	_animate_in()
	if not LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.connect(_on_lang_changed)


func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.disconnect(_on_lang_changed)


func _on_lang_changed(_lang: String) -> void:
	for c: Node in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	_animate_in()


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()

	var photo := TextureRect.new()
	photo.texture = preload("res://assets/textures/screens_v2/character_dim.webp")
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	photo.modulate = Color(1, 1, 1, 0.24)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(photo)
	photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	grad.colors = PackedColorArray([
		Color(ThemeProvider.COLOR_BG_DARK, 0.94),
		Color(ThemeProvider.COLOR_BG_DARK, 0.78),
		Color(ThemeProvider.COLOR_BG_DARK, 0.44),
	])
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2.ZERO
	grad_tex.fill_to = Vector2.RIGHT
	var bg := TextureRect.new()
	bg.name = "BG"
	bg.texture = grad_tex
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.modulate = Color(1, 1, 1, 0.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dock := Control.new()
	dock.name = "Panel"
	dock.modulate = Color(1, 1, 1, 0.0)
	add_child(dock)

	var fit := func() -> void:
		var edge: float = maxf(36.0, size.x * 0.06)
		var dock_w: float = minf(560.0, size.x - edge * 2.0)
		var dock_h: float = minf(620.0, size.y - 48.0)
		dock.size = Vector2(dock_w, dock_h)
		dock.position = Vector2(edge, maxf(24.0, (size.y - dock_h) * 0.5))
	resized.connect(fit)
	dock.tree_exiting.connect(func() -> void: resized.disconnect(fit), CONNECT_ONE_SHOT)
	fit.call()

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	dock.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	var t := Label.new()
	t.text = LocalizationManager.t("paused")
	t.add_theme_font_override("font", ThemeProvider.wordmark_font())
	t.add_theme_font_size_override("font_size", 42)
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(t)

	var accent_row := HBoxContainer.new()
	accent_row.name = "PauseDivider"
	accent_row.add_theme_constant_override("separation", 8)
	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(52.0, 3.0)
	accent.color = ThemeProvider.COLOR_SODIUM
	accent_row.add_child(accent)
	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 1)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.color = Color(AntiSlopThemeDirector.COL_IRON_EDGE, 0.85)
	accent_row.add_child(divider)
	vb.add_child(accent_row)

	var active: Array = NewGamePlus.get_active_modifiers()
	if not active.is_empty():
		var names: Array = []
		for id in active:
			var keys: Dictionary = NewGamePlus.get_modifier(String(id)).get("i18n_keys", {})
			names.append(LocalizationManager.t(String(keys.get("name", id))))
		var ml := Label.new()
		ml.text = LocalizationManager.tf("NGP_ACTIVE_LABEL", [", ".join(names)])
		ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ml.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		vb.add_child(ml)

	# Primary Resume CTA with warm sodium bar.
	var resume_btn := _btn(vb, LocalizationManager.t("resume"), func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game())
	CraftThemeBridge.prepare_editorial(resume_btn, true)
	resume_btn.custom_minimum_size.y = 54.0
	resume_btn.add_theme_font_override("font", ThemeProvider.heading_font())
	resume_btn.add_theme_font_size_override("font_size", 22)

	# Two clean borderless typographic columns (no repetitive dark boxes).
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(grid)

	_ed_btn(grid, LocalizationManager.t("inventory"), func() -> void: UIManager.open(&"inventory"))
	_ed_btn(grid, LocalizationManager.t("CODEX_TITLE"), func() -> void: UIManager.open_codex(&"journal"))
	_ed_btn(grid, LocalizationManager.t("SHOP_COINS"), func() -> void: _open_card("Shop"))
	_ed_btn(grid, LocalizationManager.t("CRAFT_UPGRADE"), func() -> void: _open_card("FlashlightUpgrade"))
	_ed_btn(grid, LocalizationManager.t("SKILL_TREE_TITLE"), func() -> void: UIManager.open(&"skill_tree"))
	_ed_btn(grid, LocalizationManager.t("PHOTO_MODE"), func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game()
		UIManager.toggle_photo())
	_ed_btn(grid, LocalizationManager.t("settings"), func() -> void: UIManager.open(&"settings"))
	_ed_btn(grid, LocalizationManager.t("restart"), func() -> void: FadeTransition.fade_to(_restart))

	var footer_div := ColorRect.new()
	footer_div.custom_minimum_size = Vector2(0, 1)
	footer_div.color = Color(ThemeProvider.COLOR_BORDER, 0.42)
	vb.add_child(footer_div)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 28)
	vb.add_child(foot)
	_ed_btn(foot, LocalizationManager.t("back_menu"), func() -> void: FadeTransition.fade_to(func() -> void: GameManager.return_to_menu()))
	_ed_btn(foot, LocalizationManager.t("PAUSE_SAVE_QUIT"), func() -> void:
		SaveSystem.save_all()
		get_tree().quit())


func _restart() -> void:
	if GameManager.restart_from_save():
		Routes.restart_game()


func _open_card(card: String) -> void:
	UIManager.close(&"pause")
	var screens := get_tree().get_first_node_in_group("screens")
	if screens != null and screens.has_method("show_screen"):
		screens.show_screen(card)


func _animate_in() -> void:
	var bg := get_node_or_null("BG") as CanvasItem
	var panel := get_node_or_null("Panel") as Control
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if bg != null:
		tw.tween_property(bg, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	if panel != null:
		tw.parallel().tween_property(panel, "modulate", Color(1, 1, 1, 1.0), 0.22).set_ease(Tween.EASE_OUT)


func _btn(parent: Container, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	CraftThemeBridge.prepare_action(b)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _ed_btn(parent: Container, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CraftThemeBridge.prepare_editorial(b, false)
	b.add_theme_font_size_override("font_size", 19)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
