extends RefCounted
## Original close-up props. The first-person and pickup paths share one signed
## outline per variant, two material slots, and the existing animation nodes.

const _Parts := preload("res://scripts/art/part_mesh.gd")
const _RIM := [Vector2(-0.65, 1), Vector2(0.65, 1), Vector2(1, 0.55), Vector2(1, -0.55),
		Vector2(0.65, -1), Vector2(-0.65, -1), Vector2(-1, -0.55), Vector2(-1, 0.55)]
const HELD_FORWARD_M: float = 0.1
const MOVING: Dictionary = {&"pistol": "Slide", &"rifle": "Bolt", &"shotgun": "Pump"}

static var _swatches: Dictionary = {}
static var _materials: Dictionary = {}
static var _models: Dictionary = {}

static func _p(kind: StringName, size: Vector3, at: Vector3, rot := Vector3.ZERO, accent := false) -> Array:
	return _Parts.part(kind, size, at, rot, int(accent))

## A closed, bevel-sided contour, controlled by successive cross-sections.
## Each artist key is (depth, vertical offset, half-width, half-height).
static func _shell(keys: Array, accent := false, at := Vector3.ZERO, rot := Vector3.ZERO) -> Array:
	return [&"contour", keys, at, rot, int(accent)]

static func _corner(k: Vector4, j: int) -> Vector3:
	var r: Vector2 = _RIM[j % _RIM.size()]
	return Vector3(r.x * k.z, k.y + r.y * k.w, k.x)

static func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot(outward) < 0.0:
		n = -n
	else:
		var save := b
		b = c
		c = save
	# Face-local planar mapping avoids tiny samples at the narrow bevels.
	var tangent := Vector3.FORWARD.slide(n).normalized()
	if tangent.length_squared() < 0.1:
		tangent = Vector3.RIGHT
	var bitangent := n.cross(tangent)
	for p: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_uv(Vector2(p.dot(tangent) * 4.0 + 0.23, p.dot(bitangent) * 6.0 + 0.47))
		st.add_vertex(p)

