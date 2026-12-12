class_name OrganicCityMapRenderer
extends RefCounted

## Municipal cartographic drafting primitives shared by the city atlas and radar chrome.
const PAPER := Color("#091017")
const GRID := Color("#12202c")
const GRID_MAJOR := Color("#1c3040")
const WALL := Color("#364d5c")
const ROOF := Color("#14212c")
const TICK := Color("#4d6272")
const MARGIN_TEXT := Color("#506574")

const COL_LABELS := ["A", "B", "C", "D", "E", "F", "G", "H"]


## Arc length is measured once per layout, not once per animation tick.
class Feeder extends RefCounted:
	var points: PackedVector2Array
	var distance := PackedFloat32Array([0.0])

	func _init(path: PackedVector2Array) -> void:
		points = path
		for i in range(1, points.size()):
			distance.append(distance[-1] + points[i - 1].distance_to(points[i]))


## GLES draws each antialiased primitive separately. Keep the tapered edges
## but submit a continuous layer of coloured triangles in painter's order.
class Ink extends RefCounted:
	var vertices := PackedVector2Array()
	var tints := PackedColorArray()
	var indices := PackedInt32Array()

	func paint(canvas: CanvasItem) -> void:
		if not indices.is_empty():
			RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(), indices, vertices, tints)

	func _point(point: Vector2, tint: Color) -> void:
		vertices.append(point)
		tints.append(tint)

	func _quad(a: int, b: int, c: int, d: int) -> void:
		indices.append(a)
		indices.append(b)
		indices.append(c)
		indices.append(a)
		indices.append(c)
		indices.append(d)

	func _section(at: Vector2, normal: Vector2, tint: Color, width: float, connect_prev: bool) -> void:
		var k := vertices.size()
		var core := normal * maxf(0.05, width * 0.5 - 0.45)
		var outer := normal * (width * 0.5 + 0.55)
		var fade := Color(tint, 0)
		_point(at - outer, fade)
		_point(at - core, tint)
		_point(at + core, tint)
		_point(at + outer, fade)
		if connect_prev:
			for j in range(k, k + 3):
				_quad(j - 4, j - 3, j + 1, j)

	func line(a: Vector2, b: Vector2, tint: Color, width: float) -> void:
		var normal := (a - b).orthogonal().normalized()
		_section(a, normal, tint, width, false)
		_section(b, normal, tint, width, true)

	func path(points: PackedVector2Array, tint: Color, width: float) -> void:
		if points.size() < 2:
			return
		var prev := (points[0] - points[1]).orthogonal().normalized()
		for i in points.size():
			var next := (points[i] - points[i + 1]).orthogonal().normalized() if i + 1 < points.size() else prev
			var bisector := (next + prev).normalized()
			_section(points[i], bisector / maxf(bisector.dot(next), 0.6), tint, width, i > 0)
			prev = next

	## Sample a tapered tail in screen pixels. Short links and long viaducts
	## carry current at the same speed, following the bends, within this batch.
	func current(feed: Feeder, seconds: float, offset: float, reverse: bool) -> void:
		var length_px := feed.distance[-1]
		if length_px < 4.0:
			return
		var reach := minf(29.0, length_px * 0.24)
		var period := length_px + reach
		var head := fposmod(seconds * 68.0 + offset * period, period)
		var lo := maxf(0.0, head - reach)
		var hi := minf(head, length_px)
		if hi - lo < 0.5:
			return
		var tip: Vector2
		for i in 7:
			var at := lerpf(lo, hi, float(i) / 6.0)
			var along := length_px - at if reverse else at
			var j := clampi(feed.distance.bsearch(along), 1, feed.points.size() - 1)
			var delta := feed.points[j] - feed.points[j - 1]
			var t := (along - feed.distance[j - 1]) / maxf(0.001, feed.distance[j] - feed.distance[j - 1])
			tip = feed.points[j - 1] + t * delta
			var gain := 1.0 - (head - at) / reach
			_section(tip, delta.orthogonal().normalized(), Color("#fff0c4", gain * gain), 1.0 + gain * 1.7, i > 0)
		if head < length_px:
			disc(tip, 8.5, Color("#ecab40", 0.56), true)
			disc(tip, 1.8, Color("#fff2c9"))

	func arc(c: Vector2, r: float, start: float, end: float, steps: int, tint: Color, width: float) -> void:
		for j in steps + 1:
			var unit := Vector2.from_angle(lerpf(start, end, float(j) / float(steps)))
			_section(c + unit * r, unit, tint, width, j > 0)

	func disc(c: Vector2, r: float, tint: Color, bloom: bool = false) -> void:
		var steps := clampi(ceili(r * 2.5), 12, 40)
		var k := vertices.size()
		_point(c, tint)
		var fade := Color(tint, 0)
		for i in steps + 1:
			var unit := Vector2.from_angle(TAU * float(i) / float(steps))
			var j := vertices.size()
			_point(c + unit * (r - 0.5), fade if bloom else tint)
			_point(c + unit * (r + 0.5), fade)
			if i > 0:
				indices.append(k)
				indices.append(j - 2)
				indices.append(j)
				if not bloom:
					_quad(j - 2, j - 1, j + 1, j)

	func quad(points: PackedVector2Array, tint: Color) -> void:
		var k := vertices.size()
		for point in points:
			_point(point, tint)
		_quad(k, k + 1, k + 2, k + 3)


