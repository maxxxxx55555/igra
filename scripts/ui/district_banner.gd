extends Control

var _label: Label
var _stage: Label
var _reduced := false
var _hud_visible := true
var _viewport: Viewport
var _t: float = 0.0
var _district: StringName

func _ready() -> void:
	add_to_group(&"district_banner")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	grow_horizontal = Control.GROW_DIRECTION_BOTH

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.clip_text = true
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color(ThemeProvider.COLOR_BG_DARK, 0.96)
	strip.border_color = ThemeProvider.COLOR_SODIUM
	strip.border_width_bottom = 1
	strip.content_margin_left = 28
	strip.content_margin_right = 28
	_label.add_theme_stylebox_override("normal", strip)
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	_label.add_theme_font_override("font", ThemeProvider.heading_font())
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage = Label.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	var backing := StyleBoxFlat.new()
	backing.bg_color = strip.bg_color
	_stage.add_theme_stylebox_override("normal", backing)
	add_child(_stage)
	_stage.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	EventBus.district_entered.connect(_on_district)
	EventBus.district_restored.connect(_on_restored)
	EventBus.hud_visibility_changed.connect(_on_hud_visibility)
	LocalizationManager.language_changed.connect(_layout)
	_viewport = get_viewport()
	_viewport.size_changed.connect(_layout)
	hide()
	set_process(false)

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	if is_instance_valid(EventBus):
		if EventBus.district_restored.is_connected(_on_restored):
			EventBus.district_restored.disconnect(_on_restored)
		if EventBus.hud_visibility_changed.is_connected(_on_hud_visibility):
			EventBus.hud_visibility_changed.disconnect(_on_hud_visibility)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_layout):
		LocalizationManager.language_changed.disconnect(_layout)
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(_layout):
		_viewport.size_changed.disconnect(_layout)

func _on_hud_visibility(shown: bool) -> void:
	_hud_visible = shown
	if not shown:
		hide()
		set_process(false)

func _on_restored(id: StringName, _stage_index: int) -> void:
	_on_district(id)

func _on_district(id: StringName) -> void:
	if not _hud_visible or UIManager.is_hud_blocked() or SettingsManager.get_setting("trailer_mode", false):
		return
	_district = id
	_layout()
	_t = 0.0
	_reduced = SettingsManager.get_setting("reduce_ui_motion", false)
	modulate.a = 1.0 if _reduced else 0.0
	_stage.modulate.a = modulate.a
	set_process(true)
	show()

func _layout(_lang: Variant = null) -> void:
	if _district == &"":
		return
	_label.text = LocalizationManager.name_for("DISTRICT_NAME_", _district, String(_district))
	var stage := clampi(PowerGrid.get_stage(_district), 0, 3)
	_stage.text = I18nSync.t(["MAP_STAGE_0", "MAP_STAGE_1", "MAP_STAGE_2", "MAP_STAGE_3"][stage])
	var vp := get_viewport_rect().size
	var inset := UiScale.insets(vp)
	var safe_width := vp.x - inset.x - inset.z
	var width := minf(540.0, maxf(safe_width * 0.44, safe_width - 520.0))
	_label.add_theme_font_size_override("font_size", 24 if width < 400.0 else 32)
	offset_left = (inset.x - inset.z - width) * 0.5
	offset_right = offset_left + width
	# Enemy readouts end at 144 and the toast stack starts at 240.
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var line := roundi(15.0 * unit)
	_stage.add_theme_font_size_override("font_size", line)
	_stage.offset_top = -line - 10.0
	_label.offset_bottom = _stage.offset_top
	offset_top = inset.y + 150.0
	offset_bottom = offset_top + 50.0 + line + 10.0

func _process(delta: float) -> void:
	# One message at a time in this corner of the eye: a notice hides the name, and the name comes back after it.
	if get_tree().get_nodes_in_group(&"hud_notice").any(func(card: Control) -> bool: return card.is_visible_in_tree()):
		modulate.a = 0.0
		_t = 0.0 if _t < 1.2 else 3.5
		return
	_t += delta
	if _reduced:
		modulate.a = 1.0
	else:
		_stage.modulate.a = smoothstep(0.24, 0.58, _t)
		modulate.a = smoothstep(0.0, 0.32, _t) * (1.0 - smoothstep(2.9, 3.5, _t))
	if _t >= 3.5:
		set_process(false)
		hide()
