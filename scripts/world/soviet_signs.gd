extends RefCounted
## The signs of a district (the Soviet canon of Session 27): stencilled Russian words on the ground floor of the skyline's blocks and on avenue plaques, diegetic and the same in every locale; the interface is never touched.
## The bundled fonts hold no Cyrillic, so the words are drawn once by a Label in a SubViewport with the engine's own font (Open Sans, which holds it), baked to a texture with mipmaps, and every sign of
## the district is one quad of one MultiMesh (assets/shaders/soviet_sign.gdshader). Nothing is drawn headless or at the Low tier (a block without windows has no storeys to hang a sign on either).

const _SHADER := preload("res://assets/shaders/soviet_sign.gdshader")
const ATLAS_W: int = 1024
const ROW_PX: int = 128
const FONT_PX: int = 96
## A sign is 1 m tall (the letters about 0.55 m) and hangs between the pavement and the first row of windows (the windows start at 1.95 m).
const SIGN_H: float = 1.0
const SIGN_Y: float = 1.2
const SIGNS: int = 5
## The clear space between two signs on one face, and the tries a sign has to find it.
const GAP: float = 0.4
const PLACE_TRIES: int = 24
## Enamel is passive at every grid stage. Actual street/flashlight lighting
## reveals it; restoring power cannot light lettering on an unlit wall.
const LIT_BY_STAGE: Array[float] = [0.0, 0.0, 0.0, 0.0]
const HAZARD: Array[String] = ["ОПАСНО", "ВЫСОКОЕ НАПРЯЖЕНИЕ", "ВХОД ВОСПРЕЩЁН", "ПРОХОД ЗАПРЕЩЁН", "НЕ ВХОДИТЬ"]
const YELLOW: Array[String] = ["АЗС", "БЕНЗИН", "ХЛЕБ"]
const WORDS := {
	&"suburbs": ["ПРОДУКТЫ", "ХЛЕБ", "ПОЧТА", "АПТЕКА"],
	&"residential": ["ГАСТРОНОМ", "ОПТИКА", "ПОЧТА", "ПАРИКМАХЕРСКАЯ", "АПТЕКА"],
	&"park": ["ПАРК КУЛЬТУРЫ", "ТАКСОФОН", "ВХОД"],
	&"school": ["ШКОЛА 7", "ВХОД"],
	&"hospital": ["БОЛЬНИЦА", "ПРИЁМНОЕ ОТДЕЛЕНИЕ", "АПТЕКА"],
	&"gas_station": ["АЗС", "БЕНЗИН", "ВЫЕЗД"],
	&"police": ["МИЛИЦИЯ", "ДЕЖУРНАЯ ЧАСТЬ", "ПОЧТА"],
	&"warehouses": ["СКЛАД 3", "ДЕПО", "ПОГРУЗКА"],
	&"industrial": ["ЦЕХ 2", "ОПАСНО", "ВХОД ВОСПРЕЩЁН"],
	&"substation": ["ПОДСТАНЦИЯ", "ВЫСОКОЕ НАПРЯЖЕНИЕ", "НЕ ВХОДИТЬ"],
	&"power_station": ["ЭЛЕКТРОСТАНЦИЯ", "ОПАСНО", "ПРОХОД ЗАПРЕЩЁН"],
}

static func words_of(district_id: StringName) -> Array[String]:
	var found: Array[String] = []
	found.assign(WORDS.get(district_id, WORDS[&"suburbs"]))
	return found

## The size a word is drawn at: FONT_PX, smaller for a word that would not fit the row of the atlas (the end of "ВЫСОКОЕ НАПРЯЖЕНИЕ" and of "ПРИЁМНОЕ ОТДЕЛЕНИЕ" was cut off at 96 px).
static func font_px(word: String, font: Font) -> int:
	var wide: float = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_PX).x
	return mini(FONT_PX, int(FONT_PX * ATLAS_W / (wide * 1.06)))

## How much of the 1024 px row of the atlas the letters of `word` fill, and the width in metres of that sign (a row is ATLAS_W / ROW_PX signs tall).
static func fill_of(word: String, font: Font) -> float:
	return clampf(font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px(word, font)).x / ATLAS_W * 1.06, 0.05, 1.0)

static func width_of(fill: float) -> float:
	return fill * ATLAS_W / ROW_PX * SIGN_H

