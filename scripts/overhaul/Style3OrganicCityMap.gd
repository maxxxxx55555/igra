class_name Style3OrganicCityMap
extends RefCounted

## Municipal atlas. District indices also drive the transparent inspection buttons.

const COL_BG: Color = Color("#091017")
const COL_RIVER: Color = Color("#0d1e2b")
const COL_RIVER_EDGE: Color = Color("#1e394a")
const COL_ARTERIAL: Color = Color("#162634")
const COL_RAIL: Color = Color("#344754")
const COL_BRIDGE: Color = Color("#4c616f")
const COL_CABLE_LOCKED: Color = Color("#4d5a63")
const COL_CABLE_AMBER: Color = Color("#d99b38")
const COL_CABLE_CORE: Color = Color("#f0c46c")
const COL_AMBER: Color = Color("#d99b38")
const COL_GOLD_CORE: Color = Color("#f0c46c")
const COL_PLATE_BG: Color = Color("#0d151d")
const COL_PLATE_BORDER: Color = Color("#283744")
const COL_PERCENT := Color("#748694")
const COL_IVORY: Color = Color("#e6dfd1")

# Synchronized 1:1 with Wave2ProgressionMap.CITY_NODE_UV
const COORDS: Array[Vector2] = [
	Vector2(0.10, 0.19),
	Vector2(0.22, 0.43),
	Vector2(0.105, 0.73),
	Vector2(0.36, 0.16),
	Vector2(0.425, 0.46),
	Vector2(0.315, 0.77),
	Vector2(0.53, 0.69),
	Vector2(0.605, 0.19),
	Vector2(0.735, 0.38),
	Vector2(0.735, 0.76),
	Vector2(0.90, 0.55),
]

# Municipal feeder graph across the 11 districts
const GRID_EDGES: Array[Array] = [
	[0, 1], [0, 3],
	[1, 2], [1, 4],
	[2, 5],
	[3, 4], [3, 7],
	[4, 6], [4, 7],
	[5, 6],
	[6, 8], [6, 9],
	[7, 8],
	[8, 10],
	[9, 10],
]


## Font sizes are local canvas units. The window stretch and the item's
## accumulated canvas transform both contribute to the final pixel height.
static func _paint_scale(canvas: CanvasItem) -> float:
	var stretch := preload("res://scripts/ui/hud_touch_layout.gd").pixel_ratio(canvas.get_viewport())
	var physical := stretch * canvas.get_global_transform_with_canvas().y.length()
	var button := canvas as BaseButton
	if button == null:
		button = canvas.get_parent() as BaseButton
	if button != null:
		# The shared focus/press animation replaces local scale. Measure from
		# rest, then reserve its smallest real painted frame, even mid-hover.
		physical *= UISFX.PRESS_SCALE / maxf(absf(button.scale.y), 0.01)
	return maxf(physical, 0.01)


static func font_px(canvas: CanvasItem, design_px: int) -> int:
	# C50-UI-10 / C50-UI-14: Guarantee true physical >= 16 px for labels/titles (design >= 14), keep margin ticks crisp.
	var min_phys := 16.0 if design_px >= 14 else 10.0
	return maxi(design_px, ceili(min_phys / _paint_scale(canvas)))


static func touch_px(button: BaseButton) -> float:
	return maxf(UiScale.min_touch(), ceilf(48.0 / _paint_scale(button)))


static func fit_font(control: Control, design_px: int) -> void:
	var pixels := font_px(control, design_px)
	if control.get_theme_font_size(&"font_size") != pixels:
		control.add_theme_font_size_override(&"font_size", pixels)


## Draw the shared survey in print units: its 10-unit margin coordinates
## stay readable, but the grid still occupies exactly the same canvas area.
static func draw_survey(canvas: CanvasItem, rect: Rect2, mono: Font) -> void:
	var unit := font_px(canvas, 10) / 10.0
	if unit != 1.0:
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * unit)
	OrganicCityMapRenderer.survey_sheet(canvas, Rect2(rect.position / unit, rect.size / unit), mono)
	if unit != 1.0:
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The shared blueprint prints its north glyph at 13 units. Normalize its
## drawing space and pan together so the player/world projection is unchanged.
static func draw_blueprint(chart: ProgressiveBlueprint, canvas: Control, rect: Rect2, bounds: Rect2, zoom: float, pan: Vector2, pose: Vector3) -> void:
	var unit := font_px(canvas, 13) / 13.0
	if unit != 1.0:
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * unit)
	chart.draw(canvas, Rect2(rect.position / unit, rect.size / unit), bounds, zoom, pan / unit, pose)
	if unit != 1.0:
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func get_legend(is_city_tab: bool) -> String:
	return I18nSync.t("MAP_LEGEND_CITY" if is_city_tab else "MAP_LEGEND_DISTRICT")


