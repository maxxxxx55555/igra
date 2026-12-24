extends Control
## The name of the district, set over the street like a title card: a soft dark veil instead of a box, wide-set
## heading letters, an amber rule that draws outward and the restoration stage in small amber under it.

const _SHOW_SEC: float = 3.5
const _SLIDE_PX: float = 10.0
const _NAME_H: float = 50.0
const _NAME_FONT: int = 32
const _NAME_FONT_PHONE: int = 38
const _NAME_FONT_NARROW: int = 24
const _TRACKING_PX: int = 3

static var _veil: GradientTexture2D

var _label: Label
var _stage: Label
var _reduced := false
var _hud_visible := true
var _viewport: Viewport
var _t: float = 0.0
var _district: StringName
var _name_font: FontVariation
var _top: float = 0.0
var _height: float = 0.0
var _rule_y: float = 0.0
var _rule: float = 1.0
var _restored := 0
var _saved := false
var _recent_xp := 0
var _xp := 0
var _xp_frame := -1
var _waited := 0.0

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
	var margins := StyleBoxEmpty.new()
	margins.content_margin_left = 28
	margins.content_margin_right = 28
	_label.add_theme_stylebox_override("normal", margins)
	_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	_name_font = FontVariation.new()
	_name_font.base_font = ThemeProvider.heading_font()
	_name_font.spacing_glyph = _TRACKING_PX
	_label.add_theme_font_override("font", _name_font)
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage = Label.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	add_child(_stage)
	_stage.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	EventBus.district_entered.connect(_on_district)
	EventBus.district_restored.connect(_on_restored)
	EventBus.district_stage_changed.connect(_begin_stage)
	XpManager.xp_gained.connect(_on_xp)
	SaveSystem.district_checkpoint.connect(_on_checkpoint)
	EventBus.hud_visibility_changed.connect(_on_hud_visibility)
	LocalizationManager.language_changed.connect(_layout)
	_viewport = get_viewport()
	_viewport.size_changed.connect(_layout)
	hide()
	set_process(false)

func _exit_tree() -> void:
	if is_instance_valid(XpManager) and XpManager.xp_gained.is_connected(_on_xp):
		XpManager.xp_gained.disconnect(_on_xp)
	if is_instance_valid(SaveSystem) and SaveSystem.district_checkpoint.is_connected(_on_checkpoint):
		SaveSystem.district_checkpoint.disconnect(_on_checkpoint)
	if is_instance_valid(EventBus) and EventBus.district_entered.is_connected(_on_district):
		EventBus.district_entered.disconnect(_on_district)
	if is_instance_valid(EventBus):
		if EventBus.district_stage_changed.is_connected(_begin_stage):
			EventBus.district_stage_changed.disconnect(_begin_stage)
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

# XpManager applies boosts and caps synchronously before this scene's listener.
func _begin_stage(_id: StringName, stage: int) -> void:
	_recent_xp = 0
	_xp_frame = Engine.get_process_frames() if stage == DistrictData.Stage.FULL else -1


func _on_xp(amount: int) -> void:
	if _xp_frame == Engine.get_process_frames():
		_recent_xp += amount


func _on_checkpoint(id: StringName, saved: bool) -> void:
	if _restored > 0 and _district == id and visible:
		_saved = saved
		_layout()


func _on_restored(id: StringName, stage: int) -> void:
	if stage != DistrictData.Stage.FULL or PowerGrid.get_stage(id) != stage:
		return
	var count := 0
	for district in PowerGrid.all_districts():
		if district.stage == DistrictData.Stage.FULL:
			count += 1
	_on_district(id, count)


