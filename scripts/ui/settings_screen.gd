extends Control

const _RemapPanel := preload("res://scripts/ui/remap_panel.gd")
const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const _DIFFICULTY_SCREEN := preload("res://scripts/ui/difficulty_screen.gd")
const PRIVACY_POLICY_URL := "https://maxxxxx55555.github.io/igra/privacy-policy.html"

var _tabs: TabContainer
var _header: HBoxContainer
var _tab_strip: GridContainer
var _back: Button
var _difficulty_choices: Array[Button] = []
var _difficulty_hint: Label

func _ready() -> void:
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_sync_difficulty()
		else:
			SettingsManager.flush_pending_settings()
	)
	_build()
	EventBus.settings_changed.connect(_on_setting_changed)
	if not LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.connect(_on_lang_changed)

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)
	if is_instance_valid(SettingsManager):
		SettingsManager.flush_pending_settings()
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.disconnect(_on_lang_changed)

func _on_lang_changed(_lang: String) -> void:
	var selected := _tabs.current_tab
	var page := _tabs.get_current_tab_control() as ScrollContainer
	var offset := page.scroll_vertical
	var focus := get_viewport().gui_get_focus_owner()
	var on_tab := focus == _tabs.get_tab_bar() or (focus != null and _tab_strip.is_ancestor_of(focus))
	var on_back := focus == _back
	var field: StringName = focus.name if focus != null and page.is_ancestor_of(focus) else &""
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	_tabs.current_tab = selected
	var next := _tabs.get_current_tab_control() as ScrollContainer
	next.set_deferred("scroll_vertical", offset)
	if not is_visible_in_tree():
		return
	if on_tab:
		_focus_current_tab()
	elif on_back:
		_back.grab_focus()
	elif field != &"":
		var target := next.find_child(field, true, false) as Control
		if target != null and target.focus_mode != Control.FOCUS_NONE:
			target.grab_focus()

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()

	var photo := TextureRect.new()
	photo.texture = preload("res://assets/textures/screens_v2/character_dim.webp")
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	photo.modulate.a = 0.32
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(photo)
	photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color(ThemeProvider.COLOR_BG_DARK, 0.78)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var t := Label.new()
	t.text = LocalizationManager.t("SETTINGS")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header = HBoxContainer.new()
	_header.add_child(t)
	vb.add_child(_header)
	UnslopThemeStyler.glass_surface(panel, UnslopThemeStyler.SLATE, 1.0)
	t.add_theme_font_override("font", ThemeProvider.heading_font())
	t.add_theme_font_size_override("font_size", 30)
	if get_tree().current_scene == self:
		CraftThemeBridge.reveal_sheet(panel)

	# ===== TAB CONTAINER =====
	var tab_container := TabContainer.new()
	_tabs = tab_container
	tab_container.add_theme_font_size_override("font_size", 16)
	tab_container.get_tab_bar().add_theme_font_size_override("font_size", 16)
	tab_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(tab_container)

	# --- GAME TAB ---
	_build_game_tab(_scroll_tab(tab_container, LocalizationManager.t("SETTINGS_GAME")))

	# --- CONTROLS TAB ---
	_build_controls_tab(_scroll_tab(tab_container, LocalizationManager.t("SETTINGS_CONTROLS")))

	# --- GRAPHICS TAB ---
	_build_graphics_tab(_scroll_tab(tab_container, LocalizationManager.t("SETTINGS_GRAPHICS")))

	# --- AUDIO TAB ---
	_build_audio_tab(_scroll_tab(tab_container, LocalizationManager.t("SETTINGS_AUDIO")))

	# --- ACCESSIBILITY TAB ---
	_build_accessibility_tab(_scroll_tab(tab_container, LocalizationManager.t("SETTINGS_ACCESSIBILITY")))

	# --- STORE & PRIVACY TAB ---
	_build_store_tab(_scroll_tab(tab_container, LocalizationManager.t("SETTINGS_STORE_PRIVACY")))

	_tab_strip = GridContainer.new()
	_tab_strip.name = &"CompactTabs"
	_tab_strip.columns = 3
	_tab_strip.hide()
	_tab_strip.add_theme_constant_override(&"h_separation", 16)
	_tab_strip.add_theme_constant_override(&"v_separation", 4)
	vb.add_child(_tab_strip)
	vb.move_child(_tab_strip, tab_container.get_index())
	var tab_group := ButtonGroup.new()
	for i in tab_container.get_tab_count():
		var tab := Button.new()
		tab.name = "Tab%d" % i
		CraftThemeBridge.prepare_editorial(tab)
		tab.text = tab_container.get_tab_title(i)
		tab.alignment = HORIZONTAL_ALIGNMENT_CENTER
		tab.toggle_mode = true
		tab.button_group = tab_group
		tab.custom_minimum_size = Vector2(51, 51)
		tab.add_theme_font_size_override(&"font_size", 16)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(tab_container.set_current_tab.bind(i))
		_tab_strip.add_child(tab)
	tab_container.tab_changed.connect(_sync_tab_strip)
	CraftThemeBridge.follow_native_tabs(tab_container)
	_sync_tab_strip(tab_container.current_tab)

	# Back button
	var b := Button.new()
	_back = b
	CraftThemeBridge.prepare_editorial(b)
	b.custom_minimum_size.y = UISFX.pulse_touch_height()
	b.text = LocalizationManager.t("Back")
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func() -> void:
		# From the main menu this screen is the scene itself: Back returns to the menu. As a pause overlay it just closes.
		if not is_inside_tree():
			return
		if get_tree().current_scene == self:
			Routes.to_menu()
		else:
			UIManager.close(&"settings"))
	vb.add_child(b)
	_fit_panel(panel)
	var fit := _fit_panel.bind(panel)
	get_viewport().size_changed.connect(fit)
	panel.tree_exiting.connect(get_viewport().size_changed.disconnect.bind(fit), CONNECT_ONE_SHOT)


