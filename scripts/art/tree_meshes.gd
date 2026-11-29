extends RefCounted
## High-detail gnarled dead city tree (8-sided limbs, root flare, organic forks, 1 MultiMesh draw call).

const SIDES: int = 8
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
	var mid: Vector3 = from + dir * (length * 0.52) + Vector3(rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.06, 0.06)) * (1.0 - float(depth) * 0.2)
	var to: Vector3 = from + dir * length
	_prism(tool, from, mid, radius, radius * 0.80)
	_prism(tool, mid, to, radius * 0.80, radius * 0.58)
	if depth >= FORKS:
		return
	var forks: int = 4 if depth == 0 else 2
	for i in forks:
		_limb(tool, rng, to - dir * length * 0.08, _bend(rng, dir, azimuth + TAU * float(i) / float(forks) + rng.randf_range(-0.28, 0.28)), radius * 0.58, length * 0.74, depth + 1, rng.randf() * TAU)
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
	var v: Vector3 = dir.cross(u)
	for k in SIDES:
		var n0: Vector3 = u * cos(TAU * float(k) / float(SIDES)) + v * sin(TAU * float(k) / float(SIDES))
		var n1: Vector3 = u * cos(TAU * float(k + 1) / float(SIDES)) + v * sin(TAU * float(k + 1) / float(SIDES))
		_tri(tool, a + n0 * r0, n0, a + n1 * r0, n1, b + n0 * r1, n0)
		_tri(tool, a + n1 * r0, n1, b + n1 * r1, n1, b + n0 * r1, n0)


static func _tri(tool: SurfaceTool, p0: Vector3, n0: Vector3, p1: Vector3, n1: Vector3, p2: Vector3, n2: Vector3) -> void:
	tool.set_normal(n0)
	tool.add_vertex(p0)
	tool.set_normal(n1)
	tool.add_vertex(p1)
	tool.set_normal(n2)
	tool.add_vertex(p2)