static func _contour(keys: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: int in keys.size() - 1:
		for j: int in _RIM.size():
			var a := _corner(keys[s], j)
			var b := _corner(keys[s], j + 1)
			var c := _corner(keys[s + 1], j + 1)
			var d := _corner(keys[s + 1], j)
			var outward: Vector2 = (_RIM[j] + _RIM[(j + 1) % _RIM.size()]).normalized()
			var n := Vector3(outward.x, outward.y, 0.0)
			_face(st, a, b, c, n)
			_face(st, a, c, d, n)
	for end: int in [0, keys.size() - 1]:
		var k: Vector4 = keys[end]
		var center := Vector3(0.0, k.y, k.x)
		var n := Vector3.FORWARD if end == 0 else Vector3.BACK
		for j: int in _RIM.size():
			_face(st, center, _corner(k, j), _corner(k, j + 1), n)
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
		var src: Mesh = _contour(p[1]) if p[0] == &"contour" else _Parts._primitive(p[0], p[1])
		tools[p[4]].append_from(src, 0, xf)
		used[p[4]] = true
	var mesh := ArrayMesh.new()
	for s in tools.size():
		if used[s]:
			tools[s].commit(mesh)
	return mesh

static func _pistol_parts() -> Array:
	var fixed := [
		_shell([Vector4(-0.156, 0, 0.013, 0.010), Vector4(-0.112, 0, 0.017, 0.015),
				Vector4(0.017, -0.002, 0.019, 0.018)]),
		_p(&"tor", Vector3(0.015, 0.024, 0), Vector3(0.0, -0.031, -0.066), Vector3(0, 0, 90)),
		_shell([Vector4(-0.110, -0.016, 0.015, 0.022), Vector4(-0.095, -0.013, 0.020, 0.025),
				Vector4(-0.057, -0.002, 0.019, 0.023), Vector4(-0.014, 0.011, 0.017, 0.021)],
				true, Vector3(0.0, 0.0, 0.004), Vector3(-90, 0, 0))]
	for i: int in 4:
		var y := -0.050 - 0.013 * i
		fixed.append(_p(&"box", Vector3(0.040, 0.003, 0.034), Vector3(0, y, 0.001 + 0.004 * i),
				Vector3(-11, 0, 0), true))
	var slide := [
		_shell([Vector4(-0.212, 0.031, 0.012, 0.013), Vector4(-0.199, 0.032, 0.017, 0.018),
				Vector4(-0.025, 0.032, 0.018, 0.019), Vector4(0.005, 0.031, 0.016, 0.015)]),
		_p(&"cyl", Vector3(0.009, 0.020, 0.009), Vector3(0, 0.032, -0.221), Vector3(90, 0, 0)),
		_p(&"box", Vector3(0.005, 0.007, 0.009), Vector3(0, 0.052, -0.192))]
	for side: float in [-1.0, 1.0]:
		slide.append(_p(&"box", Vector3(0.006, 0.008, 0.012), Vector3(0.009 * side, 0.054, -0.015)))
		for i: int in 3:
			slide.append(_p(&"box", Vector3(0.002, 0.018, 0.003),
					Vector3(0.018 * side, 0.032, -0.036 - i * 0.007), Vector3(-18, 0, 0)))
	return [fixed, slide]

static func _rifle_parts() -> Array:
	var fixed := [
		_p(&"cyl", Vector3(0.008, 0.39, 0.012), Vector3(0, 0.025, -0.484), Vector3(90, 0, 0)),
		_shell([Vector4(-0.301, 0.009, 0.017, 0.021), Vector4(-0.242, 0.012, 0.022, 0.027),
				Vector4(0.013, 0.010, 0.020, 0.023)]),
		_shell([Vector4(-0.438, -0.001, 0.013, 0.013), Vector4(-0.398, -0.005, 0.018, 0.018),
				Vector4(-0.281, -0.008, 0.022, 0.022), Vector4(-0.242, -0.005, 0.020, 0.020)], true),
		_shell([Vector4(-0.021, -0.010, 0.018, 0.023), Vector4(0.033, -0.023, 0.014, 0.021),
				Vector4(0.073, -0.023, 0.018, 0.031), Vector4(0.151, -0.038, 0.025, 0.044)], true),
		_shell([Vector4(-0.126, 0.064, 0.014, 0.020), Vector4(-0.091, 0.027, 0.015, 0.024),
				Vector4(-0.055, 0.008, 0.016, 0.024), Vector4(-0.013, 0.003, 0.016, 0.025)],
				false, Vector3(0, 0, -0.142), Vector3(-90, 0, 0)),
		_p(&"box", Vector3(0.031, 0.080, 0.039), Vector3(0, -0.054, 0.006), Vector3(-18, 0, 0), true),
		_p(&"tor", Vector3(0.012, 0.022, 0), Vector3(0, -0.036, -0.061), Vector3(0, 0, 90)),
		_p(&"box", Vector3(0.006, 0.020, 0.009), Vector3(0, 0.049, -0.656))]
	for side: float in [-1.0, 1.0]:
		fixed.append(_p(&"box", Vector3(0.006, 0.012, 0.022), Vector3(0.010 * side, 0.045, -0.070)))
	var slide := [
		_shell([Vector4(-0.213, 0.028, 0.012, 0.009), Vector4(-0.121, 0.029, 0.016, 0.008)],
				false, Vector3(0.012, 0, 0)),
		_p(&"box", Vector3(0.028, 0.009, 0.013), Vector3(0.039, 0.026, -0.136), Vector3(0, 9, -20))]
	return [fixed, slide]

static func _shotgun_parts() -> Array:
	var fixed := [
		_p(&"cyl", Vector3(0.020, 0.499, 0.023), Vector3(0, 0.032, -0.431), Vector3(90, 0, 0)),
		_p(&"cyl", Vector3(0.012, 0.36, 0.014), Vector3(0, -0.004, -0.365), Vector3(90, 0, 0)),
		_shell([Vector4(-0.207, 0.011, 0.022, 0.035), Vector4(-0.168, 0.010, 0.029, 0.037),
				Vector4(-0.005, 0.003, 0.029, 0.035), Vector4(0.019, -0.001, 0.024, 0.030)]),
		_shell([Vector4(-0.015, -0.011, 0.022, 0.026), Vector4(0.027, -0.039, 0.020, 0.032),
				Vector4(0.078, -0.036, 0.025, 0.037), Vector4(0.144, -0.051, 0.031, 0.049)], true),
		_shell([Vector4(0.143, -0.051, 0.032, 0.050), Vector4(0.156, -0.052, 0.031, 0.049)]),
		_p(&"tor", Vector3(0.013, 0.023, 0), Vector3(0, -0.043, -0.065), Vector3(0, 0, 90)),
		_p(&"box", Vector3(0.007, 0.007, 0.012), Vector3(0, 0.052, -0.661))]
	# Short raised bands alternate with the graphite base; the moving
	# assembly still starts with slot zero and retains both surface IDs.
	var pump := [
		_shell([Vector4(-0.467, -0.013, 0.021, 0.019), Vector4(-0.433, -0.014, 0.028, 0.024),
				Vector4(-0.299, -0.014, 0.029, 0.025), Vector4(-0.276, -0.011, 0.022, 0.019)])]
	for i: int in 4:
		var z := -0.429 + 0.036 * i
		pump.append(_shell([Vector4(z, -0.014, 0.031, 0.027),
				Vector4(z + 0.015, -0.014, 0.031, 0.027)], true))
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
		piece.mesh = meshes[i]
		var mats: Array[Material] = _gun_materials(id)
		for s in piece.mesh.get_surface_count():
			piece.set_surface_override_material(s, mats[s])
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(piece)
	return root

static func mesh_for(id: StringName) -> Mesh:
	return _geometry(id)[2]

## Tiny, deterministic, tileable swatches generated once, not sampled from
## a photograph or an imported material. Across-grain fibres are warped by
## slower lengthwise bands. Metal uses a quieter brushed pattern with a few
## short rubbed marks; at distance both fall into conventional mip levels.
static func _finish_texture(walnut: bool) -> Texture2D:
	if _swatches.has(walnut):
		return _swatches[walnut]
	var width := 128
	var height := 64
	var rgb := PackedByteArray()
	rgb.resize(width * height * 3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 28073 if walnut else 28091
	for y in height:
		var v := TAU * float(y) / height
		for x in width:
			var u := TAU * float(x) / width
			var grain := rng.randf_range(-0.016, 0.016)
			var col: Color
			if walnut:
				var bend := 1.8 * sin(u) + 0.66 * sin(3.0 * u + v)
				var fibre := 0.5 + 0.5 * cos(13.0 * v + bend)
				var ribbon := 0.5 + 0.5 * sin(3.0 * v + 0.52 * sin(u + v))
				var tone := clampf(0.30 + 0.43 * ribbon + 0.28 * fibre - 0.23 * pow(fibre, 7.0) + grain, 0, 1)
				col = Color(0.29, 0.14, 0.065).lerp(Color(0.65, 0.39, 0.20), tone)
			else:
				var brush := sin(18.0 * v + 0.42 * sin(3.0 * u + v))
				var scratch := pow(maxf(0.0, cos(23.0 * v + 0.51 * sin(2.0 * u))), 12.0)
				var rub := scratch * smoothstep(0.37, 0.97, sin(4.0 * u + 3.0 * v))
				var tone := clampf(0.46 + 0.09 * brush + 0.31 * rub + 2.3 * grain, 0, 1)
				col = Color(0.32, 0.35, 0.36).lerp(Color(0.68, 0.71, 0.72), tone)
			var index := 3 * (y * width + x)
			rgb[index] = roundi(col.r * 255.0)
			rgb[index + 1] = roundi(col.g * 255.0)
			rgb[index + 2] = roundi(col.b * 255.0)
	var img := Image.create_from_data(width, height, false, Image.FORMAT_RGB8, rgb)
	img.generate_mipmaps()
	_swatches[walnut] = ImageTexture.create_from_image(img)
	return _swatches[walnut]

static func _gun_materials(id: StringName) -> Array[Material]:
	if not _materials.has(id):
		var steel := StandardMaterial3D.new()
		steel.albedo_texture = _finish_texture(false)
		steel.uv1_scale = Vector3(0.78, 0.75, 1.0)
		steel.uv1_offset = Vector3(0.07, 0.28, 0.0)
		# Blued carbon steel: the swatch keeps the rubbed marks, the tint carries the oxide.
		steel.albedo_color = Color(0.27, 0.33, 0.44) if id == &"pistol" else Color(0.34, 0.39, 0.47)
		steel.metallic = 0.46 if id == &"pistol" else 0.53
		steel.metallic_specular = 0.31
		steel.roughness = 0.58 if id == &"pistol" else 0.45
		var accent := StandardMaterial3D.new()
		accent.metallic_specular = 0.18
		if id == &"rifle":
			accent.albedo_color = Color(0.24, 0.36, 0.55)
			accent.albedo_texture = _finish_texture(true)
			accent.uv1_scale = Vector3(0.56, 0.92, 1.0)
			accent.uv1_offset = Vector3(0.12, 0.28, 0.0)
			accent.roughness = 0.52
		else:
			accent.albedo_color = Color(0.115, 0.125, 0.10) if id == &"shotgun" else Color(0.085, 0.092, 0.10)
			accent.roughness = 0.83
		var pair: Array[Material] = [steel, accent]
		_materials[id] = pair
	return _materials[id]

static func tip_offset(id: StringName) -> Vector3:
	if id == &"pistol":
		return Vector3(0.0, 0.032, -0.232)
	return Vector3(0.0, 0.035 if id == &"shotgun" else 0.025, -0.683)

## UV2.x is painted into both hand LODs: supporting fingertips follow fully,
## the folded sleeve blends continuously back to its anchored elbow. Colour
## is exclusively appearance data (never a proxy for vertex membership).
static func fit_gloves(weapon: Node3D, id: StringName) -> ShaderMaterial:
	var grip: ShaderMaterial
	if id == &"shotgun":
		var shader := Shader.new()
		shader.code = "shader_type spatial;\n" \
			+ "uniform float support_travel = 0.0;\n" \
			+ "void vertex() { VERTEX.z += UV2.x * support_travel; }\n" \
			+ "void fragment() { ALBEDO = COLOR.rgb; ROUGHNESS = 0.78; }"
		grip = ShaderMaterial.new()
		grip.shader = shader
	var reach := -0.035 if id == &"pistol" else (0.19 if id == &"shotgun" else 0.16)
	for path: NodePath in [^"FirstPersonHands", ^"FirstPersonHandsLOD"]:
		var hand := weapon.get_node(path) as MeshInstance3D
		var arrays := hand.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var follow: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		for i in vertices.size():
			var w := follow[i].x
			if w > 0.0 and w < 1.0:
				# Inverse-transpose of the baked smoothstep sleeve deformation.
				var t := clampf(inverse_lerp(-0.104, 0.167, vertices[i].z), 0.0, 1.0)
				var dz := 1.0 + reach * 6.0 * t * (1.0 - t) / 0.271
				normals[i] = (normals[i] / Vector3(1.0, 1.0, dz)).normalized()
				var j := i * 4
				var right := Vector3(tangents[j], tangents[j + 1], tangents[j + 2] * dz).normalized()
				tangents[j] = right.x
				tangents[j + 1] = right.y
				tangents[j + 2] = right.z
			vertices[i].z -= reach * w
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TANGENT] = tangents
		if grip != null:
			hand.material_override = grip
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var fitted := ArrayMesh.new()
		fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		hand.mesh = fitted
	return grip