static var _radial: GradientTexture2D
static var _underlay: Texture2D

static func radial_wash(canvas: CanvasItem, center: Vector2, radius: float, tint: Color) -> void:
	if _radial == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.32, 0.76, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.78),
			Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.0)])
		gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
		_radial = GradientTexture2D.new()
		_radial.width = 256
		_radial.height = 256
		_radial.gradient = gradient
		_radial.fill = GradientTexture2D.FILL_RADIAL
		_radial.fill_from = Vector2(0.5, 0.5)
		_radial.fill_to = Vector2(1.0, 0.5)
	var extent := Vector2.ONE * radius
	canvas.draw_texture_rect(_radial, Rect2(center - extent, 2 * extent), false, tint)


static func city_underlay(canvas: CanvasItem, rect: Rect2) -> void:
	if _underlay == null:
		var path := "res://assets/textures/maps_v2/city_luxury_underlay_2048.webp"
		if not ResourceLoader.exists(path):
			path = "res://assets/textures/maps_v2/city_iso_2048.webp"
		if ResourceLoader.exists(path):
			_underlay = load(path) as Texture2D
	if _underlay != null:
		var tex_size := _underlay.get_size()
		var crop := rect.size / maxf(rect.size.x / tex_size.x, rect.size.y / tex_size.y)
		canvas.draw_texture_rect_region(_underlay, rect, Rect2((tex_size - crop) / 2, crop), Color(0.89, 0.81, 0.67, 0.44))


static func survey_sheet(canvas: CanvasItem, rect: Rect2, mono_font: Font = null) -> void:
	canvas.draw_rect(rect, PAPER, true)
	var cols: int = 8
	var rows: int = 5
	var step_x: float = rect.size.x / float(cols)
	var step_y: float = rect.size.y / float(rows)

	# Sub-grid half-steps in ultra-subtle slate
	for c in range(1, cols * 2):
		if c % 2 == 1:
			var hx: float = rect.position.x + float(c) * step_x * 0.5
			canvas.draw_line(Vector2(hx, rect.position.y), Vector2(hx, rect.end.y), Color(GRID, 0.45), 1.0)
	for r in range(1, rows * 2):
		if r % 2 == 1:
			var hy: float = rect.position.y + float(r) * step_y * 0.5
			canvas.draw_line(Vector2(rect.position.x, hy), Vector2(rect.end.x, hy), Color(GRID, 0.45), 1.0)

	# Major survey sector grid + registration crosshairs
	for c in range(1, cols):
		var x: float = rect.position.x + float(c) * step_x
		canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), GRID_MAJOR, 1.0)
		canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.position.y + 5.0), TICK, 1.0)
		canvas.draw_line(Vector2(x, rect.end.y - 5.0), Vector2(x, rect.end.y), TICK, 1.0)
	for r in range(1, rows):
		var y: float = rect.position.y + float(r) * step_y
		canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), GRID_MAJOR, 1.0)
		canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.position.x + 5.0, y), TICK, 1.0)
		canvas.draw_line(Vector2(rect.end.x - 5.0, y), Vector2(rect.end.x, y), TICK, 1.0)
		for c in range(1, cols):
			var cross := Vector2(rect.position.x + float(c) * step_x, y)
			canvas.draw_line(cross - Vector2(3.5, 0.0), cross + Vector2(3.5, 0.0), Color(WALL, 0.55), 1.0)
			canvas.draw_line(cross - Vector2(0.0, 3.5), cross + Vector2(0.0, 3.5), Color(WALL, 0.55), 1.0)

	# Perimeter margin frame and sector labels
	var inset := rect.grow(-4.0)
	canvas.draw_rect(inset, Color(WALL, 0.35), false, 1.0)
	if mono_font != null:
		for c in cols:
			var lx: float = rect.position.x + (float(c) + 0.5) * step_x
			var tag: String = COL_LABELS[c] if c < COL_LABELS.size() else str(c + 1)
			canvas.draw_string(mono_font, Vector2(lx - 4.0, rect.position.y + 15.0), tag, HORIZONTAL_ALIGNMENT_LEFT, 16.0, 10, MARGIN_TEXT)
		for r in rows:
			var ly: float = rect.position.y + (float(r) + 0.5) * step_y + 4.0
			canvas.draw_string(mono_font, Vector2(rect.position.x + 8.0, ly), "%02d" % (r + 1), HORIZONTAL_ALIGNMENT_LEFT, 22.0, 10, MARGIN_TEXT)


