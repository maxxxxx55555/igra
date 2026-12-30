extends RefCounted
## Shared one-surface woody silhouettes: street trees that died standing. A buttressed, fluted bole breaks
## into crooked limbs; a limb turns at every node and throws the next one from the outside of the turn,
## down to the winter twigs. The crown is open space between connected forks, not intersecting hulls.

const TRUNK_TOP_Y := -0.9
const BARK := Color("#c4c6c6")
const PALE := Color("#dedcd6")
const TWIG := Color("#a09e9a")
## Bark goes once round a limb and repeats this often per metre along it, so its furrows run with the wood.
const GRAIN: float = 0.34
## The widest a root may reach: the placement contract keeps 0.36 m round a tree clear.
const ROOT_REACH: float = 0.30
## Scaffold limbs, branches and twigs: nodes along one, sides of its section, pull towards the light.
const NODES: Array[int] = [5, 4, 2]
const SIDES: Array[int] = [6, 4, 3]
const LIFT: Array[float] = [0.24, 0.12, 0.02]
static var _wood: Dictionary = {}


## `knurl` gnarls the section with ridges that wind round the wood; `flare` spreads the foot into roots. A burl is a
## swelling on one side of the wood: how far along the line, the angle it looks to, and how proud it stands.
static func _tube(st: SurfaceTool, line: PackedVector3Array, radii: PackedFloat32Array, sides: int, tint: Color, knurl: float, flare: float = 0.0, burls: Array[Vector3] = []) -> void:
	var count := line.size()
	var skin := PackedVector3Array()
	var shade := PackedFloat32Array()
	var v := PackedFloat32Array([line[0].y * GRAIN])
	var across := Vector3.RIGHT
	var phase := line[0].x * 9.0 + line[0].z * 5.0
	for j in count:
		var axis := (line[mini(j + 1, count - 1)] - line[maxi(j - 1, 0)]).normalized()
		# Transport the seam frame through a crook rather than spinning the grain.
		across -= axis * axis.dot(across)
		if across.length_squared() < 0.00001:
			across = axis.cross(Vector3.UP if absf(axis.y) < 0.85 else Vector3.FORWARD)
		across = across.normalized()
		var around := across.cross(axis)
		if j > 0:
			v.append(v[j - 1] + line[j - 1].distance_to(line[j]) * GRAIN)
		var skirt := flare * exp(-line[j].y / 0.23)
		var soak := lerpf(0.66, 1.0, smoothstep(0.0, 0.8, line[j].y)) if flare > 0.0 else 1.0
		for i in sides:
			var theta := TAU * i / sides
			var ridge := 0.56 * cos(3.0 * theta + phase + line[j].y * 1.9) + 0.44 * cos(4.0 * theta - phase - line[j].y * 2.6)
			var root := maxf(0.0, 0.16 + 0.84 * cos(4.0 * theta + 0.6 + 0.8 * sin(theta)))
			var swell := 0.0
			for burl in burls:
				swell += burl.z * exp(-pow((j - burl.x) / 0.9, 2.0) - pow(angle_difference(theta, burl.y) / 0.62, 2.0))
			var r := radii[j] * (1.0 + knurl * ridge + skirt * root + swell)
			if flare > 0.0:
				r = minf(r, ROOT_REACH)
			skin.append(line[j] + (across * cos(theta) + around * sin(theta)) * r)
			# Rain sits in the furrows and at the foot; the ridges have dried to grey.
			shade.append((0.76 + 0.24 * ridge * minf(1.0, knurl * 6.0)) * soak)
	var normals := PackedVector3Array()
	for j in count:
		for i in sides:
			var at := j * sides
			var turn := skin[at + (i + 1) % sides] - skin[at + (i + sides - 1) % sides]
			var run := skin[mini(j + 1, count - 1) * sides + i] - skin[maxi(j - 1, 0) * sides + i]
			var normal := turn.cross(run).normalized()
			normals.append(normal if normal.dot(skin[at + i] - line[j]) >= 0.0 else -normal)
	for j in count - 1:
		for i in sides:
			for step: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var ring := j + step.y
				var slot := ring * sides + (i + step.x) % sides
				st.set_color(Color(tint.r * shade[slot], tint.g * shade[slot], tint.b * shade[slot]))
				st.set_uv(Vector2(float(i + step.x) / sides, v[ring]))
				st.set_normal(normals[slot])
				st.add_vertex(skin[slot])


