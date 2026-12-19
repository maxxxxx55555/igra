class_name ProgressiveBlueprint
extends RefCounted
## Architectural nocturnal survey blueprint (minimap + full district map).
## Cartography is the sole illumination authority; unlit space stays opaque.
## Strictly zero dynamic entity symbols or supply blips — only surveyed streets, walls & player heading.

const BG := Color("#070a0f")
const GRID_LINE := Color("#0e1c22")
const ROAD_FILL := Color("#1e292e")
const ROAD_CENTER := Color("#2c383f")
const COURTYARD := Color("#111b20")
const WALL_OUTER := Color("#8c6d36")
const WALL_INNER := Color("#46371e")
const FRAME_EDGE := Color("#2a363c")
const BRASS := Color("#d99b38")
const BRASS_DIM := Color("#9e7832")
const ARROW_OUTLINE := Color("#060f13")
const LIMIT := Cartography.CELL_LIMIT
const PIXELS := 4
const MIN_VIEW_SPAN := 44.0

var _texture: ImageTexture
var _stamp: int = -1
var _fog: ImageTexture
var _fog_stamp := -1


## The full blueprint used one additive disc per surveyed cell. An alpha
## field keeps overlaps uniform and lets linear filtering soften the exact
## surveyed boundary during pinch/drag. Only rebuild for new survey data.
func draw_fog(canvas: Control, cells: Dictionary, origin_px: Vector2, pixels_per_metre: float) -> void:
	if cells.is_empty():
		return
	var stamp := hash(cells)
	if _fog == null or stamp != _fog_stamp:
		var mask := Image.create(2 * LIMIT + 1, 2 * LIMIT + 1, false, Image.FORMAT_RGBA8)
		# White behind transparent texels avoids a black interpolation fringe.
		mask.fill(Color(1.0, 1.0, 1.0, 0.0))
		for cell: Vector2i in cells:
			if absi(cell.x) <= LIMIT and absi(cell.y) <= LIMIT:
				mask.set_pixelv(cell + Vector2i.ONE * LIMIT, Color.WHITE)
		mask.generate_mipmaps()
		if _fog == null:
			_fog = ImageTexture.create_from_image(mask)
		else:
			_fog.update(mask)
		_fog_stamp = stamp
	var cell_px := Cartography.CELL * pixels_per_metre
	var area := Rect2(origin_px - Vector2.ONE * LIMIT * cell_px, Vector2.ONE * _fog.get_width() * cell_px)
	canvas.draw_texture_rect(_fog, area, false, Color("#29475d", 0.88))


func draw(canvas: Control, rect: Rect2, world_bounds: Rect2, zoom: float, pan: Vector2, pose: Vector3 = Vector3.INF) -> void:
	var cells: Dictionary = Cartography.charted_cells(String(DistrictManager.current_district))
	var stamp := hash([DistrictManager.current_district, cells])
	if stamp != _stamp:
		_rebuild(canvas, cells)
		_stamp = stamp
	canvas.draw_rect(rect, BG)
	_draw_survey_grid(canvas, rect)
	var bounds := world_bounds
	if canvas.name == &"FullMapCanvas":
		bounds = survey_bounds(cells, bounds, pose)
	var scale_px := minf(rect.size.x / maxf(8.0, bounds.size.x), rect.size.y / maxf(8.0, bounds.size.y)) * zoom
	var center := bounds.get_center()
	if _texture != null:
		var atlas_min := Vector2.ONE * -LIMIT * Cartography.CELL
		var at := rect.get_center() + pan + (atlas_min - center) * scale_px
		var atlas_rect := Rect2(at, Vector2.ONE * LIMIT * 2 * Cartography.CELL * scale_px)
		canvas.draw_texture_rect(_texture, atlas_rect, false)
	if pose.is_finite():
		var at := rect.get_center() + pan + (Vector2(pose.x, pose.z) - center) * scale_px
		if rect.grow(-10.0).has_point(at):
			var ahead := Vector2(-sin(pose.y), -cos(pose.y))
			var right := Vector2(-ahead.y, ahead.x)
			canvas.draw_colored_polygon(PackedVector2Array([
				at,
				at + ahead * 24.0 + right * 11.0,
				at + ahead * 24.0 - right * 11.0,
			]), Color(BRASS, 0.14))
			canvas.draw_colored_polygon(PackedVector2Array([
				at + ahead * 9.5,
				at - ahead * 6.5 + right * 5.8,
				at - ahead * 2.5,
				at - ahead * 6.5 - right * 5.8,
			]), ARROW_OUTLINE)
			canvas.draw_colored_polygon(PackedVector2Array([
				at + ahead * 8.0,
				at - ahead * 5.2 + right * 4.4,
				at - ahead * 1.8,
				at - ahead * 5.2 - right * 4.4,
			]), BRASS)
	_draw_compass_and_frame(canvas, rect)


static func survey_bounds(cells: Dictionary, fallback: Rect2, pose: Vector3) -> Rect2:
	if cells.is_empty():
		return fallback
	var charted := Rect2()
	var first := true
	for cell: Vector2i in cells:
		var tile := Rect2(Vector2(cell) * Cartography.CELL, Vector2.ONE * Cartography.CELL)
		charted = tile if first else charted.merge(tile)
		first = false
	charted = charted.grow(12.0)
	if pose.is_finite():
		charted = charted.expand(Vector2(pose.x, pose.z))
	var span: float = maxf(MIN_VIEW_SPAN, maxf(charted.size.x, charted.size.y))
	return Rect2(charted.get_center() - Vector2.ONE * span * 0.5, Vector2.ONE * span)


