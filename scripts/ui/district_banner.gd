extends Control

var _label: Label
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
	strip.border_width_bottom = 2
	strip.content_margin_left = 28
	strip.content_margin_right = 28
	_label.add_theme_stylebox_override("normal", strip)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)  # brass
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	set_process(true)
	show()

func _layout(_lang: Variant = null) -> void:
	if _district == &"":
		return
	_label.text = LocalizationManager.name_for("DISTRICT_NAME_", _district, String(_district))
	var vp := get_viewport_rect().size
	var inset := UiScale.insets(vp)
	var width := minf(540.0, maxf(1.0, vp.x - inset.x - inset.z - 32.0))
	offset_left = (inset.x - inset.z - width) * 0.5
	offset_right = offset_left + width
	offset_top = inset.y + 110.0
	offset_bottom = offset_top + 56.0

func _process(delta: float) -> void:
	_t += delta
	if _t >= 3.5:
		set_process(false)
		hide()