static func draw_compass_minimap_chrome(canvas: CanvasItem, center: Vector2, radius: float, _font: Font) -> void:
	if canvas == null or radius < 16.0:
		return
	var key := Vector3(center.x, center.y, radius)
	if _chrome_points.is_empty() or not _chrome_key.is_equal_approx(key):
		_chrome_key = key
		_build_compass_chrome(center, radius)
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), _chrome_order, _chrome_points, _chrome_inks)


static var _chrome_key := Vector3.INF
static var _chrome_points := PackedVector2Array()
static var _chrome_inks := PackedColorArray()
static var _chrome_order := PackedInt32Array()
## Width of the soft edge that stands in for line antialiasing, in canvas pixels.
const _CHROME_SOFT: float = 0.9

## A steel bezel lit from the upper left, its two dark grooves and twelve graduations in one array: drawn one by one they cost the HUD a
## draw call per ring and per change of width, on every frame the radar turns.
static func _build_compass_chrome(center: Vector2, radius: float) -> void:
	_chrome_points.clear()
	_chrome_inks.clear()
	_chrome_order.clear()
	var brass := ThemeProvider.COLOR_SODIUM
	_chrome_ring(center, radius - 1.5, 0.0, TAU, 96, Color(0.012, 0.018, 0.024, 0.92), 7.0)
	for i in 96:
		var a := Vector2.from_angle(TAU * i / 96.0)
		var b := Vector2.from_angle(TAU * (i + 1) / 96.0)
		var lamp := clampf(0.5 - 0.5 * a.dot(Vector2(0.55, 0.84)), 0.0, 1.0)
		_chrome_strip(center + a * radius, center + b * radius, a, b, Color(0.20, 0.23, 0.26).lerp(Color(0.86, 0.90, 0.93), lamp * lamp), 2.4)
	for step in 12:
		var unit := Vector2.UP.rotated(step * TAU / 12.0)
		var major := step % 3 == 0
		var ink := brass if step == 0 else Color(COL_IVORY, 0.75 if major else 0.38)
		_chrome_strip(center + unit * (radius - (9 if major else 6)), center + unit * (radius - 3.5), unit.orthogonal(), unit.orthogonal(), ink, 1.8 if major else 1.0)


static func _chrome_ring(center: Vector2, radius: float, from: float, to: float, steps: int, ink: Color, width: float) -> void:
	for i in steps:
		var a := Vector2.from_angle(lerpf(from, to, float(i) / steps))
		var b := Vector2.from_angle(lerpf(from, to, float(i + 1) / steps))
		_chrome_strip(center + a * radius, center + b * radius, a, b, ink, width)


## A soft-edged band from `a` to `b`; `na` and `nb` point across it at either end.
static func _chrome_strip(a: Vector2, b: Vector2, na: Vector2, nb: Vector2, ink: Color, width: float) -> void:
	var core := maxf(0.0, width * 0.5 - _CHROME_SOFT * 0.5)
	var first := _chrome_points.size()
	for row: float in [-core - _CHROME_SOFT, -core, core, core + _CHROME_SOFT]:
		var shade := ink if absf(row) <= core else Color(ink, 0.0)
		_chrome_points.append_array(PackedVector2Array([a + na * row, b + nb * row]))
		_chrome_inks.append_array(PackedColorArray([shade, shade]))
	for i in 3:
		var at := first + i * 2
		_chrome_order.append_array(PackedInt32Array([at, at + 1, at + 3, at, at + 3, at + 2]))


static var _lamp_glass: GradientTexture2D

