class_name ProgressiveBlueprint
extends RefCounted
## Shared cached architectural nocturnal blueprint (minimap + full district map).
## Cartography is the sole illumination authority; unlit space stays opaque.
## Strictly zero dynamic entity symbols or supply blips — only surveyed streets, walls & player heading.

const BG := Color("#060f13")
const GRID_LINE := Color("#0e1c22")
const ROAD_FILL := Color("#1f282d")
const ROAD_CENTER := Color("#2c383f")
const COURTYARD := Color("#111b20")
const WALL_OUTER := Color("#8c6d36")
const WALL_INNER := Color("#46371e")
const FRAME_EDGE := Color("#2a363c")
const BRASS := Color("#d4a94e")
const ARROW_OUTLINE := Color("#060f13")
const LIMIT := Cartography.CELL_LIMIT
const PIXELS := 4

var _texture: ImageTexture
var _stamp: int = -1


func draw(canvas: Control, rect: Rect2, world_bounds: Rect2, zoom: float, pan: Vector2, pose: Vector3 = Vector3.INF) -> void:
	var cells: Dictionary = Cartography.charted_cells(String(DistrictManager.current_district))
	var stamp := hash([DistrictManager.current_district, cells])
	if stamp != _stamp:
		_rebuild(canvas, cells)
		_stamp = stamp
	canvas.draw_rect(rect, BG)
	_draw_survey_grid(canvas, rect)
	var scale_px := minf(rect.size.x / maxf(8.0, world_bounds.size.x), rect.size.y / maxf(8.0, world_bounds.size.y)) * zoom
	var center := world_bounds.get_center()
	if _texture != null:
		var atlas_min := Vector2.ONE * -LIMIT * Cartography.CELL
		var at := rect.get_center() + pan + (atlas_min - center) * scale_px
		var atlas_rect := Rect2(at, Vector2.ONE * LIMIT * 2 * Cartography.CELL * scale_px)
		canvas.draw_texture_rect(_texture, atlas_rect, false)
	if pose.is_finite():
		var at := rect.get_center() + pan + (Vector2(pose.x, pose.z) - center) * scale_px
		if rect.grow(-8.0).has_point(at):
			var ahead := Vector2(-sin(pose.y), -cos(pose.y))
			var right := Vector2(-ahead.y, ahead.x)
			canvas.draw_colored_polygon(PackedVector2Array([
				at + ahead * 8.5,
				at - ahead * 6.0 + right * 5.2,
				at - ahead * 2.5,
				at - ahead * 6.0 - right * 5.2,
			]), ARROW_OUTLINE)
			canvas.draw_colored_polygon(PackedVector2Array([
				at + ahead * 7.0,
				at - ahead * 4.8 + right * 4.0,
				at - ahead * 1.8,
				at - ahead * 4.8 - right * 4.0,
			]), BRASS)
	_draw_compass_and_frame(canvas, rect)


func _draw_survey_grid(canvas: Control, rect: Rect2) -> void:
	var step: float = maxf(24.0, minf(rect.size.x, rect.size.y) / 8.0)
	var x: float = rect.position.x + step
	while x < rect.end.x:
		canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), GRID_LINE, 1.0)
		x += step
	var y: float = rect.position.y + step
	while y < rect.end.y:
		canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), GRID_LINE, 1.0)
		y += step


func _draw_compass_and_frame(canvas: Control, rect: Rect2) -> void:
	canvas.draw_rect(rect.grow(-0.5), FRAME_EDGE, false, 1.0)
	var cx: float = rect.get_center().x
	var top_y: float = rect.position.y + 6.0
	canvas.draw_line(Vector2(cx - 14.0, top_y + 7.0), Vector2(cx - 7.0, top_y + 7.0), FRAME_EDGE, 1.0)
	canvas.draw_line(Vector2(cx + 7.0, top_y + 7.0), Vector2(cx + 14.0, top_y + 7.0), FRAME_EDGE, 1.0)
	var font := ThemeProvider.heading_font()
	if font != null:
		canvas.draw_string(font, Vector2(cx - 4.5, rect.position.y + 18.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, BRASS)


func _rebuild(canvas: Control, cells: Dictionary) -> void:
	var dim: int = LIMIT * 2 * PIXELS
	var image := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var sb := canvas.get_tree().get_first_node_in_group(&"street_builder") as StreetBuilder
	var skyline := canvas.get_tree().get_first_node_in_group(&"city_skyline") as CitySkyline
	var roads: Array = sb.road_footprints() if sb != null else []
	for cell: Vector2i in cells:
		if absi(cell.x) >= LIMIT or absi(cell.y) >= LIMIT:
			continue
		var local := (Vector2(cell) + Vector2.ONE * 0.5) * Cartography.CELL
		var street := false
		for road: Rect2 in roads:
			if road.has_point(local):
				street = true
				break
		var px := (cell + Vector2i.ONE * LIMIT) * PIXELS
		var base_col := ROAD_FILL if street else COURTYARD
		image.fill_rect(Rect2i(px, Vector2i.ONE * PIXELS), base_col)
		if street and ((cell.x + cell.y) & 1) == 0:
			image.fill_rect(Rect2i(px + Vector2i(1, 1), Vector2i(2, 2)), ROAD_CENTER)
		elif not street and ((cell.x ^ cell.y) & 3) == 0:
			image.set_pixel(px.x + 1, px.y + 1, GRID_LINE)
		for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if cells.has(cell + side) or sb == null or skyline == null:
				continue
			var next := (Vector2(cell + side) + Vector2.ONE * 0.5) * Cartography.CELL
			var point := skyline.to_local(sb.to_global(Vector3(next.x, 0.0, next.y)))
			if skyline.occupies_local(Vector2(point.x, point.z)):
				if side.x != 0:
					var ox: int = (PIXELS - 1) if side.x > 0 else 0
					var ix: int = (PIXELS - 2) if side.x > 0 else 1
					image.fill_rect(Rect2i(px + Vector2i(ox, 0), Vector2i(1, PIXELS)), WALL_OUTER)
					image.fill_rect(Rect2i(px + Vector2i(ix, 0), Vector2i(1, PIXELS)), WALL_INNER)
				else:
					var oy: int = (PIXELS - 1) if side.y > 0 else 0
					var iy: int = (PIXELS - 2) if side.y > 0 else 1
					image.fill_rect(Rect2i(px + Vector2i(0, oy), Vector2i(PIXELS, 1)), WALL_OUTER)
					image.fill_rect(Rect2i(px + Vector2i(0, iy), Vector2i(PIXELS, 1)), WALL_INNER)
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
	else:
		_texture.update(image)
