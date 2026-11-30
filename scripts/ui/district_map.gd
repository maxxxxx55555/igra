extends Control
## North-up architectural blueprint of what Cartography has charted in this district (v2.0).
## Starts dark and grows ONLY where a lit lamp or flashlight beam showed the ground.
## Strictly zero player, monster, item, quest, lamp, or route markers; unknown space stays opaque.

const STONE := AntiSlopThemeDirector.COL_IRON_EDGE
const BUILDING_EDGE := AntiSlopThemeDirector.COL_SODIUM_KEY
const CANVAS_BG := ThemeProvider.COLOR_BG_DARK
const ZOOM_MIN: float = 0.5
const ZOOM_MAX: float = 4.0

var _canvas: Control = null
var _blank: Label = null
var _zoom: float = 1.0
var _pan: Vector2 = Vector2.ZERO
var _captions: Dictionary[String, Control] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	var bg := ColorRect.new()
	bg.color = ThemeProvider.COLOR_BG_PANEL
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 24)
	root.add_theme_constant_override("separation", 12)
	add_child(root)
	var title := Label.new()
	title.text = LocalizationManager.t("MAP_TITLE")
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	root.add_child(title)
	_captions["MAP_TITLE"] = title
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
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	root.add_child(row)
	for spec: Array in [["MAP_ZOOM_IN", func() -> void: _zoom_by(1.25)], ["MAP_ZOOM_OUT", func() -> void: _zoom_by(0.8)],
			["MAP_RESET", _reset_view], ["MAP_DISTRICTS", _open_travel], ["BTN_CLOSE", _close]]:
		var btn := Button.new()
		btn.text = LocalizationManager.t(spec[0])
		btn.custom_minimum_size = Vector2(132, 48)
		btn.pressed.connect(spec[1])
		row.add_child(btn)
		_captions[String(spec[0])] = btn
	LocalizationManager.language_changed.connect(_on_language_changed)
	visibility_changed.connect(func() -> void:
		if visible:
			_reset_view())


func _on_language_changed(_language: String) -> void:
	for key: String in _captions:
		_captions[key].set("text", LocalizationManager.t(key))


func _cells() -> Dictionary:
	var dm := get_node_or_null("/root/DistrictManager")
	return Cartography.charted_cells(String(dm.current_district)) if dm != null else {}


func _bounds(cells: Dictionary) -> Rect2:
	var rect := Rect2()
	var first := true
	for cell: Vector2i in cells:
		var r := Rect2(Vector2(cell), Vector2.ONE)
		rect = r if first else rect.merge(r)
		first = false
	return rect


func _reset_view() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	if _blank != null:
		_blank.visible = _cells().is_empty()
	if _canvas != null:
		_canvas.queue_redraw()