func _on_district(id: StringName, restored := 0) -> void:
	if not _hud_visible or UIManager.is_hud_blocked() or SettingsManager.get_setting("trailer_mode", false):
		return
	_district = id
	_restored = restored
	_saved = false
	_waited = 0.0
	_xp = _recent_xp if _xp_frame == Engine.get_process_frames() else 0
	_layout()
	_t = 0.0
	_reduced = SettingsManager.get_setting("reduce_ui_motion", false)
	modulate.a = 1.0 if _reduced else 0.0
	_stage.modulate.a = modulate.a
	_rule = 1.0 if _reduced else 0.0
	_slide(0.0 if _reduced else -_SLIDE_PX)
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
	var compact := vp.y < 540.0
	var width := clampf(safe_width - 504.0, 196.0, 540.0)
	_name_font.spacing_glyph = 1 if width < 360 else _TRACKING_PX
	if _restored > 0:
		_label.text = tr(&"GRID_LIT")
		var parts := PackedStringArray(["%d/%d" % [_restored, PowerGrid.total_count()]])
		if _xp > 0:
			parts.append(tr(&"GRID_XP") % _xp)
		if _saved:
			parts.append(tr(&"GRID_SAVED"))
		_stage.text = " · ".join(parts)
	offset_left = (inset.x - inset.z - width) * 0.5
	offset_right = offset_left + width
	# Enemy readouts end at 144 and the toast stack starts at 240.
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	_label.add_theme_font_size_override("font_size", _name_size(width - 56.0, _NAME_FONT if unit < 1.5 else _NAME_FONT_PHONE))
	var line := maxi(15, ceili(11.0 * unit))
	var font := _stage.get_theme_font("font")
	while line > 12 and font.get_string_size(_stage.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line).x > width:
		line -= 1
	_stage.add_theme_font_size_override("font_size", line)
	_stage.offset_top = -line - 10.0
	_label.offset_bottom = _stage.offset_top
	_rule_y = 36.0 if compact else _NAME_H
	_height = _rule_y + line + 10.0
	_top = inset.y + (24.0 if compact else minf(150.0, vp.y * 0.5 - _height - 44.0))
	_slide(0.0)
	queue_redraw()

## The widest letters that still fit the line: a long name gives up size before it is cut.
func _name_size(room: float, px: int) -> int:
	var minimum := 16 if room < 300.0 else _NAME_FONT_NARROW
	while px > minimum and _name_font.get_string_size(_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > room:
		px -= 2
	return px

func _slide(by: float) -> void:
	offset_top = _top + by
	offset_bottom = _top + by + _height

func _draw() -> void:
	if _veil == null:
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		fade.colors = PackedColorArray([Color(0, 0, 0, 0.86), Color(0, 0, 0, 0.66), Color(0, 0, 0, 0.0)])
		_veil = GradientTexture2D.new()
		_veil.gradient = fade
		_veil.width = 128
		_veil.height = 64
		_veil.fill = GradientTexture2D.FILL_RADIAL
		_veil.fill_from = Vector2(0.5, 0.5)
		_veil.fill_to = Vector2(1.0, 0.5)
	draw_texture_rect(_veil, Rect2(Vector2.ZERO, size).grow_individual(size.x * 0.08, 14.0, size.x * 0.08, 12.0), false)
	var reach := size.x * 0.32 * _rule
	if reach < 1.0:
		return
	var centre := Vector2(size.x * 0.5, _rule_y + 0.5)
	var lit := ThemeProvider.COLOR_SODIUM
	if _restored > 0:
		var total := PowerGrid.total_count()
		var spacing := minf(14.0, size.x * 0.6 / maxf(1.0, total))
		for i in total:
			var x := (i - (total - 1) * 0.5) * spacing
			if absf(x) <= reach:
				draw_circle(centre + Vector2(x, 0), 3.0 if i < _restored else 2.0, lit if i < _restored else ThemeProvider.COLOR_TEXT_DIM)
		return
	var gone := Color(lit, 0.0)
	draw_polyline_colors(PackedVector2Array([centre - Vector2(reach, 0), centre, centre + Vector2(reach, 0)]), PackedColorArray([gone, lit, gone]), 2.0)

func _process(delta: float) -> void:
	# One message at a time in this corner of the eye: a notice hides the name, and the name comes back after it.
	var hint := TutorialSystem.hint_rect()
	var busy := hint.has_area() and get_global_rect().grow(_SLIDE_PX).intersects(hint)
	for card: Control in get_tree().get_nodes_in_group(&"hud_notice"):
		if card.is_visible_in_tree() and get_global_rect().grow(_SLIDE_PX).intersects(card.get_global_rect()):
			busy = true
			break
	if busy:
		modulate.a = 0.0
		_waited += delta
		if _waited >= 6.0:
			set_process(false)
			hide()
		return
	_t += delta
	if _reduced:
		modulate.a = 1.0
	else:
		_stage.modulate.a = smoothstep(0.30, 0.66, _t)
		modulate.a = smoothstep(0.0, 0.32, _t) * (1.0 - smoothstep(2.9, _SHOW_SEC, _t))
		var arrive := 1.0 - clampf(_t / 0.42, 0.0, 1.0)
		_slide(-_SLIDE_PX * (arrive * arrive * arrive + 0.6 * smoothstep(2.9, _SHOW_SEC, _t)))
		var drawn := smoothstep(0.10, 0.62, _t)
		if drawn != _rule:
			_rule = drawn
			queue_redraw()
	if _t >= _SHOW_SEC:
		set_process(false)
		hide()