func _fit_panel(panel: PanelContainer) -> void:
	var unit := _LAYOUT.sheet_scale(get_viewport())
	var screen := get_viewport_rect().size
	var inset := UiScale.insets(screen)
	var available := (screen - Vector2(inset.x + inset.z, inset.y + inset.w)) / unit
	panel.scale = Vector2.ONE * unit
	panel.size = (available - Vector2(32, 24)).min(Vector2(996, 632))
	panel.position = Vector2(inset.x, inset.y) + (available - panel.size) * (0.5 * unit)
	# Use the actual translated captions and theme padding, not a locale or
	# handset breakpoint. The sheet already compensates for canvas stretch.
	var bar := _tabs.get_tab_bar()
	var font := bar.get_theme_font(&"font")
	var px := bar.get_theme_font_size(&"font_size")
	var margins := bar.get_theme_stylebox(&"tab_selected").get_minimum_size().max(bar.get_theme_stylebox(&"tab_unselected").get_minimum_size())
	var fits := font.get_height(px) + margins.y >= 48.0
	var span := 0.0
	for i in _tabs.get_tab_count():
		var w := ceilf(font.get_string_size(_tabs.get_tab_title(i), HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x) + margins.x
		span += w + 1.0
		fits = fits and w >= 48.0
	fits = fits and span <= panel.size.x - panel.get_theme_stylebox(&"panel").get_minimum_size().x
	var focus := get_viewport().gui_get_focus_owner()
	var restore := _tabs.tabs_visible != fits and (bar.has_focus() or (focus != null and _tab_strip.is_ancestor_of(focus)))
	_tabs.tabs_visible = fits
	_tab_strip.visible = not fits
	# Two translated tab rows cost an extra 51 px. Tighten chrome gaps,
	# not the targets, so a whole settings row fits in the scroll window.
	var body := _tab_strip.get_parent() as VBoxContainer
	var tight := available.y <= 440.0
	body.add_theme_constant_override(&"separation", 4 if tight else 10)
	# A short window keeps its height for the settings: Back joins the title, and the tabs take one row if every word fits.
	var row := panel.size.x - panel.get_theme_stylebox(&"panel").get_minimum_size().x
	# Columns need not be equal: each takes its own longest word, and what is left over is shared out.
	var needs := PackedFloat32Array()
	var total := 8.0 * float(_tab_strip.get_child_count() - 1)
	for node in _tab_strip.get_children():
		var tab := node as Button
		var need := 0.0
		for word: String in tab.text.split(" "):
			need = maxf(need, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16).x)
		var pad := 0.0
		for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]:
			pad = maxf(pad, tab.get_theme_stylebox(state).get_minimum_size().x)
		needs.append(maxf(51.0, ceilf(need) + pad + 2.0))
		total += needs[-1]
	var one_row := tight and total <= row
	for i in needs.size():
		(_tab_strip.get_child(i) as Button).custom_minimum_size.x = needs[i] if one_row else 51.0
	_tab_strip.columns = _tab_strip.get_child_count() if one_row else 3
	_tab_strip.add_theme_constant_override(&"h_separation", 8 if one_row else 12)
	# C50-UI-16: Never shrink Settings tabs below 16 px.
	for node in _tab_strip.get_children():
		(node as Button).add_theme_font_size_override(&"font_size", 16)
	var home: Control = (_header as Control) if tight else (body as Control)
	if _back.get_parent() != home:
		var held := _back.has_focus()
		_back.reparent(home, false)
		# A wrapping caption has no width of its own, and a row would stand it on end.
		_back.autowrap_mode = TextServer.AUTOWRAP_OFF if tight else TextServer.AUTOWRAP_WORD_SMART
		if held:
			_back.grab_focus()
	if restore:
		_focus_current_tab()


func _sync_tab_strip(index: int) -> void:
	for node in _tab_strip.get_children():
		var tab := node as Button
		var active := tab.get_index() == index
		tab.set_pressed_no_signal(active)
		tab.theme_type_variation = &"PrimaryAction" if active else &"EditorialLink"
		if active:
			CraftThemeBridge.follow_tab(tab, _tab_strip)


func _focus_current_tab() -> void:
	if _tabs.tabs_visible:
		_tabs.get_tab_bar().grab_focus()
	elif _tabs.current_tab >= 0:
		(_tab_strip.get_child(_tabs.current_tab) as Button).grab_focus()