## Where each sign goes, as (face, x): a face wide enough for it and clear of the signs already on it by GAP (v10 N013: the word of the power station and its hazard word were drawn over each other).
## Try deterministic edge slots if the initial sample misses; skip impossible placements.
static func place(widths: Array[float], sign_w: Array[float], rng: RandomNumberGenerator, entries: Array[Vector2] = []) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	for i in sign_w.size():
		var spot := Vector2(-1, 0)
		for _try in PLACE_TRIES:
			var k: int = rng.randi() % widths.size()
			var span: float = maxf(0.0, widths[k] * 0.5 - sign_w[i] * 0.5 - 0.6)
			var pick := Vector2(k, rng.randf_range(-span, span))
			if k < entries.size() and absf(pick.y - entries[k].x) < (sign_w[i] + entries[k].y) * 0.5 + 0.58:
				continue
			if widths[k] >= sign_w[i] + 1.4 and _clear(spots, sign_w, pick, sign_w[i]):
				spot = pick
				break
		if spot.x < 0:
			for k in widths.size():
				var end := (widths[k] - sign_w[i]) * 0.5 - 0.7
				if end < 0.0:
					continue
				for x in [-end, 0.0, end]:
					var pick := Vector2(k, x)
					if k < entries.size() and absf(pick.y - entries[k].x) < (sign_w[i] + entries[k].y) * 0.5 + 0.58:
						continue
					if _clear(spots, sign_w, pick, sign_w[i]):
						spot = pick
						break
				if spot.x >= 0:
					break
		spots.append(spot)
	return spots

static func _clear(spots: Array[Vector2], sign_w: Array[float], at: Vector2, w: float) -> bool:
	for j in spots.size():
		if spots[j].x == at.x and absf(spots[j].y - at.y) < (sign_w[j] + w) * 0.5 + GAP:
			return false
	return true

## `fronts` are the front faces of the skyline's blocks at the ground (z toward the street) and `widths` their widths; the signs are laid on them from a stream of the district's own.
static func build(parent: Node3D, district_id: StringName, fronts: Array[Transform3D], widths: Array[float], entries: Array[Vector2] = []) -> void:
	if DisplayServer.get_name() == "headless" or fronts.is_empty() or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	var words: Array[String] = words_of(district_id)
	var font: Font = ThemeDB.fallback_font
	var viewport := SubViewport.new()
	viewport.size = Vector2i(ATLAS_W, ROW_PX * words.size())
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var fills: Array[float] = []
	for i in words.size():
		var px: int = font_px(words[i], font)
		var label := Label.new()
		label.text = words[i]
		label.position = Vector2(0.0, i * ROW_PX)
		label.size = Vector2(ATLAS_W, ROW_PX)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", font)
		label.add_theme_font_size_override("font_size", px)
		label.add_theme_color_override("font_color", Color.WHITE)
		viewport.add_child(label)
		fills.append(fill_of(words[i], font))
	parent.add_child(viewport)
	await parent.get_tree().process_frame
	if not is_instance_valid(viewport) or viewport.is_queued_for_deletion():
		return
	if not viewport.is_inside_tree() or not is_instance_valid(parent) or parent.is_queued_for_deletion():
		viewport.queue_free()
		return
	await RenderingServer.frame_post_draw
	if not is_instance_valid(viewport) or viewport.is_queued_for_deletion():
		return
	if not viewport.is_inside_tree() or not is_instance_valid(parent) or parent.is_queued_for_deletion() or viewport.get_parent() != parent:
		viewport.queue_free()
		return
	var image: Image = viewport.get_texture().get_image()
	viewport.queue_free()
	if image == null or image.is_empty():
		return
	image.generate_mipmaps()
	# B10 markers are already present after the atlas draw. Constrain
	# the search to our district: an outgoing world can still exist on
	# this frame. The plaque uses the existing atlas, not another mesh draw.
	var plaques := _plaque_faces(parent)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("signs_" + String(district_id))
	var sign_w: Array[float] = []
	for i in SIGNS:
		sign_w.append(width_of(fills[i % words.size()]))
	var spots: Array[Vector2] = place(widths, sign_w, rng, entries)
	var count := 0
	for spot in spots:
		count += int(spot.x >= 0)
	mm.instance_count = count + plaques.size()
	var placed := 0
	for i in SIGNS:
		if spots[i].x < 0:
			continue
		var row: int = i % words.size()
		mm.set_instance_transform(placed, fronts[int(spots[i].x)] * Transform3D(Basis.from_scale(Vector3(sign_w[i], SIGN_H, 1.0)), Vector3(spots[i].y, SIGN_Y, 0.07)))
		mm.set_instance_custom_data(placed, Color(float(row), fills[row], rng.randf(), _paint(words[row])))
		placed += 1
	# The main district name reads on the closest prop; short alternate
	# civic words remain on the larger perimeter building faces.
	for i in plaques.size():
		var plaque := plaques[i]
		var width := width_of(fills[0])
		var scale := minf(0.50, float(plaque.width) / maxf(width, 0.001))
		var face: Transform3D = plaque.transform
		face.basis = face.basis.scaled_local(Vector3(width * scale, SIGN_H * scale, 1.0))
		mm.set_instance_transform(count + i, face)
		mm.set_instance_custom_data(count + i, Color(0.0, fills[0], rng.randf(), _paint(words[0])))
	var mat := ShaderMaterial.new()
	mat.shader = _SHADER
	mat.set_shader_parameter("atlas", ImageTexture.create_from_image(image))
	mat.set_shader_parameter("rows", float(words.size()))
	mat.set_shader_parameter("detail", float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2)))
	var signs := MultiMeshInstance3D.new()
	signs.name = "Signs"
	signs.multimesh = mm
	signs.material_override = mat
	signs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_stage(signs, PowerGrid.get_stage(district_id))
	# The front face of the steel blank is 4 mm behind the original stencil.
	# Six dissimilar widths still use a single batch for all blanks and bolts.
	_backplates(signs)
	parent.add_child(signs)