## A single radial glaze keeps the municipal underlay visible in the centre
## and drops its outer indexes into a dark steel rebate.
static func _table_glass(canvas: CanvasItem, rect: Rect2) -> void:
	if _lamp_glass == null:
		var stops := Gradient.new()
		stops.offsets = PackedFloat32Array([0.0, 0.39, 0.72, 1.0])
		stops.colors = PackedColorArray([Color("#f2c977", 0.18), Color("#d99b38", 0.085),
			Color("#10161e", 0.08), Color("#070a0f", 0.54)])
		_lamp_glass = GradientTexture2D.new()
		_lamp_glass.width = 128
		_lamp_glass.height = 96
		_lamp_glass.fill = GradientTexture2D.FILL_RADIAL
		_lamp_glass.fill_from = Vector2(0.38, 0.34)
		_lamp_glass.fill_to = Vector2(0.97, 0.50)
		_lamp_glass.gradient = stops
	canvas.draw_texture_rect(_lamp_glass, rect, false)
	var ticks := PackedVector2Array()
	for col in range(1, 8):
		var x := rect.position.x + rect.size.x * col / 8.0
		ticks.append_array(PackedVector2Array([Vector2(x, rect.position.y + 1), Vector2(x, rect.position.y + 5),
			Vector2(x, rect.end.y - 5), Vector2(x, rect.end.y - 1)]))
	for row in range(1, 5):
		var y := rect.position.y + rect.size.y * row / 5.0
		ticks.append_array(PackedVector2Array([Vector2(rect.position.x + 1, y), Vector2(rect.position.x + 5, y),
			Vector2(rect.end.x - 5, y), Vector2(rect.end.x - 1, y)]))
	canvas.draw_multiline(ticks, Color(COL_CABLE_AMBER, 0.54), 1.0)


static func _draft_feeders(rect: Rect2) -> Array[OrganicCityMapRenderer.Feeder]:
	var network: Array[OrganicCityMapRenderer.Feeder] = []
	for edge: Array in GRID_EDGES:
		var a := int(edge[0])
		var b := int(edge[1])
		var p0 := _pt(rect, COORDS[a].x, COORDS[a].y)
		var p1 := _pt(rect, COORDS[b].x, COORDS[b].y)
		var sign_y := 1.0 if (a + b) % 2 == 0 else -1.0
		var perp := (p1 - p0).normalized().rotated(PI * 0.5)
		var mid := (p0 + p1) * 0.5 + perp * minf(p0.distance_to(p1) * 0.10, 18.0) * sign_y
		network.append(OrganicCityMapRenderer.Feeder.new(_round_corners(PackedVector2Array([p0, mid, p1]))))
	return network


# The separate travel atlas otherwise only refreshes when progression changes.
# No background redraws when it is hidden or reduced motion is enabled.
class AtlasClock extends Timer:
	func _ready() -> void:
		var sheet := get_parent() as CanvasItem
		wait_time = 1.0 / 24.0
		process_mode = Node.PROCESS_MODE_ALWAYS
		timeout.connect(sheet.queue_redraw)
		sheet.visibility_changed.connect(_sync_clock)
		EventBus.settings_changed.connect(_on_setting)
		_sync_clock()

	func _exit_tree() -> void:
		if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting):
			EventBus.settings_changed.disconnect(_on_setting)

	func _on_setting(key: String, _value: Variant) -> void:
		if key == "reduce_ui_motion":
			_sync_clock()

	func _sync_clock() -> void:
		var sheet := get_parent() as CanvasItem
		if sheet.is_visible_in_tree() and not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
			start()
		else:
			stop()
		sheet.queue_redraw()


static func _install_clock(id: int) -> void:
	if not is_instance_id_valid(id):
		return
	var sheet := instance_from_id(id) as CanvasItem
	if sheet != null and sheet.is_inside_tree() and not sheet.is_queued_for_deletion():
		sheet.add_child(AtlasClock.new(), false, Node.INTERNAL_MODE_BACK)


