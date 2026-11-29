extends Control
## Pause menu: Resume / Settings / Restart / Quit + затемнение + tween-появление.

func _ready() -> void:
	_build()
	_animate_in()
	if not LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.connect(_on_lang_changed)

## The rebuilt menu starts transparent like the first build, so it animates in again (it stayed invisible over the paused
## game). The old children leave the tree at once: a dying BG or Panel would rename the new ones and _animate_in would miss them.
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
	# Затемнение фона
	var bg := ColorRect.new()
	bg.name = "BG"
	bg.color = Color(0.0, 0.0, 0.0, 0.0)  # начало tween
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# Панель
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.custom_minimum_size = Vector2(380, 580)
	panel.modulate = Color(1, 1, 1, 0.0)  # начало tween
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	# the list grew past the minimum height (skills, photo mode): it grows both ways and stays centred
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_apply_panel_shader(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	var t := Label.new()
	t.text = LocalizationManager.t("paused")
	t.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var divider := ColorRect.new()
	divider.name = "PauseDivider"
	divider.custom_minimum_size = Vector2(0, 2)
	divider.color = ThemeProvider.COLOR_BORDER
	vb.add_child(divider)
	# Активные модификаторы NG+ должны быть видны, не держаться в голове:
	# они меняют расход батареи, слух охотников и выдачу достижений.
	var active: Array = NewGamePlus.get_active_modifiers()
	if not active.is_empty():
		var names: Array = []
		for id in active:
			var keys: Dictionary = NewGamePlus.get_modifier(String(id)).get("i18n_keys", {})
			names.append(LocalizationManager.t(String(keys.get("name", id))))
		var ml := Label.new()
		ml.text = LocalizationManager.tf("NGP_ACTIVE_LABEL", [", ".join(names)])
		ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(ml)
	_btn(vb, LocalizationManager.t("resume"),   func() -> void: UIManager.close(&"pause"); GameManager.resume_game())
	# «Кодекс» (журнал, задания, достижения, характеристики, бестиарий) раньше
	# открывался только с клавиатуры — на телефоне разделы были недоступны.
	_btn(vb, LocalizationManager.t("inventory"), func() -> void: UIManager.open(&"inventory"))
	_btn(vb, LocalizationManager.t("CODEX_TITLE"), func() -> void: UIManager.open_codex(&"journal"))
	# The shop and the flashlight upgrades are cards of the Screens layer: coins have nothing to buy without them.
	_btn(vb, LocalizationManager.t("SHOP_COINS"), func() -> void: _open_card("Shop"))
	_btn(vb, LocalizationManager.t("CRAFT_UPGRADE"), func() -> void: _open_card("FlashlightUpgrade"))
	# a phone has no T or P key: the skill tree and the photo mode open from here (the owner: every action has a button)
	_btn(vb, LocalizationManager.t("SKILL_TREE_TITLE"), func() -> void: UIManager.open(&"skill_tree"))
	_btn(vb, LocalizationManager.t("PHOTO_MODE"), func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game()
		UIManager.toggle_photo())
	_btn(vb, LocalizationManager.t("settings"), func() -> void: UIManager.open(&"settings"))
	_btn(vb, LocalizationManager.t("restart"),  func() -> void: FadeTransition.fade_to(_restart))
	_btn(vb, LocalizationManager.t("back_menu"),func() -> void: FadeTransition.fade_to(func() -> void: GameManager.return_to_menu()))
	# GDD 24.7: the exit offers to keep the progress.
	_btn(vb, LocalizationManager.t("PAUSE_SAVE_QUIT"), func() -> void:
		SaveSystem.save_all()
		get_tree().quit())

## Restart reloads the last save (GameManager.restart_from_save), then the scene, as a Retry does: a bare reload left the state
## PAUSED and gave the new player full health and charge.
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
		tw.tween_property(bg, "color", Color(0.0, 0.0, 0.0, 0.55), 0.3).set_ease(Tween.EASE_OUT)
	if panel:
		tw.tween_property(panel, "modulate", Color(1, 1, 1, 1.0), 0.3).set_ease(Tween.EASE_OUT)

## Art pass's chamfered-panel shader on the pause panel (one of the 2-3 key
## panels this got wired to, per scope). rect_px must match actual pixel
## size, so set it once the panel's fixed size is known.
func _apply_panel_shader(panel: Control) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/ui_panel.gdshader")
	mat.set_shader_parameter("rect_px", panel.custom_minimum_size)
	panel.material = mat

func _btn(p: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	b.pressed.connect(UISFX.click)
	b.pressed.connect(UISFX.press_pulse.bind(b))
	b.mouse_entered.connect(UISFX.hover)
	p.add_child(b)