## A tab whose rows scroll: the Controls and Accessibility tabs outgrow the panel with their rows, and sooner in a long language.
func _scroll_tab(tabs: TabContainer, tab_name: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.name = tab_name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	# Keep numerical readouts clear of the scrollbar without shrinking row heights.
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right", 18)
	scroll.add_child(inset)
	preload("res://scripts/ui/scroll_cue.gd").attach(scroll)
	var rows := VBoxContainer.new()
	inset.add_child(rows)
	return rows

func _build_game_tab(parent: VBoxContainer) -> void:
	parent.add_theme_constant_override("separation", 14)

	_difficulty_choices.clear()
	var difficulty_row := _setting_row(parent, LocalizationManager.t("Difficulty"))
	var choices := HBoxContainer.new()
	choices.name = &"DifficultyChoices"
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choices.add_theme_constant_override(&"separation", 8)
	difficulty_row.add_child(choices)
	(difficulty_row.get_child(0) as Control).custom_minimum_size.x = 200.0  # leaves room for three whole words
	for level in SettingsManager.DIFFICULTY_NAME_KEYS.size():
		var pick := Button.new()
		var key: String = SettingsManager.DIFFICULTY_NAME_KEYS[level]
		pick.name = key.to_pascal_case()
		pick.text = LocalizationManager.t(key)
		pick.toggle_mode = true
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.custom_minimum_size = Vector2.ONE * _DIFFICULTY_SCREEN.TOUCH_HEIGHT
		CraftThemeBridge.prepare_editorial(pick)
		pick.autowrap_mode = TextServer.AUTOWRAP_OFF
		pick.alignment = HORIZONTAL_ALIGNMENT_CENTER
		pick.add_theme_font_size_override(&"font_size", 18)
		pick.pressed.connect(SettingsManager.set_difficulty.bind(level, true))
		choices.add_child(pick)
		_difficulty_choices.append(pick)
	_difficulty_hint = Label.new()
	_difficulty_hint.name = &"DifficultyPresetDetails"
	_difficulty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_difficulty_hint.add_theme_font_size_override(&"font_size", 16)
	_difficulty_hint.add_theme_color_override(&"font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	parent.add_child(_difficulty_hint)
	_sync_difficulty()

	# Auto-save
	_toggle(parent, LocalizationManager.t("Auto-save"), "autosave")

	# Hints
	_toggle(parent, LocalizationManager.t("Hints"), "hints")

	# Hardcore mode
	_toggle(parent, LocalizationManager.t("Hardcore Mode"), "hardcore")

	# Objective markers on HUD
	_toggle(parent, LocalizationManager.t("Objective Markers"), "objective_markers")

	# Trailer Mode — hides the HUD and adds a slow-mo/FOV beat at the game's
	# three "wow" moments (for recording shorts). Opt-in, off by default.
	_toggle(parent, LocalizationManager.t("Trailer Mode"), "trailer_mode")

	# GOLD MASTER v5 hooks pass: Share button on the win screen copies a
	# run summary to the clipboard (DisplayServer.clipboard_set) - works
	# on every platform Godot ships to. On, by default.
	_toggle(parent, LocalizationManager.t("Share Progress"), "share_enabled")

	# RELEASE CONVERGENCE STEP 6: anti "lost phone" - copies the live save
	# to/from the OS's own Downloads folder (no share-sheet plugin in this
	# project, see save_system.gd). Import has no confirm dialog like
	# Reset Progress below: it always backs up the current save to .bak
	# first, so an accidental import is recoverable the same way a
	# corrupt autosave already is (see save_system.gd, _save_integrity_check.gd).
	var export_btn := Button.new()
	export_btn.custom_minimum_size.y = UISFX.pulse_touch_height()
	export_btn.text = LocalizationManager.t("Export Save")
	export_btn.pressed.connect(func() -> void:
		var key := "SAVE_EXPORTED" if SaveSystem.export_save_to_file() else "SAVE_EXPORT_FAILED"
		EventBus.inventory_notice.emit(LocalizationManager.t(key)))
	parent.add_child(export_btn)

	var import_btn := Button.new()
	import_btn.custom_minimum_size.y = UISFX.pulse_touch_height()
	import_btn.text = LocalizationManager.t("Import Save")
	import_btn.pressed.connect(func() -> void:
		var key := "SAVE_IMPORTED" if SaveSystem.import_save_from_file() else "SAVE_IMPORT_FAILED"
		EventBus.inventory_notice.emit(LocalizationManager.t(key)))
	# an import swaps the whole state under a running world: only from the menu, where Continue then rebuilds it
	import_btn.disabled = not GameManager.is_menu()
	parent.add_child(import_btn)

	# TRUTH WAVE P0.3: раньше единственный способ стереть прогресс —
	# руками удалить файлы user:// на диске. Кнопка с подтверждением.
	var reset_btn := Button.new()
	reset_btn.custom_minimum_size.y = UISFX.pulse_touch_height()
	reset_btn.text = LocalizationManager.t("Reset Progress")
	ThemeProvider.style_control(reset_btn, &"danger")
	reset_btn.pressed.connect(_confirm_reset_progress)
	parent.add_child(reset_btn)

	# Language. Список строится из LocalizationManager: раньше здесь было 8
	# захардкоженных названий из 13 поддерживаемых, и порядок не совпадал с
	# индексом, который читает _dropdown — выбор прыгал на чужой язык.
	var lang_codes: Array = LocalizationManager.SUPPORTED
	var lang_names: Array = []
	for code in lang_codes:
		lang_names.append(String(LocalizationManager.LANG_NAMES.get(code, code)))
	_dropdown(parent, LocalizationManager.t("language"), "language", lang_names,
		func(idx: int) -> void:
			SettingsManager.set_language(lang_codes[idx])
	)

func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "difficulty":
		_sync_difficulty()
	# Presets change other rows while this screen is open. Reflect the applied
	# values without turning a tier's FPS recommendation into an explicit cap.
	elif key in ["fps_cap", "shadows", "textures", "effects", "graphics_tier"]:
		var select := _tabs.find_child(key.to_pascal_case() + "Select", true, false) as OptionButton
		if select != null:
			select.select(clampi(int(value), 0, maxi(0, select.item_count - 1)))
	elif key == "haptics":
		var cb := _tabs.find_child("HapticsToggle", true, false) as CheckBox
		if cb != null:
			cb.set_pressed_no_signal(bool(value))
	elif key in ["touch_sensitivity", "deadzone"]:
		var slider := _tabs.find_child(key.to_pascal_case() + "Slider", true, false) as HSlider
		if slider != null:
			slider.set_value_no_signal(float(value))
			var val_lbl := slider.get_parent().get_node_or_null("Value") as Label
			if val_lbl != null:
				val_lbl.text = "%.2f" % slider.value


func _sync_difficulty() -> void:
	if not is_instance_valid(_difficulty_hint):
		return
	var selected := _DIFFICULTY_SCREEN.selected_level()
	for i in _difficulty_choices.size():
		var active := i == selected
		var pick := _difficulty_choices[i]
		pick.set_pressed_no_signal(active)
		pick.theme_type_variation = &"PrimaryAction" if active else &"EditorialLink"
	_difficulty_hint.text = _DIFFICULTY_SCREEN.preset_details(selected)


func _build_controls_tab(parent: VBoxContainer) -> void:
	parent.add_theme_constant_override("separation", 14)

	_slider(parent, LocalizationManager.t("Sensitivity"), "sensitivity", 0.5, 2.0, 0.05,
		func(v: float) -> void: SettingsManager.set_sensitivity(v))

	_slider(parent, LocalizationManager.t("Deadzone"), "deadzone", 0.05, 0.25, 0.01,
		func(v: float) -> void: SettingsManager.set_deadzone(v))

	_dropdown(parent, LocalizationManager.t("Crouch Input"), "crouch_input",
		[LocalizationManager.t("ci_long"), LocalizationManager.t("ci_button"), LocalizationManager.t("ci_disabled")],
		func(idx: int) -> void: SettingsManager.set_crouch_input(idx))

	_slider(parent, LocalizationManager.t("HUD Opacity"), "hud_opacity", 0.5, 1.0, 0.05,
		func(v: float) -> void: SettingsManager.set_hud_opacity(v))

	var button_floor := maxf(0.8, ceilf(UiScale.min_touch() / 64.0 * 20.0) / 20.0)
	_slider(parent, LocalizationManager.t("Button Size"), "button_size", button_floor, 1.5, 0.05,
		func(v: float) -> void: SettingsManager.set_button_size(v))


	# FINAL HARDENING PASS: one-tap preset over sensitivity+deadzone+haptics
	# (SettingsManager.TOUCH_TUNING_PRESETS) - the sliders below still work
	# individually afterward, this is a shortcut, not a lock.
	_dropdown(parent, LocalizationManager.t("Touch Tuning"), "touch_tuning_preset",
		[LocalizationManager.t("tt_comfort"), LocalizationManager.t("tt_default"), LocalizationManager.t("tt_responsive")],
		func(idx: int) -> void: SettingsManager.set_touch_tuning_preset(idx))

	# GOLD MASTER v4 mobile-art pass: touch/look controls.
	_slider(parent, tr(&"OPT_LOOK"), "touch_sensitivity", 0.5, 2.0, 0.05,
		func(v: float) -> void: SettingsManager.set_touch_sensitivity(v))

	# The legacy "auto_aim" preference is migrated by SettingsManager.
	_dropdown(parent, tr(&"OPT_AIM"), "aim_assist",
		[tr(&"OPT_OFF"), tr(&"OPT_LIGHT"), tr(&"OPT_STANDARD")])
	_toggle(parent, tr(&"OPT_SPRINT"), "auto_sprint")
	_dropdown(parent, LocalizationManager.t("SET_CROSSHAIR"), "crosshair_style",
		[LocalizationManager.t("CROSSHAIR_OFF"), LocalizationManager.t("CROSSHAIR_DOT"), LocalizationManager.t("CROSSHAIR_CLASSIC")])
	_toggle(parent, tr(&"OPT_HITS"), "hitmarkers")
	_toggle(parent, LocalizationManager.t("Haptic Feedback"), "haptics")

	_toggle(parent, LocalizationManager.t("Invert Look"), "invert_look")

	# Session 23: the keyboard keys of the actions (scripts/systems/input_remap.gd), in a dialog of their own.
	var keys_button := Button.new()
	keys_button.custom_minimum_size.y = UISFX.pulse_touch_height()
	keys_button.text = LocalizationManager.t("Key Bindings")
	keys_button.pressed.connect(func() -> void: add_child(_RemapPanel.new()))
	parent.add_child(keys_button)

func _build_graphics_tab(parent: VBoxContainer) -> void:
	parent.add_theme_constant_override("separation", 14)

	var _tier_opts: Array = []
	for tier in ["opt_low", "opt_medium", "opt_high", "opt_ultra"]:
		_tier_opts.append(LocalizationManager.t(tier))
	_dropdown(parent, LocalizationManager.t("Graphics Tier"), "graphics_tier", _tier_opts,
		func(idx: int) -> void: SettingsManager.set_graphics_tier(idx))

	if get_window().mode == Window.MODE_WINDOWED and not OS.has_feature("mobile"):
		_dropdown(parent, LocalizationManager.t("Resolution"), "resolution",
			["720p", "1080p", "1440p"],
			func(idx: int) -> void: SettingsManager.set_resolution(idx))

	# GOLD MASTER v4 mobile-art pass: the mobile-relevant scale knob —
	# "Resolution" above changes the OS window, a no-op fullscreen on
	# Android; this renders at a fraction of the viewport and upscales.
	# C50-UI-04: Match ANDROID_SCALE Low floor (0.68) with 0.01 step & live sync on tier switch.
	_slider(parent, LocalizationManager.t("Render Scale"), "render_scale", 0.68 if OS.has_feature("android") else 0.5, 1.0, 0.01,
		func(v: float) -> void: SettingsManager.set_render_scale(v))
	if not EventBus.settings_changed.is_connected(_sync_render_scale_slider):
		EventBus.settings_changed.connect(_sync_render_scale_slider)

	# Daylight phone readability: persists through tier changes and reloads.
	_slider(parent, LocalizationManager.t("SETTINGS_BRIGHTNESS"), "brightness", 0.75, 1.65, 0.05,
		func(v: float) -> void: SettingsManager.set_brightness(v))

	parent.add_child(preload("res://scripts/ui/exposure_preview.gd").new())
	var guide := Label.new()
	guide.text = tr(&"OPT_RAMP")
	guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	parent.add_child(guide)
	_toggle(parent, tr(&"OPT_FPS"), "show_fps")
	_toggle(parent, LocalizationManager.t("VSync"), "vsync")

	# Under 30 FPS for 2 s the 3D scale drops to 70 %; over 45 FPS for 4 s it comes back (scripts/systems/dynamic_resolution.gd)
	_toggle(parent, LocalizationManager.t("Dynamic Resolution"), "dynamic_resolution")
	_dropdown(parent, LocalizationManager.t("FPS Cap"), "fps_cap", ["30", "60", "120"],
		func(idx: int) -> void: SettingsManager.set_fps_cap(idx))

	_dropdown(parent, LocalizationManager.t("Shadow Quality"), "shadows",
		[LocalizationManager.t("opt_low"), LocalizationManager.t("opt_medium"), LocalizationManager.t("opt_high")],
		func(idx: int) -> void: SettingsManager.set_shadow_quality(idx))

	_dropdown(parent, LocalizationManager.t("Texture Quality"), "textures",
		[LocalizationManager.t("opt_low"), LocalizationManager.t("opt_medium"), LocalizationManager.t("opt_high")],
		func(idx: int) -> void: SettingsManager.set_texture_quality(idx))

	_dropdown(parent, LocalizationManager.t("Effects Quality"), "effects",
		[LocalizationManager.t("opt_low"), LocalizationManager.t("opt_medium"), LocalizationManager.t("opt_high")],
		func(idx: int) -> void: SettingsManager.set_effects_quality(idx))

	_slider(parent, LocalizationManager.t("Draw Distance"), "draw_distance", 10.0, 100.0, 5.0,
		func(v: float) -> void: SettingsManager.set_draw_distance(v))

func _build_audio_tab(parent: VBoxContainer) -> void:
	parent.add_theme_constant_override("separation", 14)

	_slider(parent, tr("MASTER VOLUME"), "master", 0.0, 1.0, 0.05,
		func(v: float) -> void:
			SettingsManager.set_volume("Master", v)
			AtmosphereAudioRig.set_bus_gain(&"Master", v))
	_slider(parent, tr("MUSIC"), "music", 0.0, 1.0, 0.05,
		func(v: float) -> void:
			SettingsManager.set_volume("Music", v)
			AtmosphereAudioRig.set_bus_gain(&"Music", v))
	_slider(parent, tr("SFX"), "sfx", 0.0, 1.0, 0.05,
		func(v: float) -> void:
			SettingsManager.set_volume("SFX", v)
			AtmosphereAudioRig.set_bus_gain(&"SFX", v))
	_slider(parent, LocalizationManager.t("Voice Volume"), "voice", 0.0, 1.0, 0.05,
		func(v: float) -> void: SettingsManager.set_volume("Voice", v))
	# PHASE 2 (audio normal): district ambience plays on the "Ambient" bus
	# (scripts/core/audio_system.gd, district_atmosphere.gd) but had no
	# player-facing volume control at all - fixed.
	_slider(parent, LocalizationManager.t("Ambient Volume"), "ambient", 0.0, 1.0, 0.05,
		func(v: float) -> void: SettingsManager.set_volume("Ambient", v))

func _build_accessibility_tab(parent: VBoxContainer) -> void:
	parent.add_theme_constant_override("separation", 14)

	# Colorblind mode
	_dropdown(parent, LocalizationManager.t("Colorblind Mode"), "colorblind",
		[LocalizationManager.t("opt_off"), LocalizationManager.t("cb_deut"), LocalizationManager.t("cb_prot"), LocalizationManager.t("cb_trit")],
		func(idx: int) -> void: SettingsManager.set_colorblind_mode(idx))

	# Text size
	_dropdown(parent, LocalizationManager.t("Text Size"), "text_size",
		[LocalizationManager.t("ts_small"), LocalizationManager.t("ts_medium"), LocalizationManager.t("ts_large")],
		func(idx: int) -> void: SettingsManager.set_text_size(idx))

	# High contrast
	_toggle(parent, LocalizationManager.t("High Contrast"), "high_contrast")

	# Interactable things get a bright rim in range (scripts/effects/edge_highlight.gd)
	_toggle(parent, LocalizationManager.t("Edge Highlight"), "edge_highlight")

	# Arachnophobia mode
	_toggle(parent, LocalizationManager.t("Arachnophobia Mode"), "arachnophobia")


	# Reduce screen shake (vestibular) — consumed in screen_shake.gd::add_trauma
	_toggle(parent, LocalizationManager.t("Reduce Screen Shake"), "reduce_screen_shake")

	# No camera kicks: no shake, no FOV punch, no sprint blur (docs/A11Y_PLAN.md)
	_toggle(parent, LocalizationManager.t("Motion Comfort"), "reduce_camera_motion")

	# docs/GAMEFEEL_SPEC.md accessibility toggles — consumed in wow_director.gd
	# (flash/hit-stop) and toast_manager.gd/ui_button micro-motion.
	_toggle(parent, LocalizationManager.t("Reduce Flash"), "reduce_flash")
	_toggle(parent, LocalizationManager.t("Reduce Time Effects"), "reduce_time_fx")
	_toggle(parent, LocalizationManager.t("Reduce UI Motion"), "reduce_ui_motion")

	# Hearing: captions for what the Keeper says and for the sounds the game makes (scripts/ui/subtitle_manager.gd)
	_toggle(parent, LocalizationManager.t("Subtitles"), "subtitles")
	_dropdown(parent, LocalizationManager.t("Subtitle Size"), "subtitle_size",
		[LocalizationManager.t("ts_small"), LocalizationManager.t("ts_medium"), LocalizationManager.t("ts_large")])
	_dropdown(parent, LocalizationManager.t("Subtitle Background"), "subtitle_bg", ["0%", "50%", "100%"])
	_dropdown(parent, LocalizationManager.t("Subtitle Color"), "subtitle_color",
		[LocalizationManager.t("sc_white"), LocalizationManager.t("sc_yellow"), LocalizationManager.t("sc_cyan")])
	_toggle(parent, LocalizationManager.t("Sound Cues"), "sound_cues")

	# Hands and attention: the touch buttons within one thumb's reach and no hold gestures; HUD information that does not fade
	_toggle(parent, LocalizationManager.t("One-Handed Mode"), "one_handed")
	# C50-UI-26: Minimal PUBG-style HUD default (0) vs Expanded layout (1).
	_dropdown(parent, LocalizationManager.t("SETTINGS_HUD_LAYOUT"), "hud_layout",
		[LocalizationManager.t("SETTINGS_HUD_MINIMAL"), LocalizationManager.t("SETTINGS_HUD_EXPANDED")],
		func(idx: int) -> void: SettingsManager.set_hud_layout(idx))
	_toggle(parent, LocalizationManager.t("Clear Objectives"), "clear_objectives")

## Store & Privacy: the two Play-mandated doors (restore + consent) live next to
## the purchase history they belong to, not buried in the gameplay tab.
func _build_store_tab(parent: VBoxContainer) -> void:
	parent.add_theme_constant_override("separation", 14)

	var hint := Label.new()
	hint.text = LocalizationManager.t("SETTINGS_STORE_HINT")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	hint.add_theme_font_size_override("font_size", 16)
	parent.add_child(hint)

	var restore := Button.new()
	restore.name = "RestorePurchases"
	restore.text = LocalizationManager.t("SETTINGS_RESTORE")
	restore.custom_minimum_size = Vector2(0, UISFX.pulse_touch_height())
	restore.focus_mode = Control.FOCUS_ALL
	restore.pressed.connect(func() -> void:
		var started := BillingService.restore_purchases()
		var key := "SHOP_RESTORE_STARTED" if started else "SHOP_PLAY_UNAVAILABLE"
		EventBus.toast_requested.emit(LocalizationManager.t(key), "info"))
	parent.add_child(restore)

	var privacy := Button.new()
	privacy.name = "AdPrivacy"
	privacy.text = LocalizationManager.t("SETTINGS_AD_PRIVACY")
	privacy.custom_minimum_size = Vector2(0, UISFX.pulse_touch_height())
	privacy.focus_mode = Control.FOCUS_ALL
	privacy.pressed.connect(MapBonuses.open_privacy_options)
	parent.add_child(privacy)

	var note := Label.new()
	note.text = LocalizationManager.t("SETTINGS_AD_PRIVACY_HINT")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	note.add_theme_font_size_override("font_size", 16)
	parent.add_child(note)

	var policy := Button.new()
	policy.name = "PrivacyPolicy"
	policy.text = LocalizationManager.t("SETTINGS_PRIVACY_POLICY")
	policy.custom_minimum_size = Vector2(0, UISFX.pulse_touch_height())
	policy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # the Russian caption is twice as long
	policy.focus_mode = Control.FOCUS_ALL
	policy.pressed.connect(_open_privacy_modal.bind(policy))
	parent.add_child(policy)

# One baseline for the label, value and control. Draw the divider inside the
# existing row rather than adding another child to a scrolling list.
# A fractional viewport can round the visible edge of a scrolled row in by
# one pixel. The same rest-height allowance protects both scroll and press.
func _setting_row(parent: Node, label: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = UISFX.pulse_touch_height()
	row.add_theme_constant_override("separation", 16)
	row.draw.connect(func() -> void:
		row.draw_rect(Rect2(0.0, row.size.y - 1.0, row.size.x, 1.0), Color(ThemeProvider.COLOR_TEXT_DIM, 0.18)))
	parent.add_child(row)
	var caption := Label.new()
	caption.text = label
	caption.custom_minimum_size = Vector2(264, 48)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption.add_theme_font_size_override("font_size", 18)
	row.add_child(caption)
	return row

func _slider(parent: Node, label: String, key: String, min_v: float, max_v: float, step: float, callback) -> void:
	var row := _setting_row(parent, label)
	var s := HSlider.new()
	s.name = key.to_pascal_case() + "Slider"
	s.custom_minimum_size = Vector2(128, UISFX.pulse_touch_height())
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	var bus: String = {"master": "Master", "music": "Music", "sfx": "SFX", "voice": "Voice", "ambient": "Ambient"}.get(key, "")
	s.value = SettingsManager.get_volume(bus) if bus != "" else SettingsManager.get_setting(key, (min_v + max_v) / 2)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var readout := Label.new()
	readout.name = "Value"
	readout.custom_minimum_size = Vector2(80, 48)
	readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.add_theme_font_override("font", ThemeProvider.mono_font())
	readout.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	var volume := bus != ""
	var fmt := "%.0f%%" if volume else ("%.0f" if step >= 1 else "%.2f")
	var multiplier := 100.0 if volume else 1.0
	readout.text = fmt % (s.value * multiplier)
	s.value_changed.connect(func(v: float) -> void:
		readout.text = fmt % (v * multiplier)
		callback.call(v)
	)
	row.add_child(s)
	row.add_child(readout)

func _sync_render_scale_slider(key: String, value: Variant) -> void:
	if key != "render_scale" and key != "graphics_tier":
		return
	var slider := find_child("RenderScaleSlider", true, false) as HSlider
	if slider == null:
		return
	var target: float = float(SettingsManager.get_setting("render_scale", value if key == "render_scale" else 1.0))
	slider.set_value_no_signal(clampf(target, slider.min_value, slider.max_value))
	var val_lbl := slider.get_parent().get_node_or_null("Value") as Label
	if val_lbl != null:
		val_lbl.text = "%.2f" % slider.value

func _toggle(parent: Node, label: String, key: String) -> void:
	var row := _setting_row(parent, label)
	var cb := CheckBox.new()
	cb.name = key.to_pascal_case() + "Toggle"
	cb.custom_minimum_size.y = UISFX.pulse_touch_height()
	cb.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cb.layout_direction = Control.LAYOUT_DIRECTION_RTL  # the box ends its row; all of the row's right half takes the finger
	cb.button_pressed = SettingsManager.get_setting(key, false)
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cb.toggled.connect(func(pressed: bool) -> void:
		SettingsManager.set_setting(key, pressed)
	)
	# Hardcore is chosen before a run: in a running game the box is shown but cannot be changed
	cb.disabled = key == "hardcore" and not GameManager.is_menu()
	# The modal theme owns the checkbox labels, but these three toggles sit on
	# dark slate (#14181e): give every state an explicit steel (#52606b) rim.
	cb.add_theme_icon_override(&"unchecked", UnslopThemeStyler.checkbox_icon(false))
	cb.add_theme_icon_override(&"checked", UnslopThemeStyler.checkbox_icon(true))
	cb.add_theme_icon_override(&"unchecked_disabled", UnslopThemeStyler.checkbox_icon(false, true))
	cb.add_theme_icon_override(&"checked_disabled", UnslopThemeStyler.checkbox_icon(true, true))
	cb.add_theme_color_override(&"checkbox_unchecked_color", Color.WHITE)
	cb.add_theme_color_override(&"checkbox_checked_color", Color.WHITE)
	row.add_child(cb)

## Процедурное окно подтверждения (как confirm_quit.gd) —
## отдельной .tscn под это заводить не стоит, этот экран целиком в коде.
func _confirm_reset_progress() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 130
	add_child(layer)

	var dim := ColorRect.new()
	dim.color = Color(ThemeProvider.COLOR_BG_DARK, 0.78)
	dim.theme = theme
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH  # centre anchor + grow both = centred
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(520, 0)
	dim.add_child(panel)
	var unit := _LAYOUT.sheet_scale(get_viewport())
	panel.scale = Vector2.ONE * unit
	panel.resized.connect(func() -> void: panel.pivot_offset = panel.size * 0.5)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var title := Label.new()
	title.text = LocalizationManager.t("Reset Progress")
	box.add_child(title)
	UnslopThemeStyler.UIWindowFrame.apply(panel, title)

	var body := Label.new()
	body.text = LocalizationManager.t("Reset Progress Warning")
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(body)

	var yes := Button.new()
	yes.custom_minimum_size.y = UISFX.pulse_touch_height()
	ThemeProvider.style_control(yes, &"danger")
	yes.text = LocalizationManager.t("yes")
	yes.pressed.connect(func() -> void:
		SaveSystem.wipe_all_saves()
		layer.queue_free()
		UIManager.close(&"settings")
		Routes.to_menu())
	box.add_child(yes)

	var no := Button.new()
	no.custom_minimum_size.y = UISFX.pulse_touch_height()
	CraftThemeBridge.prepare_action(no, true)
	no.text = LocalizationManager.t("no")
	no.pressed.connect(func() -> void: layer.queue_free())
	box.add_child(no)
	no.grab_focus()


func _open_privacy_modal(opener: Button = null) -> void:
	if get_node_or_null("PrivacyPolicyLayer") != null:
		return
	var layer := CanvasLayer.new()
	layer.name = "PrivacyPolicyLayer"
	layer.layer = 130
	add_child(layer)

	var dim := ColorRect.new()
	dim.color = Color(ThemeProvider.COLOR_BG_DARK, 0.84)
	dim.theme = theme
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	var panel := Panel.new()
	panel.name = "PrivacyPolicyPanel"
	panel.clip_contents = true
	dim.add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var title := Label.new()
	title.text = LocalizationManager.t("SETTINGS_PRIVACY_MODAL_TITLE")
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	UnslopThemeStyler.UIWindowFrame.apply(panel, title)

	var scroll := ScrollContainer.new()
	scroll.name = "PrivacyScroll"
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)

	var body := Label.new()
	body.name = "PrivacyPolicyBody"
	body.text = LocalizationManager.t("SETTINGS_PRIVACY_MODAL_BODY")
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_theme_font_size_override("font_size", 16)
	body.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	scroll.add_child(body)

	var open_btn := Button.new()
	open_btn.name = "OpenPolicyBrowser"
	open_btn.custom_minimum_size = Vector2(0, UISFX.pulse_touch_height())
	open_btn.focus_mode = Control.FOCUS_ALL
	open_btn.text = LocalizationManager.t("SETTINGS_PRIVACY_OPEN_BROWSER")
	open_btn.pressed.connect(func() -> void: OS.shell_open(PRIVACY_POLICY_URL))
	_add_privacy_action(box, open_btn)

	var close_btn := Button.new()
	close_btn.name = "ClosePrivacyModal"
	close_btn.custom_minimum_size = Vector2(0, UISFX.pulse_touch_height())
	close_btn.focus_mode = Control.FOCUS_ALL
	CraftThemeBridge.prepare_action(close_btn, true)
	close_btn.text = LocalizationManager.t("UI_CLOSE")
	close_btn.pressed.connect(func() -> void:
		layer.queue_free()
		if is_instance_valid(opener) and opener.is_inside_tree():
			opener.grab_focus())
	_add_privacy_action(box, close_btn)

	var fit_modal := func() -> void:
		if not is_instance_valid(panel):
			return
		var unit := _LAYOUT.sheet_scale(get_viewport())
		var screen := get_viewport_rect().size
		var inset := UiScale.insets(screen)
		var available := (screen - Vector2(inset.x + inset.z, inset.y + inset.w)) / unit
		panel.scale = Vector2.ONE * unit
		var target := Vector2(minf(780.0, maxf(280.0, available.x - 32.0)), minf(520.0, maxf(220.0, available.y - 24.0)))
		panel.size = target
		panel.position = Vector2(inset.x, inset.y) + (available - target) * (0.5 * unit)
	fit_modal.call()
	var vp := get_viewport()
	vp.size_changed.connect(fit_modal)
	layer.tree_exiting.connect(func() -> void:
		if is_instance_valid(vp) and vp.size_changed.is_connected(fit_modal):
			vp.size_changed.disconnect(fit_modal), CONNECT_ONE_SHOT)
	close_btn.grab_focus()


func _add_privacy_action(box: VBoxContainer, button: Button) -> void:
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_theme_constant_override("margin_right", 22)
	pad.add_theme_constant_override("margin_top", 3)
	pad.add_theme_constant_override("margin_bottom", 3)
	box.add_child(pad)
	pad.add_child(button)
	button.resized.connect(func() -> void: button.pivot_offset = button.size * 0.5)

func _dropdown(parent: Node, label: String, key: String, options: Array, callback: Callable = Callable()) -> void:
	var row := _setting_row(parent, label)
	var ob := OptionButton.new()
	ob.name = key.to_pascal_case() + "Select"
	ob.custom_minimum_size.y = UISFX.pulse_touch_height()
	ob.add_theme_font_size_override("font_size", 18)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for opt in options:
		ob.add_item(opt)
	var current = LocalizationManager.SUPPORTED.find(LocalizationManager.current_lang) if key == "language" else SettingsManager.get_setting(key, 0)
	ob.selected = clamp(current, 0, options.size() - 1)
	ob.item_selected.connect(func(idx: int) -> void:
		if callback.is_valid():
			callback.call(idx)
		else:
			SettingsManager.set_setting(key, idx)
	)
	row.add_child(ob)
