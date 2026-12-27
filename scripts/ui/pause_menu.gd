extends Control
## Editorial left-docked Pause overlay: smooth nocturnal gradient scrim over the live scene,
## prominent Resume CTA, borderless typographic navigation, and quiet footer actions.


var _captions: Dictionary[Control, String] = {}
var _modifiers: Label
var _resume: Button
var _telemetry: Label
var _options: VBoxContainer
var _primary_row: BoxContainer
var _secondary_grid: GridContainer
var _guard: VBoxContainer
var _cancel: Button
var _restart_button: Button
var _dock_scroll: ScrollContainer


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
	_telemetry.text = "%s\n%s" % [district, stage]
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
	photo.modulate.a = 0.44
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(photo)
	photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := TextureRect.new()
	bg.texture = CraftThemeBridge.rail_scrim(0.46, 0.20)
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
	_telemetry.add_theme_font_size_override("font_size", 16)
	_telemetry.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	_telemetry.add_theme_constant_override("line_spacing", 4)
	_telemetry.add_theme_stylebox_override("normal", CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.PLATE, 18.0))
	_telemetry.draw.connect(func() -> void:
		_telemetry.draw_rect(Rect2(12.0, 2.0, minf(52.0, maxf(0.0, _telemetry.size.x - 24.0)), 2.0), ThemeProvider.COLOR_SODIUM))
	add_child(_telemetry)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_dock_scroll = scroll
	dock.add_child(scroll)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options = vb
	scroll.add_child(vb)
	_guard = VBoxContainer.new()
	_guard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guard.add_theme_constant_override("separation", 12)
	_guard.hide()
	scroll.add_child(_guard)
	preload("res://scripts/ui/scroll_cue.gd").attach(scroll)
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

	t.add_theme_font_size_override("font_size", 30)
	_modifiers = Label.new()
	_modifiers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_modifiers.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_modifiers.add_theme_font_size_override("font_size", 15)
	vb.add_child(_modifiers)
	_refresh_modifiers()

	# Tier 1 — Primary Action Column: Resume, Inventory, Settings, Save & Quit.
	var primary_col := VBoxContainer.new()
	primary_col.name = &"PrimaryActions"
	primary_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	primary_col.add_theme_constant_override("separation", 6)
	vb.add_child(primary_col)

	_resume = _ed_btn(primary_col, "resume", func() -> void:
		UIManager.close(&"pause")
		GameManager.resume_game())
	CraftThemeBridge.prepare_editorial(_resume, true)
	var resume_normal := StyleBoxFlat.new()
	resume_normal.bg_color = Color(UnslopThemeStyler.ELEVATED, 0.96)
	resume_normal.border_color = ThemeProvider.COLOR_SODIUM
	resume_normal.border_width_left = 4
	resume_normal.border_width_top = 1
	resume_normal.border_width_right = 1
	resume_normal.border_width_bottom = 1
	resume_normal.set_corner_radius_all(3)
	resume_normal.content_margin_left = 18.0
	resume_normal.content_margin_right = 18.0
	resume_normal.content_margin_top = 8.0
	resume_normal.content_margin_bottom = 8.0
	_resume.add_theme_stylebox_override(&"normal", resume_normal)
	_resume.add_theme_color_override(&"font_color", UnslopThemeStyler.GOLD_HOT)
	_resume.custom_minimum_size.y = 56.0
	_resume.add_theme_font_override("font", ThemeProvider.heading_font())
	_resume.add_theme_font_size_override("font_size", 22)

	_primary_row = BoxContainer.new()
	_primary_row.name = &"PrimaryLinks"
	_primary_row.vertical = true
	_primary_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_primary_row.add_theme_constant_override("separation", 4)
	primary_col.add_child(_primary_row)

	var inv_btn := _ed_btn(_primary_row, "inventory", func() -> void: UIManager.open(&"inventory"))
	var cfg_btn := _ed_btn(_primary_row, "settings", func() -> void: UIManager.open(&"settings"))
	for pbtn: Button in [inv_btn, cfg_btn]:
		pbtn.add_theme_font_override("font", ThemeProvider.heading_font())
		pbtn.add_theme_font_size_override("font_size", 18)
		pbtn.add_theme_color_override(&"font_color", UnslopThemeStyler.INK)
		pbtn.custom_minimum_size.y = maxf(48.0, UISFX.pulse_touch_height())

	var leave := _ed_btn(primary_col, "PAUSE_SAVE_QUIT", func() -> void:
		SaveSystem.save_all()
		GameManager.quit_game())
	leave.add_theme_font_override("font", ThemeProvider.heading_font())
	leave.add_theme_font_size_override("font_size", 16)
	leave.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)
	leave.custom_minimum_size.y = maxf(48.0, UISFX.pulse_touch_height())

	# Hairline divider separating hero navigation from secondary utility tools.
	CraftThemeBridge.add_rule(vb, 42.0)

	# Tier 2 — Quiet Grouped Secondary Utility Strip.
	var grid := GridContainer.new()
	grid.name = &"SecondaryUtilities"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 4)
	CraftThemeBridge.inset_rows(grid)
	_secondary_grid = grid
	vb.add_child(grid)

	var utility_btns: Array[Button] = [
		_ed_btn(grid, "CODEX_TITLE", func() -> void: UIManager.open_codex(&"journal")),
		_ed_btn(grid, "CRAFT_UPGRADE", func() -> void: _open_card("FlashlightUpgrade")),
		_ed_btn(grid, "SKILL_TREE_TITLE", func() -> void: UIManager.open(&"skill_tree")),
		_ed_btn(grid, "SHOP_COINS", func() -> void: _open_card("Shop")),
		_ed_btn(grid, "PHOTO_MODE", func() -> void:
			UIManager.close(&"pause")
			GameManager.resume_game()
			UIManager.toggle_photo()),
		_ed_btn(grid, "back_menu", func() -> void: FadeTransition.fade_to(func() -> void: GameManager.return_to_menu())),
	]
	_restart_button = _ed_btn(grid, "restart", func() -> void:
		_options.hide()
		_guard.show()
		scroll.scroll_vertical = 0
		_cancel.grab_focus())
	for ubtn: Button in utility_btns:
		ubtn.add_theme_font_size_override("font_size", 16)
		ubtn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	_restart_button.add_theme_font_size_override("font_size", 16)
	_restart_button.add_theme_color_override(&"font_color", ThemeProvider.COLOR_DANGER_TEXT)

	var fit := func() -> void:
		var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
		var available := size / unit
		var compact := available.y <= 440.0
		dock.scale = Vector2.ONE * unit
		_telemetry.scale = dock.scale
		# A phone on its side is wide and short: every action lands on one page, three to a row, then four.
		var home := (_primary_row if compact else primary_col) as Container
		if leave.get_parent() != home:
			leave.reparent(home, false)
		grid.columns = 4 if compact and available.x >= 700.0 else 2
		grid.add_theme_constant_override("h_separation", 8 if grid.columns == 4 else 20)
		_primary_row.vertical = not compact
		_primary_row.add_theme_constant_override("separation", 12 if compact else 4)
		_resume.custom_minimum_size.y = 50.0 if compact else 56.0
		vb.add_theme_constant_override("separation", 6 if compact else 10)
		primary_col.add_theme_constant_override("separation", 4 if compact else 6)
		var edge: float = 16.0 if compact else maxf(28.0, available.x * 0.05)
		var dock_w: float = minf(840.0 if compact else 500.0, available.x - edge * 2.0)
		var max_h: float = available.y - (16.0 if compact else 40.0)
		var content_h: float = vb.get_combined_minimum_size().y + 34.0
		var dock_h: float = minf(content_h, max_h) if compact else minf(maxf(content_h, 460.0), max_h)
		var room := available.x - edge * 2.0 - dock_w - 32.0
		_telemetry.visible = room >= 260.0 and not compact
		_telemetry.size = Vector2(clampf(room, 240.0, 300.0), 0.0)
		var tele_h: float = _telemetry.get_combined_minimum_size().y
		_telemetry.position = Vector2(available.x - edge - _telemetry.size.x, available.y - edge - tele_h) * unit
		dock.size = Vector2(dock_w, dock_h)
		# On a phone the panel is the whole screen: it stands in the middle of it, with the captions over the thumb.
		dock.position = Vector2((available.x - dock_w) * 0.5 if compact else edge, (available.y - dock_h) * 0.5) * unit
		var settle := HORIZONTAL_ALIGNMENT_CENTER if compact else HORIZONTAL_ALIGNMENT_LEFT
		for button: Control in _captions:
			if button is Button:
				(button as Button).alignment = settle
	get_viewport().size_changed.connect(fit)
	dock.tree_exiting.connect(get_viewport().size_changed.disconnect.bind(fit), CONNECT_ONE_SHOT)
	fit.call_deferred()
	fit.call()


func _restart() -> void:
	if not preload("res://scripts/core/input_service.gd").accept_action(self, &"retry"):
		return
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
	b.custom_minimum_size.y = UISFX.pulse_touch_height()
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