static func draw_city_map(
	canvas: CanvasItem,
	rect: Rect2,
	current_district_1_based: int,
	progress: Array[int],
	district_names: Array[String],
	font: Font,
	external_clock: bool = false,
	selected: int = -1,
	hovered: int = -1
) -> void:
	if canvas == null or rect.size.x < 100.0 or rect.size.y < 100.0:
		return

	if not external_clock and not canvas.has_meta(&"_brass_atlas_clock"):
		canvas.set_meta(&"_brass_atlas_clock", true)
		_install_clock.call_deferred(canvas.get_instance_id())

	var mono: Font = ThemeProvider.mono_font() if ThemeProvider != null else font

	# 1. Cartographic sector survey sheet + alphanumeric margin coordinates
	draw_survey(canvas, rect, mono)
	OrganicCityMapRenderer.drafting_ticks(canvas, rect)
	_table_glass(canvas, rect)
	var moving := not bool(SettingsManager.get_setting("reduce_ui_motion", false))
	var seconds := float(Time.get_ticks_msec()) * 0.001 if moving else 0.0

	# Only the feeder current and the selected node animate. Reuse the
	# municipal linework until the atlas is resized or its district set changes.
	var district_count := mini(COORDS.size(), progress.size())
	var street: OrganicCityMapRenderer.Ink
	if canvas.get_meta(&"_atlas_rect", Rect2()) == rect and canvas.get_meta(&"_atlas_count", 0) == district_count:
		street = canvas.get_meta(&"_atlas_streets") as OrganicCityMapRenderer.Ink
	if street == null:
		street = OrganicCityMapRenderer.Ink.new()
		_draft_streets(street, rect, district_count)
		canvas.set_meta(&"_atlas_rect", rect)
		canvas.set_meta(&"_atlas_count", district_count)
		canvas.set_meta(&"_atlas_streets", street)
		canvas.set_meta(&"_atlas_feeders", _draft_feeders(rect))
	var feeders: Array[OrganicCityMapRenderer.Feeder] = canvas.get_meta(&"_atlas_feeders")
	street.paint(canvas)

	# Print all pools together, below the wirework and nameplates. Shared radial
	# texture, no per-district sprites, lights, materials or render targets.
	for i in mini(COORDS.size(), progress.size()):
		if progress[i] < 66:
			continue
		var center := _pt(rect, COORDS[i].x, COORDS[i].y)
		var radius := 36.0 if progress[i] == 100 else 26.0
		OrganicCityMapRenderer.radial_wash(canvas, center, radius, Color(COL_AMBER, 0.29))
		OrganicCityMapRenderer.radial_wash(canvas, center, radius * 0.55, Color(COL_CABLE_CORE, 0.23))

	var wires := OrganicCityMapRenderer.Ink.new()
	# 6. Power-Grid Transmission Cables (Restored dual-pass amber glow vs Locked #4d5a63 dashed)
	for edge_index in GRID_EDGES.size():
		var a_idx := int(GRID_EDGES[edge_index][0])
		var b_idx := int(GRID_EDGES[edge_index][1])
		var pa: int = progress[a_idx] if a_idx < progress.size() else 0
		var pb: int = progress[b_idx] if b_idx < progress.size() else 0
		var cable := feeders[edge_index].points
		if mini(pa, pb) >= 66:
			# Active / restored dual-pass glowing feeder line
			wires.path(cable, Color(COL_CABLE_AMBER, 0.20), 8.0)
			wires.path(cable, COL_CABLE_AMBER, 3.0)
			wires.path(cable, COL_CABLE_CORE, 1.3)
			if moving:
				wires.current(feeders[edge_index], seconds, edge_index * 0.381966, pb > pa)
		elif mini(pa, pb) > 0:
			# Partially energized feeder line (amber + dashed core)
			wires.path(cable, Color(COL_CABLE_AMBER, 0.36), 2.2)
			OrganicCityMapRenderer.draw_dashed_polyline(wires, cable, Color(COL_CABLE_AMBER, 0.64), 1.4, 9.0, 5.0)
		else:
			# Unpowered locked feeder (#4d5a63 dashed)
			OrganicCityMapRenderer.draw_dashed_polyline(wires, cable, Color(COL_CABLE_LOCKED, 0.88), 1.8, 7.0, 5.0)

	wires.paint(canvas)

	# 7. Classical Cartographic Compass Rose (top-right inside sheet)
	var compass := Vector2(rect.end.x - 42.0, rect.position.y + 46.0)
	draw_compass_rose(canvas, compass, 17.0, mono)
	var compact := OrganicCityMapRenderer.touch_extent(canvas.get_viewport()) > 64.0
	var min_size := maxi(16, font_px(canvas, 16))
	var percent_px := maxi(16, font_px(canvas, 20 if compact else 16))
	var occupied: Array[Rect2] = [Rect2(compass - Vector2(26, 36), Vector2(52, 62))]
	for uv: Vector2 in COORDS:
		occupied.append(Rect2(_pt(rect, uv.x, uv.y) - Vector2(21, 21), Vector2(42, 42)))
	var pins := OrganicCityMapRenderer.Ink.new()
	# 8. 3-State Nodes & Non-Overlapping Dark-Slate Nameplates (ShareTechMono %)
	for i in range(mini(progress.size(), COORDS.size())):
		var idx: int = i + 1
		var c: Vector2 = _pt(rect, COORDS[i].x, COORDS[i].y)
		var pct: int = progress[i]
		var is_cleared: bool = pct == 100
		var is_cur: bool = idx == current_district_1_based
		var rim := COL_PERCENT
		if pct >= 66:
			rim = COL_GOLD_CORE
		elif pct > 0:
			rim = COL_AMBER.lerp(COL_CABLE_LOCKED, 0.32)
		var inspected := i == hovered or i == selected
		if inspected or is_cur:
			pins.disc(c, 27, Color(COL_AMBER, 0.32), true)
		if is_cur:
			pins.arc(c, 19, 0, TAU, 48, COL_GOLD_CORE, 1.6)
		if inspected:
			for quarter in 4:
				var angle := quarter * PI * 0.5
				pins.arc(c, 22, angle - 0.30, angle + 0.30, 8, COL_IVORY, 2.2)
		pins.disc(c, 16.0, COL_BG)
		pins.disc(c, 14.5, COL_GOLD_CORE if is_cleared else COL_PLATE_BG)
		pins.arc(c, 14.5, 0, TAU, 36, rim, 1.6)
		OrganicCityMapRenderer.landmark(pins, i, c, COL_BG if is_cleared else rim)
	pins.paint(canvas)
	if font == null:
		return
	for i in range(mini(progress.size(), COORDS.size())):
		var idx := i + 1
		var c := _pt(rect, COORDS[i].x, COORDS[i].y)
		var pct := progress[i]
		var is_cur := idx == current_district_1_based
		var label: String = district_names[i] if i < district_names.size() else ("D%02d" % idx)
		var sub: String = "%d%%" % pct
		var wide := rect.size.x >= 1050.0 and rect.size.y >= 320.0
		var max_w := clampf(rect.size.x * 0.18, 110.0, 224.0 if compact else 195.0)
		var font_size := maxi(min_size, 24 if compact else (18 if wide else 14))
		var text_w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		while font_size > min_size and text_w > max_w - 16.0:
			font_size -= 1
			text_w = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		# Grow the plate before ever abbreviating the district to a number.
		var plate_w := minf(ceilf(maxf(text_w + 16.0, 64.0)), rect.size.x - 16.0)
		var plate_h := maxf(48.0 if compact else (41.0 if wide else 35.0), font_size + percent_px + 5.0)
		var plate_x := clampf(c.x - plate_w * 0.5, rect.position.x + 8.0, rect.end.x - plate_w - 8.0)
		var plate_y := clampf(c.y + 26.0, rect.position.y + 8.0, rect.end.y - plate_h - 8.0)
		var plate := Rect2(Vector2(plate_x, plate_y).round(), Vector2(plate_w, plate_h))
		plate = _place_plate(plate, rect.grow(-6.0), occupied)
		if not plate.has_area():
			# UI-14: Never silently vanish a district pin/label — fall back to closest clamped slot inside sheet.
			var safe_rect := rect.grow(-4.0)
			plate = Rect2(
				Vector2(
					clampf(c.x - plate_w * 0.5, safe_rect.position.x, maxf(safe_rect.position.x, safe_rect.end.x - plate_w)),
					clampf(c.y + 18.0, safe_rect.position.y, maxf(safe_rect.position.y, safe_rect.end.y - plate_h))
				).round(),
				Vector2(plate_w, plate_h)
			)
		occupied.append(plate.grow(3.0))
		var anchor := c.clamp(plate.position, plate.end)
		var leader := (anchor - c).normalized()
		canvas.draw_line(c + leader * 22, anchor, COL_PERCENT, 1.0, true)
		var inspected := i == hovered or i == selected
		canvas.draw_rect(plate, Color("#192632") if inspected else COL_PLATE_BG)
		var border_col := COL_GOLD_CORE if is_cur or inspected else (Color(COL_AMBER, 0.72) if pct > 0 else COL_PLATE_BORDER)
		canvas.draw_rect(plate, border_col, false, 1.0)
		if inspected:
			canvas.draw_rect(Rect2(plate.position, Vector2(3.0, plate_h)), COL_GOLD_CORE)
		var name_color := COL_IVORY if inspected or is_cur or pct > 0 else Color(COL_IVORY, 0.82)
		canvas.draw_string(font, plate.position + Vector2(0, font_size + 2), label, HORIZONTAL_ALIGNMENT_CENTER, plate_w, font_size, name_color)
		canvas.draw_string(mono if mono != null else font, plate.position + Vector2(0, plate_h - 6), sub, HORIZONTAL_ALIGNMENT_CENTER, plate_w, percent_px, COL_GOLD_CORE if pct > 0 else COL_PERCENT)


