class_name ProgressiveBlueprint
extends RefCounted
## Shared, cached architectural atlas. Cartography is the sole illumination authority.
const BG := Color("#060f13")
const BRASS := Color("#c9a24a")
const LIMIT := Cartography.CELL_LIMIT
const PIXELS := 2
var _texture: ImageTexture
var _stamp: int = -1

func draw(canvas: Control, rect: Rect2, world_bounds: Rect2, zoom: float, pan: Vector2, pose: Vector3 = Vector3.INF) -> void:
	var cells: Dictionary = Cartography.charted_cells(String(DistrictManager.current_district))
	var stamp := hash([DistrictManager.current_district, cells])
	if stamp != _stamp:
		_rebuild(canvas, cells)
		_stamp = stamp
	var scale_px := minf(rect.size.x / maxf(8.0, world_bounds.size.x), rect.size.y / maxf(8.0, world_bounds.size.y)) * zoom
	var center := world_bounds.get_center()
	if _texture != null:
		var atlas_min := Vector2.ONE * -LIMIT * Cartography.CELL
		var at := rect.get_center() + pan + (atlas_min - center) * scale_px
		var atlas_rect := Rect2(at, Vector2.ONE * LIMIT * 2 * Cartography.CELL * scale_px)
		if not atlas_rect.encloses(rect):
			canvas.draw_rect(rect, BG)
		canvas.draw_texture_rect(_texture, atlas_rect, false)
	if pose.is_finite():
		var at := rect.get_center() + pan + (Vector2(pose.x, pose.z) - center) * scale_px
		if rect.grow(-8.0).has_point(at):
			var ahead := Vector2(-sin(pose.y), -cos(pose.y))
			var right := Vector2(-ahead.y, ahead.x)
			canvas.draw_colored_polygon(PackedVector2Array([at + ahead * 7.0, at - ahead * 5.0 + right * 4.0, at - ahead * 2.0, at - ahead * 5.0 - right * 4.0]), BRASS)
	var font := ThemeProvider.heading_font()
	if font != null:
		canvas.draw_string(font, Vector2(rect.get_center().x - 5.0, rect.position.y + 19.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, BRASS)

func _rebuild(canvas: Control, cells: Dictionary) -> void:
	var image := Image.create(LIMIT * 2 * PIXELS, LIMIT * 2 * PIXELS, false, Image.FORMAT_RGBA8)
	image.fill(BG)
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
		var pixel := (cell + Vector2i.ONE * LIMIT) * PIXELS
		image.fill_rect(Rect2i(pixel, Vector2i.ONE * PIXELS), Color("#232322") if street else Color("#151e23"))
		for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if cells.has(cell + side) or sb == null or skyline == null:
				continue
			var next := (Vector2(cell + side) + Vector2.ONE * 0.5) * Cartography.CELL
			var point := skyline.to_local(sb.to_global(Vector3(next.x, 0.0, next.y)))
			if skyline.occupies_local(Vector2(point.x, point.z)):
				var edge := pixel + Vector2i(maxi(side.x, 0), maxi(side.y, 0)) * (PIXELS - 1)
				image.fill_rect(Rect2i(edge, Vector2i(1, PIXELS) if side.x != 0 else Vector2i(PIXELS, 1)), Color("#5a4a2a"))
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
	else:
		_texture.update(image)