static func draw_dashed_polyline(canvas: Ink, points: PackedVector2Array, color: Color, width: float, dash_len: float = 8.0, gap_len: float = 5.0) -> void:
	if canvas == null or points.size() < 2:
		return
	var cycle: float = maxf(dash_len + gap_len, 1.0)
	var accum: float = 0.0
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var seg: Vector2 = b - a
		var seg_len: float = seg.length()
		if seg_len < 0.001:
			continue
		var dir: Vector2 = seg / seg_len
		var pos: float = 0.0
		while pos < seg_len - 0.0001:
			var phase: float = fmod(accum + pos, cycle)
			if phase < dash_len - 0.0001:
				var end_pos: float = minf(seg_len, pos + (dash_len - phase))
				canvas.line(a + dir * pos, a + dir * end_pos, color, width)
				pos = end_pos
			else:
				pos += maxf(0.0001, cycle - phase)
		accum += seg_len


static func draw_district_silhouette(canvas: Ink, idx: int, center: Vector2, scale_r: float) -> void:
	if canvas == null or scale_r < 4.0:
		return
	var fill := Color(ROOF, 0.72)
	var edge := Color(WALL, 0.65)
	var r: float = scale_r
	match idx:
		0: # Outskirts Courtyard (suburbs): scattered cottages around an entry yard
			for off: Vector3 in [Vector3(-1.3, -0.5, 0.12), Vector3(0.4, -0.9, -0.18), Vector3(1.1, 0.35, 0.08), Vector3(-0.7, 0.75, 0.25)]:
				var p: Vector2 = center + Vector2(off.x, off.y) * (r * 0.68)
				_draw_rot_box(canvas, p, Vector2(r * 0.56, r * 0.38), off.z, fill, edge)
		1: # Old Depot Lane: rail-side tram depot shed + flanking service bays
			_draw_rot_box(canvas, center + Vector2(0.0, -r * 0.35), Vector2(r * 1.45, r * 0.42), -0.16, fill, edge)
			_draw_rot_box(canvas, center + Vector2(0.0, r * 0.35), Vector2(r * 1.15, r * 0.34), -0.16, fill, edge)
		2: # Quiet Panel Blocks: staggered panel housing slabs around inner court
			for row: int in 3:
				var p: Vector2 = center + Vector2(float(row - 1) * 0.42, float(row - 1) * 0.56) * (r * 0.72)
				_draw_rot_box(canvas, p, Vector2(r * 1.05, r * 0.32), -0.18, fill, edge)
		3: # Abandoned Clinic: symmetrical H-wing hospital compound + ambulance bay
			_draw_rot_box(canvas, center, Vector2(r * 1.25, r * 0.36), 0.06, fill, edge)
			_draw_rot_box(canvas, center + Vector2(-r * 0.58, 0.0), Vector2(r * 0.36, r * 1.02), 0.06, fill, edge)
			_draw_rot_box(canvas, center + Vector2(r * 0.58, 0.0), Vector2(r * 0.36, r * 1.02), 0.06, fill, edge)
		4: # Canal Embankment: riverside quay wall + canal boathouse & pier pilings
			_draw_rot_box(canvas, center + Vector2(0.0, -r * 0.36), Vector2(r * 1.38, r * 0.44), -0.14, fill, edge)
			_draw_rot_box(canvas, center + Vector2(-r * 0.36, r * 0.38), Vector2(r * 0.62, r * 0.36), -0.14, fill, edge)
		5: # Railway Overpass: twin switchhouse arches flanking the freight rail bridge
			_draw_rot_box(canvas, center + Vector2(-r * 0.48, 0.0), Vector2(r * 0.42, r * 1.02), 0.14, fill, edge)
			_draw_rot_box(canvas, center + Vector2(r * 0.48, 0.0), Vector2(r * 0.42, r * 1.02), 0.14, fill, edge)
			canvas.line(center + Vector2(-r * 0.85, -r * 0.18), center + Vector2(r * 0.85, -r * 0.18), edge, 1.2)
		6: # Closed Market Square: covered octagonal hall + perimeter trading stalls
			_draw_rot_box(canvas, center, Vector2(r * 1.15, r * 0.78), 0.08, fill, edge)
			_draw_rot_box(canvas, center, Vector2(r * 0.55, r * 0.36), 0.08, Color(PAPER, 0.8), Color(WALL, 0.5))
		7: # Factory Quarters: twin saw-tooth mill halls + brick smokestack
			_draw_rot_box(canvas, center + Vector2(-r * 0.24, -r * 0.26), Vector2(r * 1.24, r * 0.46), 0.18, fill, edge)
			_draw_rot_box(canvas, center + Vector2(r * 0.10, r * 0.36), Vector2(r * 1.05, r * 0.42), 0.18, fill, edge)
			canvas.disc(center + Vector2(r * 0.72, -r * 0.46), r * 0.25, fill)
			canvas.arc(center + Vector2(r * 0.72, -r * 0.46), r * 0.25, 0.0, TAU, 16, edge, 1.0)
		8: # Substation Approach: HV transformer yard & insulator busbars
			_draw_rot_box(canvas, center, Vector2(r * 1.32, r * 0.88), 0.0, fill, edge)
			for gx: float in [-0.4, 0.0, 0.4]:
				canvas.line(center + Vector2(gx * r, -r * 0.44), center + Vector2(gx * r, r * 0.44), Color(WALL, 0.48), 1.0)
				canvas.disc(center + Vector2(gx * r, 0.0), r * 0.12, edge)
		9: # Central Avenue: twin grand boulevards + central fountain rotary
			_draw_rot_box(canvas, center + Vector2(-r * 0.55, -r * 0.35), Vector2(r * 0.68, r * 0.40), 0.0, fill, edge)
			_draw_rot_box(canvas, center + Vector2(r * 0.55, r * 0.35), Vector2(r * 0.68, r * 0.40), 0.0, fill, edge)
			canvas.arc(center, r * 0.40, 0.0, TAU, 16, edge, 1.1)
		10: # Last Streetlight Square: central turbine hall + twin cooling towers
			_draw_rot_box(canvas, center + Vector2(-r * 0.25, 0.28 * r), Vector2(r * 1.35, r * 0.60), -0.10, fill, edge)
			for tx: float in [-0.36, 0.36]:
				var tc := center + Vector2(tx * r * 1.2, -r * 0.48)
				canvas.disc(tc, r * 0.34, fill)
				canvas.arc(tc, r * 0.34, 0.0, TAU, 18, edge, 1.1)
				canvas.arc(tc, r * 0.16, 0.0, TAU, 14, Color(WALL, 0.4), 1.0)