static func _place_plate(preferred: Rect2, bounds: Rect2, occupied: Array[Rect2]) -> Rect2:
	for distance in range(0, ceili(bounds.size.y), 6):
		for side: int in [1, -1]:
			var candidate := preferred
			candidate.position.y += distance * side
			if not bounds.encloses(candidate):
				continue
			for offset: float in [0.0, -preferred.size.x * 0.5, preferred.size.x * 0.5]:
				candidate.position.x = clampf(preferred.position.x + offset, bounds.position.x, bounds.end.x - preferred.size.x)
				var clear := true
				for other in occupied:
					if candidate.intersects(other):
						clear = false
						break
				if clear:
					return candidate
	return Rect2()


static func _draw_railway_ties(canvas: OrganicCityMapRenderer.Ink, line: PackedVector2Array, col: Color, spacing: float, half_len: float) -> void:
	var dist_acc: float = 0.0
	for i in line.size() - 1:
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var seg: Vector2 = b - a
		var len_s: float = seg.length()
		if len_s < 0.01:
			continue
		var tangent: Vector2 = seg / len_s
		var norm: Vector2 = tangent.rotated(PI * 0.5)
		var pos: float = spacing - fmod(dist_acc, spacing)
		while pos < len_s:
			var p: Vector2 = a + tangent * pos
			canvas.line(p - norm * half_len, p + norm * half_len, col, 1.2)
			pos += spacing
		dist_acc += len_s


