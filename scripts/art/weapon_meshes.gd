extends RefCounted
## Original close-up props. The first-person and pickup paths share one signed
## outline per variant, two material slots, and the existing animation nodes.

const _GUN_SHADER := preload("res://assets/shaders/viewmodel_gun.gdshader")
const _METAL_ALBEDO := preload("res://assets/textures/pbr/rusted_metal_albedo.webp")
const _METAL_NORMAL := preload("res://assets/textures/pbr/rusted_metal_normal.webp")
const _METAL_ROUGH := preload("res://assets/textures/pbr/rusted_metal_rough.webp")
const _WOOD_ALBEDO := preload("res://assets/textures/surfaces/bench_wood_512.webp")
const _WOOD_NORMAL := preload("res://assets/textures/pbr/plywood_normal.webp")
const _WOOD_ROUGH := preload("res://assets/textures/pbr/plywood_rough.webp")
## Cross-sections, clockwise from the top left, in half-widths and half-heights.
## BLOCK is milled stock with a narrow chamfer, DOME a slide or receiver cover,
## STOCK carved wood, ROUND a turned part.
const BLOCK := [Vector2(-0.72, 1), Vector2(0.72, 1), Vector2(1, 0.70), Vector2(1, -0.70),
		Vector2(0.72, -1), Vector2(-0.72, -1), Vector2(-1, -0.70), Vector2(-1, 0.70)]
const DOME := [Vector2(-0.36, 1), Vector2(0.36, 1), Vector2(0.83, 0.77), Vector2(1, 0.32), Vector2(1, -0.88),
		Vector2(0.86, -1), Vector2(-0.86, -1), Vector2(-1, -0.88), Vector2(-1, 0.32), Vector2(-0.83, 0.77)]
const STOCK := [Vector2(-0.41, 1), Vector2(0.41, 1), Vector2(0.95, 0.53), Vector2(0.97, -0.38),
		Vector2(0.54, -1), Vector2(-0.54, -1), Vector2(-0.97, -0.38), Vector2(-0.95, 0.53)]
const ROUND := [Vector2(-0.3827, 0.9239), Vector2(0.3827, 0.9239), Vector2(0.9239, 0.3827), Vector2(0.9239, -0.3827),
		Vector2(0.3827, -0.9239), Vector2(-0.3827, -0.9239), Vector2(-0.9239, -0.3827), Vector2(-0.9239, 0.3827)]
const PLAIN := Color(1, 0, 0)
const GROOVED := Color(1, 0, 1)
const FRONT := 1
const REAR := 2
## No edge to rub on a turned or carved part: far from every corner, in metres.
const _NO_EDGE := Vector2(0.05, 0.05)
const HELD_FORWARD_M: float = 0.1
const MOVING: Dictionary = {&"pistol": "Slide", &"rifle": "Bolt", &"shotgun": "Pump"}

static var _materials: Dictionary = {}
static var _models: Dictionary = {}

## One closed part. Each artist key is (depth, vertical offset, half-width,
## half-height); `caps` closes its ends; `ink` goes to COLOR: shade, rubber, moulded grooves.
static func _shell(keys: Array, rim: Array, accent := false, caps := FRONT | REAR, at := Vector3.ZERO, rot := Vector3.ZERO, ink := PLAIN) -> Array:
	return [&"shell", keys, at, rot, int(accent), rim, caps, ink]

static func _bar(size: Vector3, at: Vector3, rot := Vector3.ZERO, accent := false, ink := PLAIN) -> Array:
	return [&"bar", size, at, rot, int(accent), [], 0, ink]

## A turned tube with a crowned muzzle: outer wall, lip, and a black bore.
static func _barrel(rear: float, tip: float, y: float, radius: float, brake := 0.0) -> Array:
	var r := maxf(radius, brake)
	var keys: Array = [Vector4(tip + 0.008, y, r * 0.58, r * 0.58), Vector4(tip, y, r * 0.70, r * 0.70), Vector4(tip + 0.003, y, r, r)]
	if brake > radius:
		keys.append(Vector4(tip + 0.034, y, r, r))
		keys.append(Vector4(tip + 0.036, y, radius, radius))
	keys.append(Vector4(rear, y, radius, radius))
	return _shell(keys, ROUND, false, FRONT)