## All plate detail is opaque and lit. A pressed bevel, rubbed border, rusty
## corners and dark fasteners share one vertex-coloured mesh and one material.
static func _backplates(signs: MultiMeshInstance3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := Vector2(0.50, 0.50)
	var inner := Vector2(0.487, 0.451)
	var face := Color("#31454a")
	var rim := Color("#928b72")
	var edge := Color("#544337")
	for k in 4:
		var a := _plate_corner(k)
		var b := _plate_corner((k + 1) % 4)
		_tile(st, a * outer, b * outer, b * inner, a * inner, -0.010, edge if k == 2 else rim)
	_tile(st, Vector2(-inner.x, inner.y), Vector2(inner.x, inner.y),
			Vector2(inner.x, -inner.y), Vector2(-inner.x, -inner.y), -0.010, face)
	for k in 4:
		var hand := _plate_corner(k)
		var center := hand * Vector2(0.458, 0.365)
		# Water runs from the screw, feathering into the surviving enamel.
		_tile(st, center + Vector2(-0.008, 0.0), center + Vector2(0.009, 0.0),
				center + Vector2(0.006, -0.063), center + Vector2(-0.002, -0.076), -0.009, Color("#875f43"))
		var rad := Vector2(0.008, 0.027)
		_tile(st, center + Vector2(-rad.x, 0), center + Vector2(0, rad.y),
				center + Vector2(rad.x, 0), center + Vector2(0, -rad.y), -0.006, Color("#aa9c80"))
	st.index()
	var plate_mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.metallic = 0.20
	mat.roughness = 0.64
	mat.metallic_specular = 0.38
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = plate_mesh
	mm.instance_count = signs.multimesh.instance_count
	for i in mm.instance_count:
		mm.set_instance_transform(i, signs.multimesh.get_instance_transform(i))
	var blanks := MultiMeshInstance3D.new()
	blanks.name = "EnamelBlanks"
	blanks.multimesh = mm
	blanks.material_override = mat
	blanks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	signs.add_child(blanks)

static func _plate_corner(index: int) -> Vector2:
	match index:
		0: return Vector2(-1, 1)
		1: return Vector2(1, 1)
		2: return Vector2(1, -1)
	return Vector2(-1, -1)

static func _tile(st: SurfaceTool, a: Vector2, b: Vector2, c: Vector2, d: Vector2, z: float, ink: Color) -> void:
	for p: Vector2 in [a, b, c, a, c, d]:
		st.set_normal(Vector3.BACK)
		st.set_color(ink)
		st.add_vertex(Vector3(p.x, p.y, z))

static func _plaque_faces(parent: Node3D) -> Array[Dictionary]:
	var plaques: Array[Dictionary] = []
	if not is_instance_valid(parent) or not parent.is_inside_tree():
		return plaques
	var props := parent.get_parent() as CityStreetProps
	if props == null:
		return plaques
	var local_from_world := parent.global_transform.affine_inverse()
	for node in parent.get_tree().get_nodes_in_group(&"civic_sign_face"):
		if node is Marker3D and props.is_ancestor_of(node) and not node.is_queued_for_deletion():
			plaques.append({
				"transform": local_from_world * node.global_transform,
				"width": node.get_meta(&"civic_width", 0.0),
			})
	return plaques


static func set_stage(signs: MultiMeshInstance3D, stage: int) -> void:
	var s := stage if stage >= 0 and stage < LIT_BY_STAGE.size() else 0
	(signs.material_override as ShaderMaterial).set_shader_parameter("lit", LIT_BY_STAGE[s])

## The paint of a word: 2 faded red for a warning, 1 faded yellow for the road and the bread, 0 bone for the rest.
static func _paint(word: String) -> float:
	if HAZARD.has(word):
		return 2.0
	return 1.0 if YELLOW.has(word) else 0.0