static func _draw_bridge(canvas: OrganicCityMapRenderer.Ink, center: Vector2, length: float, angle: float) -> void:
	var span_v: Vector2 = Vector2.from_angle(angle) * (length * 0.5)
	var w_v: Vector2 = Vector2.from_angle(angle + PI * 0.5) * 4.5
	canvas.line(center - span_v, center + span_v, COL_ARTERIAL, 7.0)
	canvas.line(center - span_v - w_v, center + span_v - w_v, COL_BRIDGE, 1.5)
	canvas.line(center - span_v + w_v, center + span_v + w_v, COL_BRIDGE, 1.5)


static func draw_compass_rose(canvas: CanvasItem, center: Vector2, radius: float, mono: Font) -> void:
	canvas.draw_circle(center, radius + 5.0, COL_PLATE_BG, true, -1.0, true)
	canvas.draw_rect(Rect2(center - Vector2(10, radius + 18), Vector2(20, 18)), COL_PLATE_BG)
	canvas.draw_arc(center, radius, 0.0, TAU, 32, Color(COL_CABLE_LOCKED, 0.65), 1.1, true)
	# N/E/S/W diamond pointers
	var dirs: Array[Vector2] = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]
	for i in 4:
		var d: Vector2 = dirs[i]
		var perp: Vector2 = d.rotated(PI * 0.5) * (radius * 0.22)
		var tip: Vector2 = center + d * radius
		var fill_tri := PackedVector2Array([center, tip, center + perp])
		canvas.draw_colored_polygon(fill_tri, COL_GOLD_CORE if i == 0 else COL_CABLE_LOCKED)
		var dim_tri := PackedVector2Array([center, tip, center - perp])
		canvas.draw_colored_polygon(dim_tri, Color(COL_AMBER, 0.45) if i == 0 else Color(COL_CABLE_LOCKED, 0.45))
	if mono != null:
		var north_size := font_px(canvas, 20 if OrganicCityMapRenderer.touch_extent(canvas.get_viewport()) > 64.0 else 12)
		canvas.draw_string(mono, center + Vector2(-10.0, -(radius + 5.0)), I18nSync.t("MAP_NORTH_MARK"), HORIZONTAL_ALIGNMENT_CENTER, 20.0, north_size, COL_GOLD_CORE)


static func _pt(r: Rect2, nx: float, ny: float) -> Vector2:
	return Vector2(r.position.x + r.size.x * nx, r.position.y + r.size.y * ny)