static func _draw_rot_box(canvas: Ink, center: Vector2, size: Vector2, angle: float, fill: Color, edge: Color) -> void:
	var h := size * 0.5
	var corners := PackedVector2Array([
		center + Vector2(-h.x, -h.y).rotated(angle),
		center + Vector2(h.x, -h.y).rotated(angle),
		center + Vector2(h.x, h.y).rotated(angle),
		center + Vector2(-h.x, h.y).rotated(angle),
	])
	canvas.quad(corners, fill)
	var closed := PackedVector2Array([corners[0], corners[1], corners[2], corners[3], corners[0]])
	canvas.path(closed, edge, 1.0)


static func draw_block(canvas: CanvasItem, center: Vector2, span: float, angle: float) -> void:
	# Kept only for API compatibility if external tools call draw_block directly.
	var layer := Ink.new()
	_draw_rot_box(layer, center, Vector2(span * 1.5, span * 0.8), angle, ROOF, WALL)
	layer.paint(canvas)


static func draw_organic_city_map(
	canvas: CanvasItem,
	rect: Rect2,
	current_district_1_based: int,
	progress: Array[int],
	district_names: Array[String],
	font: Font
) -> void:
	Style3OrganicCityMap.draw_city_map(canvas, rect, current_district_1_based, progress, district_names, font)
