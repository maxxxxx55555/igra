extends RefCounted
## Shared one-surface woody silhouettes. Bark follows the bend of each limb;
## the crown is open space between connected forks, not intersecting hulls.

const TRUNK_TOP_Y := -0.9
const BARK := Color("#6a665f")
const PALE := Color("#a39a84")
const TWIG := Color("#716558")
const LEAF := Color("#897344")
static var _wood: Dictionary = {}


static func _tube(st: SurfaceTool, line: PackedVector3Array, radii: PackedFloat32Array, sides: int, tint: Color) -> void:
	var rings := PackedVector3Array()
	var normals := PackedVector3Array()
	var v := PackedFloat32Array([0.0])
	var count := line.size()
	var across := Vector3.RIGHT
	for j in count:
		var prev := maxi(j - 1, 0)
		var next := mini(j + 1, count - 1)
		var axis := (line[next] - line[prev]).normalized()
		# Transport the seam frame through a crook rather than spinning the grain.
		across -= axis * axis.dot(across)
		if across.length_squared() < 0.00001:
			across = axis.cross(Vector3.UP if absf(axis.y) < 0.85 else Vector3.FORWARD)
		across = across.normalized()
		var around := across.cross(axis)
		var slope := axis * ((radii[prev] - radii[next]) / line[prev].distance_to(line[next]))
		if j > 0:
			v.append(v[j - 1] + line[j - 1].distance_to(line[j]) * 0.66)
		for i in sides:
			var theta := TAU * i / sides
			var radial := across * cos(theta) + around * sin(theta)
			rings.append(line[j] + radial * radii[j])
			normals.append((radial + slope).normalized())
	for j in count - 1:
		for i in sides:
			for step: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var ring := j + step.y
				var k := (i + step.x) % sides
				var slot := ring * sides + k
				st.set_color(tint.darkened(0.035 * (k % 3)))
				st.set_uv(Vector2(float(i + step.x) / sides, v[ring]))
				st.set_normal(normals[slot])
				st.add_vertex(rings[slot])


static func _bud(st: SurfaceTool, at: Vector3, dir: Vector3, reach: float) -> void:
	var side := Vector3(-dir.z, 0.12, dir.x).normalized() * reach * 0.21
	var mid := at + dir * reach * 0.53
	var ridge := mid + Vector3.UP * reach * 0.10
	var tip := at + dir * reach - Vector3.UP * reach * 0.32
	for corners: Array in [[at, ridge, mid + side], [at, mid - side, ridge], [ridge, tip, mid + side], [ridge, mid - side, tip]]:
		var a: Vector3 = corners[0]
		var b: Vector3 = corners[1]
		var c: Vector3 = corners[2]
		var normal := (c - a).cross(b - a).normalized()
		for q: Vector3 in corners:
			st.set_color(LEAF)
			st.set_uv(Vector2(q.x, q.y))
			st.set_normal(normal)
			st.add_vertex(q)


static func _finish(st: SurfaceTool) -> ArrayMesh:
	st.index()
	st.generate_tangents()
	return st.commit()


## Family 2 is the crown of a street tree: the limbs of family 0 on a slimmer spine, so its root sits inside the trunk.
static func _tree(family: int) -> ArrayMesh:
	if _wood.has(family):
		return _wood[family] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3601 + 811 * (family % 2)
	var bark := PALE if family == 1 else BARK
	var girth := 0.64 if family == 2 else 1.0
	var spine := PackedVector3Array([Vector3.ZERO, Vector3(0.19, 1.18, -0.09), Vector3(-0.08, 2.38, 0.13), Vector3(0.33, 3.39, 0.24), Vector3(0.21, 4.47, 0.48), Vector3(0.64, 5.27, 0.41)])
	if family == 1:
		spine[2] += Vector3(0.31, -0.16, -0.15)
		spine[3] += Vector3(0.39, 0.07, -0.23)
		spine[4] += Vector3(0.74, 0.20, -0.42)
		spine[5] += Vector3(0.90, 0.48, -0.56)
	var radii := PackedFloat32Array([0.26, 0.20, 0.145, 0.096, 0.054, 0.014])
	for i in radii.size():
		radii[i] *= girth
	_tube(st, spine, radii, 7, bark)
	for i in 10:
		var j := 1 + i / 3
		var start := spine[j].lerp(spine[j + 1], 0.10 + 0.27 * (i % 3))
		var yaw := i * 2.39996 + rng.randf_range(-0.22, 0.22)
		var radial := Vector3(cos(yaw), 0.0, sin(yaw))
		var side := Vector3(-radial.z, 0.0, radial.x)
		var span := (1.52 - 0.068 * i) * rng.randf_range(0.78, 1.16)
		if family == 1:
			span *= 0.70
		var gust := Vector3(0.18, 0.0, -0.10)
		var elbow := start + radial * (0.52 * span) + Vector3.UP * rng.randf_range(0.12, 0.56)
		var fork := elbow + (radial + side * 0.36) * (0.43 * span) + Vector3.UP * 0.42
		var tip := fork + radial * (0.29 * span) + gust + Vector3.UP * rng.randf_range(0.22, 0.67)
		_tube(st, PackedVector3Array([start, elbow, fork, tip]), PackedFloat32Array([(0.108 - 0.005 * i) * girth, 0.065 * girth, 0.032 * girth, 0.006]), 5, bark)
		for k in 2:
			var joint := elbow.lerp(fork, 0.23 if k == 0 else 0.76)
			var split := (radial * 0.43 + side * (-0.70 if k == 0 else 0.76)).normalized()
			var bend := joint + (split * 0.42 + gust) * span + Vector3.UP * rng.randf_range(0.15, 0.40)
			var end := bend + split * span * 0.32 + Vector3.UP * rng.randf_range(0.32, 0.59)
			_tube(st, PackedVector3Array([joint, bend, end]), PackedFloat32Array([0.035, 0.018, 0.004]), 3, TWIG)
			if (i + k + family % 2) % 3 == 0:
				_bud(st, bend.lerp(end, 0.70), split + Vector3.DOWN * 0.30, 0.23)
				_bud(st, end, radial + gust, 0.19)
	_wood[family] = _finish(st)
	return _wood[family] as ArrayMesh


static func grove(family: int) -> ArrayMesh:
	return _tree(clampi(family, 0, 1))


## Crown root matches the two-piece street-tree placement contract.
static func build() -> ArrayMesh:
	if not _wood.has(3):
		var st := SurfaceTool.new()
		var pose := Transform3D(Basis.from_scale(Vector3(0.78, 0.49, 0.78)), Vector3.UP * TRUNK_TOP_Y)
		st.append_from(_tree(2), 0, pose)
		_wood[3] = st.commit()
	return _wood[3] as ArrayMesh


static func trunk(height: float) -> ArrayMesh:
	var key := roundi(height * 100)
	if not _wood.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var points := PackedVector3Array([Vector3.ZERO, Vector3(-0.01, height * 0.07, 0.01), Vector3(-0.06, height * 0.32, 0.05), Vector3(0.08, height * 0.69, -0.04), Vector3.UP * height])
		_tube(st, points, PackedFloat32Array([0.29, 0.205, 0.18, 0.165, 0.152]), 9, BARK)
		_wood[key] = _finish(st)
	return _wood[key] as ArrayMesh
