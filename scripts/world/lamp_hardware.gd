extends RefCounted
## The streetlight of the visual recovery brief, built in code once per process: a concrete plinth, a slender tapered steel pole with collars, a gooseneck arm and a hooded fixture over the lens, in one mesh with
## vertex colours (rust near the foot, dark steel above) and one material, so a district draws every pole in one call. The geometry is laid out around the head offset the lights and the lens share
## (HEAD, the same point street_props.gd and streetlight_3d.tscn use), so the light starts where the lens is. The poles are street_props.gd's; the lens is its emissive sphere, flattened.

const HEAD := Vector3(1.16, 4.2, 0.0)
## Wave 4: the plinth and collars read as a pale beige stump under a sodium
## lamp; lower the concrete/steel albedo so the pole stays iron-dark.
const CONCRETE := Color("#1c1d1c")
const STEEL := Color("#101315")
const STEEL_LIGHT := Color("#171b1f")
const RUST := Color("#3a2418")
const ARM: Array[Vector3] = [
	Vector3(0.0, 3.95, 0.0), Vector3(0.0, 4.28, 0.0), Vector3(0.07, 4.43, 0.0), Vector3(0.22, 4.51, 0.0),
	Vector3(0.45, 4.55, 0.0), Vector3(0.75, 4.54, 0.0), Vector3(1.0, 4.5, 0.0), Vector3(1.16, 4.44, 0.0),
]
const WIRE_TOP := Vector3(0.0, 4.3, 0.0)
const WIRE_REACH := 20.0
const WIRE_STEPS := 10
## A house is fed from the nearest pole; no pole feeds more than two.
const DROP_REACH := 19.0
const DROPS_PER_POLE := 2
const _WIRE := preload("res://assets/shaders/street_wire.gdshader")
static var _mesh: ArrayMesh = null
const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
static var _wire_material: ShaderMaterial = null

static func _hits_building(a: Vector2, b: Vector2, obstacles: Array[Rect2]) -> bool:
	for rect: Rect2 in obstacles:
		var inner := rect.grow(0.08)
		if not inner.has_area():
			continue
		var p0 := inner.position
		var p1 := Vector2(inner.end.x, inner.position.y)
		var p2 := inner.end
		var p3 := Vector2(inner.position.x, inner.end.y)
		if (Geometry2D.segment_intersects_segment(a, b, p0, p1) != null
				or Geometry2D.segment_intersects_segment(a, b, p1, p2) != null
				or Geometry2D.segment_intersects_segment(a, b, p2, p3) != null
				or Geometry2D.segment_intersects_segment(a, b, p3, p0) != null):
			return true
	return false

## The overhead wires of the owner's reference: every pole strung to its two nearest neighbours within reach, sagging at the middle,
## and from the poles to the eaves of the houses, as 1 px lines in one mesh (one draw call a district); null when no two poles are in reach.
static func wire_mesh(spots: Array[Vector3], houses := PackedVector3Array(), obstacles: Array[Rect2] = []) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var strung: Dictionary = {}
	for i: int in spots.size():
		var near: Array = []
		for j: int in spots.size():
			var d: float = spots[i].distance_to(spots[j])
			if j != i and d > 4.0 and d < WIRE_REACH:
				var a2 := Vector2(spots[i].x, spots[i].z)
				var b2 := Vector2(spots[j].x, spots[j].z)
				if not _hits_building(a2, b2, obstacles):
					near.append([d, j])
		near.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		for pick: Array in near.slice(0, 2):
			var key := Vector2i(mini(i, pick[1]), maxi(i, pick[1]))
			if strung.has(key):
				continue
			strung[key] = true
			_string(st, spots[i] + WIRE_TOP, spots[int(pick[1])] + WIRE_TOP, 0.04 * float(pick[0]))
	var fed := PackedInt32Array()
	fed.resize(spots.size())
	for eave: Vector3 in houses:
		var best := -1
		var reach := DROP_REACH
		for i: int in spots.size():
			var d := (spots[i] + WIRE_TOP).distance_to(eave)
			if fed[i] < DROPS_PER_POLE and d < reach:
				var a2 := Vector2(spots[i].x, spots[i].z)
				var e2 := Vector2(eave.x, eave.z)
				var mid2 := a2.lerp(e2, 0.992)
				if not _hits_building(a2, mid2, obstacles) and not _hits_building(a2, a2.lerp(e2, 0.95), obstacles):
					best = i
					reach = d
		if best >= 0:
			fed[best] += 1
			_string(st, spots[best] + WIRE_TOP, eave, 0.032 * reach)
	return st.commit() if not strung.is_empty() else null

## One cable from `a` to `b`, `sag` metres low at its middle.
static func _string(st: SurfaceTool, a: Vector3, b: Vector3, sag: float) -> void:
	for s: int in WIRE_STEPS:
		var from := a.lerp(b, float(s) / WIRE_STEPS)
		var to := a.lerp(b, float(s + 1) / WIRE_STEPS)
		var t0 := float(s) / WIRE_STEPS
		var t1 := float(s + 1) / WIRE_STEPS
		from.y -= sag * 4.0 * t0 * (1.0 - t0)
		to.y -= sag * 4.0 * t1 * (1.0 - t1)
		st.set_normal((to - from).normalized())
		st.add_vertex(from)
		st.set_normal((to - from).normalized())
		st.add_vertex(to)

static func wire_material() -> ShaderMaterial:
	if _wire_material == null:
		_wire_material = ShaderMaterial.new()
		_wire_material.shader = _WIRE
	return _wire_material