static func _point(k: Vector4, r: Vector2) -> Vector3:
	return Vector3(r.x * k.z, k.y + r.y * k.w, k.x)

## Rounded corners from flat stock: every vertex takes the normals of the faces
## around it weighted by area, so the wide faces stay true and the chamfers roll.
static func _mean_normal(faces: Array[Vector3], own: Vector3) -> Vector3:
	var sum := Vector3.ZERO
	for n: Vector3 in faces:
		if n.length_squared() > 0.0 and n.normalized().dot(own) > 0.34:
			sum += n
	return sum.normalized() if sum.length_squared() > 0.0 else own

static func _emit(st: SurfaceTool, p: Array, n: Array, wear: Array, ink: Color, facing: Vector3) -> void:
	# Planar mapping in metres, the grain running along the part.
	var tangent := Vector3.FORWARD.slide(facing).normalized()
	if tangent.length_squared() < 0.1:
		tangent = Vector3.RIGHT
	var bitangent := facing.cross(tangent)
	var order := [0, 1, 2] if (Vector3(p[1]) - p[0]).cross(Vector3(p[2]) - p[0]).dot(facing) < 0.0 else [0, 2, 1]
	for i: int in order:
		st.set_normal(n[i])
		st.set_color(ink)
		st.set_uv(Vector2(Vector3(p[i]).dot(tangent) * 4.0 + 0.23, Vector3(p[i]).dot(bitangent) * 6.0 + 0.47))
		st.set_uv2(wear[i])
		st.add_vertex(p[i])

static func _contour(keys: Array, rim: Array, caps: int, ink: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := rim.size()
	var normals: Array = []
	for s: int in keys.size() - 1:
		var row: Array[Vector3] = []
		for j: int in sides:
			var a := _point(keys[s], rim[j])
			var c := _point(keys[s + 1], rim[(j + 1) % sides])
			# Twice the area of the quad, pointing out.
			row.append((c - a).cross(_point(keys[s], rim[(j + 1) % sides]) - _point(keys[s + 1], rim[j])))
		var middle: Vector2 = (Vector2(rim[0]) + Vector2(rim[1])) * 0.5
		if row[0].dot(Vector3(middle.x, middle.y, 0.0)) < 0.0 and Vector4(keys[s]).x < Vector4(keys[s + 1]).x:
			for j: int in sides:
				row[j] = -row[j]
		normals.append(row)
	var hard := rim != ROUND and rim != STOCK
	for s: int in keys.size() - 1:
		# A lip runs back toward the bore: its wall faces the axis.
		var inward := Vector4(keys[s]).x >= Vector4(keys[s + 1]).x
		var shade := Color(0.10, 0, 0) if inward and Vector4(keys[s]).z < Vector4(keys[s + 1]).z * 0.95 and s == 0 else ink
		for j: int in sides:
			var j2 := (j + 1) % sides
			var pts := [_point(keys[s], rim[j]), _point(keys[s], rim[j2]), _point(keys[s + 1], rim[j2]), _point(keys[s + 1], rim[j])]
			var own: Vector3 = Vector3(normals[s][j]).normalized()
			var ns: Array = []
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 0)]:
				var around: Array[Vector3] = []
				for ds: int in [-1, 0]:
					var row := s + corner.x + ds
					if row >= 0 and row < normals.size():
						around.append(normals[row][(j + corner.y + sides - 1) % sides])
						around.append(normals[row][(j + corner.y) % sides])
				ns.append(_mean_normal(around, own))
			var width: float = Vector3(pts[0]).distance_to(pts[1])
			var chamfer: bool = hard and Vector2(rim[j]).distance_to(rim[j2]) < 0.45
			var w0 := _NO_EDGE if not hard else (Vector2.ZERO if chamfer else Vector2(0.0, width))
			var w1 := _NO_EDGE if not hard else (Vector2.ZERO if chamfer else Vector2(width, 0.0))
			_emit(st, [pts[0], pts[1], pts[2]], [ns[0], ns[1], ns[2]], [w0, w1, w1], shade, own)
			_emit(st, [pts[0], pts[2], pts[3]], [ns[0], ns[2], ns[3]], [w0, w1, w0], shade, own)
	for end: int in [0, keys.size() - 1]:
		if caps & (FRONT if end == 0 else REAR) == 0:
			continue
		var k: Vector4 = keys[end]
		var n := Vector3.FORWARD if end == 0 else Vector3.BACK
		var bored := end == 0 and Vector4(keys[1]).x < k.x
		var heart := Vector2.ONE * minf(k.z, k.w)
		for j: int in sides:
			_emit(st, [Vector3(0.0, k.y, k.x), _point(k, rim[j]), _point(k, rim[(j + 1) % sides])], [n, n, n],
					[heart, Vector2.ZERO, Vector2.ZERO] if hard else [_NO_EDGE, _NO_EDGE, _NO_EDGE], Color(0.03, 0, 0) if bored else ink, n)
	return _finished(st)

