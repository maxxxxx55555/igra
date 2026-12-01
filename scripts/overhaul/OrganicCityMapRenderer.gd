class_name OrganicCityMapRenderer
extends RefCounted

## Survey linework shared by the city travel screen and the progression atlas.
const PAPER := Color("#071014")
const GRID := Color("#18282e")
const WALL := Color("#41545a")
const ROOF := Color("#24363c")

static func survey_sheet(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, PAPER)
	var step := maxf(32.0, floorf(rect.size.x / 12.0))
	for column in range(1, ceili(rect.size.x / step)):
		var x := rect.position.x + column * step
		canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), GRID)
	for row in range(1, ceili(rect.size.y / step)):
		var y := rect.position.y + row * step
		canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), GRID)
		for column in range(2, ceili(rect.size.x / step), 2):
			var crosshair := Vector2(rect.position.x + column * step, y)
			canvas.draw_line(crosshair - Vector2(3, 0), crosshair + Vector2(3, 0), WALL)
			canvas.draw_line(crosshair - Vector2(0, 3), crosshair + Vector2(0, 3), WALL)


static func draw_block(canvas: CanvasItem, center: Vector2, span: float, angle: float) -> void:
	# An L-shaped tenement wraps a service court. The inset follows the return wall.
	var outline := PackedVector2Array([Vector2(-1,-0.6), Vector2(1,-0.6), Vector2(1,0),
		Vector2(-0.25,0), Vector2(-0.25,0.65), Vector2(-1,0.65), Vector2(-1,-0.6)])
	var inner := PackedVector2Array()
	for i in outline.size():
		var offset := outline[i].rotated(angle) * span
		outline[i] = center + offset
		inner.append(center + offset * 0.78)
	canvas.draw_colored_polygon(outline.slice(0, -1), ROOF)
	canvas.draw_polyline(outline, WALL, 1.0, true)
	if span < 10.0:
		return
	canvas.draw_polyline(inner, WALL, 1.0, true)
	canvas.draw_line(center + Vector2(-0.7,-0.3).rotated(angle) * span,
		center + Vector2(0.8,-0.3).rotated(angle) * span, WALL, 1.0, true)
	for i in 3:
		var foot := Vector2(float(i) * 0.25, 0.48)
		canvas.draw_line(center + foot.rotated(angle) * span,
			center + (foot + Vector2(0.18,-0.22)).rotated(angle) * span, GRID, 1.0, true)


static func draw_organic_city_map(
	canvas: CanvasItem,
	rect: Rect2,
	current_district_1_based: int,
	progress: Array[int],
	district_names: Array[String],
	font: Font
) -> void:
	Style3OrganicCityMap.draw_city_map(canvas, rect, current_district_1_based, progress, district_names, font)
