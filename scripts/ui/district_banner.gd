extends Control

var _label: Label
var _t: float = 0.0
var _district: StringName
var _viewport: Viewport
var _show: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	offset_top = 110
	offset_bottom = 166
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	EventBus.district_entered.connect(_on_district)
	LocalizationManager.language_changed.connect(_refresh)
	_viewport = get_viewport()
	_viewport.size_changed.connect(_refresh)
	visible = false

func _on_district(id: StringName) -> void:
	_district = id
	_refresh()
	_t = 0.0
	_show = true
	visible = true

func _refresh(_lang: String = "") -> void:
	if _district == &"":
		return
	_label.text = LocalizationManager.name_for("DISTRICT_NAME_", _district, String(_district))
	var vp := get_viewport_rect().size
	var inset := UiScale.insets(vp)
	var width := minf(480.0, vp.x - 2.0 * maxf(inset.x, inset.z))
	offset_top = 110.0 + inset.y
	offset_bottom = offset_top + 56.0
	offset_left = -width * 0.5
	offset_right = width * 0.5


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_refresh):
		LocalizationManager.language_changed.disconnect(_refresh)
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(_refresh):
		_viewport.size_changed.disconnect(_refresh)


func _process(delta: float) -> void:
	if not _show:
		return
	_t += delta
	if _t > 3.5:
		_show = false
		visible = false