func _draw_survey_grid(canvas: Control, rect: Rect2) -> void:
	var step: float = maxf(32.0, minf(rect.size.x, rect.size.y) / 6.0)
	var strokes := PackedVector2Array()
	var x := rect.position.x + step
	while x < rect.end.x - 4.0:
		strokes.append(Vector2(x, rect.position.y + 4.0))
		strokes.append(Vector2(x, rect.end.y - 4.0))
		x += step
	var y := rect.position.y + step
	while y < rect.end.y - 4.0:
		strokes.append(Vector2(rect.position.x + 4.0, y))
		strokes.append(Vector2(rect.end.x - 4.0, y))
		y += step
	if not strokes.is_empty():
		canvas.draw_multiline(strokes, Color(GRID_LINE, 0.72), 1.0, true)


func _draw_compass_and_frame(canvas: Control, rect: Rect2) -> void:
	canvas.draw_rect(rect.grow(-0.5), Color(FRAME_EDGE, 0.90), false, 1.0)
	if rect.size.x > 260.0 and rect.size.y > 200.0:
		canvas.draw_rect(rect.grow(-5.5), Color(GRID_LINE, 0.95), false, 1.0)
		var blen: float = 16.0
		var c := Color(BRASS_DIM, 0.85)
		canvas.draw_line(rect.position, rect.position + Vector2(blen, 0), c, 2.0)
		canvas.draw_line(rect.position, rect.position + Vector2(0, blen), c, 2.0)
		canvas.draw_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x - blen, rect.position.y), c, 2.0)
		canvas.draw_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.end.x, rect.position.y + blen), c, 2.0)
		canvas.draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.position.x + blen, rect.end.y), c, 2.0)
		canvas.draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.position.x, rect.end.y - blen), c, 2.0)
		canvas.draw_line(rect.end, rect.end - Vector2(blen, 0), c, 2.0)
		canvas.draw_line(rect.end, rect.end - Vector2(0, blen), c, 2.0)
	var cx: float = rect.get_center().x
	var top_y: float = rect.position.y + 10.0
	canvas.draw_line(Vector2(cx - 22.0, top_y + 7.0), Vector2(cx - 9.0, top_y + 7.0), Color(BRASS_DIM, 0.8), 1.0)
	canvas.draw_line(Vector2(cx + 9.0, top_y + 7.0), Vector2(cx + 22.0, top_y + 7.0), Color(BRASS_DIM, 0.8), 1.0)
	var font := ThemeProvider.heading_font()
	if font != null:
		canvas.draw_string(font, Vector2(cx - 9.0, rect.position.y + 22.0), I18nSync.t("MAP_NORTH_MARK"), HORIZONTAL_ALIGNMENT_CENTER, 18.0, 13, BRASS)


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
			if cells.has(cell + side):
				# Round the inside corner of an L-shaped discovery as well as
				# its outer tips, without painting the uncharted diagonal.
				var turn := Vector2i(-side.y, side.x)
				if cells.has(cell + turn) and not cells.has(cell + side + turn):
					var corner := px + (side + turn + Vector2i.ONE) * (PIXELS - 1) / 2
					var tint := image.get_pixelv(corner)
					tint.a *= 0.68
					image.set_pixelv(corner, tint)
				continue
			# Feather inwards only. At a corner the two ramps multiply;
			# no pixels of an unexplored cell are ever populated.
			_feather_edge(image, px, side)
			if sb == null or skyline == null:
				continue
			var next := (Vector2(cell + side) + Vector2.ONE * 0.5) * Cartography.CELL
			var point := skyline.to_local(sb.to_global(Vector3(next.x, 0.0, next.y)))
			if skyline.occupies_local(Vector2(point.x, point.z)):
				_paint_edge(image, px, side)
	image.generate_mipmaps()
	if _texture == null or _texture.get_width() != dim:
		_texture = ImageTexture.create_from_image(image)
	else:
		_texture.update(image)


func _feather_edge(image: Image, px: Vector2i, side: Vector2i) -> void:
	var step := Vector2i(absi(side.y), absi(side.x))
	var start := px + Vector2i(maxi(0, side.x), maxi(0, side.y)) * (PIXELS - 1)
	for i in PIXELS:
		var at := start + step * i
		for depth in 2:
			var color := image.get_pixelv(at)
			color.a *= 0.18 if depth == 0 else 0.85
			image.set_pixelv(at, color)
			at -= side


func _paint_edge(image: Image, px: Vector2i, side: Vector2i) -> void:
	if side == Vector2i.LEFT:
		image.fill_rect(Rect2i(px, Vector2i(1, PIXELS)), WALL_OUTER)
		image.fill_rect(Rect2i(px + Vector2i(1, 0), Vector2i(1, PIXELS)), WALL_INNER)
	elif side == Vector2i.RIGHT:
		image.fill_rect(Rect2i(px + Vector2i(PIXELS - 1, 0), Vector2i(1, PIXELS)), WALL_OUTER)
		image.fill_rect(Rect2i(px + Vector2i(PIXELS - 2, 0), Vector2i(1, PIXELS)), WALL_INNER)
	elif side == Vector2i.UP:
		image.fill_rect(Rect2i(px, Vector2i(PIXELS, 1)), WALL_OUTER)
		image.fill_rect(Rect2i(px + Vector2i(0, 1), Vector2i(PIXELS, 1)), WALL_INNER)
	else:
		image.fill_rect(Rect2i(px + Vector2i(0, PIXELS - 1), Vector2i(PIXELS, 1)), WALL_OUTER)
		image.fill_rect(Rect2i(px + Vector2i(0, PIXELS - 2), Vector2i(PIXELS, 1)), WALL_INNER)