static func _round_corners(points: PackedVector2Array) -> PackedVector2Array:
	for _pass_idx in 3:
		var refined := PackedVector2Array([points[0]])
		for i in points.size() - 1:
			refined.append(points[i].lerp(points[i + 1], 0.24))
			refined.append(points[i].lerp(points[i + 1], 0.76))
		refined.append(points[-1])
		points = refined
	return points


static func _draft_streets(canvas: OrganicCityMapRenderer.Ink, rect: Rect2, district_count: int) -> void:
	# 2. Municipal River & Bridges
	if rect.size.x > 600:
		for index in district_count:
			var center := rect.position + COORDS[index] * rect.size
			OrganicCityMapRenderer.draw_parcels(canvas, center, index, rect)
	var river_raw := PackedVector2Array([
		_pt(rect, -0.02, 0.60),
		_pt(rect, 0.22, 0.57),
		_pt(rect, 0.49, 0.61),
		_pt(rect, 0.66, 0.52),
		_pt(rect, 0.83, 0.28),
		_pt(rect, 1.02, 0.16),
	])
	var river := _round_corners(river_raw)
	var river_w: float = clampf(minf(rect.size.x, rect.size.y) * 0.055, 14.0, 26.0)
	# Survey terraces follow the bank, widening along the floodplain.
	for bank: float in [-1.0, 1.0]:
		for band in 4:
			var terrace := PackedVector2Array()
			for j in river.size():
				var tangent := river[mini(j + 1, river.size() - 1)] - river[maxi(j - 1, 0)]
				var spread := 5.0 + band * (7.0 + 3.0 * sin(j * 0.31 + bank))
				terrace.append(river[j] + tangent.normalized().orthogonal() * bank * (river_w * 0.5 + spread))
			canvas.path(terrace, Color(COL_BRIDGE, 0.38 - band * 0.065), 1.0)
	canvas.path(river, COL_RIVER_EDGE, river_w + 2.5)
	canvas.path(river, COL_RIVER, river_w)
	# Subtle river centerline current hint
	OrganicCityMapRenderer.draw_dashed_polyline(canvas, river, Color(COL_RIVER_EDGE, 0.45), 1.0, 14.0, 10.0)

	# 3. Freight Railway Corridor passing Railway Overpass (5) & Factory Quarters (7)
	var rail_raw := PackedVector2Array([
		_pt(rect, 0.04, 0.96),
		_pt(rect, 0.315, 0.77),
		_pt(rect, 0.52, 0.48),
		_pt(rect, 0.605, 0.19),
		_pt(rect, 0.99, 0.18),
	])
	var rail := _round_corners(rail_raw)
	canvas.path(rail, COL_RAIL, 5.0)
	canvas.path(rail, COL_BG, 2.6)
	_draw_railway_ties(canvas, rail, Color(COL_RAIL, 0.82), 9.0, 4.5)

	# 4. Subtle Secondary Arterial Boulevard Ring
	for art: PackedVector2Array in [
		PackedVector2Array([_pt(rect, 0.04, 0.12), _pt(rect, 0.34, 0.46), _pt(rect, 0.68, 0.84), _pt(rect, 0.95, 0.78)]),
		PackedVector2Array([_pt(rect, 0.10, 0.88), _pt(rect, 0.48, 0.42), _pt(rect, 0.78, 0.12)]),
	]:
		canvas.path(_round_corners(art), COL_ARTERIAL, 3.0)

	# Bridges across the river at main avenue crossings
	for bridge_pt: Array in [
		[_pt(rect, 0.20, 0.58), 1.55],
		[_pt(rect, 0.50, 0.59), 1.08],
		[_pt(rect, 0.80, 0.32), 0.72],
	]:
		_draw_bridge(canvas, bridge_pt[0] as Vector2, river_w + 18.0, float(bridge_pt[1]))

	# 5. Unique Subtle District Silhouettes per District Archetype (NO Г-stamps)
	var sil_r: float = clampf(minf(rect.size.x, rect.size.y) * 0.125, 24.0, 68.0)
	for i in mini(COORDS.size(), district_count):
		var c: Vector2 = _pt(rect, COORDS[i].x, COORDS[i].y)
		# Fit the ink, not the anchor: hit regions and feeders stay registered.
		var clearance := c.y - rect.position.y - 13.0
		OrganicCityMapRenderer.draw_district_silhouette(canvas, i, c, minf(sil_r, clearance))