## Dead wood zigzags: a node kinks to one hand, the next to the other, and what grew on the outside of the
## turn became a branch of its own. Now and then a branch is a stub the wind has left.
static func _grow(st: SurfaceTool, rng: RandomNumberGenerator, from: Vector3, heading: Vector3, reach: float, girth: float, order: int, tint: Color, spray: bool = false) -> void:
	var nodes := NODES[order]
	var line := PackedVector3Array([from])
	var radii := PackedFloat32Array([girth])
	var dir := heading.normalized()
	var hand := 1.0 if rng.randf() < 0.5 else -1.0
	var forks: Array[Array] = []
	for n in nodes:
		var aside := dir.cross(Vector3.UP if absf(dir.y) < 0.94 else Vector3.RIGHT).normalized()
		var kink := aside.rotated(dir, rng.randf_range(-1.1, 1.1)) * hand * rng.randf_range(0.42, 0.86)
		if n > 0:
			if n > order:
				forks.append([line[n], (dir - kink * 1.45 + Vector3.UP * 0.10).normalized(), radii[n], float(n) / nodes])
			dir = (dir + kink + Vector3.UP * LIFT[order]).normalized()
			hand = -hand
		line.append(line[n] + dir * (reach / nodes) * rng.randf_range(0.80, 1.20))
		radii.append(maxf(0.0055, girth * pow(1.0 - float(n + 1) / nodes, 0.80)))
	radii[0] = girth * 1.28  # the collar a limb grows out of
	_tube(st, line, radii, SIDES[order], tint, 0.20 if order == 0 else 0.12)
	if order >= NODES.size() - 1:
		return
	forks.append([line[nodes - 1], (dir + Vector3(rng.randf_range(-0.7, 0.7), 0.35, rng.randf_range(-0.7, 0.7))).normalized(), radii[nodes - 1], 0.82])
	if spray and order == NODES.size() - 2:
		# A street crown ends in a broom of winter twigs, not in single points.
		forks.append([line[nodes - 1].lerp(line[nodes], 0.45), (dir * 1.3 - forks.back()[1]).normalized(), radii[nodes - 1] * 0.8, 0.70])
	for fork: Array in forks:
		var share := rng.randf_range(0.50, 0.74) * (1.0 - 0.34 * float(fork[3]))
		var stub := order == 0 and rng.randf() < 0.14
		_grow(st, rng, fork[0], fork[1], reach * (0.13 if stub else share), float(fork[2]) * (0.80 if stub else 0.66), 2 if stub else order + 1, tint if order == 0 else TWIG, spray)


static func _finish(st: SurfaceTool) -> ArrayMesh:
	st.index()
	st.generate_tangents()
	return st.commit()


