class_name Style3OrganicCityMap
extends RefCounted

## Municipal Power-Grid Cartographic City Atlas (Tab 0 Visual / Tab 1 Engine ID)
## Zero repeated Г-stamps; real river + bridges, dashed railway, arterial roads,
## unique per-district silhouettes, dual-pass glowing #d99b38 restored feeders,
## dashed #4d5a63 locked cables, 3-state nodes, dark-slate plates with ShareTechMono %.

const COL_BG: Color = Color("#091017")
const COL_RIVER: Color = Color("#0d1e2b")
const COL_RIVER_EDGE: Color = Color("#1e394a")
const COL_ARTERIAL: Color = Color("#162634")
const COL_RAIL: Color = Color("#344754")
const COL_BRIDGE: Color = Color("#4c616f")
const COL_CABLE_LOCKED: Color = Color("#4d5a63")
const COL_CABLE_AMBER: Color = Color("#d99b38")
const COL_CABLE_CORE: Color = Color("#f0c46c")
const COL_ROAD_DIM: Color = Color("#4d5a63")
const COL_ROAD_LIT: Color = Color("#d99b38")
const COL_AMBER: Color = Color("#d99b38")
const COL_GOLD_CORE: Color = Color("#f0c46c")
const COL_PLATE_BG: Color = Color("#0d151d")
const COL_PLATE_BORDER: Color = Color("#283744")
const COL_PERCENT := Color("#748694")
const COL_IVORY: Color = Color("#e6dfd1")

