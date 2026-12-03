extends Control
## Anti-Slop Editorial Pause Menu: centered smoked-glass modal with prominent Resume CTA,
## quiet 2-column navigation grid, hairline separator, and clean footer actions.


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
	photo.modulate = Color(1, 1, 1, 0.32)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(photo)
	photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.name = "BG"
	bg.color = Color(0.0, 0.0, 0.0, 0.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2.ZERO
	panel.modulate = Color(1, 1, 1, 0.0)
	add_child(panel)
	var fit := func() -> void:
		var extent := Vector2(minf(672.0, size.x - 32.0), minf(600.0, size.y - 32.0))
		panel.size = extent
		panel.position = (size - extent) * 0.5
	resized.connect(fit)
	panel.tree_exiting.connect(func() -> void: resized.disconnect(fit), CONNECT_ONE_SHOT)
	fit.call()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	panel.add_child(scroll)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	var t := Label.new()
	t.text = LocalizationManager.t("paused")
	t.add_theme_font_override("font", ThemeProvider.heading_font())
	t.add_theme_font_size_override("font_size", 28)
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(t)

	var divider := ColorRect.new()
	divider.name = "PauseDivider"
	divider.custom_minimum_size = Vector2(0, 1)
	divider.color = AntiSlopThemeDirector.COL_IRON_EDGE
	vb.add_child(divider)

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

	# Primary full-width Resume action with warm sodium left accent
	var resume_btn := _btn(vb, LocalizationManager.t("resume"), func() -> void: UIManager.close(&"pause"); GameManager.resume_game())
	CraftThemeBridge.prepare_action(resume_btn, true)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	vb.add_child(grid)

	_btn(grid, LocalizationManager.t("inventory"), func() -> void: UIManager.open(&"inventory"))
	_btn(grid, LocalizationManager.t("CODEX_TITLE"), func() -> void: UIManager.open_codex(&"journal"))
	_btn(grid, LocalizationManager.t("SHOP_COINS"), func() -> void: _open_card("Shop"))
	_btn(grid, LocalizationManager.t("CRAFT_UPGRADE"), func() -> void: _open_card("FlashlightUpgrade"))
	_btn(grid, LocalizationManager.t("SKILL_TREE_TITLE"), func() -> void: UIManager.open(&"skill_tree"))
	_btn(grid, LocalizationManager.t("PHOTO_MODE"), func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game()
		UIManager.toggle_photo())
	_btn(grid, LocalizationManager.t("settings"), func() -> void: UIManager.open(&"settings"))
	_btn(grid, LocalizationManager.t("restart"), func() -> void: FadeTransition.fade_to(_restart))

	var footer_div := ColorRect.new()
	footer_div.custom_minimum_size = Vector2(0, 1)
	footer_div.color = Color(ThemeProvider.COLOR_BORDER, 0.38)
	vb.add_child(footer_div)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	vb.add_child(foot)
	_btn(foot, LocalizationManager.t("back_menu"), func() -> void: FadeTransition.fade_to(func() -> void: GameManager.return_to_menu()))
	_btn(foot, LocalizationManager.t("PAUSE_SAVE_QUIT"), func() -> void:
		SaveSystem.save_all()
		get_tree().quit())


func _restart() -> void:
	if GameManager.restart_from_save():
		Routes.restart_game()


func _open_card(card: String) -> void:
	var screens := get_tree().current_scene.get_node_or_null("Screens")
	if screens != null:
		screens.show_screen(card)


func _animate_in() -> void:
	var bg: ColorRect = get_node_or_null("BG")
	var panel: Control = get_node_or_null("Panel")
	var tw := create_tween()
	tw.set_parallel(true)
	if bg:
		tw.tween_property(bg, "color", Color(ThemeProvider.COLOR_BG_DARK, 0.64), 0.25).set_ease(Tween.EASE_OUT)
	if panel:
		tw.tween_property(panel, "modulate", Color(1, 1, 1, 1.0), 0.25).set_ease(Tween.EASE_OUT)


func _btn(p: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	CraftThemeBridge.prepare_action(b)
	b.custom_minimum_size = Vector2(0, 48)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	b.pressed.connect(UISFX.click)
	b.pressed.connect(UISFX.press_pulse.bind(b))
	b.mouse_entered.connect(UISFX.hover)
	p.add_child(b)
	return b
