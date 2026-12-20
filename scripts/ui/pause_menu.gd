extends Control
## Editorial left-docked Pause overlay: smooth nocturnal gradient scrim over the live scene,
## prominent Resume CTA, borderless typographic navigation, and quiet footer actions.


var _captions: Dictionary[Control, String] = {}
var _modifiers: Label
var _resume: Button
var _telemetry: Label
var _options: VBoxContainer
var _guard: VBoxContainer
var _cancel: Button
var _restart_button: Button


func _ready() -> void:
	# GameManager routes Android Back through UIManager.back() once.
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputService.release_touch_input()
	_build()
	visibility_changed.connect(_on_visibility)
	_on_visibility()
	if not LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.connect(_on_lang_changed)


func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.disconnect(_on_lang_changed)


func _on_visibility() -> void:
	_guard.hide()
	_options.show()
	if is_visible_in_tree() and _resume.is_inside_tree():
		_refresh_modifiers()
		_resume.grab_focus()


func _on_lang_changed(_lang: String) -> void:
	# Reuse the exact controls so switching language in the overlay never
	# detaches the focused action or scrolls the paused rail back to the top.
	for control: Control in _captions:
		control.set("text", LocalizationManager.t(_captions[control]))
	_refresh_modifiers()


const _STAGE_KEYS: Array[String] = ["MAP_STAGE_0", "MAP_STAGE_1", "MAP_STAGE_2", "MAP_STAGE_3"]