# Synchronized 1:1 with Wave2ProgressionMap.CITY_NODE_UV
const COORDS: Array[Vector2] = [
	Vector2(0.11, 0.22), # 0: Outskirts Courtyard
	Vector2(0.24, 0.42), # 1: Old Depot Lane
	Vector2(0.15, 0.72), # 2: Quiet Panel Blocks
	Vector2(0.41, 0.18), # 3: Abandoned Clinic
	Vector2(0.44, 0.50), # 4: Canal Embankment
	Vector2(0.35, 0.76), # 5: Railway Overpass
	Vector2(0.58, 0.67), # 6: Closed Market Square
	Vector2(0.64, 0.24), # 7: Factory Quarters
	Vector2(0.77, 0.39), # 8: Substation Approach
	Vector2(0.73, 0.76), # 9: Central Avenue
	Vector2(0.88, 0.56), # 10: Last Streetlight Square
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


static func get_legend(is_city_tab: bool) -> String:
	return I18nSync.t("MAP_LEGEND_CITY" if is_city_tab else "MAP_LEGEND_DISTRICT")


static func draw_compass_minimap_chrome(canvas: CanvasItem, center: Vector2, radius: float, font: Font) -> void:
	if canvas == null or radius < 16.0:
		return
	canvas.draw_arc(center, radius + 1.5, 0.0, TAU, 48, Color(COL_BG, 0.78), 3.0, true)
	canvas.draw_arc(center, radius, 0.0, TAU, 48, Color(COL_CABLE_LOCKED, 0.65), 1.3, true)
	for deg in [0, 90, 180, 270]:
		var rad: float = deg_to_rad(float(deg))
		var dir: Vector2 = Vector2(sin(rad), -cos(rad))
		canvas.draw_line(
			center + dir * (radius - 4.0),
			center + dir * (radius + 1.0),
			Color(COL_GOLD_CORE, 0.92) if deg == 0 else Color(COL_CABLE_LOCKED, 0.55),
			1.5,
			true
		)
	if font != null:
		canvas.draw_string(font, center + Vector2(-4.0, -(radius + 5.0)), I18nSync.t("MAP_NORTH_MARK"), HORIZONTAL_ALIGNMENT_LEFT, 16.0, 11, COL_GOLD_CORE)


static func draw_city_map(
	canvas: CanvasItem,
	rect: Rect2,
	current_district_1_based: int,
	progress: Array[int],
	district_names: Array[String],
	font: Font
) -> void:
	if canvas == null or rect.size.x < 100.0 or rect.size.y < 100.0:
		return

	var mono: Font = ThemeProvider.mono_font() if ThemeProvider != null else font

	# 1. Cartographic sector survey sheet + alphanumeric margin coordinates
	OrganicCityMapRenderer.survey_sheet(canvas, rect, mono)
	OrganicCityMapRenderer.city_underlay(canvas, rect)

	# 2. Municipal River & Bridges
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
	canvas.draw_polyline(river, COL_RIVER_EDGE, river_w + 2.5, true)
	canvas.draw_polyline(river, COL_RIVER, river_w, true)
	# Subtle river centerline current hint
	OrganicCityMapRenderer.draw_dashed_polyline(canvas, river, Color(COL_RIVER_EDGE, 0.45), 1.0, 14.0, 10.0)

	# 3. Freight Railway Corridor passing Railway Overpass (5) & Factory Quarters (7)
	var rail_raw := PackedVector2Array([
		_pt(rect, 0.04, 0.96),
		_pt(rect, 0.35, 0.76),
		_pt(rect, 0.52, 0.48),
		_pt(rect, 0.64, 0.24),
		_pt(rect, 0.99, 0.18),
	])
	var rail := _round_corners(rail_raw)
	canvas.draw_polyline(rail, Color(COL_RAIL, 0.72), 1.6, true)
	_draw_railway_ties(canvas, rail, Color(COL_RAIL, 0.82), 15.0, 4.0)

	# 4. Subtle Secondary Arterial Boulevard Ring
	for art: PackedVector2Array in [
		PackedVector2Array([_pt(rect, 0.04, 0.12), _pt(rect, 0.34, 0.46), _pt(rect, 0.68, 0.84), _pt(rect, 0.95, 0.78)]),
		PackedVector2Array([_pt(rect, 0.10, 0.88), _pt(rect, 0.48, 0.42), _pt(rect, 0.78, 0.12)]),
	]:
		canvas.draw_polyline(_round_corners(art), COL_ARTERIAL, 3.0, true)

	# Bridges across the river at main avenue crossings
	for bridge_pt: Array in [
		[_pt(rect, 0.20, 0.57), 0.18],
		[_pt(rect, 0.50, 0.60), -0.32],
		[_pt(rect, 0.80, 0.32), 0.72],
	]:
		_draw_bridge(canvas, bridge_pt[0] as Vector2, river_w + 8.0, float(bridge_pt[1]))

	# 5. Unique Subtle District Silhouettes per District Archetype (NO Г-stamps)
	var sil_r: float = clampf(minf(rect.size.x, rect.size.y) * 0.046, 12.0, 26.0)
	for i in mini(COORDS.size(), progress.size()):
		var c: Vector2 = _pt(rect, COORDS[i].x, COORDS[i].y)
		OrganicCityMapRenderer.draw_district_silhouette(canvas, i, c, sil_r)

	# 6. Power-Grid Transmission Cables (Restored dual-pass amber glow vs Locked #4d5a63 dashed)
	for edge: Array in GRID_EDGES:
		var a_idx: int = int(edge[0])
		var b_idx: int = int(edge[1])
		if a_idx >= COORDS.size() or b_idx >= COORDS.size():
			continue
		var p0: Vector2 = _pt(rect, COORDS[a_idx].x, COORDS[a_idx].y)
		var p1: Vector2 = _pt(rect, COORDS[b_idx].x, COORDS[b_idx].y)
		var pa: int = progress[a_idx] if a_idx < progress.size() else 0
		var pb: int = progress[b_idx] if b_idx < progress.size() else 0
		var curve_sign: float = 1.0 if ((a_idx + b_idx) % 2 == 0) else -1.0
		var perp: Vector2 = (p1 - p0).normalized().rotated(PI * 0.5)
		var mid: Vector2 = (p0 + p1) * 0.5 + perp * (minf(p0.distance_to(p1) * 0.10, 18.0) * curve_sign)
		var cable: PackedVector2Array = _round_corners(PackedVector2Array([p0, mid, p1]))
		if pa >= 66 and pb > 0:
			# Active / restored dual-pass glowing feeder line
			canvas.draw_polyline(cable, Color(COL_CABLE_AMBER, 0.24), 7.0, true)
			canvas.draw_polyline(cable, COL_CABLE_AMBER, 3.0, true)
			canvas.draw_polyline(cable, COL_CABLE_CORE, 1.3, true)
		elif pa > 0 or pb > 0:
			# Partially energized feeder line (amber + dashed core)
			canvas.draw_polyline(cable, Color(COL_CABLE_AMBER, 0.36), 2.2, true)
			OrganicCityMapRenderer.draw_dashed_polyline(canvas, cable, Color(COL_CABLE_GOLD_SAFE(), 0.72), 1.4, 9.0, 5.0)
		else:
			# Unpowered locked feeder (#4d5a63 dashed)
			OrganicCityMapRenderer.draw_dashed_polyline(canvas, cable, Color(COL_CABLE_LOCKED, 0.88), 1.8, 7.0, 5.0)

	# 7. Classical Cartographic Compass Rose (top-right inside sheet)
	_draw_compass_rose(canvas, Vector2(rect.end.x - 42.0, rect.position.y + 42.0), 17.0, mono)

	var occupied: Array[Rect2] = []
	for uv: Vector2 in COORDS:
		occupied.append(Rect2(_pt(rect, uv.x, uv.y) - Vector2(10, 10), Vector2(20, 20)))
	# 8. 3-State Nodes & Non-Overlapping Dark-Slate Nameplates (ShareTechMono %)
	for i in range(mini(progress.size(), COORDS.size())):
		var idx: int = i + 1
		var c: Vector2 = _pt(rect, COORDS[i].x, COORDS[i].y)
		var pct: int = progress[i]
		var is_cleared: bool = pct == 100
		var is_cur: bool = idx == current_district_1_based
		var is_partial: bool = pct > 0 and not is_cleared

		if is_cleared or pct >= 66:
			canvas.draw_circle(c, 28.0 if is_cleared else 22.0, Color(COL_AMBER, 0.14))
			canvas.draw_circle(c, 16.0, Color(COL_AMBER, 0.24))

		if is_cur:
			# Active node tactical reticle with cardinal ticks
			canvas.draw_arc(c, 16.5, 0.0, TAU, 32, COL_GOLD_CORE, 1.6, true)
			for deg_step in 4:
				var ang: float = float(deg_step) * PI * 0.5
				if not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
					ang += fmod(Time.get_ticks_msec() * 0.00045, TAU)
				var u: Vector2 = Vector2.from_angle(ang)
				canvas.draw_line(c + u * 13.0, c + u * 19.5, COL_GOLD_CORE, 1.5, true)

		var node_r: float = 9.0
		var fill_c: Color
		var rim_c: Color
		if is_cleared:
			fill_c = COL_AMBER
			rim_c = COL_GOLD_CORE
		elif is_cur or is_partial:
			fill_c = Color("#182734")
			rim_c = COL_GOLD_CORE if is_cur else COL_AMBER
		else:
			fill_c = Color("#0e1720")
			rim_c = COL_CABLE_LOCKED

		canvas.draw_circle(c, node_r + 2.0, COL_BG)
		canvas.draw_circle(c, node_r, fill_c)
		canvas.draw_arc(c, node_r, 0.0, TAU, 24, rim_c, 1.8 if (is_cleared or is_cur) else 1.5, true)
		if is_cleared:
			canvas.draw_circle(c, 3.0, COL_BG)
		elif is_cur or is_partial:
			canvas.draw_circle(c, 3.5, COL_GOLD_CORE if is_cur else COL_AMBER)

		if font != null:
			var label: String = district_names[i] if i < district_names.size() else ("D%02d" % idx)
			var sub: String = "%d%%" % pct
			if rect.size.x < 520.0:
				label = "%02d" % idx
			var max_w: float = clampf(rect.size.x * 0.145, 72.0, 148.0) if rect.size.x >= 520.0 else 36.0
			var font_size: int = 12
			while font_size > 9 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_w - 14.0:
				font_size -= 1
			var text_w: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var plate_w: float = clampf(maxf(text_w + 18.0, 56.0), 52.0, max_w)
			var plate_h: float = 31.0
			var plate_x: float = clampf(c.x - plate_w * 0.5, rect.position.x + 8.0, rect.end.x - plate_w - 8.0)
			var plate_y: float = clampf(c.y + 14.0, rect.position.y + 8.0, rect.end.y - plate_h - 8.0)
			var plate := Rect2(plate_x, plate_y, plate_w, plate_h)
			plate = _place_plate(plate, rect, occupied)
			if not plate.has_area():
				continue
			occupied.append(plate.grow(2))
			canvas.draw_rect(plate, Color(COL_PLATE_BG, 0.94), true)
			var border_col: Color = COL_GOLD_CORE if is_cur else (Color(COL_AMBER, 0.72) if (is_cleared or is_partial) else COL_PLATE_BORDER)
			canvas.draw_rect(plate, border_col, false, 1.0)
			canvas.draw_string(font, Vector2(plate.position.x, plate.position.y + 13.0), label, HORIZONTAL_ALIGNMENT_CENTER, plate_w, font_size, COL_IVORY if (is_cur or pct > 0) else Color(COL_IVORY, 0.80))
			canvas.draw_string(mono if mono != null else font, Vector2(plate.position.x, plate.position.y + 26.0), sub, HORIZONTAL_ALIGNMENT_CENTER, plate_w, 10, COL_GOLD_CORE if pct > 0 else COL_PERCENT)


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


static func COL_CABLE_GOLD_SAFE() -> Color:
	return COL_CABLE_AMBER


static func _draw_railway_ties(canvas: CanvasItem, line: PackedVector2Array, col: Color, spacing: float, half_len: float) -> void:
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
			canvas.draw_line(p - norm * half_len, p + norm * half_len, col, 1.2, true)
			pos += spacing
		dist_acc += len_s


static func _draw_bridge(canvas: CanvasItem, center: Vector2, length: float, angle: float) -> void:
	var span_v: Vector2 = Vector2.from_angle(angle) * (length * 0.5)
	var w_v: Vector2 = Vector2.from_angle(angle + PI * 0.5) * 4.5
	canvas.draw_line(center - span_v, center + span_v, COL_ARTERIAL, 7.0, true)
	canvas.draw_line(center - span_v - w_v, center + span_v - w_v, COL_BRIDGE, 1.5, true)
	canvas.draw_line(center - span_v + w_v, center + span_v + w_v, COL_BRIDGE, 1.5, true)


static func _draw_compass_rose(canvas: CanvasItem, center: Vector2, radius: float, mono: Font) -> void:
	canvas.draw_circle(center, radius + 3.0, Color(COL_BG, 0.82))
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
		canvas.draw_string(mono, center + Vector2(-4.0, -(radius + 6.0)), I18nSync.t("MAP_NORTH_MARK"), HORIZONTAL_ALIGNMENT_LEFT, 14.0, 10, COL_GOLD_CORE)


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
