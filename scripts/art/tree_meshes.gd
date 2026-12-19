extends RefCounted
## Forked dead city tree with five-sided tapered limbs, 400 triangles and one MultiMesh draw call.

const SIDES: int = 5
const FORKS: int = 3
const SEED: int = 3601
const TRUNK_TOP_Y: float = -0.9


static func build() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_limb(tool, rng, Vector3(0.0, TRUNK_TOP_Y, 0.0), Vector3.UP, 0.145, 1.05, 0, rng.randf() * TAU)
	return tool.commit()


static func _limb(tool: SurfaceTool, rng: RandomNumberGenerator, from: Vector3, dir: Vector3, radius: float, length: float, depth: int, azimuth: float) -> void:
	var mid: Vector3 = from + dir * (length * 0.52)
	var to: Vector3 = from + dir * length
	# Crook just the four primary limbs; every secondary fork starts
	# on the actual centreline rather than hovering next to the bark.
	if depth == 1:
		mid += Vector3(0.055, -0.072, -0.025)
		_prism(tool, from, mid, radius, radius * 0.78)
		_prism(tool, mid, to, radius * 0.78, radius * 0.58)
	else:
		_prism(tool, from, to, radius, radius * 0.58)
	if depth >= FORKS:
		return
	var forks: int = 4 if depth == 0 else 2
	for i in forks:
		var angle := azimuth + TAU * float(i) / float(forks) + rng.randf_range(-0.28, 0.28)
		var reach := length * rng.randf_range(0.57, 0.84)
		_limb(tool, rng, to.lerp(mid, 0.16), _bend(rng, dir, angle), radius * 0.58, reach, depth + 1, rng.randf() * TAU)
	if depth < 2:
		_limb(tool, rng, mid, _bend(rng, dir, azimuth + PI * 0.5), radius * 0.42, length * 0.52, depth + 2, rng.randf() * TAU)


static func _bend(rng: RandomNumberGenerator, dir: Vector3, azimuth: float) -> Vector3:
	var across: Vector3 = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD).normalized().rotated(dir, azimuth)
	var bent: Vector3 = dir.rotated(across, rng.randf_range(0.48, 0.92))
	bent.y = maxf(bent.y, 0.14)
	return bent.normalized()


static func _prism(tool: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float) -> void:
	var dir: Vector3 = (b - a).normalized()
	var u: Vector3 = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD).normalized()
	# Godot fronts wind clockwise. Tilt the normal for the taper.
	var v: Vector3 = u.cross(dir)
	var slope := dir * ((r0 - r1) / a.distance_to(b))
	for k in SIDES:
		var n0: Vector3 = u * cos(TAU * float(k) / float(SIDES)) + v * sin(TAU * float(k) / float(SIDES))
		var n1: Vector3 = u * cos(TAU * float(k + 1) / float(SIDES)) + v * sin(TAU * float(k + 1) / float(SIDES))
		var normal0 := (n0 + slope).normalized()
		var normal1 := (n1 + slope).normalized()
		_tri(tool, a + n0 * r0, normal0, a + n1 * r0, normal1, b + n0 * r1, normal0)
		_tri(tool, a + n1 * r0, normal1, b + n1 * r1, normal1, b + n0 * r1, normal0)


static func _tri(tool: SurfaceTool, p0: Vector3, n0: Vector3, p1: Vector3, n1: Vector3, p2: Vector3, n2: Vector3) -> void:
	tool.set_normal(n0)
	tool.add_vertex(p0)
	tool.set_normal(n1)
	tool.add_vertex(p1)
	tool.set_normal(n2)
	tool.add_vertex(p2)