func _zoom_by(factor: float) -> void:
	_zoom = clampf(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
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
				_zoom_by(1.1)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_by(0.9)


func _to_canvas(cell: Vector2, bounds: Rect2, px: float) -> Vector2:
	return _canvas.size * 0.5 + _pan + (cell - bounds.get_center()) * px


func _draw_canvas() -> void:
	var sheet := Rect2(Vector2.ZERO, _canvas.size)
	_canvas.draw_rect(sheet, CANVAS_BG)

	# Quiet dark architectural blueprint grid
	var grid_col := Color(ThemeProvider.COLOR_BORDER, 0.14)
	var step_px: float = 48.0
	var gx: float = step_px
	while gx < sheet.size.x:
		_canvas.draw_line(Vector2(gx, 0.0), Vector2(gx, sheet.size.y), grid_col, 1.0)
		gx += step_px
	var gy: float = step_px
	while gy < sheet.size.y:
		_canvas.draw_line(Vector2(0.0, gy), Vector2(sheet.size.x, gy), grid_col, 1.0)
		gy += step_px

	# Crisp top-right North compass mark (uses valid ThemeProvider.heading_font() — zero compile error!)
	var comp := Vector2(sheet.size.x - 28.0, 26.0)
	var arrow := PackedVector2Array([comp + Vector2(0.0, -10.0), comp + Vector2(5.0, 0.0), comp + Vector2(-5.0, 0.0)])
	_canvas.draw_colored_polygon(arrow, ThemeProvider.COLOR_AMBER)
	var font: Font = ThemeProvider.heading_font()
	if font != null:
		_canvas.draw_string(font, comp + Vector2(-5.0, 14.0), "N", HORIZONTAL_ALIGNMENT_LEFT, 16.0, 12, ThemeProvider.COLOR_AMBER)

	var cells := _cells()
	if cells.is_empty():
		_canvas.draw_rect(sheet.grow(-0.5), Color(ThemeProvider.COLOR_BORDER, 0.45), false, 1.0)
		return

	var bounds := _bounds(cells)
	var px: float = minf(_canvas.size.x / maxf(bounds.size.x + 4.0, 1.0), _canvas.size.y / maxf(bounds.size.y + 4.0, 1.0)) * _zoom
	var sb := get_tree().get_first_node_in_group(&"street_builder") as StreetBuilder
	var streets: Array[Rect2] = []
	if sb != null:
		streets = sb.road_footprints()
	var skyline := get_tree().get_first_node_in_group(&"city_skyline") as CitySkyline
	var paving := {}

	for cell: Vector2i in cells:
		var at := _to_canvas(Vector2(cell), bounds, px)
		_canvas.draw_circle(at + Vector2(px * 0.5, px * 0.5), px * 0.88, Color(ThemeProvider.COLOR_SODIUM, 0.045))

	for cell: Vector2i in cells:
		var local := (Vector2(cell) + Vector2(0.5, 0.5)) * Cartography.CELL
		for street: Rect2 in streets:
			if street.has_point(local):
				paving[cell] = true
				break
		var at := _to_canvas(Vector2(cell), bounds, px)
		var fill_col: Color = STONE if paving.has(cell) else ThemeProvider.COLOR_IRON
		_canvas.draw_rect(Rect2(at, Vector2(px + 0.5, px + 0.5)), fill_col)

	for cell: Vector2i in cells:
		var at := _to_canvas(Vector2(cell), bounds, px)
		for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + side
			var edge := BUILDING_EDGE
			var lw: float = 2.0
			if cells.has(next):
				if not paving.has(cell) or paving.has(next):
					continue
				edge = Color(ThemeProvider.COLOR_BORDER, 0.60)
				lw = 1.0
			elif sb == null or not _is_building(sb, skyline, next):
				continue
			var a := at + Vector2(maxi(side.x, 0), maxi(side.y, 0)) * px
			var b := a + (Vector2(0, px) if side.x != 0 else Vector2(px, 0))
			_canvas.draw_line(a, b, edge, lw)

	_canvas.draw_rect(sheet.grow(-0.5), Color(ThemeProvider.COLOR_BORDER, 0.45), false, 1.0)
	var b_len: float = 14.0
	for cx in [0.0, sheet.size.x]:
		for cy in [0.0, sheet.size.y]:
			var sx: float = 1.0 if cx < 1.0 else -1.0
			var sy: float = 1.0 if cy < 1.0 else -1.0
			_canvas.draw_line(Vector2(cx + sx * 2.0, cy + sy * 2.0), Vector2(cx + sx * b_len, cy + sy * 2.0), ThemeProvider.COLOR_AMBER, 2.0)
			_canvas.draw_line(Vector2(cx + sx * 2.0, cy + sy * 2.0), Vector2(cx + sx * 2.0, cy + sy * b_len), ThemeProvider.COLOR_AMBER, 2.0)


func _is_building(sb: Node3D, skyline: CitySkyline, cell: Vector2i) -> bool:
	if skyline != null and skyline.has_footprints():
		var local := (Vector2(cell) + Vector2(0.5, 0.5)) * Cartography.CELL
		var world := sb.to_global(Vector3(local.x, 0.0, local.y))
		var point := skyline.to_local(world)
		return skyline.occupies_local(Vector2(point.x, point.z))
	return is_block(sb, cell)


static func is_block(sb: Node, cell: Vector2i) -> bool:
	var at := (Vector2(cell) + Vector2(0.5, 0.5)) * Cartography.CELL
	return maxf(absf(at.x), absf(at.y)) > 1.5 * float(sb.get("grid_spacing")) + CitySkyline.RING_GAP


func _open_travel() -> void:
	UIManager.close(&"district_map")
	UIManager.open(&"city_map")


func _close() -> void:
	UIManager.close(&"district_map")
