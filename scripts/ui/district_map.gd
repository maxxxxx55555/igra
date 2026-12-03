extends Control
## North-up architectural blueprint of what Cartography has charted in this district (v2.0).
## Starts dark and grows ONLY where a lit lamp or flashlight beam showed the ground.
## Unknown space stays opaque. The only moving glyph is the player heading.

const STONE := AntiSlopThemeDirector.COL_IRON_EDGE
const BUILDING_EDGE := AntiSlopThemeDirector.COL_SODIUM_KEY
const CANVAS_BG := ThemeProvider.COLOR_BG_DARK
const ZOOM_MIN: float = 0.6
const ZOOM_MAX: float = 3.5

var _blueprint := ProgressiveBlueprint.new()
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
		btn.custom_minimum_size = Vector2(132, 56)
		btn.pressed.connect(spec[1])
		row.add_child(btn)
		_captions[String(spec[0])] = btn
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	visibility_changed.connect(func() -> void:
		if visible:
			_reset_view())


func _exit_tree() -> void:
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)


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


func _draw_canvas() -> void:
	var sb := get_tree().get_first_node_in_group(&"street_builder") as StreetBuilder
	var bounds := Rect2(-60, -60, 120, 120)
	if sb != null:
		for road: Rect2 in sb.road_footprints():
			bounds = bounds.merge(road)
	var player := GameManager.player as Node3D
	var pose := Vector3.INF
	if is_instance_valid(player):
		var local := player.global_position - Cartography.district_origin()
		pose = Vector3(local.x, player.global_rotation.y, local.z)
	_blueprint.draw(_canvas, Rect2(Vector2.ZERO, _canvas.size), bounds, _zoom, _pan, pose)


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
	var map := get_tree().get_first_node_in_group(&"progressive_map")
	if map != null:
		map.open_full_map(1)
	else:
		UIManager.open(&"city_map")


func _close() -> void:
	UIManager.close(&"district_map")