static func _tree(family: int) -> ArrayMesh:
	if _wood.has(family):
		return _wood[family] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3601 + 811 * family
	var bark := PALE if family == 1 else BARK
	var lean := Vector3(0.34, 0.0, -0.22) if family == 1 else Vector3(-0.12, 0.0, 0.16)
	var spine := PackedVector3Array([Vector3.ZERO, Vector3(0.0, 0.08, 0.0), Vector3(-0.02, 0.22, 0.01), Vector3(-0.07, 0.48, 0.04), Vector3(-0.15, 0.86, 0.07), Vector3(0.02, 1.22, -0.07), Vector3(0.19, 1.60, -0.03), Vector3(0.10, 1.98, 0.14), Vector3(-0.07, 2.34, 0.12)])
	for i in spine.size():
		spine[i] += lean * pow(spine[i].y / 2.2, 1.5)
	_tube(st, spine, PackedFloat32Array([0.150, 0.150, 0.148, 0.144, 0.152, 0.140, 0.158, 0.132, 0.104]), 11, bark, 0.19, 0.95)
	# Scaffold limbs leave the bole at different heights, never as a whorl.
	for limb: Array in [[8, 0.4, 1.05, 2.75, 0.096], [7, 3.3, 0.66, 2.50, 0.092], [6, 5.1, 0.40, 1.95, 0.074]]:
		var yaw := float(limb[1]) + family * 1.9 + rng.randf_range(-0.25, 0.25)
		var rise := float(limb[2])
		_grow(st, rng, spine[limb[0]], Vector3(cos(yaw), rise * 1.35, sin(yaw)), limb[3], limb[4], 0, bark)
	_wood[family] = _finish(st)
	return _wood[family] as ArrayMesh


static func grove(family: int) -> ArrayMesh:
	return _tree(clampi(family, 0, 1))


## Crown root matches the two-piece street-tree placement contract: the neck rises out of the domed top of the trunk.
static func build() -> ArrayMesh:
	if not _wood.has(3):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7219
		var neck := Vector3(0.03, TRUNK_TOP_Y + 0.22, -0.02)
		_tube(st, PackedVector3Array([Vector3(0.0, TRUNK_TOP_Y - 0.26, 0.0), Vector3(0.0, TRUNK_TOP_Y - 0.03, 0.0), neck, neck + Vector3(-0.02, 0.15, 0.03)]), PackedFloat32Array([0.088, 0.122, 0.130, 0.085]), 8, BARK, 0.16)
		for limb: Array in [[0.5, 1.05, 2.15, 0.112], [2.8, 0.62, 1.90, 0.100], [4.7, 0.36, 1.60, 0.084]]:
			var yaw := float(limb[0]) + rng.randf_range(-0.2, 0.2)
			_grow(st, rng, neck, Vector3(cos(yaw), float(limb[1]) * 1.35, sin(yaw)), limb[2], limb[3], 0, BARK, true)
		_wood[3] = _finish(st)
	return _wood[3] as ArrayMesh


static func trunk(height: float) -> ArrayMesh:
	var key := roundi(height * 100)
	if not _wood.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# A bole does not sway like a hose: it stands, breaks at an old wound half way up and stands again.
		var points := PackedVector3Array([Vector3.ZERO, Vector3(0.0, 0.07, 0.0), Vector3(0.0, 0.18, 0.0), Vector3(-0.006, 0.36, 0.004), Vector3(-0.016, height * 0.27, 0.010), Vector3(-0.034, height * 0.38, 0.018), Vector3(-0.048, height * 0.47, 0.012), Vector3(0.012, height * 0.56, -0.030), Vector3(0.034, height * 0.66, -0.026), Vector3(0.030, height * 0.77, -0.004), Vector3(0.014, height * 0.87, 0.010), Vector3(0.004, height * 0.95, 0.006), Vector3.UP * height])
		_tube(st, points, PackedFloat32Array([0.160, 0.160, 0.158, 0.154, 0.146, 0.142, 0.158, 0.150, 0.134, 0.132, 0.146, 0.150, 0.074]), 13, BARK, 0.21, 1.02, [Vector3(6.2, 3.5, 0.42), Vector3(3.4, 0.7, 0.24), Vector3(9.4, 5.2, 0.30)])
		# What is left of two lower limbs.
		for snag: Array in [[7, 0.9, 0.050], [9, 3.7, 0.040]]:
			var out := Vector3(cos(snag[1]), 0.62, sin(snag[1]))
			var root := points[snag[0]] + out * 0.09
			_tube(st, PackedVector3Array([root, root + out * 0.10, root + out * 0.15 + Vector3.UP * 0.05]), PackedFloat32Array([float(snag[2]) * 1.5, snag[2], float(snag[2]) * 0.45]), 5, BARK, 0.16)
		_wood[key] = _finish(st)
	return _wood[key] as ArrayMesh