static func _box(size: Vector3, ink: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	for axis: int in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for side: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = side
			var pts: Array = []
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p := n * h
				p[u] = corner.x * h[u]
				p[v] = corner.y * h[v]
				pts.append(p)
			# Small parts wear along their short side only.
			var across := size[v] < size[u]
			var w := minf(size[u], size[v])
			var a := Vector2(0.0, w)
			var b := Vector2(w, 0.0)
			var wear := [a, a if across else b, b, b if across else a]
			_emit(st, [pts[0], pts[1], pts[2]], [n, n, n], [wear[0], wear[1], wear[2]], ink, n)
			_emit(st, [pts[0], pts[2], pts[3]], [n, n, n], [wear[0], wear[2], wear[3]], ink, n)
	return _finished(st)

static func _finished(st: SurfaceTool) -> ArrayMesh:
	st.index()
	st.generate_tangents()
	return st.commit()

static func _build(parts: Array, basis := Basis.IDENTITY) -> ArrayMesh:
	var tools: Array[SurfaceTool] = [SurfaceTool.new(), SurfaceTool.new()]
	var used := [false, false]
	for st in tools:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Array in parts:
		var v: Vector3 = p[3] * (PI / 180.0)
		var xf := Transform3D(basis * Basis.from_euler(v), basis * Vector3(p[2]))
		var src: Mesh = _contour(p[1], p[5], p[6], p[7]) if p[0] == &"shell" else _box(p[1], p[7])
		tools[p[4]].append_from(src, 0, xf)
		used[p[4]] = true
	var mesh := ArrayMesh.new()
	for s in tools.size():
		if used[s]:
			tools[s].commit(mesh)
			# A part of wood alone has one surface. Its name tells which of the two materials it is made of.
			mesh.surface_set_name(mesh.get_surface_count() - 1, str(s))
	return mesh

## A trigger guard bent from flat strip, and the trigger inside it.
static func _guard(y: float, z: float, drop: float, reach: float) -> Array:
	return [
		# The frame over it keeps the sky off the lower strap.
		_bar(Vector3(0.008, 0.0028, reach * 1.08), Vector3(0, y - drop, z), Vector3.ZERO, false, Color(0.55, 0, 0)),
		_bar(Vector3(0.008, 0.0028, drop * 1.12), Vector3(0, y - drop * 0.50, z - reach * 0.66), Vector3(68, 0, 0), false, Color(0.75, 0, 0)),
		_bar(Vector3(0.006, drop * 0.66, 0.0036), Vector3(0, y - drop * 0.40, z + reach * 0.06), Vector3(-14, 0, 0))]

## Cocking serrations: a raised rib per cut, on both flanks.
static func _serrations(half_width: float, y: float, height: float, z: float, count: int, pitch: float, lean: float) -> Array:
	var cuts: Array = []
	for i: int in count:
		cuts.append(_bar(Vector3(half_width * 2.0 + 0.0022, height, pitch * 0.46), Vector3(0, y, z - pitch * i), Vector3(lean, 0, 0)))
	return cuts

static func _pistol_parts() -> Array:
	var fixed := [
		# Dust cover, rails and the beaver tail behind the web of the hand.
		_shell([Vector4(-0.158, 0.001, 0.0125, 0.0095), Vector4(-0.152, 0.0, 0.0150, 0.0120), Vector4(-0.112, -0.001, 0.0162, 0.0145),
				Vector4(0.010, -0.002, 0.0165, 0.0160), Vector4(0.027, 0.004, 0.0120, 0.0070)], BLOCK),
		# Bakelite grip with a palm swell, over a steel magazine base.
		_shell([Vector4(-0.106, -0.016, 0.0150, 0.0215), Vector4(-0.095, -0.013, 0.0185, 0.0240),
				Vector4(-0.057, -0.002, 0.0190, 0.0235), Vector4(-0.014, 0.011, 0.0165, 0.0210)],
				STOCK, true, FRONT, Vector3(0.0, 0.0, 0.004), Vector3(-90, 0, 0), GROOVED),
		_bar(Vector3(0.027, 0.005, 0.043), Vector3(0, -0.109, 0.020), Vector3(-5, 0, 0)),
		# Slide stop, safety lever and take-down pin on the thumb side.
		_bar(Vector3(0.0360, 0.0042, 0.026), Vector3(0, 0.0085, -0.052)),
		_bar(Vector3(0.0375, 0.0080, 0.0085), Vector3(0, 0.0085, -0.036), Vector3(-20, 0, 0)),
		_bar(Vector3(0.0065, 0.019, 0.0075), Vector3(0, 0.034, 0.0155), Vector3(-32, 0, 0))]
	fixed.append_array(_guard(-0.016, -0.066, 0.027, 0.046))
	var slide := [
		_shell([Vector4(-0.213, 0.030, 0.0115, 0.0125), Vector4(-0.209, 0.031, 0.0150, 0.0160), Vector4(-0.186, 0.032, 0.0165, 0.0180),
				Vector4(-0.003, 0.032, 0.0170, 0.0185), Vector4(0.004, 0.031, 0.0155, 0.0165)], DOME),
		_barrel(-0.205, -0.226, 0.031, 0.0072),
		# Ejection port with the bright chamber hood standing in it.
		_bar(Vector3(0.0125, 0.0062, 0.040), Vector3(0.0085, 0.0455, -0.098), Vector3(0, 0, -34), false, Color(0.16, 0, 0)),
		# Sights: a ramped blade, and a rear block cut by its notch.
		_bar(Vector3(0.0036, 0.0075, 0.012), Vector3(0, 0.0525, -0.194), Vector3(-12, 0, 0))]
	for side: float in [-1.0, 1.0]:
		slide.append(_bar(Vector3(0.0066, 0.0088, 0.0100), Vector3(0.0068 * side, 0.0540, -0.014), Vector3(8, 0, 0)))
	slide.append(_bar(Vector3(0.0200, 0.0036, 0.0125), Vector3(0, 0.0508, -0.0145)))
	slide.append_array(_serrations(0.0168, 0.0305, 0.022, -0.012, 5, 0.0054, -12.0))
	return [fixed, slide]

static func _rifle_parts() -> Array:
	var fixed := [
		_barrel(-0.300, -0.678, 0.025, 0.0082, 0.0113),
		# Gas tube, and the upper handguard clipped over it.
		_shell([Vector4(-0.532, 0.0415, 0.0068, 0.0068), Vector4(-0.420, 0.0420, 0.0068, 0.0068)], ROUND, false, FRONT),
		_shell([Vector4(-0.436, 0.037, 0.0115, 0.0100), Vector4(-0.424, 0.038, 0.0165, 0.0135), Vector4(-0.292, 0.038, 0.0175, 0.0140)], STOCK, true, FRONT),
		# Milled receiver under a pressed cover.
		_shell([Vector4(-0.301, 0.006, 0.0160, 0.0200), Vector4(-0.290, 0.006, 0.0195, 0.0220), Vector4(0.013, 0.004, 0.0190, 0.0205)], BLOCK, false, REAR),
		_shell([Vector4(-0.246, 0.029, 0.0182, 0.0135), Vector4(0.004, 0.029, 0.0182, 0.0135), Vector4(0.015, 0.024, 0.0150, 0.0090)], DOME, false, REAR),
		_shell([Vector4(-0.438, -0.001, 0.0130, 0.0130), Vector4(-0.398, -0.005, 0.0185, 0.0180),
				Vector4(-0.281, -0.008, 0.0225, 0.0220), Vector4(-0.262, -0.005, 0.0200, 0.0190)], STOCK, true),
		# Walnut stock: slim wrist, raised comb, steel butt plate.
		_shell([Vector4(-0.010, -0.010, 0.0165, 0.0200), Vector4(0.033, -0.022, 0.0140, 0.0200),
				Vector4(0.073, -0.023, 0.0180, 0.0300), Vector4(0.149, -0.036, 0.0225, 0.0430)], STOCK, true, 0),
		_shell([Vector4(0.149, -0.036, 0.0235, 0.0440), Vector4(0.157, -0.037, 0.0205, 0.0410)], STOCK, false, REAR),
		# Curved magazine with a pressed rib.
		_shell([Vector4(-0.126, 0.064, 0.0125, 0.0190), Vector4(-0.078, 0.019, 0.0138, 0.0228), Vector4(-0.013, 0.003, 0.0145, 0.0240)],
				BLOCK, false, FRONT, Vector3(0, 0, -0.142), Vector3(-90, 0, 0)),
		_shell([Vector4(-0.096, -0.021, 0.0130, 0.0160), Vector4(-0.016, 0.003, 0.0138, 0.0170)], STOCK, true, FRONT, Vector3.ZERO, Vector3(-90, 0, 0)),
		# Tangent rear sight on its block, hooded post at the muzzle.
		_bar(Vector3(0.0170, 0.0130, 0.034), Vector3(0, 0.0460, -0.268)),
		_bar(Vector3(0.0125, 0.0030, 0.046), Vector3(0, 0.0545, -0.252), Vector3(5, 0, 0)),
		_bar(Vector3(0.0100, 0.0200, 0.014), Vector3(0, 0.0400, -0.626)),
		_bar(Vector3(0.0028, 0.0130, 0.0040), Vector3(0, 0.0555, -0.626))]
	fixed.append_array(_guard(-0.018, -0.056, 0.026, 0.046))
	# Two pressed ribs stiffen the cover.
	for z: float in [-0.165, -0.060]:
		fixed.append(_bar(Vector3(0.0160, 0.0024, 0.0065), Vector3(0, 0.0428, z)))
	var slide := [
		_shell([Vector4(-0.213, 0.029, 0.0105, 0.0085), Vector4(-0.121, 0.029, 0.0120, 0.0080)],
				BLOCK, false, FRONT | REAR, Vector3(0.0098, 0, 0)),
		_bar(Vector3(0.030, 0.0072, 0.0090), Vector3(0.036, 0.027, -0.134), Vector3(0, 9, -16))]
	return [fixed, slide]

static func _shotgun_parts() -> Array:
	var fixed := [
		_barrel(-0.190, -0.680, 0.032, 0.0128),
		# Sighting rib, magazine tube, its cap and the barrel band.
		_bar(Vector3(0.0070, 0.0040, 0.470), Vector3(0, 0.0462, -0.440)),
		_shell([Vector4(-0.566, -0.004, 0.0095, 0.0095), Vector4(-0.560, -0.004, 0.0136, 0.0136), Vector4(-0.538, -0.004, 0.0136, 0.0136),
				Vector4(-0.190, -0.004, 0.0116, 0.0116)], ROUND, false, FRONT),
		_shell([Vector4(-0.528, 0.014, 0.0150, 0.0330), Vector4(-0.514, 0.014, 0.0150, 0.0330)], STOCK),
		_shell([Vector4(-0.207, 0.012, 0.0190, 0.0310), Vector4(-0.198, 0.012, 0.0235, 0.0355), Vector4(-0.014, 0.008, 0.0235, 0.0340),
				Vector4(0.016, 0.000, 0.0190, 0.0265)], DOME),
		# Loading port and ejection window, both in shadow.
		_bar(Vector3(0.0100, 0.0190, 0.062), Vector3(0.0194, 0.0230, -0.112), Vector3.ZERO, false, Color(0.14, 0, 0)),
		_shell([Vector4(-0.004, -0.010, 0.0195, 0.0240), Vector4(0.027, -0.036, 0.0170, 0.0270),
				Vector4(0.078, -0.036, 0.0215, 0.0350), Vector4(0.141, -0.050, 0.0260, 0.0470)], STOCK, true, 0),
		# Ventilated rubber recoil pad behind a thin black spacer.
		_shell([Vector4(0.141, -0.050, 0.0272, 0.0482), Vector4(0.146, -0.050, 0.0272, 0.0482)], STOCK, false, 0, Vector3.ZERO, Vector3.ZERO, Color(0.30, 0, 0)),
		_shell([Vector4(0.146, -0.050, 0.0272, 0.0482), Vector4(0.159, -0.051, 0.0250, 0.0460), Vector4(0.163, -0.051, 0.0200, 0.0410)], STOCK, false, REAR, Vector3.ZERO, Vector3.ZERO, Color(1, 1, 0)),
		_bar(Vector3(0.0046, 0.0052, 0.0052), Vector3(0, 0.0505, -0.668)),
		_bar(Vector3(0.0500, 0.0058, 0.0100), Vector3(0, -0.020, -0.034), Vector3(-10, 0, 0))]
	fixed.append_array(_guard(-0.026, -0.060, 0.028, 0.050))
	# The slide handle is one turned walnut piece with a waist for the fingers.
	var pump := [_shell([Vector4(-0.471, -0.012, 0.0180, 0.0160), Vector4(-0.462, -0.014, 0.0268, 0.0232), Vector4(-0.420, -0.014, 0.0285, 0.0250),
			Vector4(-0.372, -0.014, 0.0268, 0.0234), Vector4(-0.322, -0.014, 0.0285, 0.0250), Vector4(-0.284, -0.013, 0.0265, 0.0230),
			Vector4(-0.276, -0.011, 0.0190, 0.0168)], STOCK, true, FRONT | REAR, Vector3.ZERO, Vector3.ZERO, GROOVED)]
	return [fixed, pump]

static func _parts(id: StringName) -> Array:
	if id == &"pistol":
		return _pistol_parts()
	if id == &"rifle":
		return _rifle_parts()
	return _shotgun_parts()

static func _geometry(id: StringName) -> Array:
	if not _models.has(id):
		var parts := _parts(id)
		_models[id] = [_build(parts[0]), _build(parts[1]),
				_build(parts[0] + parts[1], Basis(Vector3.BACK, PI / 2.0))]
	return _models[id]

static func model(id: StringName) -> Node3D:
	var meshes := _geometry(id)
	var root := Node3D.new()
	root.name = "WeaponModel"
	root.position.z = -HELD_FORWARD_M
	for i in 2:
		var piece := MeshInstance3D.new()
		piece.name = "Body" if i == 0 else String(MOVING[id])
		var mesh := meshes[i] as ArrayMesh
		piece.mesh = mesh
		var mats: Array[Material] = _gun_materials(id)
		for s in mesh.get_surface_count():
			piece.set_surface_override_material(s, mats[int(mesh.surface_get_name(s))])
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(piece)
	return root

static func mesh_for(id: StringName) -> Mesh:
	return _geometry(id)[2]

## Steel and furniture share a shader and the scans the streets already load.
static func _gun_materials(id: StringName) -> Array[Material]:
	if not _materials.has(id):
		var steel := ShaderMaterial.new()
		steel.shader = _GUN_SHADER
		steel.set_shader_parameter(&"albedo_map", _METAL_ALBEDO)
		steel.set_shader_parameter(&"normal_map", _METAL_NORMAL)
		steel.set_shader_parameter(&"rough_map", _METAL_ROUGH)
		steel.set_shader_parameter(&"map_mean", 0.063)
		steel.set_shader_parameter(&"map_scale", Vector2(2.6, 2.6))
		steel.set_shader_parameter(&"map_offset", Vector2(0.37, 0.61))
		# Blued carbon steel, rubbed back to bright metal along its edges.
		steel.set_shader_parameter(&"pigment", Color("#1b2025") if id == &"pistol" else Color("#1d2226"))
		steel.set_shader_parameter(&"worn", Color("#585f67"))
		var furniture := ShaderMaterial.new()
		furniture.shader = _GUN_SHADER
		furniture.set_shader_parameter(&"wood", 1.0)
		furniture.set_shader_parameter(&"albedo_map", _WOOD_ALBEDO)
		furniture.set_shader_parameter(&"normal_map", _WOOD_NORMAL)
		furniture.set_shader_parameter(&"rough_map", _WOOD_ROUGH)
		furniture.set_shader_parameter(&"map_mean", 0.024)
		furniture.set_shader_parameter(&"map_scale", Vector2(3.6, 14.0))
		# Oil-stained walnut on the long guns, dark bakelite on the pistol:
		# #3a2518 on screen, once the film curve has deepened it.
		furniture.set_shader_parameter(&"pigment", Color("#211b19") if id == &"pistol" else Color("#2c211a"))
		furniture.set_shader_parameter(&"worn", Color("#3e322a") if id == &"pistol" else Color("#4a3829"))
		furniture.set_shader_parameter(&"ribs", 210.0 if id == &"pistol" else 78.0)
		var pair: Array[Material] = [steel, furniture]
		_materials[id] = pair
	return _materials[id]

## The close fill of a held gun: 0 while neither the beam nor the street is lit.
static func set_fill(id: StringName, amount: float) -> void:
	for mat: ShaderMaterial in _gun_materials(id):
		mat.set_shader_parameter(&"fill", amount)

## The light of the street on the held gun: the way to it in the space of the eye, and its strength in w.
static func set_lamp(id: StringName, lamp: Vector4) -> void:
	for mat: ShaderMaterial in _gun_materials(id):
		mat.set_shader_parameter(&"lamp_near", lamp)

static func tip_offset(id: StringName) -> Vector3:
	if id == &"pistol":
		return Vector3(0.0, 0.032, -0.232)
	return Vector3(0.0, 0.035 if id == &"shotgun" else 0.025, -0.683)

## UV2.x is painted into both hand LODs: supporting fingertips follow fully,
## the folded sleeve blends continuously back to its anchored elbow. Colour
## is exclusively appearance data (never a proxy for vertex membership).
static func fit_gloves(weapon: Node3D, id: StringName) -> ShaderMaterial:
	var grip: ShaderMaterial = (weapon.get_node(^"FirstPersonHands") as MeshInstance3D).material_override as ShaderMaterial if id == &"shotgun" else null
	var reach := -0.035 if id == &"pistol" else (0.19 if id == &"shotgun" else 0.16)
	for path: NodePath in [^"FirstPersonHands", ^"FirstPersonHandsLOD"]:
		var hand := weapon.get_node(path) as MeshInstance3D
		var arrays := hand.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var follow: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in vertices.size():
			var w := follow[i].x
			if w > 0.0 and w < 1.0:
				# Inverse-transpose of the baked smoothstep sleeve deformation.
				var t := clampf(inverse_lerp(-0.104, 0.167, vertices[i].z), 0.0, 1.0)
				var dz := 1.0 + reach * 6.0 * t * (1.0 - t) / 0.271
				normals[i] = (normals[i] / Vector3(1.0, 1.0, dz)).normalized()
			vertices[i].z -= reach * w
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_VERTEX] = vertices
		# The baked mesh has no usable tangents; the folds and seams need them.
		var fitted := SurfaceTool.new()
		fitted.create_from_arrays(arrays)
		fitted.generate_tangents()
		hand.mesh = fitted.commit()
	return grip