func _refresh_modifiers() -> void:
	var district_id := StringName(DistrictManager.current_district)
	var district := LocalizationManager.name_for("DISTRICT_NAME_", district_id, String(district_id))
	var stage := LocalizationManager.t(_STAGE_KEYS[clampi(PowerGrid.get_stage(district_id), 0, 3)])
	var player := GameManager.player
	var hp := "—"
	var battery := "—"
	if is_instance_valid(player):
		if "hp" in player:
			hp = str(ceili(player.get("hp")))
		if "battery" in player and "battery_max" in player:
			battery = "%d%%" % roundi(100.0 * player.get("battery") / maxf(1.0, player.get("battery_max")))
	_telemetry.text = "%s\n%s\n\n%s   %s\n%s   %s" % [
		district, stage, LocalizationManager.t("HUD_HP"), hp, LocalizationManager.t("HUD_BATTERY"), battery]
	var names: Array[String] = []
	for id in NewGamePlus.get_active_modifiers():
		var keys: Dictionary = NewGamePlus.get_modifier(String(id)).get("i18n_keys", {})
		names.append(LocalizationManager.t(String(keys.get("name", id))))
	_modifiers.visible = not names.is_empty()
	if _modifiers.visible:
		_modifiers.text = LocalizationManager.tf("NGP_ACTIVE_LABEL", [", ".join(names)])


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()

	var photo := TextureRect.new()
	photo.texture = preload("res://assets/textures/screens_v2/character_dim.webp")
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	photo.modulate.a = 0.36
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(photo)
	photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := TextureRect.new()
	bg.texture = CraftThemeBridge.rail_scrim(0.54, 0.28)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.name = "BG"
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dock := PanelContainer.new()
	dock.name = "Panel"
	add_child(dock)

	_telemetry = Label.new()
	_telemetry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_telemetry.add_theme_font_override("font", ThemeProvider.mono_font())
	_telemetry.add_theme_font_size_override("font_size", 18)
	_telemetry.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	_telemetry.add_theme_constant_override("line_spacing", 6)
	var plate := StyleBoxFlat.new()
	plate.bg_color = ThemeProvider.COLOR_BG_PANEL
	plate.border_color = ThemeProvider.COLOR_SODIUM
	plate.border_width_left = 2
	plate.set_content_margin_all(20)
	_telemetry.add_theme_stylebox_override("normal", plate)
	add_child(_telemetry)

	var fit := func() -> void:
		var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
		var available := size / unit
		dock.scale = Vector2.ONE * unit
		_telemetry.scale = dock.scale
		var edge: float = maxf(24.0, available.x * 0.06)
		var dock_w: float = minf(560.0, available.x - edge * 2.0)
		var dock_h: float = minf(620.0, available.y - 32.0)
		var room := available.x - edge * 2.0 - dock_w - 32.0
		_telemetry.visible = room >= 300.0
		_telemetry.size = Vector2(clampf(room, 300.0, 380.0), 0)
		_telemetry.position = Vector2(available.x - edge - _telemetry.size.x, (available.y - _telemetry.size.y) * 0.5) * unit
		dock.size = Vector2(dock_w, dock_h)
		dock.position = Vector2(edge, (available.y - dock_h) * 0.5) * unit
	get_viewport().size_changed.connect(fit)
	dock.tree_exiting.connect(get_viewport().size_changed.disconnect.bind(fit), CONNECT_ONE_SHOT)
	fit.call()

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	dock.add_child(scroll)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options = vb
	scroll.add_child(vb)
	_guard = VBoxContainer.new()
	_guard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guard.add_theme_constant_override("separation", 12)
	_guard.hide()
	scroll.add_child(_guard)
	var prompt := Label.new()
	_captions[prompt] = "UI_RESTART"
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt.text = LocalizationManager.t("UI_RESTART")
	prompt.add_theme_font_override("font", ThemeProvider.heading_font())
	prompt.add_theme_font_size_override("font_size", 24)
	_guard.add_child(prompt)
	_cancel = _ed_btn(_guard, "cancel", func() -> void:
		_guard.hide()
		_options.show()
		_restart_button.grab_focus())
	var confirm := _ed_btn(_guard, "confirm", func() -> void:
		if _guard.is_visible_in_tree():
			_guard.hide()
			_options.show()
			FadeTransition.fade_to(_restart))
	confirm.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)

	var t := Label.new()
	t.text = LocalizationManager.t("paused")
	_captions[t] = "paused"
	vb.add_child(t)

	UnslopThemeStyler.UIWindowFrame.apply(dock, t)

	t.add_theme_font_size_override("font_size", 32)
	_modifiers = Label.new()
	_modifiers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modifiers.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_modifiers.add_theme_font_size_override("font_size", 16)
	vb.add_child(_modifiers)
	_refresh_modifiers()

	# Primary Resume CTA with warm sodium bar.
	_resume = _ed_btn(vb, "resume", func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game())
	CraftThemeBridge.prepare_editorial(_resume, true)
	_resume.custom_minimum_size.y = 56.0
	_resume.add_theme_font_override("font", ThemeProvider.heading_font())
	_resume.add_theme_font_size_override("font_size", 22)

	# Two clean borderless typographic columns (no repetitive dark boxes).
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 8)
	vb.add_child(grid)

	_ed_btn(grid, "inventory", func() -> void: UIManager.open(&"inventory"))
	_ed_btn(grid, "CODEX_TITLE", func() -> void: UIManager.open_codex(&"journal"))
	_ed_btn(grid, "SHOP_COINS", func() -> void: _open_card("Shop"))
	_ed_btn(grid, "CRAFT_UPGRADE", func() -> void: _open_card("FlashlightUpgrade"))
	_ed_btn(grid, "SKILL_TREE_TITLE", func() -> void: UIManager.open(&"skill_tree"))
	_ed_btn(grid, "PHOTO_MODE", func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game()
		UIManager.toggle_photo())
	CraftThemeBridge.add_rule(vb)
	var system := HBoxContainer.new()
	system.add_theme_constant_override("separation", 28)
	vb.add_child(system)
	_ed_btn(system, "settings", func() -> void: UIManager.open(&"settings"))
	_restart_button = _ed_btn(system, "restart", func() -> void:
		_options.hide()
		_guard.show()
		scroll.scroll_vertical = 0
		_cancel.grab_focus())

	CraftThemeBridge.add_rule(vb)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 28)
	vb.add_child(foot)
	_ed_btn(foot, "back_menu", func() -> void: FadeTransition.fade_to(func() -> void: GameManager.return_to_menu()))
	var leave := _ed_btn(foot, "PAUSE_SAVE_QUIT", func() -> void:
		SaveSystem.save_all()
		GameManager.quit_game())
	leave.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)


func _restart() -> void:
	TutorialSystem.resuming = SaveSystem.has_save()
	var restarted := GameManager.restart_from_save()
	TutorialSystem.resuming = false
	if restarted:
		Routes.restart_game()


func _open_card(card: String) -> void:
	var screens := get_tree().get_first_node_in_group(&"screens")
	if not is_instance_valid(screens):
		screens = get_tree().root.find_child("Screens", true, false)
	if screens != null and screens.has_method("show_screen"):
		UIManager.close(&"pause", true)
		screens.show_screen(card, true)


func _ed_btn(parent: Container, key: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = key.to_pascal_case()
	_captions[b] = key
	b.text = LocalizationManager.t(key)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CraftThemeBridge.prepare_editorial(b, false)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size.y = maxf(48.0, UiScale.min_touch())
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
