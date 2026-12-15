extends Control

var _label: Label
var _stage: Label
var _reduced := false
var _viewport: Viewport
var _t: float = 0.0
var _district: StringName

func _ready() -> void:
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
	strip.bg_color = Color(UnslopThemeStyler.SLATE, 0.94)
	strip.border_color = ThemeProvider.COLOR_SODIUM
	strip.border_width_bottom = 1
	strip.content_margin_left = 28
	strip.content_margin_right = 28
	_label.add_theme_stylebox_override("normal", strip)
	_label.add_theme_font_size_override("font_size", 28)
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	_label.add_theme_font_override("font", ThemeProvider.heading_font())
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.offset_bottom = -26
	_stage = Label.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_theme_font_size_override("font_size", 16)
	_stage.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	var backing := StyleBoxFlat.new()
	backing.bg_color = UnslopThemeStyler.SLATE
	_stage.add_theme_stylebox_override("normal", backing)
	add_child(_stage)
	_stage.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_stage.offset_top = -26
	EventBus.district_entered.connect(_on_district)
	LocalizationManager.language_changed.connect(_layout)
	_viewport = get_viewport()
	_viewport.size_changed.connect(_layout)
	hide()
	set_process(false)

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_layout):
		LocalizationManager.language_changed.disconnect(_layout)
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(_layout):
		_viewport.size_changed.disconnect(_layout)

func _on_district(id: StringName) -> void:
	_district = id
	_layout()
	_t = 0.0
	_reduced = SettingsManager.get_setting("reduce_ui_motion", false)
	modulate.a = 1.0 if _reduced else 0.0
	set_process(true)
	show()

func _layout(_lang: Variant = null) -> void:
	if _district == &"":
		return
	_label.text = LocalizationManager.name_for("DISTRICT_NAME_", _district, String(_district))
	var stage := clampi(PowerGrid.get_stage(_district), 0, 3)
	_stage.text = LocalizationManager.t(["MAP_STAGE_0", "MAP_STAGE_1", "MAP_STAGE_2", "MAP_STAGE_3"][stage])
	var vp := get_viewport_rect().size
	var inset := UiScale.insets(vp)
	var width := minf(540.0, maxf(1.0, vp.x - inset.x - inset.z - 32.0))
	offset_left = (inset.x - inset.z - width) * 0.5
	offset_right = offset_left + width
	offset_top = inset.y + 94.0
	offset_bottom = offset_top + 72.0

func _process(delta: float) -> void:
	_t += delta
	if not _reduced:
		modulate.a = smoothstep(0.0, 0.32, _t) * (1.0 - smoothstep(2.9, 3.5, _t))
	if _t >= 3.5:
		set_process(false)
		hide()