## Tall, slender forest birch with peeling white bark UVs & crooked weeping upper branches (0 X-quads).
static func birch(variant: int = 0) -> ArrayMesh:
	var key := 10000 + (variant & 3)
	if _wood.has(key):
		return _wood[key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9401 + 313 * (variant & 3)
	var h := rng.randf_range(7.8, 9.6)
	var lean := Vector3(rng.randf_range(-0.38, 0.38), 0.0, rng.randf_range(-0.32, 0.32))
	var spine := PackedVector3Array()
	var radii := PackedFloat32Array()
	var steps := 10
	for i in steps + 1:
		var t := float(i) / float(steps)
		var sway := Vector3(sin(t * PI * 1.6 + variant) * 0.14, 0.0, cos(t * PI * 1.3 + variant) * 0.10) * t
		spine.append(Vector3(0.0, t * h, 0.0) + lean * (t * t) + sway)
		var base_r := lerpf(0.145, 0.026, pow(t, 0.85))
		radii.append(base_r)
	_tube(st, spine, radii, 9, Color.WHITE, 0.07, 0.82)
	# Slender crooked ascending & weeping birch boughs along upper 55% of trunk.
	for b_idx in 7:
		var t_pos := lerpf(0.42, 0.90, float(b_idx) / 6.0)
		var node_i := clampi(int(round(t_pos * steps)), 3, steps - 1)
		var yaw := float(b_idx) * 2.39996 + rng.randf_range(-0.32, 0.32)
		var rise := lerpf(0.42, 0.92, float(b_idx) / 6.0)
		var reach := lerpf(2.35, 1.15, float(b_idx) / 6.0) * rng.randf_range(0.88, 1.14)
		var girth := lerpf(0.048, 0.022, float(b_idx) / 6.0)
		_grow(st, rng, spine[node_i], Vector3(cos(yaw), rise, sin(yaw)), reach, girth, 1, Color(0.86, 0.84, 0.82), true)
	_wood[key] = _finish(st)
	return _wood[key] as ArrayMesh


## Dark winter bare alder / woodland tree with multi-order forked crown (0 X-quads).
static func alder(variant: int = 0) -> ArrayMesh:
	var key := 20000 + (variant & 3)
	if _wood.has(key):
		return _wood[key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12301 + 419 * (variant & 3)
	var h := rng.randf_range(6.8, 8.8)
	var lean := Vector3(rng.randf_range(-0.34, 0.34), 0.0, rng.randf_range(-0.30, 0.30))
	var spine := PackedVector3Array()
	var radii := PackedFloat32Array()
	var steps := 9
	for i in steps + 1:
		var t := float(i) / float(steps)
		var sway := Vector3(cos(t * PI * 1.4 + variant) * 0.16, 0.0, sin(t * PI * 1.7 + variant) * 0.13) * t
		spine.append(Vector3(0.0, t * h, 0.0) + lean * (t * t) + sway)
		radii.append(lerpf(0.185, 0.036, pow(t, 0.82)))
	_tube(st, spine, radii, 9, Color.WHITE, 0.14, 0.90)
	for b_idx in 6:
		var node_i := clampi(int(round(lerpf(0.36, 0.86, float(b_idx) / 5.0) * steps)), 3, steps - 1)
		var yaw := float(b_idx) * 2.15 + float(variant) * 1.3 + rng.randf_range(-0.3, 0.3)
		var rise := lerpf(0.38, 0.98, float(b_idx) / 5.0)
		var reach := lerpf(2.8, 1.5, float(b_idx) / 5.0) * rng.randf_range(0.86, 1.12)
		var girth := lerpf(0.072, 0.032, float(b_idx) / 5.0)
		_grow(st, rng, spine[node_i], Vector3(cos(yaw), rise, sin(yaw)), reach, girth, 0, Color(0.80, 0.78, 0.75), true)
	_wood[key] = _finish(st)
	return _wood[key] as ArrayMesh