static func pole_mesh() -> ArrayMesh:
	if _mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_frustum(st, Vector3.ZERO,Vector3.UP*0.09,0.235,0.235,12,CONCRETE,STEEL_LIGHT,true)
		_frustum(st,Vector3.UP*0.09,Vector3.UP*0.16,0.235,0.19,12,STEEL_LIGHT,STEEL,false)
		_frustum(st,Vector3.UP*0.16,Vector3.UP*0.56,0.19,0.15,12,STEEL,STEEL_LIGHT,false)
		_frustum(st,Vector3.UP*0.56,Vector3.UP*0.62,0.17,0.15,12,STEEL_LIGHT,STEEL,true)
		_frustum(st, Vector3(0.0, 0.62, 0.0), Vector3(0.0, 0.7, 0.0), 0.12, 0.1, 10, STEEL_LIGHT, STEEL_LIGHT, true)
		_frustum(st, Vector3(0.0, 0.7, 0.0), Vector3(0.0, 1.5, 0.0), 0.072, 0.0647, 12, RUST, STEEL, false)
		_frustum(st, Vector3(0.0, 1.5, 0.0), Vector3(0.0, 4.0, 0.0), 0.0647, 0.042, 12, STEEL, STEEL, false)
		for collar: Array in [[0.7, 0.09, 0.05], [2.4, 0.058, 0.04], [3.92, 0.056, 0.06]]:
			_frustum(st, Vector3(0.0, float(collar[0]), 0.0), Vector3(0.0, float(collar[0]) + float(collar[2]), 0.0), float(collar[1]), float(collar[1]), 12, STEEL_LIGHT, STEEL_LIGHT, true)
		# the wire cage of the owner's reference, round the pole under the arm
		for k: int in 8:
			var rod := Vector3(cos(TAU * k / 8.0), 0.0, sin(TAU * k / 8.0)) * 0.13
			_frustum(st, rod + Vector3(0.0, 2.55, 0.0), rod + Vector3(0.0, 3.05, 0.0), 0.006, 0.006, 3, RUST, STEEL, false)
		for band: float in [2.55, 2.8, 3.05]:
			_frustum(st, Vector3(0.0, band - 0.006, 0.0), Vector3(0.0, band + 0.006, 0.0), 0.133, 0.133, 12, STEEL_LIGHT, STEEL_LIGHT, false)
		for i in ARM.size() - 1:
			var radius_a := lerpf(0.036, 0.026, float(i) / float(ARM.size() - 1))
			var radius_b := lerpf(0.036, 0.026, float(i + 1) / float(ARM.size() - 1))
			_frustum(st, ARM[i], ARM[i + 1], radius_a, radius_b, 8, STEEL, STEEL, i == ARM.size() - 2)
		_frustum(st, Vector3(HEAD.x, 4.44, 0.0), Vector3(HEAD.x, 4.36, 0.0), 0.03, 0.03, 8, STEEL, STEEL, true)
		_frustum(st, Vector3(HEAD.x, 4.22, 0.0), Vector3(HEAD.x, 4.38, 0.0), 0.28, 0.09, 8, STEEL_LIGHT, STEEL, true)
		_frustum(st, Vector3(HEAD.x, 4.18, 0.0), Vector3(HEAD.x, 4.22, 0.0), 0.27, 0.28, 8, Color("#0c0d0e"), STEEL, true)
		st.index()
		st.generate_tangents()
		_mesh = st.commit()
	return _mesh

static func material() -> ORMMaterial3D:
	return DETAIL.hardware()

## A frustum from `a` (radius `ra`, colour `ca`) to `b` (`rb`, `cb`) with `sides` sides, smooth side normals and flat end caps when `caps`; the front face winds clockwise.
static func _frustum(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, sides: int, ca: Color, cb: Color, caps: bool) -> void:
	var axis := (b - a).normalized()
	var length := a.distance_to(b)
	var ref := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var u := axis.cross(ref).normalized()
	var v := u.cross(axis)
	var rim_a: Array[Vector3] = []
	var rim_b: Array[Vector3] = []
	var norms: Array[Vector3] = []
	for i in sides:
		var angle := TAU * float(i) / float(sides)
		var dir := u * cos(angle) + v * sin(angle)
		rim_a.append(a + dir * ra)
		rim_b.append(b + dir * rb)
		norms.append((dir * length - axis * (rb - ra)).normalized())
	for i in sides:
		var j := (i + 1) % sides
		var t0 := float(i)/sides
		var t1 := float(i+1)/sides
		for corner: Array in [[rim_a[i], norms[i], ca, Vector2(t0,0)], [rim_b[j], norms[j], cb, Vector2(t1,length)], [rim_b[i], norms[i], cb, Vector2(t0,length)],
				[rim_a[i], norms[i], ca, Vector2(t0,0)], [rim_a[j], norms[j], ca, Vector2(t1,0)], [rim_b[j], norms[j], cb, Vector2(t1,length)]]:
			st.set_normal(corner[1])
			st.set_color(corner[2])
			st.set_uv(corner[3])
			st.add_vertex(corner[0])
	if not caps:
		return
	for end: int in [0, 1]:
		var centre := b if end == 1 else a
		var rim: Array[Vector3] = rim_b if end == 1 else rim_a
		var colour := cb if end == 1 else ca
		var normal := axis if end == 1 else -axis
		for i in sides:
			var j := (i + 1) % sides
			for point: Vector3 in ([centre, rim[i], rim[j]] if end == 1 else [centre, rim[j], rim[i]]):
				st.set_normal(normal)
				st.set_color(colour)
				var off := point-centre
				st.set_uv(Vector2(0.5,0.5)+Vector2(off.dot(u),off.dot(v)) / (2.0 * (rb if end == 1 else ra)))
				st.add_vertex(point)
