extends Control
## North-up architectural survey blueprint of what Cartography has charted in this district (v2.1).
## Auto-frames the explored street sector cleanly so charted streets & walls read at architectural scale.
## Unknown space stays opaque. The only moving glyph is the player heading.

const STONE := AntiSlopThemeDirector.COL_IRON_EDGE
const BUILDING_EDGE := AntiSlopThemeDirector.COL_SODIUM_KEY
const CANVAS_BG := ThemeProvider.COLOR_BG_DARK
const ZOOM_MIN: float = 0.55
const ZOOM_MAX: float = 3.5
const DISTRICT_IDS: Array[String] = [
	"suburbs", "residential", "park", "school", "hospital", "gas_station",
	"police", "warehouses", "industrial", "substation", "power_station",
]

var _scale_label: Label
var _legend: Label
var _blueprint := ProgressiveBlueprint.new()
var _canvas: Control = null
var _blank: Label = null
var _sector_lbl: Label = null
var _zoom: float = 1.0
var _pan: Vector2 = Vector2.ZERO
var _captions: Dictionary[String, Control] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	var bg := ColorRect.new()
	bg.color = ThemeProvider.COLOR_BG_DARK
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var root := VBoxContainer.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 28)
	root.add_theme_constant_override("separation", 14)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root.add_child(header)

	var title_box := HBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 12)
	header.add_child(title_box)

	var tick := ColorRect.new()
	tick.color = ThemeProvider.COLOR_SODIUM
	tick.custom_minimum_size = Vector2(4.0, 28.0)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_box.add_child(tick)

	var title := Label.new()
	title.text = LocalizationManager.t("MAP_TITLE")
	title.add_theme_font_override("font", ThemeProvider.wordmark_font())
	title.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_HUGE)
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	title_box.add_child(title)
	_captions["MAP_TITLE"] = title

	_sector_lbl = Label.new()
	_sector_lbl.theme_type_variation = &"MonoLabel"
	_sector_lbl.add_theme_font_size_override("font_size", 16)
	_sector_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	_sector_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_sector_lbl)

	_blank = Label.new()
	_blank.text = LocalizationManager.t("MAP_BLANK")
	_blank.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	root.add_child(_blank)
	_captions["MAP_BLANK"] = _blank

	_canvas = Control.new()
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.clip_contents = true
	_canvas.draw.connect(_draw_canvas)
	_canvas.gui_input.connect(_on_canvas_input)
	root.add_child(_canvas)

	_legend = Label.new()
	_legend.text = LocalizationManager.t("MAP_LEGEND_DISTRICT")
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	_legend.add_theme_font_size_override("font_size", 16)
	_legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var strip := StyleBoxFlat.new()
	strip.bg_color = ThemeProvider.COLOR_BG_PANEL
	strip.border_color = ThemeProvider.COLOR_BORDER
	strip.border_width_top = 1
	strip.set_content_margin_all(6)
	_legend.add_theme_stylebox_override("normal", strip)
	root.add_child(_legend)
	var controls := PanelContainer.new()
	root.add_child(controls)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	controls.add_child(row)

	for spec: Array in [
		["MAP_ZOOM_IN", func() -> void: _zoom_by(1.25)],
		["MAP_ZOOM_OUT", func() -> void: _zoom_by(0.8)],
		["MAP_RESET", _reset_view],
	]:
		var btn := Button.new()
		btn.text = LocalizationManager.t(spec[0])
		CraftThemeBridge.prepare_action(btn, false)
		btn.custom_minimum_size = Vector2(80.0, maxf(48.0, UiScale.min_touch()))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.pressed.connect(spec[1])
		row.add_child(btn)
		_captions[String(spec[0])] = btn

	_scale_label = Label.new()
	_scale_label.add_theme_font_override("font", ThemeProvider.mono_font())
	_scale_label.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	_scale_label.custom_minimum_size.x = 64
	_scale_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_scale_label)
	var spacer := Control.new()
	spacer.custom_minimum_size.x = 8
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	var dist_btn := Button.new()
	dist_btn.text = LocalizationManager.t("MAP_DISTRICTS")
	dist_btn.custom_minimum_size = Vector2(120, 50)
	dist_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dist_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CraftThemeBridge.prepare_action(dist_btn, true)
	dist_btn.pressed.connect(_open_travel)
	row.add_child(dist_btn)
	_captions["MAP_DISTRICTS"] = dist_btn

	var close_btn := Button.new()
	close_btn.text = LocalizationManager.t("BTN_CLOSE")
	close_btn.custom_minimum_size = Vector2(112, 50)
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CraftThemeBridge.prepare_action(close_btn, false)
	close_btn.pressed.connect(_close)
	row.add_child(close_btn)
	_captions["BTN_CLOSE"] = close_btn

	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	EventBus.district_entered.connect(_on_district_entered)
	visibility_changed.connect(func() -> void:
		if visible:
			_reset_view())
	get_viewport().size_changed.connect(_resize_actions)
	_resize_actions()
	_reset_view()


