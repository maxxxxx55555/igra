class_name Style3OrganicCityMap
extends RefCounted

## Anti-Slop v2.0 City & District Map Painter (0 enemy markers, 0 item markers, non-overlapping pill labels).

const COL_BG: Color = Color("#060f13")
const COL_RIVER: Color = Color("#0f1314")
const COL_PARK: Color = Color("#161e22")
const COL_BLOCK: Color = Color("#1c1e1d")
const COL_ROAD_DIM: Color = Color("#5a4a2a")
const COL_ROAD_LIT: Color = Color("#c9a24a")
const COL_AMBER: Color = Color("#d4a94e")
const COL_PERCENT := Color(0.60, 0.54, 0.42)
const COL_IVORY: Color = Color("#e6dfd1")

const COORDS: Array[Vector2] = [
	Vector2(0.13, 0.16),
	Vector2(0.28, 0.34),
	Vector2(0.14, 0.58),
	Vector2(0.41, 0.15),
	Vector2(0.44, 0.49),
	Vector2(0.32, 0.78),
	Vector2(0.58, 0.65),
	Vector2(0.64, 0.20),
	Vector2(0.79, 0.37),
	Vector2(0.72, 0.80),
	Vector2(0.87, 0.60),
]


static func get_legend(is_city_tab: bool) -> String:
	return I18nSync.t("MAP_LEGEND_CITY" if is_city_tab else "MAP_LEGEND_DISTRICT")


static func draw_compass_minimap_chrome(canvas: CanvasItem, center: Vector2, radius: float, font: Font) -> void:
	if canvas == null or radius < 16.0:
		return
	canvas.draw_arc(center, radius + 1.5, 0.0, TAU, 48, Color(COL_BG, 0.72), 3.0, true)
	canvas.draw_arc(center, radius, 0.0, TAU, 48, Color(COL_ROAD_DIM, 0.52), 1.2, true)
	for deg in [0, 90, 180, 270]:
		var rad: float = deg_to_rad(float(deg))
		var dir: Vector2 = Vector2(sin(rad), -cos(rad))
		canvas.draw_line(center + dir * (radius - 4.0), center + dir * (radius + 1.0), Color(COL_AMBER, 0.85) if deg == 0 else Color(COL_ROAD_DIM, 0.45), 1.4, true)
	if font != null:
		canvas.draw_string(font, center + Vector2(-4.0, -(radius + 5.0)), "N", HORIZONTAL_ALIGNMENT_LEFT, 16.0, 11, COL_AMBER)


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

	OrganicCityMapRenderer.survey_sheet(canvas, rect)
	var north := rect.position + Vector2(22, 26)
	canvas.draw_polyline(PackedVector2Array([north + Vector2(-4, 6), north - Vector2(0, 8),
		north + Vector2(4, 6), north, north + Vector2(-4, 6)]), COL_IVORY, 1.0, true)
	if font != null:
		canvas.draw_string(font, north + Vector2(7, 3), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COL_IVORY)
	var span := clampf(minf(rect.size.x, rect.size.y) * 0.032, 4.0, 18.0)
	for i in mini(COORDS.size(), progress.size()):
		if progress[i] <= 0:
			continue
		var c := _pt(rect, COORDS[i].x, COORDS[i].y)
		for b in 3:
			var heading := float(i % 3) * 0.28
			var lane := Vector2((b - 1) * 2.5, -1.8).rotated(heading) * span
			OrganicCityMapRenderer.draw_block(canvas, c + lane, span, heading)

	for i in range(mini(progress.size(), COORDS.size()) - 1):
		if progress[i] <= 0 or progress[i + 1] <= 0:
			continue
		var p0: Vector2 = _pt(rect, COORDS[i].x, COORDS[i].y)
		var p1: Vector2 = _pt(rect, COORDS[i + 1].x, COORDS[i + 1].y)
		var mid: Vector2 = (p0 + p1) * 0.5 + Vector2(0.0, 12.0 if (i % 2 == 0) else -12.0)
		var is_lit: bool = progress[i] == 100 and progress[i + 1] > 0
		var road_col: Color = COL_ROAD_LIT if is_lit else Color(COL_ROAD_DIM, 0.55)
		var avenue := _round_corners(PackedVector2Array([p0, mid, p1]))
		canvas.draw_polyline(avenue, road_col, 4.0, true)
		canvas.draw_polyline(avenue, OrganicCityMapRenderer.PAPER, 2.0, true)

	for i in range(mini(progress.size(), COORDS.size())):
		var idx: int = i + 1
		var c: Vector2 = _pt(rect, COORDS[i].x, COORDS[i].y)
		var pct: int = progress[i]
		var is_cleared: bool = pct == 100
		var is_cur: bool = idx == current_district_1_based

		if pct >= 66:
			var glow_r: float = 34.0 if is_cleared else 26.0
			canvas.draw_circle(c, glow_r, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.14 if is_cleared else 0.10))
			canvas.draw_circle(c, glow_r * 0.58, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.22))

		var fill_c: Color = COL_AMBER if is_cleared else (Color(0.22, 0.29, 0.34, 1.0) if is_cur else Color(0.09, 0.13, 0.16, 1.0))
		canvas.draw_circle(c, 9.5, fill_c)
		canvas.draw_arc(c, 9.5, 0.0, TAU, 24, COL_AMBER if (is_cleared or is_cur) else COL_ROAD_DIM, 1.5, true)
		if is_cur:
			canvas.draw_arc(c, 15.0, 0.0, TAU, 28, COL_AMBER, 1.6, true)

		if font != null:
			var label: String = district_names[i] if i < district_names.size() else ("D%02d" % idx)
			var sub: String = "%d%%" % pct
			if rect.size.x < 520.0:
				label = "%02d" % idx
			var label_width: float = clampf(rect.size.x * 0.21, 32.0, 150.0)
			if rect.size.x < 520.0:
				label_width = 32.0
			var font_size: int = 12
			while font_size > 9 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > label_width - 8.0:
				font_size -= 1
			var pill := Rect2(c.x - label_width * 0.5, c.y + 13.0, label_width, 28.0)
			canvas.draw_rect(pill, Color(COL_BG, 0.84), true)
			canvas.draw_string(font, Vector2(pill.position.x, c.y + 25.0), label,
				HORIZONTAL_ALIGNMENT_CENTER, label_width, font_size, COL_IVORY)
			canvas.draw_string(font, c + Vector2(-24.0, 38.0), sub,
				HORIZONTAL_ALIGNMENT_CENTER, 48.0, 10, COL_AMBER if pct > 0 else COL_PERCENT)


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