func _resize_actions() -> void:
	var target := Style3OrganicCityMap.touch_px(_captions["BTN_CLOSE"])
	for control: Control in _captions.values():
		if control is Button:
			control.custom_minimum_size = Vector2(maxf(target, control.custom_minimum_size.x), target)
			Style3OrganicCityMap.fit_font(control, ThemeProvider.FONT_SIZE_BUTTON)
	for label: Label in [_sector_lbl, _blank, _legend, _scale_label]:
		Style3OrganicCityMap.fit_font(label, ThemeProvider.FONT_SIZE_BODY)
	Style3OrganicCityMap.fit_font(_captions["MAP_TITLE"], ThemeProvider.FONT_SIZE_HUGE)
	_canvas.queue_redraw()


func _on_district_entered(_district: StringName) -> void:
	if is_visible_in_tree():
		_reset_view()

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.disconnect(_on_district_entered)
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)


func _on_language_changed(_language: String) -> void:
	_legend.text = LocalizationManager.t("MAP_LEGEND_DISTRICT")
	for key: String in _captions:
		_captions[key].set("text", LocalizationManager.t(key))
	_update_sector_label()


func _cells() -> Dictionary:
	var dm := get_node_or_null("/root/DistrictManager")
	return Cartography.charted_cells(String(dm.current_district)) if dm != null else {}


func _update_sector_label() -> void:
	if _sector_lbl == null:
		return
	var dm := get_node_or_null("/root/DistrictManager")
	var dist_id: String = String(dm.current_district) if dm != null else "suburbs"
	var idx: int = DISTRICT_IDS.find(dist_id)
	if idx < 0:
		idx = 0
	var dist_name := LocalizationManager.name_for("DISTRICT_NAME_", DISTRICT_IDS[idx])
	_sector_lbl.text = "%s  |  %02d/11" % [dist_name, idx + 1]


func _reset_view() -> void:
	_zoom = 1.0
	_scale_label.text = "%d%%" % roundi(_zoom * 100)
	_pan = Vector2.ZERO
	_update_sector_label()
	if _blank != null:
		_blank.visible = _cells().is_empty()
		_legend.visible = true
	if _canvas != null:
		_canvas.queue_redraw()


func _zoom_by(factor: float, anchor := Vector2.INF) -> void:
	var previous := _zoom
	_zoom = clampf(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
	var offset := anchor - _canvas.size * 0.5 if anchor.is_finite() else Vector2.ZERO
	_pan = offset + (_pan - offset) * (_zoom / previous)
	_scale_label.text = "%d%%" % roundi(_zoom * 100)
	_canvas.queue_redraw()


func _on_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		_pan += (event as InputEventMouseMotion).relative
		_canvas.queue_redraw()
	elif event is InputEventScreenDrag:
		_pan += (event as InputEventScreenDrag).relative
		_canvas.queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_by(1.1, event.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_by(1.0 / 1.1, event.position)


func _draw_canvas() -> void:
	if _canvas.size.x <= 0 or _canvas.size.y <= 0:
		return
	var limit := _canvas.size * (_zoom * 0.45)
	_pan = _pan.clamp(-limit, limit)
	var cells := _cells()
	var player := GameManager.player as Node3D
	var pose := Vector3.INF
	if is_instance_valid(player):
		var local := player.global_position - Cartography.district_origin()
		pose = Vector3(local.x, player.global_rotation.y, local.z)

	var span := ProgressiveBlueprint.MIN_VIEW_SPAN
	var bounds := Rect2(-span * 0.5, -span * 0.5, span, span)
	if cells.is_empty():
		var sb := get_tree().get_first_node_in_group(&"street_builder") as StreetBuilder
		if sb != null:
			for road: Rect2 in sb.road_footprints():
				bounds = bounds.merge(road)
	bounds = ProgressiveBlueprint.survey_bounds(cells, bounds, pose)
	var sheet := Rect2(Vector2.ZERO, _canvas.size)
	Style3OrganicCityMap.draw_blueprint(_blueprint, _canvas, sheet, bounds, _zoom, _pan, pose)
	OrganicCityMapRenderer.drafting_ticks(_canvas, sheet)


static func is_block(sb: Node, cell: Vector2i) -> bool:
	var at := (Vector2(cell) + Vector2(0.5, 0.5)) * Cartography.CELL
	return maxf(absf(at.x), absf(at.y)) > 1.5 * float(sb.get("grid_spacing")) + CitySkyline.RING_GAP


func _open_travel() -> void:
	UIManager.close(&"district_map")
	var map := get_tree().get_first_node_in_group(&"progressive_map")
	if map != null:
		map.open_full_map(1)
	else:
		UIManager.open(&"city_map")


func _close() -> void:
	UIManager.close(&"district_map")
