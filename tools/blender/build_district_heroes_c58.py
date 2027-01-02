"""Builds, bakes and exports the hero architecture of districts D4-D11 (Cycle 58).

blender --background --factory-startup --threads 4 --python tools/blender/build_district_heroes_c58.py -- [--only school,hospital] [--stage mesh|draft|final]

mesh: shapes and their checks alone. draft: quarter-size bake into .qa_logs/c58. final: the shipped GLB and WebP files.
Same rules as build_hero_1980s.py: -Y is the front, +Z is up, the foot stands at Z = 0; Godot sees +Z, +Y and y = 0.
Nothing here shines: every lamp is dead glass, and no hospital sign carries a cross.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bmesh  # noqa: E402
import tls_bake as t  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

at, box, w = t.at, t.box, t.weathered
ONE = Matrix.Identity(4)
BACK, UP, DOWN = (0, 1, 0), (0, 0, 1), (0, 0, -1)
SOOT, RED_RUST = (0.125, 0.115, 0.105), (0.255, 0.125, 0.065)
FLIP = Matrix.Scale(-1.0, 4, (1.0, 0.0, 0.0))
GAME_LIGHT = 0.27  # the districts are lit for dark albedo: at full value pale enamel burns out under a street lamp


def dark(name, tint=(0.05, 0.048, 0.046), rough=0.9):
	return w(name, tint, rough=rough, grime=0.0, vary=0.1, bump=0.0)


def pair(where):
	"""A part and its mirror image on the other side of the axis: both wear the same texels."""
	return [where, FLIP @ where]


def out(x, y, z, yaw=0.0):
	"""A spot on a wall that looks to -Y, turned by `yaw`; local +Z points away from the wall."""
	return at(x, y, z) @ at(rz=yaw) @ at(rx=90)


def studs(kit, spots, radius, rise, look, hexes=False):
	"""Rivet heads, or bolt heads, seen by the bake only. A spot is a matrix whose +Z leaves the surface."""
	if t.SHAPES_ONLY:
		return
	bm = bmesh.new()
	for m in spots:
		if hexes:
			bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=radius, radius2=radius * 0.92, depth=2.0 * rise, matrix=m)
		else:
			bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0, matrix=m @ Matrix.Diagonal((radius, radius, rise, 1.0)))
	kit.detail(bm, look)


def band(r0, r1, z0, z1, n, where):
	"""An open hoop: a lathe would close it to a disc."""
	bm = bmesh.new()
	rings = [[bm.verts.new((q * math.cos(math.tau * i / n), q * math.sin(math.tau * i / n), h)) for i in range(n)] for q, h in ((r0, z0), (r1, z0), (r1, z1), (r0, z1))]
	for a, b in zip(rings, rings[1:] + rings[:1]):
		for i in range(n):
			bm.faces.new([a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]])
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return t.placed(bm, where)


def row(a, b, n):
	a, b = Vector(a), Vector(b)
	return [a.lerp(b, i / (n - 1)) for i in range(n)]


def courses(size, where, seed, course=0.075, length=0.255, joint=0.011, proud=0.0015):
	"""Bricks laid round the four upright sides of a block, each a little out of true and some with a lost face."""
	dice = random.Random(seed)
	bm = bmesh.new()
	sx, sy, sz = size
	rows = max(1, round(sz / course))
	high = sz / rows
	for yaw, wide, deep in ((0, sx, sy), (90, sy, sx), (180, sx, sy), (270, sy, sx)):
		for r in range(rows):
			x = -wide / 2 - (length / 2 if r % 2 else 0.0)
			while x < wide / 2 - 0.004:
				a, b = max(x, -wide / 2), min(x + length, wide / 2)
				x += length
				if b - a < 0.03:
					continue
				lost = dice.random() < 0.045
				face = -deep / 2 - proud + dice.uniform(-0.0015, 0.0030) + (0.0045 if lost else 0.0)
				cell = Matrix.Diagonal((b - a - joint, 0.05, high - joint, 1.0))
				spot = at((a + b) / 2, face + 0.025, -sz / 2 + (r + 0.5) * high, rx=dice.uniform(-0.8, 0.8), rz=dice.uniform(-0.6, 0.6))
				bmesh.ops.create_cube(bm, size=1.0, matrix=at(rz=yaw) @ spot @ cell)
	t.bevel(bm, 0.0035)
	return t.placed(bm, where)


def masonry(kit, size, where, brick, mortar, seed, density=1.0, unseen=(UP, DOWN)):
	"""A brick block: the game gets a box, the bake sees every brick of the first copy and the plain bulk of the rest."""
	kit.add(box(size), ("body", mortar), density, where, high=False, unseen=unseen)
	if t.SHAPES_ONLY:
		return
	for m in where:
		kit.detail(box([s - 0.014 for s in size], m), mortar)
	kit.detail(courses(size, where[0], seed), brick)


def flaked(kit, size, where, skin, bed, seed, hole=0.20, cell=0.011):
	"""Plaster on the front of a block. Where the noise runs high it has fallen and shows the brick below."""
	if t.SHAPES_ONLY:
		return
	sx, sy, sz = size
	nx, nz = round(sx / cell), round(sz / cell)
	bm = bmesh.new()
	grid = {}

	def corner(i, k):
		if (i, k) not in grid:
			x, z = -sx / 2 + sx * i / nx, -sz / 2 + sz * k / nz
			swell = 0.0016 * noise.noise(Vector((x * 6.0, z * 6.0, seed)))
			grid[i, k] = bm.verts.new((x, -sy / 2 - 0.001 + swell, z))
		return grid[i, k]
	fall = {}
	for i in range(nx):
		for k in range(nz):
			x, z = -sx / 2 + sx * (i + 0.5) / nx, -sz / 2 + sz * (k + 0.5) / nz
			rim = 0.16 * max(0.0, 1.0 - min(sx / 2 - abs(x), sz / 2 - abs(z)) / 0.09)
			fall[i, k] = noise.fractal(Vector((x * 2.3, z * 2.3, seed * 3.7)), 1.0, 2.1, 5) + rim
	limit = sorted(fall.values())[int(len(fall) * (1.0 - hole))]
	for (i, k), depth in fall.items():
		if depth < limit:
			bm.faces.new([corner(i, k), corner(i + 1, k), corner(i + 1, k + 1), corner(i, k + 1)])
	kit.detail(t.placed(bm, where), skin)
	kit.detail(box((sx, sy - 0.040, sz), where @ at(0, 0.020, 0)), skin)
	kit.detail(courses((sx - 0.004, sy - 0.020, sz), where, seed + 1), bed)


def sign(kit, size, where, field, rim, words, ink, tall, steel, density=1.6, bold=0.016):
	"""An enamel plate with a raised rim, four screws and its lettering."""
	sx, sy, sz = size
	kit.add(box(size, where, 0.004), ("body", field), density, unseen=(BACK,))
	front = where @ at(0, -sy / 2, 0)
	for z in (-1, 1):
		kit.detail(box((sx - 0.030, 0.004, 0.009), front @ at(0, -0.001, z * (sz / 2 - 0.020))), rim)
	for x in (-1, 1):
		kit.detail(box((0.009, 0.004, sz - 0.030), front @ at(x * (sx / 2 - 0.020), -0.001, 0)), rim)
	lines = words if isinstance(words, tuple) else (words,)
	step = (sz - 0.09) / len(lines)
	for i, line in enumerate(lines):
		kit.detail(t.lettering(line, tall, 0.004, front @ at(0, -0.001, ((len(lines) - 1) / 2 - i) * step), sx - 0.14, bold), ink)
	studs(kit, [front @ out(x * (sx / 2 - 0.038), 0.0, z * (sz / 2 - 0.038)) for x in (-1, 1) for z in (-1, 1)], 0.008, 0.004, steel)


def channel(kit, long, wide, look, where, density=1.0, rivets=None, ends=3):
	"""A rolled steel member along local X: a plain bar in the game, sunk webs between its flanges in the bake."""
	kit.add(box((long, wide, wide)), ("body", look), density, where, high=False)
	if t.SHAPES_ONLY:
		return
	m = where[0]
	kit.detail(box((long, wide - 0.022, wide - 0.022), m), look)
	lip = wide * 0.17
	for y in (-1, 1):
		for z in (-1, 1):
			kit.detail(box((long, lip, lip), m @ at(0, y * (wide - lip) / 2, z * (wide - lip) / 2), 0.002), look)
	if rivets is not None:
		spots = []
		for side in (-1, 1):
			for i in range(ends):
				x = side * (long / 2 - 0.05 - i * 0.065)
				spots += [m @ at(x) @ at(rx=a) @ at(0, 0, wide / 2 - 0.011) for a in (0, 90, 180, 270)]
		studs(kit, spots, 0.012, 0.008, rivets)


def concrete(name="concrete", tint=(0.37, 0.36, 0.335), **more):
	return w(name, tint, **{**dict(rough=0.92, vary=0.34, wear=0.34, under=(0.25, 0.24, 0.22), streaks=0.35, mud=(0.0, 0.12, 0.6), grime=0.7, bump=0.0013, grit=70.0, radius=0.008), **more})


def iron(name="iron", tint=(0.17, 0.18, 0.185), **more):
	return w(name, tint, **{**dict(rough=0.60, metal=0.35, wear=0.5, under=(0.33, 0.32, 0.31), under_metal=0.6, rust=0.5, streaks=0.5, dust=0.28, mud=(0.0, 0.18, 0.5)), **more})


# ---------------------------------------------------------------- D4 school

def school():
	kit = t.Kit("school_portico_1980s")
	brick = w("brick", (0.42, 0.185, 0.120), rough=0.90, vary=0.32, each=0.55, wear=0.30, under=(0.50, 0.33, 0.24), streaks=0.25, dust=0.24, grime=0.55, mud=(0.42, 0.66, 0.35), bump=0.0011, grit=95.0)
	mortar = w("mortar", (0.40, 0.385, 0.345), rough=0.96, vary=0.3, grime=0.5, bump=0.0009)
	plaster = w("plaster", (0.60, 0.545, 0.415), rough=0.88, vary=0.28, streaks=0.55, dust=0.25, grime=0.6, bump=0.0006, grit=150.0, weep=(3.62, 0.62, SOOT))
	stone = concrete()
	wood = w("wood", (0.245, 0.150, 0.085), rough=0.62, vary=0.45, wear=0.50, under=(0.37, 0.31, 0.235), streaks=0.25, dust=0.18, grime=0.7, grain=(75.0, 75.0, 5.0), bump=0.0007)
	steel = iron("steel", (0.27, 0.27, 0.265), metal=0.6, rough=0.46, mud=None, rust=0.35)
	blue = w("blue", (0.070, 0.135, 0.285), rough=0.42, wear=0.42, under=(0.10, 0.085, 0.08), rust=0.40, streaks=0.35, dust=0.22, grime=0.5)
	white = w("white", (0.60, 0.585, 0.53), rough=0.46, wear=0.25, under=(0.12, 0.10, 0.09), dust=0.25, grime=0.4)
	# Nobody has washed them in years: a clean pane an arm away throws the torch back as a white plate.
	pane = w("pane", (0.055, 0.065, 0.066), rough=0.46, vary=0.2, grime=0.3, dust=0.35, streaks=0.3)

	stairs = [(0.95, 0.0), (-0.99, 0.0), (-0.99, 0.15), (-0.67, 0.15), (-0.67, 0.30), (-0.35, 0.30), (-0.35, 0.45), (0.95, 0.45)]
	kit.add(t.prism(stairs, 2.98, edge=0.012), ("body", stone), 0.95, unseen=(BACK, DOWN))
	for y, z in ((-0.99, 0.15), (-0.67, 0.30), (-0.35, 0.45)):  # boots have hollowed the noses, so steel angles were let in
		kit.detail(box((2.86, 0.045, 0.006), at(0, y + 0.034, z), 0.002), steel)
	kit.add(box((0.24, 1.96, 0.60), edge=0.012), ("body", stone), 0.85, pair(at(1.60, -0.03, 0.30)), unseen=(UP, DOWN, BACK))
	kit.add(box((0.31, 2.00, 0.07), edge=0.012), ("body", stone), 0.75, pair(at(1.60, -0.03, 0.632)))

	masonry(kit, (0.41, 0.41, 2.36), pair(at(1.24, -0.10, 1.63)), brick, mortar, 4, 1.1)
	kit.add(box((0.50, 0.50, 0.14), edge=0.014), ("body", stone), 0.8, pair(at(1.24, -0.10, 0.515)))
	kit.add(box((0.50, 0.50, 0.13), edge=0.014), ("body", stone), 0.8, pair(at(1.24, -0.10, 2.868)))
	masonry(kit, (0.74, 0.33, 2.48), pair(at(1.17, 0.785, 1.69)), brick, mortar, 9, 1.0, (UP, DOWN, BACK))

	lintel = (1.66, 0.36, 0.38)
	kit.add(box(lintel, at(0, 0.765, 2.74)), ("body", plaster), 1.3, high=False, unseen=(BACK, UP))
	flaked(kit, lintel, at(0, 0.765, 2.74), plaster, brick, 2.0, 0.22)

	# The double door stands a hand deep behind the brick; its two leaves share one bake.
	kit.add(box((0.08, 0.13, 2.10), edge=0.006), ("body", wood), 1.0, pair(at(0.76, 0.70, 1.50)))
	kit.add(box((1.46, 0.13, 0.08), at(0, 0.70, 2.51), 0.006), ("body", wood), 1.0)
	leaf = at(0.361, 0.735, 1.462)
	kit.add(box((0.716, 0.06, 2.02)), ("body", wood), 1.6, pair(leaf), high=False, unseen=(BACK,))
	for m in pair(leaf):
		kit.detail(box((0.716, 0.036, 2.02), m), wood)
		for x in (-0.308, 0.308):
			kit.detail(box((0.100, 0.060, 2.02), m @ at(x), 0.003), wood)
		for z, h in ((-0.90, 0.22), (-0.16, 0.14), (0.95, 0.12)):
			kit.detail(box((0.530, 0.060, h), m @ at(0, 0, z), 0.003), wood)
		kit.detail(box((0.36, 0.030, 0.40), m @ at(0, -0.008, -0.51), 0.010), wood)
		kit.detail(box((0.516, 0.008, 0.99), m @ at(0, -0.020, 0.40)), pane)
		for z in (0.07, 0.40, 0.73):
			kit.detail(box((0.516, 0.030, 0.026), m @ at(0, -0.012, z), 0.003), wood)
		kit.detail(box((0.66, 0.004, 0.17), m @ at(0, -0.031, -0.90)), steel)
		studs(kit, [m @ out(x, -0.033, z) for x in (-0.30, 0.0, 0.30) for z in (-0.965, -0.835)], 0.006, 0.003, steel)
	kit.add(t.tube([(0.075, 0.715, 1.36), (0.075, 0.640, 1.39), (0.075, 0.640, 1.71), (0.075, 0.715, 1.74)], 0.013, 6), ("body", steel), 1.6, pair(ONE))

	kit.add(box((3.36, 1.52, 0.15), at(0, 0.19, 3.005), 0.012), ("body", stone), 0.70, unseen=(UP, BACK))
	beam = (3.36, 0.24, 0.54)
	kit.add(box(beam, at(0, -0.45, 3.35)), ("body", plaster), 1.1, high=False, unseen=(UP, DOWN))
	flaked(kit, beam, at(0, -0.45, 3.35), plaster, brick, 7.0, 0.14)
	kit.add(box((3.46, 0.34, 0.045), at(0, -0.45, 3.637), 0.008), ("body", steel), 0.7)
	sign(kit, (1.84, 0.034, 0.36), at(0, -0.586, 3.34), blue, white, "ШКОЛА № 4", white, 0.185, steel)
	# A dead bulkhead lamp under the slab.
	lamp = at(0, 0.12, 2.935, rx=180)
	kit.add_round(lambda n: t.lathe([(0.0, 0.0), (0.125, 0.0), (0.125, 0.040), (0.095, 0.052), (0.0, 0.052)], n, lamp), 10, ("body", steel), 1.2)
	kit.add_round(lambda n: t.lathe([(0.0, 0.045), (0.088, 0.045), (0.080, 0.095), (0.045, 0.125), (0.0, 0.132)], n, lamp), 10, ("body", white), 1.2)
	return kit, 1600


# ---------------------------------------------------------------- D5 hospital

def hospital():
	kit = t.Kit("hospital_canopy_1980s")
	stone = concrete(tint=(0.40, 0.395, 0.37), streaks=0.65, weep=(3.06, 0.50, SOOT))
	rusty = iron("rusty", (0.27, 0.30, 0.29), wear=0.62, rust=0.75, streaks=0.65, metal=0.25, mud=(0.0, 0.30, 0.55), radius=0.006)
	steel = iron("steel", (0.28, 0.28, 0.275), metal=0.6, rough=0.46, mud=None, rust=0.4)
	tin = w("tin", (0.50, 0.50, 0.46), rough=0.50, wear=0.40, under=(0.15, 0.13, 0.12), rust=0.45, streaks=0.3, dust=0.3, grime=0.8)
	glass = w("glass", (0.47, 0.49, 0.47), rough=0.24, vary=0.15, grime=0.6, dust=0.4)
	teal = w("teal", (0.085, 0.245, 0.240), rough=0.44, wear=0.45, under=(0.12, 0.095, 0.08), rust=0.50, streaks=0.45, dust=0.24, grime=0.5)
	cream = w("cream", (0.62, 0.575, 0.455), rough=0.48, wear=0.28, under=(0.13, 0.10, 0.09), dust=0.25, grime=0.4)
	black = w("black", (0.060, 0.058, 0.056), rough=0.7, wear=0.5, under=(0.30, 0.29, 0.27), dust=0.35)

	# A thin slab hangs out over the ambulance bay on five ribs that grow towards the wall.
	kit.add(box((3.60, 2.50, 0.12), at(0, 0.0, 2.90), 0.010), ("body", stone), 0.75, unseen=(UP, BACK))
	rib = [(1.22, 2.50), (1.22, 2.85), (-1.20, 2.85), (-1.20, 2.74)]
	kit.add(t.prism(rib, 0.13, edge=0.008), ("body", stone), 0.95, [at(x=x) for x in (-1.60, -0.80, 0.0, 0.80, 1.60)])
	kit.add(box((3.65, 0.24, 0.55), at(0, 1.145, 2.68), 0.012), ("body", stone), 0.8, unseen=(UP, BACK))
	face = at(0, -1.25, 2.86)
	kit.add(box((3.66, 0.11, 0.40), face), ("body", stone), 1.2, high=False, unseen=(UP, BACK))
	kit.detail(box((3.66, 0.086, 0.40), face), stone)
	for x in row((-1.79, 0, 0), (1.79, 0, 0), 47):  # the ribs the shuttering left in the fascia
		kit.detail(t.prism([(-0.055, -0.19), (-0.055, 0.19), (-0.040, 0.20), (0.030, 0.20), (0.030, -0.20), (-0.040, -0.20)], 0.044, face @ at(x=x.x), 0.005), stone)
	kit.add(box((3.74, 0.20, 0.035), at(0, -1.25, 3.075), 0.006), ("body", steel), 0.7)

	pole = pair(at(1.52, -0.98, 0.0))
	kit.add(box((0.42, 0.42, 0.14), at(z=0.07), 0.014), ("body", stone), 0.9, pole)
	kit.add_round(lambda n: t.lathe([(0.0, 0.13), (0.072, 0.13), (0.072, 1.45), (0.079, 1.452), (0.079, 1.53), (0.072, 1.532), (0.072, 2.80), (0.0, 2.80)], n), 12, ("body", rusty), 1.3, pole)
	kit.add(box((0.27, 0.27, 0.022), at(z=0.150), 0.003), ("body", rusty), 1.2, pole)
	kit.add(box((0.25, 0.25, 0.022), at(z=2.735), 0.003), ("body", rusty), 1.0, pole)
	gusset = t.loft([[(0.065, y, 0.155), (0.128, y, 0.155), (0.065, y, 0.30)] for y in (-0.006, 0.006)])
	kit.add(gusset, ("body", rusty), 1.2, [p @ at(rz=a) for p in pole for a in (45, 135, 225, 315)])
	for p in pole:
		studs(kit, [p @ at(x * 0.105, y * 0.105, 0.161) for x in (-1, 1) for y in (-1, 1)], 0.014, 0.012, steel, True)
		for i in range(3):  # bands of road paint against bumpers
			kit.detail(t.lathe([(0.066, 0.42 + i * 0.28), (0.0735, 0.42 + i * 0.28), (0.0735, 0.56 + i * 0.28), (0.066, 0.56 + i * 0.28)], 40, p), cream if i % 2 == 0 else black)

	tray = box((1.56, 0.30, 0.12), at(0, -0.42, 2.785))
	tray.faces.ensure_lookup_table()
	mouth = min(tray.faces, key=lambda f: f.calc_center_median().z)
	bmesh.ops.inset_region(tray, faces=[mouth], thickness=0.026, depth=-0.045, use_even_offset=True)
	mouth.material_index = 1
	kit.add(tray, [("body", tin), ("body", tin)], 1.3)
	for y in (-0.06, 0.06):
		kit.detail(t.tube([(-0.70, -0.42 + y, 2.764), (0.70, -0.42 + y, 2.764)], 0.017, 20), glass)
		for x in (-0.715, 0.715):
			kit.detail(box((0.030, 0.045, 0.034), at(x, -0.42 + y, 2.764), 0.003), black)
	for m in (at(-0.55, -0.42, 2.72), at(0.55, -0.42, 2.72)):
		kit.add(box((0.026, 0.305, 0.014), m), ("body", steel), 1.0)
	conduit = [(0.70, -0.42, 2.80), (0.70, -0.30, 2.815), (0.70, 1.00, 2.815), (0.70, 1.03, 2.60)]
	kit.add(t.tube(conduit, 0.013, 6), ("body", steel), 1.0)

	sign(kit, (2.72, 0.040, 0.44), at(0, -1.355, 2.86), teal, cream, "ПРИЁМНЫЙ ПОКОЙ", cream, 0.200, steel, 1.5)
	for m in pair(at(1.10, -1.322, 2.86)):
		kit.add(box((0.05, 0.040, 0.52), m), ("body", steel), 1.0)
	# The gutter pipe drops down the left rear corner.
	drop = [(-1.68, 1.02, 2.96), (-1.68, 1.02, 0.34), (-1.68, 0.93, 0.16), (-1.68, 0.80, 0.10)]
	kit.add(t.tube(drop, 0.052, 8), ("body", rusty), 0.9)
	for z in (0.75, 1.65, 2.35):
		kit.add(box((0.135, 0.135, 0.030), at(-1.68, 1.02, z), 0.003), ("body", steel), 0.9)
	kit.add(box((0.30, 0.34, 0.07), at(-1.68, 0.72, 0.035), 0.010), ("body", stone), 0.8)
	return kit, 1700


# ---------------------------------------------------------------- D7 militia

def militia():
	kit = t.Kit("militia_checkpoint_1980s")
	stone = concrete()
	blue = w("blue", (0.115, 0.190, 0.300), rough=0.56, wear=0.55, under=(0.36, 0.33, 0.29), rust=0.60, streaks=0.6, dust=0.28, mud=(0.10, 0.50, 0.5), grime=0.65, radius=0.006, foot=0.10, weep=(1.05, 0.80, RED_RUST))
	cream = w("cream", (0.58, 0.545, 0.455), rough=0.55, wear=0.42, under=(0.20, 0.15, 0.12), rust=0.45, streaks=0.5, dust=0.24, grime=0.55, foot=1.05, weep=(2.42, 1.10, RED_RUST))
	white = w("white", (0.60, 0.59, 0.54), rough=0.52, wear=0.50, under=(0.20, 0.15, 0.12), rust=0.35, streaks=0.35, dust=0.25, grime=0.5)
	red = w("red", (0.360, 0.062, 0.045), rough=0.52, wear=0.50, under=(0.38, 0.35, 0.32), rust=0.35, streaks=0.3, dust=0.24, grime=0.5)
	navy = w("navy", (0.050, 0.085, 0.190), rough=0.42, wear=0.42, under=(0.11, 0.09, 0.08), rust=0.45, streaks=0.35, dust=0.22, grime=0.4)
	steel = iron("steel", (0.25, 0.25, 0.245), metal=0.55, rough=0.5, rust=0.45)
	cast = iron("cast", (0.115, 0.115, 0.112), rough=0.7, rust=0.55, bump=0.0012, grit=150.0)
	pane = w("pane", (0.050, 0.058, 0.060), rough=0.44, vary=0.2, grime=0.08, dust=0.45, streaks=0.3)
	gap = dark("gap")

	hut = at(x=-1.50)
	kit.add(box((1.52, 1.52, 0.12), hut @ at(z=0.06), 0.014), ("body", stone), 0.8, unseen=(UP, DOWN))
	kit.add(box((1.30, 1.30, 0.97), hut @ at(z=0.595)), ("body", blue), 1.1, unseen=(UP, DOWN))
	top = box((1.30, 1.30, 1.36), hut @ at(z=1.74))
	top.faces.ensure_lookup_table()
	lit = [f for f in top.faces if abs(f.normal.z) < 0.5 and f.normal.y < 0.5]
	for f in lit:
		bmesh.ops.inset_region(top, faces=[f], thickness=0.225, depth=0.0, use_even_offset=True)
		bmesh.ops.inset_region(top, faces=[f], thickness=0.004, depth=-0.075, use_even_offset=True)
		f.material_index = 1
	kit.add(top, [("body", cream), ("body", pane)], 1.1, unseen=(UP, DOWN))
	kit.add(box((1.345, 1.345, 0.060), hut @ at(z=1.075), 0.006), ("body", steel), 1.0, unseen=(UP, DOWN))
	for yaw in (0, 90, -90):
		side = hut @ at(rz=yaw)
		frame = side @ at(0, -0.652, 1.74)
		for x in (-0.440, 0.440):
			kit.detail(box((0.045, 0.014, 0.955), frame @ at(x), 0.003), steel)
		for z in (-0.47, 0.47):
			kit.detail(box((0.93, 0.014, 0.045), frame @ at(z=z), 0.003), steel)
		kit.detail(box((0.030, 0.012, 0.91), frame @ at(0, 0.070, 0), 0.003), steel)
		studs(kit, [frame @ out(x, -0.004, z) for x in (-0.44, 0.44) for z in (-0.35, -0.12, 0.12, 0.35)], 0.010, 0.006, steel)
		studs(kit, [side @ out(p.x, -0.651, z) for z in (0.17, 0.99) for p in row((-0.60, 0, 0), (0.60, 0, 0), 13)], 0.011, 0.007, blue)
		studs(kit, [side @ out(x, -0.651, p.x) for x in (-0.60, 0.60) for p in row((0.27, 0, 0), (0.88, 0, 0), 6)], 0.011, 0.007, blue)
		studs(kit, [side @ out(x, -0.651, p.x) for x in (-0.60, 0.60) for p in row((1.18, 0, 0), (2.34, 0, 0), 10)], 0.011, 0.007, cream)
	bar = t.tube([(0, 0, -0.475), (0, 0, 0.475)], 0.012, 5)
	kit.add(bar, ("body", steel), 1.2, [hut @ at(rz=yaw) @ at(x, -0.618, 1.74) for yaw in (0, 90, -90) for x in (-0.27, -0.09, 0.09, 0.27)])
	kit.add(box((0.90, 0.020, 0.026)), ("body", steel), 1.2, [hut @ at(rz=yaw) @ at(0, -0.618, 1.74) for yaw in (0, 90, -90)])
	# The door is in the back: a seam all round, two hinges and a hasp.
	back = hut @ at(rz=180) @ at(0, -0.652, 0)
	for a, b in (((-0.38, 1.16), (0.012, 1.90)), ((0.38, 1.16), (0.012, 1.90)), ((0.0, 2.11), (0.77, 0.012)), ((0.0, 0.215), (0.77, 0.012))):
		kit.detail(box((b[0], 0.006, b[1]), back @ at(a[0], 0.0, a[1])), gap)
	kit.add(box((0.07, 0.05, 0.20), back @ at(0.28, -0.02, 1.16), 0.006), ("body", steel), 1.0)
	kit.add(box((0.14, 0.03, 0.05), edge=0.004), ("body", steel), 1.0, [back @ at(-0.36, -0.010, z) for z in (0.50, 1.80)])

	kit.add(box((1.56, 1.56, 0.075), hut @ at(z=2.455), 0.010), ("body", steel), 0.8, unseen=(UP, DOWN))
	kit.add(t.loft([[(x * a, y * a, z) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for a, z in ((0.74, 2.480), (0.72, 2.515), (0.10, 2.665))]), ("body", steel), 0.6, [hut])
	flue = [(0.0, 2.45), (0.060, 2.45), (0.060, 2.93), (0.115, 2.935), (0.0, 3.01)]
	kit.add_round(lambda n: t.lathe(flue, n), 9, ("body", cast), 0.9, [hut @ at(0.38, 0.34, 0)])

	sign(kit, (1.16, 0.030, 0.215), hut @ at(0, -0.664, 2.305), navy, white, "МИЛИЦИЯ", white, 0.125, steel, 1.8)
	shield = [(-0.23, 0.25), (0.23, 0.25), (0.23, -0.06), (0.15, -0.19), (0.0, -0.27), (-0.15, -0.19), (-0.23, -0.06)]
	spot = hut @ at(0, -0.663, 0.63)
	kit.add(t.loft([[(x * s, y, z * s) for x, z in shield] for y, s in ((0.015, 1.0), (-0.011, 1.0), (-0.015, 0.975))], True), ("body", navy), 1.8, [spot])
	for s, far, look in ((0.93, -0.0155, white), (0.87, -0.0170, navy)):
		kit.detail(t.placed(t.loft([[(x * s, y, z * s) for x, z in shield] for y in (0.0, far)]), spot), look)
	kit.detail(t.lettering("КПП", 0.150, 0.005, spot @ at(0, -0.018, 0.045), 0.33, 0.020), white)
	kit.detail(box((0.30, 0.005, 0.026), spot @ at(0, -0.018, -0.085)), red)

	# The barrier: a cast post, a tapered pole in nine painted lengths and the iron that balances it.
	y, z = -0.96, 1.02
	kit.add(box((0.42, 0.42, 0.10), edge=0.012), ("body", stone), 0.9, [at(-0.48, y, 0.05), at(2.34, y, 0.05)])
	kit.add(box((0.17, 0.15, 0.80), at(-0.48, y, 0.49), 0.010), ("body", steel), 1.0)
	kit.add(box((0.19, 0.030, 0.34), edge=0.006), ("body", steel), 1.1, [at(-0.48, y - 0.085, 0.99), at(-0.48, y + 0.085, 0.99)])
	pin = at(-0.48, y + 0.13, z, rx=90)
	kit.add_round(lambda n: t.lathe([(0.0, 0.0), (0.036, 0.0), (0.036, 0.26), (0.0, 0.26)], n, pin), 8, ("body", steel), 1.1)
	studs(kit, [at(-0.48 + dx, y, 0.095) @ at(0, dy, 0) for dx in (-0.14, 0.14) for dy in (-0.14, 0.14)], 0.016, 0.014, steel, True)
	lengths = 9

	def boom(n):
		x0, x1 = -0.86, 2.44
		radii = [0.056 - 0.020 * i / lengths for i in range(lengths + 1)]
		bm = t.tube([(x0 + (x1 - x0) * i / lengths, y, z) for i in range(lengths + 1)], radii, n)
		for f in bm.faces:
			f.material_index = int((f.calc_center_median().x - x0) / (x1 - x0) * lengths * 0.9999) % 2
		return bm
	kit.add_round(boom, 8, [("body", red), ("body", white)], 1.3)
	kit.add(box((0.30, 0.21, 0.27), at(-0.95, y, z - 0.01), 0.014), ("body", cast), 1.0)
	kit.add(box((0.06, 0.225, 0.285), at(-0.95, y, z - 0.01), 0.004), ("body", steel), 0.9)
	kit.add(box((0.08, 0.08, 0.84), at(2.34, y, 0.51), 0.006), ("body", steel), 0.9)
	kit.add(box((0.085, 0.022, 0.17), edge=0.004), ("body", steel), 1.0, [at(2.34, y - 0.056, 0.995), at(2.34, y + 0.056, 0.995)])
	kit.add(box((0.085, 0.13, 0.024), at(2.34, y, 0.925)), ("body", steel), 1.0)
	stop = at(0.98, y - 0.045, z - 0.02, rx=90)
	kit.add_round(lambda n: t.lathe([(0.0, 0.0), (0.215, 0.0), (0.215, 0.014), (0.0, 0.014)], n, stop), 14, ("body", red), 1.7)
	kit.detail(band(0.185, 0.200, 0.0135, 0.0165, 48, stop), white)
	kit.detail(t.lettering("СТОП", 0.098, 0.004, at(0.98, y - 0.060, z - 0.02), 0.31, 0.022), white)
	return kit, 2200


# ---------------------------------------------------------------- D8 warehouses

def drape(bm, skin, low, high, step):
	"""Lays flat lettering on a ribbed sheet: cut at every level, then pushed back to `skin(z)`."""
	z = low
	while z < high:
		bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, z), plane_no=(0, 0, 1))
		z += step
	for v in bm.verts:
		v.co.y = skin(v.co.z)
	return bm


def warehouse():
	kit = t.Kit("warehouse_shutter_1980s")
	stone = concrete(streaks=0.6, weep=(3.45, 1.50, SOOT))
	sheet = w("sheet", (0.215, 0.285, 0.275), rough=0.55, metal=0.25, wear=0.58, under=(0.36, 0.34, 0.32), under_metal=0.5, rust=0.62, streaks=0.75, dust=0.28, mud=(0.56, 0.95, 0.45), grime=0.75, radius=0.005, foot=0.52, weep=(2.95, 1.90, RED_RUST))
	steel = iron("steel", (0.20, 0.205, 0.205), metal=0.5, rust=0.58, streaks=0.5)
	rubber = w("rubber", (0.050, 0.049, 0.048), rough=0.86, vary=0.3, wear=0.3, under=(0.12, 0.115, 0.11), dust=0.22, grime=0.4, mud=(0.0, 0.16, 0.45), bump=0.0008)
	amber = w("amber", (0.50, 0.340, 0.070), rough=0.60, wear=0.58, under=(0.27, 0.24, 0.21), rust=0.5, streaks=0.35, dust=0.28, grime=0.55)
	ink = w("ink", (0.58, 0.56, 0.50), rough=0.72, vary=0.45, wear=0.60, under=(0.20, 0.25, 0.24), streaks=0.5, dust=0.25, grime=0.45)
	brass = iron("brass", (0.34, 0.27, 0.14), metal=0.7, rough=0.42, rust=0.1, streaks=0.2)
	black = dark("black", (0.055, 0.053, 0.05), 0.8)

	dock, slats, pitch = 0.54, 20, 0.122
	kit.add(box((3.50, 0.98, dock), at(0, -0.17, dock / 2), 0.014), ("body", stone), 0.95, unseen=(BACK, DOWN))
	kit.add(box((3.53, 0.075, 0.075), at(0, -0.635, dock - 0.030), 0.006), ("body", amber), 1.0)
	studs(kit, [out(p.x, -0.6725, dock - 0.030) for p in row((-1.65, 0, 0), (1.65, 0, 0), 12)], 0.013, 0.007, steel)

	kit.add(box((0.37, 0.40, 2.62), edge=0.016), ("body", stone), 0.95, pair(at(1.56, 0.12, dock + 1.30)), unseen=(BACK, UP, DOWN))
	kit.add(box((3.50, 0.46, 0.34), at(0, 0.10, dock + 2.76), 0.016), ("body", stone), 0.9, unseen=(BACK, UP))
	for m in pair(at(1.56, 0.12, dock + 1.30)):  # corner irons, as high as a tailgate
		kit.detail(box((0.055, 0.010, 1.10), m @ at(-0.155, -0.200, -0.72), 0.003), amber)

	def lath(z):
		"""The rolled face of a lath: a flat belly with a groove where two hook together."""
		p = (z - dock) / pitch % 1.0
		return 0.040 - 0.024 * min(1.0, max(0.0, math.sin(math.pi * p)) * 1.55)
	front = [(0.040, dock - 0.004)]
	for i in range(slats):
		front += [(0.0165, dock + pitch * (i + 0.26)), (0.0165, dock + pitch * (i + 0.74)), (0.040, dock + pitch * (i + 1))]
	kit.add(t.prism(front + [(0.085, dock + pitch * slats), (0.085, dock - 0.004)], 2.76), ("body", sheet), 1.3, high=False, unseen=(BACK,))
	fine = [(lath(dock + pitch * i / 12), dock + pitch * i / 12) for i in range(slats * 12 + 1)]
	if not t.SHAPES_ONLY:
		kit.detail(t.prism(fine + [(0.085, dock + pitch * slats), (0.085, dock)], 2.76), sheet)
		words = t.lettering("СКЛАД-3", 0.47, 0.004, at(0, 0.0, 2.02), 2.05, 0.014)
		words.normal_update()
		bmesh.ops.delete(words, geom=[f for f in words.faces if f.normal.y > -0.5], context="FACES")  # one layer of paint
		bmesh.ops.triangulate(words, faces=words.faces)
		stencil(words)
		kit.detail(drape(words, lambda z: lath(z) - 0.0012, 1.70, 2.34, pitch / 12), ink)
	kit.add(box((2.76, 0.060, 0.085), at(0, 0.010, dock + 0.046), 0.006), ("body", steel), 1.0)
	kit.add(t.tube([(-0.17, -0.015, dock + 0.06), (-0.17, -0.075, dock + 0.075), (0.17, -0.075, dock + 0.075), (0.17, -0.015, dock + 0.06)], 0.012, 6), ("body", steel), 1.2)
	rail = pair(at(1.345, -0.010, dock + 1.22))
	kit.add(box((0.095, 0.110, 2.44), edge=0.006), ("body", steel), 1.0, rail)
	studs(kit, [m @ out(0.0, -0.055, p.x) for m in rail for p in row((-1.12, 0, 0), (1.12, 0, 0), 9)], 0.012, 0.008, steel, True)
	hood = [(0.02, 0.0), (-0.20, 0.03), (-0.275, 0.11), (-0.275, 0.27), (-0.20, 0.35), (0.02, 0.38)]
	kit.add(t.prism(hood, 2.92, at(0, -0.02, dock + 2.40), 0.008), ("body", steel), 0.95, unseen=(BACK,))
	studs(kit, [out(p.x, -0.296, dock + 2.59) for p in row((-1.38, 0, 0), (1.38, 0, 0), 11)], 0.011, 0.007, steel)
	hasp = at(1.24, -0.055, dock + 0.16)
	kit.add(box((0.085, 0.045, 0.100), hasp, 0.010), ("body", brass), 1.3)
	kit.add(t.tube([hasp @ Vector(p) for p in ((-0.024, 0, 0.045), (-0.024, 0, 0.095), (0.024, 0, 0.095), (0.024, 0, 0.045))], 0.0075, 5), ("body", steel), 1.3)
	kit.add(box((0.11, 0.09, 0.022), at(1.24, -0.020, dock + 0.252)), ("body", steel), 1.0)
	kit.detail(box((0.008, 0.006, 0.024), hasp @ at(0, -0.022, -0.012)), black)

	# Three worn tyres hang on the dock face: one bake, turned so that no scuff lines up.
	def tyre(n):
		m, bm = (8 if n < 40 else 24), bmesh.new()
		skin = []
		for i in range(n):
			a = math.tau * i / n
			ring = []
			for k in range(m):
				b = math.tau * k / m + math.pi / m
				r = 0.205 + 0.078 * math.copysign(abs(math.cos(b)) ** 0.9, math.cos(b))
				ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), 0.072 * math.copysign(abs(math.sin(b)) ** 0.9, math.sin(b)))))
			skin.append(ring)
		for i in range(n):
			for k in range(m):
				bm.faces.new([skin[i][k], skin[(i + 1) % n][k], skin[(i + 1) % n][(k + 1) % m], skin[i][(k + 1) % m]])
		bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
		return bm
	hung = [at(x, -0.725, 0.292, rx=90) @ at(rz=a) for x, a in ((-1.12, 0), (0.0, 77), (1.12, 154))]
	kit.add_round(tyre, 14, ("body", rubber), 1.2, hung)
	if not t.SHAPES_ONLY:
		blocks = bmesh.new()
		for i in range(44):
			for side in (-1, 1):
				m = at(rz=i * 360 / 44 + side * 2) @ at(0.279, 0, side * 0.026, rz=0) @ at(rx=side * 24)
				bmesh.ops.create_cube(blocks, size=1.0, matrix=m @ Matrix.Diagonal((0.016, 0.022, 0.046, 1.0)))
		kit.detail(t.placed(blocks, hung[0]), rubber)
		kit.detail(band(0.232, 0.239, 0.060, 0.0755, 60, hung[0]), rubber)
	for m in hung:
		kit.add(box((0.060, 0.100, 0.060), m @ at(0, 0.165, 0.0, rx=-90), 0.006), ("body", steel), 1.0)
	return kit, 1900


def stencil(bm):
	"""A cut stencil holds the heart of a letter by bridges: a strip of bare metal down the middle of each wide one."""
	bm.verts.ensure_lookup_table()
	seen, letters = set(), []
	for v in bm.verts:
		if v in seen:
			continue
		heap, island = [v], []
		seen.add(v)
		while heap:
			u = heap.pop()
			island.append(u)
			for e in u.link_edges:
				o = e.other_vert(u)
				if o not in seen:
					seen.add(o)
					heap.append(o)
		xs, zs = [u.co.x for u in island], [u.co.z for u in island]
		if max(zs) - min(zs) > 0.2:
			letters.append((min(xs) + max(xs)) / 2)
	for x in letters:
		for s in (-0.011, 0.011):
			bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(x + s, 0, 0), plane_no=(1, 0, 0))
	gone = [f for f in bm.faces if any(abs(f.calc_center_median().x - x) < 0.0109 for x in letters)]
	bmesh.ops.delete(bm, geom=gone, context="FACES")


# ---------------------------------------------------------------- D9 industrial

def industrial():
	kit = t.Kit("industrial_pipe_bridge_1980s")
	stone = concrete()
	beam = iron("beam", (0.205, 0.165, 0.135), rust=0.72, wear=0.58, metal=0.25, rough=0.68, radius=0.005)
	rivet = iron("rivet", (0.19, 0.155, 0.13), rust=0.6, metal=0.3)
	jacket = w("jacket", (0.40, 0.41, 0.405), rough=0.46, metal=0.55, vary=0.26, wear=0.42, under=(0.25, 0.22, 0.19), rust=0.38, streaks=0.65, dust=0.34, grime=0.75, radius=0.004)
	lagging = w("lagging", (0.47, 0.42, 0.32), rough=0.94, vary=0.4, streaks=0.5, dust=0.3, grime=0.8, bump=0.0022, grit=45.0)
	cast = iron("cast", (0.135, 0.135, 0.13), rust=0.6, rough=0.66, bump=0.0010, grit=150.0)
	brass = iron("brass", (0.36, 0.28, 0.14), metal=0.7, rough=0.42, rust=0.08, streaks=0.2)
	white = w("white", (0.58, 0.565, 0.50), rough=0.38, grime=0.6, dust=0.25, vary=0.12)
	red = w("red", (0.36, 0.065, 0.045), rough=0.55, wear=0.5, under=(0.3, 0.28, 0.26), rust=0.4, dust=0.25)
	print_ = dark("print", (0.06, 0.057, 0.055), 0.6)

	legs = [(x, y) for x in (2.16, -2.16) for y in (-0.46, 0.46)]  # the gauge board must not print on the leg that is baked
	kit.add(box((0.34, 0.34, 0.16), edge=0.014), ("body", stone), 0.9, [at(x, y, 0.08) for x, y in legs])
	kit.add(box((0.23, 0.23, 0.020), edge=0.003), ("body", beam), 1.0, [at(x, y, 0.168) for x, y in legs])
	studs(kit, [at(legs[0][0] + a * 0.085, legs[0][1] + b * 0.085, 0.178) for a in (-1, 1) for b in (-1, 1)], 0.015, 0.014, rivet, True)
	channel(kit, 3.60, 0.11, beam, [at(x, y, 1.97, ry=90) for x, y in legs], 0.9, rivet)
	low, top = 3.10, 3.72
	channel(kit, 4.62, 0.10, beam, [at(0, y, z) for y in (-0.46, 0.46) for z in (low, top)], 0.9, rivet, 2)
	bays = 6
	span = 4.32 / bays
	lean = math.degrees(math.atan2(top - low, span))
	slope = math.hypot(span, top - low)
	web = [at(-2.16 + span * (i + 0.5), y, (low + top) / 2, ry=lean if i % 2 else -lean) for y in (-0.46, 0.46) for i in range(bays)]
	channel(kit, slope, 0.062, beam, web, 1.0)
	plate = box((0.20, 0.014, 0.18), edge=0.002)
	kit.add(plate, ("body", beam), 1.0, [at(-2.16 + span * i, y * 0.517, low + 0.02 if i % 2 == 0 else top - 0.02) for y in (-1, 1) for i in range(1, bays)])
	studs(kit, [at(-2.16 + span, -0.524, top - 0.02) @ out(a * 0.065, 0.0, b * 0.055) for a in (-1, 0, 1) for b in (-1, 1)], 0.011, 0.008, rivet)
	cross = [at(x, 0, low, rz=90) for x in (-2.16, 2.16, 0.0)]
	channel(kit, 0.92, 0.090, beam, cross, 0.9)
	brace = math.hypot(0.92, 1.25)
	turn = math.degrees(math.atan2(1.25, 0.92))
	channel(kit, brace, 0.050, beam, [at(x, 0, 2.30, rz=90) @ at(ry=s * turn) for x in (-2.16, 2.16) for s in (-1, 1)], 0.9)

	# Two steam mains in tin jackets; the front one has lost a length of it down to the lagging.
	def main_pipe(n):
		return t.tube([(-2.62, 0, 0), (2.62, 0, 0)], 0.170, n)
	mains = [at(0, -0.215, 3.325), at(0, 0.215, 3.325)]
	kit.add_round(main_pipe, 14, ("body", jacket), 1.0, mains)
	hoop = lambda n: t.tube([(-0.022, 0, 0), (0.022, 0, 0)], 0.1755, n)  # noqa: E731
	if not t.SHAPES_ONLY:
		for x in (-2.05, -1.45, -0.85, 0.72, 1.20, 1.80, 2.30):
			kit.detail(t.placed(hoop(48), mains[0] @ at(x)), jacket)
			studs(kit, [mains[0] @ at(x, 0, 0, rx=a) @ at(0, 0, 0.1755) for a in (60, 240)], 0.010, 0.010, rivet, True)
		torn = bmesh.new()
		for i in range(56):
			for k in range(40):
				a, x = math.tau * i / 56, -0.55 + 0.9 * k / 40
				if noise.fractal(Vector((math.cos(a) * 1.4, math.sin(a) * 1.4, x * 2.6)), 1.0, 2.0, 4) + 0.9 * abs(x + 0.10) / 0.45 < 0.60:
					quad = [(x + dx * 0.9 / 40, 0.1745 * math.cos(a + da * math.tau / 56), 0.1745 * math.sin(a + da * math.tau / 56)) for dx, da in ((0, 1), (1, 1), (1, 0), (0, 0))]
					torn.faces.new([torn.verts.new(p) for p in quad])
		kit.detail(t.placed(torn, mains[0]), lagging)
	collar = [(0.0, -0.046), (0.245, -0.046), (0.245, -0.004), (0.236, 0.0), (0.245, 0.004), (0.245, 0.046), (0.0, 0.046)]
	flanges = [m @ at(x, 0, 0, ry=90) for m in mains for x in (-2.50, 2.50)] + [mains[1] @ at(0.35, 0, 0, ry=90)]
	kit.add_round(lambda n: t.lathe(collar if n >= 40 else [p for p in collar if p[0] != 0.236 and abs(p[1]) > 0.01], n), 14, ("body", cast), 1.2, flanges)
	studs(kit, [flanges[0] @ at(rz=i * 30) @ at(0.208, 0, s * 0.046, rx=0 if s > 0 else 180) for i in range(12) for s in (-1, 1)], 0.018, 0.016, rivet, True)
	kit.add(box((0.10, 0.86, 0.030), edge=0.004), ("body", beam), 0.9, [at(x, 0, 3.158) for x in (-2.16, 0.0, 2.16)])

	# Down the left front leg runs the impulse line to three gauges at eye level.
	lx, ly = -2.16, -0.46
	board = at(lx, ly - 0.075, 1.56)
	kit.add(box((0.50, 0.030, 0.30), board, 0.006), ("body", beam), 1.2)
	gauge = [(0.0, 0.0), (0.066, 0.0), (0.072, 0.010), (0.072, 0.044), (0.060, 0.050), (0.0, 0.046)]
	spots = [board @ out(x, -0.015, 0.045) for x in (-0.160, 0.0, 0.160)]
	kit.add_round(lambda n: t.lathe(gauge, n), 12, ("body", brass), 1.9, spots)
	dial = spots[0] @ at(0, 0, 0.0475)
	kit.detail(t.lathe([(0.0, 0.0), (0.058, 0.0), (0.058, 0.0015), (0.0, 0.0015)], 40, dial), white)
	for i in range(13):
		kit.detail(box((0.0022, 0.010 if i % 3 else 0.016, 0.0016), dial @ at(rz=-135 + i * 22.5) @ at(0, 0.046, 0.002)), print_ if i < 10 else red)
	kit.detail(box((0.0032, 0.050, 0.002), dial @ at(rz=52) @ at(0, 0.018, 0.0032)), print_)
	kit.add(t.tube([(lx - 0.22, ly - 0.100, 1.455), (lx + 0.235, ly - 0.100, 1.455), (lx + 0.235, ly - 0.085, 1.52), (lx + 0.235, ly - 0.085, 3.20), (lx + 0.235, ly + 0.15, 3.28)], 0.013, 6), ("body", brass), 1.0)
	wheel = board @ out(-0.19, -0.026, -0.105)
	kit.add_round(lambda n: t.lathe([(0.0, 0.0), (0.014, 0.0), (0.014, 0.045), (0.040, 0.047), (0.040, 0.062), (0.0, 0.064)], n, wheel), 9, ("body", red), 1.4)
	return kit, 2200


# ---------------------------------------------------------------- D10 substation

def substation():
	kit = t.Kit("substation_transformer_1980s")
	stone = concrete()
	green = w("green", (0.215, 0.275, 0.245), rough=0.54, metal=0.15, wear=0.52, under=(0.34, 0.31, 0.28), under_metal=0.5, rust=0.58, streaks=0.65, dust=0.28, mud=(0.22, 0.55, 0.4), grime=0.75, radius=0.005, foot=0.30, weep=(1.57, 1.10, RED_RUST))
	clay = w("clay", (0.235, 0.105, 0.055), rough=0.20, vary=0.22, wear=0.18, under=(0.50, 0.45, 0.38), dust=0.26, grime=0.55, bump=0.0001, radius=0.003)
	steel = iron("steel", (0.28, 0.28, 0.275), metal=0.6, rough=0.46, rust=0.4, mud=None)
	copper = iron("copper", (0.34, 0.215, 0.135), metal=0.7, rough=0.48, rust=0.0, under=(0.20, 0.30, 0.26), under_metal=0.1, wear=0.35, mud=None, streaks=0.2)
	yellow = w("yellow", (0.62, 0.440, 0.070), rough=0.46, wear=0.40, under=(0.12, 0.10, 0.09), rust=0.42, streaks=0.35, dust=0.22, grime=0.4)
	black = w("black", (0.050, 0.048, 0.046), rough=0.5, wear=0.2, under=(0.4, 0.3, 0.08), dust=0.25, grime=0.2)
	white = w("white", (0.58, 0.57, 0.52), rough=0.46, wear=0.3, under=(0.13, 0.11, 0.10), rust=0.3, dust=0.25, grime=0.4)
	oil = w("glass", (0.24, 0.145, 0.045), rough=0.16, vary=0.1, grime=0.5, dust=0.3)

	kit.add(box((2.50, 1.66, 0.20), at(z=0.10), 0.016), ("body", stone), 0.75, unseen=(DOWN,))
	channel(kit, 1.56, 0.13, steel, [at(x, 0, 0.262, rz=90) for x in (-0.48, 0.48)], 0.9)
	kit.add(box((1.44, 0.74, 1.24), at(0, 0, 0.945), 0.012), ("body", green), 1.15, unseen=(UP, DOWN))
	kit.add(box((1.58, 0.88, 0.050), at(0, 0, 1.580), 0.006), ("body", green), 0.9)
	studs(kit, [at(p.x, s * 0.410, 1.605) for s in (-1, 1) for p in row((-0.74, 0, 0), (0.74, 0, 0), 15)] + [at(s * 0.755, p.x, 1.605) for s in (-1, 1) for p in row((-0.32, 0, 0), (0.32, 0, 0), 7)], 0.014, 0.014, steel, True)
	for x in (-0.66, 0.66):  # stiffeners welded up the front and the back of the tank
		for y in (-0.376, 0.376):
			kit.detail(box((0.050, 0.014, 1.16), at(x, y, 0.945), 0.003), green)
	kit.detail(box((1.40, 0.012, 0.045), at(0, -0.374, 0.40), 0.003), green)

	# Cooling fins: three banks a side, every fin the same pressed sheet, hung between two headers.
	fins = [s * (0.82 + 0.0) for s in (-1, 1)]
	fin = box((0.30, 0.020, 0.98))
	kit.add(fin, ("body", green), 1.0, [at(x + math.copysign(0.05, x), -0.315 + i * 0.07, 0.94) for x in fins for i in range(10)], high=False)
	if not t.SHAPES_ONLY:
		first = at(fins[0] - 0.05, -0.315, 0.94)
		for i in range(10):
			kit.detail(box((0.30, 0.013, 0.98), first @ at(0, i * 0.07, 0), 0.003), green)
		for x in (-0.09, 0.0, 0.09):
			for s in (-1, 1):
				kit.detail(box((0.055, 0.008, 0.90), first @ at(x, s * 0.0065, 0), 0.0035), green)
	kit.add(t.tube([(0, -0.365, 0), (0, 0.365, 0)], 0.042, 8), ("body", green), 0.9, [at(s * 0.79, 0, z) for s in (-1, 1) for z in (0.53, 1.35)])

	# The oil conservator lies across the lid on two saddles, with a sight glass in its end.
	drum = at(0, 0.22, 1.985)
	kit.add_round(lambda n: t.lathe([(0.0, -0.64), (0.10, -0.635), (0.155, -0.60), (0.155, 0.60), (0.10, 0.635), (0.0, 0.64)], n, drum @ at(ry=90)), 14, ("body", green), 1.0)
	kit.add(box((0.050, 0.26, 0.28), edge=0.005), ("body", green), 0.9, [at(x, 0.22, 1.73) for x in (-0.42, 0.42)])
	kit.add(t.tube([(0.26, 0.22, 1.90), (0.26, 0.22, 1.60)], 0.024, 6), ("body", steel), 0.9)
	kit.detail(box((0.008, 0.030, 0.16), drum @ at(-0.634, 0.0, 0), 0.003), oil)

	# Three high-voltage bushings in brown glaze, and four small ones behind a bar.
	def bushing(sheds, pitch, wide, core, n, base):
		ring = [(0.0, 0.0), (base, 0.0), (base, 0.030), (core, 0.034)]
		for i in range(sheds):
			z = 0.050 + pitch * i
			lip = wide * (1.0 - 0.035 * i)
			ring += [(lip, z + pitch * 0.18), (lip * 0.96, z + pitch * 0.36), (core, z + pitch * 0.80)] if n >= 40 else [(lip, z + pitch * 0.27), (core, z + pitch * 0.80)]
		return t.lathe(ring + [(core * 0.9, ring[-1][1] + 0.012), (0.0, ring[-1][1] + 0.012)], n)
	hv = [at(x, -0.17, 1.600) for x in (-0.46, 0.0, 0.46)]
	kit.add_round(lambda n: bushing(5, 0.088, 0.108, 0.050, n, 0.088), 10, ("body", clay), 1.5, hv)
	tip = 1.600 + 0.050 + 4.8 * 0.088 + 0.008
	kit.add(t.lathe([(0.0, 0.0), (0.030, 0.0), (0.030, 0.040), (0.016, 0.042), (0.016, 0.120), (0.0, 0.120)], 6), ("body", copper), 1.2, [at(x, -0.17, tip) for x in (-0.46, 0.0, 0.46)])
	kit.add(box((0.060, 0.012, 0.62), edge=0.002), ("body", copper), 1.1, [at(x, -0.17, tip + 0.085) @ at(rx=-90) @ at(0, 0, 0.27) for x in (-0.46, 0.0, 0.46)])
	# The bars end on posts of their own over the back edge of the lid.
	kit.add(box((1.16, 0.050, 0.050), at(0, 0.375, tip + 0.040), 0.005), ("body", steel), 1.0)
	kit.add(box((0.050, 0.050, 0.62), edge=0.005), ("body", steel), 0.9, [at(x, 0.395, 1.600 + 0.30) for x in (-0.60, 0.60)])

	# The warning every Soviet child could read.
	tri = [(0.0, 0.215), (-0.235, -0.190), (0.235, -0.190)]
	spot = at(-0.26, -0.383, 1.16)

	def slab(s, near, far):
		return t.placed(t.loft([[(x * s, y, z * s) for x, z in tri] for y in (near, far)]), spot)
	kit.add(slab(1.0, 0.016, -0.010), ("body", black), 1.9)
	kit.detail(slab(0.985, 0.0, -0.0110), black)
	kit.detail(slab(0.80, 0.0, -0.0125), yellow)
	bolt = [(0.030, 0.105), (-0.050, -0.018), (-0.006, -0.012), (-0.034, -0.118), (0.052, 0.012), (0.008, 0.008)]
	kit.detail(t.placed(t.loft([[(x, y, z - 0.030) for x, z in bolt] for y in (0.0, -0.0145)]), spot), black)
	sign(kit, (0.60, 0.022, 0.26), at(-0.26, -0.379, 0.805), yellow, black, ("НЕ ВЛЕЗАЙ", "УБЬЁТ"), black, 0.066, steel, 1.9, 0.020)
	sign(kit, (0.34, 0.020, 0.20), at(0.40, -0.378, 1.16), white, black, ("ТМ-400", "10 кВ"), black, 0.046, steel, 1.5, 0.012)
	valve = at(0.46, -0.36, 0.52, rx=90)
	kit.add_round(lambda n: t.lathe([(0.0, 0.0), (0.050, 0.0), (0.050, 0.022), (0.026, 0.026), (0.026, 0.085), (0.052, 0.088), (0.052, 0.104), (0.0, 0.106)], n, valve), 9, ("body", steel), 1.3)
	return kit, 2200


# ---------------------------------------------------------------- D11 power station

def power():
	kit = t.Kit("power_turbine_duct_1980s")
	stone = concrete()
	plate = w("plate", (0.275, 0.265, 0.245), rough=0.56, metal=0.35, vary=0.28, wear=0.55, under=(0.36, 0.34, 0.32), under_metal=0.55, rust=0.66, streaks=0.70, dust=0.30, grime=0.8, radius=0.006, foot=0.52, weep=(1.75, 1.15, RED_RUST))
	hoop = iron("hoop", (0.185, 0.180, 0.170), rust=0.60, wear=0.55, metal=0.35)
	rivet = iron("rivet", (0.24, 0.23, 0.215), rust=0.5, metal=0.4)
	bronze = w("bellows", (0.335, 0.285, 0.215), rough=0.44, metal=0.55, vary=0.3, wear=0.35, under=(0.22, 0.16, 0.12), rust=0.42, streaks=0.3, dust=0.32, grime=0.9)
	louvre = iron("louvre", (0.215, 0.235, 0.230), rust=0.55, wear=0.55, metal=0.3, mud=None)
	black = dark("black", (0.030, 0.029, 0.028))
	amber = w("amber", (0.52, 0.345, 0.070), rough=0.55, wear=0.5, under=(0.2, 0.17, 0.15), rust=0.45, dust=0.25)

	r, z = 0.66, 1.20
	block = [(-0.74, 0.0), (0.74, 0.0), (0.74, 0.34), (0.60, 0.74), (-0.60, 0.74), (-0.74, 0.34)]
	kit.add(t.prism(block, 0.58, edge=0.018), ("body", stone), 0.9, [at(x=-1.42), at(x=0.72)])
	kit.add(box((0.20, 1.16, 0.10), edge=0.006), ("body", hoop), 0.9, [at(-1.42, 0, 0.775), at(0.72, 0, 0.775)])
	saddle = t.loft([[(x, a * 0.52, 0.80), (x, a * 0.56, 0.80), (x, a * 0.56, 0.98), (x, a * 0.52, 0.93)] for a in (1,) for x in (-0.10, 0.10)])
	kit.add(saddle, ("body", hoop), 0.9, [m for x in (-1.42, 0.72) for m in (at(x=x), at(x=x) @ at(rz=180))])

	# The duct lies on two blocks, swallows its own growth in a bellows and turns up into the night.
	def straight(n):
		return t.tube([(-2.18, 0, z), (-1.0, 0, z), (-0.62, 0, z)], r, n)

	def rest(n):
		bend = [(1.05 + 0.86 * math.sin(a), 0, z + 0.86 * (1.0 - math.cos(a))) for a in (math.radians(18 * i) for i in range(6))]
		return t.tube([(-0.02, 0, z), (0.50, 0, z)] + bend + [(1.91, 0, 3.02)], r, n)
	kit.add_round(straight, 18, ("body", plate), 1.0)
	kit.add_round(rest, 18, ("body", plate), 1.0)
	folds = [(0.0, -0.33), (0.60, -0.33)]
	for i in range(5):
		c = -0.24 + 0.12 * i
		folds += [(0.60, c - 0.045), (0.725, c - 0.018), (0.725, c + 0.018), (0.60, c + 0.045)]
	kit.add_round(lambda n: t.lathe(folds + [(0.60, 0.33), (0.0, 0.33)], n, at(-0.32, 0, z, ry=90)), 18, ("body", bronze), 1.0)
	ring = [(0.0, -0.035), (0.765, -0.035), (0.765, 0.035), (0.0, 0.035)]
	rings = [at(x, 0, z, ry=90) for x in (-2.18, -0.66, 0.02)] + [at(1.91, 0, 3.02)]
	kit.add_round(lambda n: t.lathe(ring, n), 18, ("body", hoop), 1.2, rings)
	studs(kit, [rings[0] @ at(rz=i * 15) @ at(0.718, 0, s * 0.035, rx=0 if s > 0 else 180) for i in range(24) for s in (-1, 1)], 0.022, 0.018, rivet, True)
	studs(kit, [rings[0] @ at(rz=i * 30) @ at(k * 0.17, 0, -0.035, rx=180) for i in range(12) for k in (1, 3)], 0.015, 0.009, rivet)
	bolts = []
	for x in (-2.06, -1.42 - 0.13, -1.42 + 0.13, -0.78, 0.13, 0.48, 0.96):
		bolts += [at(x, 0, z, rx=i * 12) @ at(0, 0, r) for i in range(30)]
	for a in (35, -35, 145, 215):
		bolts += [at(p.x, 0, z, rx=a) @ at(0, 0, r) for p in row((-1.98, 0, 0), (-0.86, 0, 0), 12)] + [at(p.x, 0, z, rx=a) @ at(0, 0, r) for p in row((0.18, 0, 0), (0.92, 0, 0), 9)]
	bolts += [at(1.91, 0, h) @ at(rz=i * 12) @ at(r, 0, 0, ry=90) for h in (2.14, 2.92) for i in range(30)]
	studs(kit, bolts, 0.016, 0.010, rivet)
	if not t.SHAPES_ONLY:
		for x in (-1.42, 0.55):  # a lap strap over each joint of the plating
			kit.detail(t.tube([(x - 0.17, 0, z), (x + 0.17, 0, z)], r + 0.007, 72), plate)

	# The vent: a frame stands off the side of the duct, its blades are real and the dark behind them is paint.
	vent = at(-1.42, -0.655, z + 0.02)
	frame = box((0.86, 0.30, 0.72), vent)
	frame.faces.ensure_lookup_table()
	mouth = min(frame.faces, key=lambda f: f.calc_center_median().y)
	bmesh.ops.inset_region(frame, faces=[mouth], thickness=0.055, depth=0.0, use_even_offset=True)
	bmesh.ops.inset_region(frame, faces=[mouth], thickness=0.003, depth=-0.085, use_even_offset=True)
	mouth.material_index = 1
	kit.add(frame, [("body", louvre), ("body", black)], 1.2)
	kit.add(box((0.765, 0.095, 0.012), at(rx=38)), ("body", louvre), 1.2, [vent @ at(0, -0.108, -0.255 + i * 0.085) for i in range(7)])
	studs(kit, [vent @ out(p.x, -0.151, s * 0.332) for s in (-1, 1) for p in row((-0.39, 0, 0), (0.39, 0, 0), 7)] + [vent @ out(s * 0.402, -0.151, p.x) for s in (-1, 1) for p in row((-0.22, 0, 0), (0.22, 0, 0), 4)], 0.012, 0.008, rivet)
	hatch = at(0.60, 0, z, rx=68)
	kit.add(box((0.44, 0.36, 0.050), hatch @ at(0, 0, r - 0.008), 0.008), ("body", plate), 1.2)
	studs(kit, [hatch @ at(a * 0.185, b * 0.145, r + 0.017) for a in (-1, 0, 1) for b in (-1, 1)], 0.014, 0.014, rivet, True)
	kit.add(t.tube([hatch @ Vector(p) for p in ((-0.08, 0, r + 0.012), (-0.08, 0, r + 0.062), (0.08, 0, r + 0.062), (0.08, 0, r + 0.012))], 0.010, 5), ("body", hoop), 1.1)
	sign(kit, (0.52, 0.016, 0.15), at(0.72, -0.746, 0.19), amber, black, "ТУРБИНА № 2", black, 0.060, rivet, 1.8, 0.016)
	return kit, 2100


BUILDERS = {"school": school, "hospital": hospital, "militia": militia, "warehouse": warehouse, "industrial": industrial, "substation": substation, "power": power}


def hanging(mesh):
	"""Loose parts that touch neither the ground nor, through others, anything that stands on it."""
	bm = bmesh.new()
	bm.from_mesh(mesh)
	bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
	bm.verts.ensure_lookup_table()
	part, parts = {}, []
	for v in bm.verts:
		if v.index in part:
			continue
		heap, island = [v], []
		part[v.index] = len(parts)
		while heap:
			u = heap.pop()
			island.append(u)
			for e in u.link_edges:
				o = e.other_vert(u)
				if o.index not in part:
					part[o.index] = len(parts)
					heap.append(o)
		parts.append(island)
	trees, boxes = [], []
	for island in parts:
		faces = {f for v in island for f in v.link_faces}
		slot = {v.index: i for i, v in enumerate(island)}
		trees.append(BVHTree.FromPolygons([v.co for v in island], [[slot[v.index] for v in f.verts] for f in faces]))
		co = [v.co for v in island]
		boxes.append([(min(c[k] for c in co) - 0.003, max(c[k] for c in co) + 0.003) for k in range(3)])

	def touch(a, b):
		if any(boxes[a][k][0] > boxes[b][k][1] or boxes[b][k][0] > boxes[a][k][1] for k in range(3)):
			return False
		if trees[a].overlap(trees[b]):
			return True
		near = [trees[j].find_nearest(v.co, 0.003)[0] is not None for i, j in ((a, b), (b, a)) for v in parts[i]]
		inside = all(boxes[b][k][0] <= boxes[a][k][0] and boxes[a][k][1] <= boxes[b][k][1] for k in range(3))
		return any(near) or inside
	held = {i for i, b in enumerate(boxes) if b[2][0] < 0.0}
	front = list(held)
	while front:
		a = front.pop()
		for b in range(len(parts)):
			if b not in held and touch(a, b):
				held.add(b)
				front.append(b)
	return [[round(sum(c) / 2, 2) for c in boxes[i]] for i in range(len(parts)) if i not in held]


def main():
	stage, only = t.option("stage", "final"), t.option("only")
	for name in only.split(",") if only else BUILDERS:
		t.SHAPES_ONLY = stage == "mesh"
		t.reset({"final": 14, "draft": 6}.get(stage, 1))
		t.GRAPHS.clear()
		kit, budget = BUILDERS[name]()
		kit.assemble(0.004, rotate_method="CARDINAL", shape_method="AABB")
		if stage != "mesh":
			size = 1024 if stage == "final" else 512
			maps = kit.bake(size, 0.016)
			folder = t.MODELS if stage == "final" else os.path.join(t.ROOT, ".qa_logs", "c58")
			os.makedirs(folder, exist_ok=True)
			stem = os.path.join(folder, kit.name)
			t.save(stem + "_albedo.webp", t.encode(maps["albedo"][..., :3] * GAME_LIGHT), quality=88)
			t.save(stem + "_normal.webp", maps["normal"][..., :3], quality=90)
			t.save(stem + "_orm.webp", maps["orm"][..., :3], quality=86)
		kit.check(budget)
		loose = hanging(kit.body.data)
		assert not loose, "parts hang in the air at %s" % loose
		low = [min(v.co[k] for v in kit.body.data.vertices) for k in range(3)]
		high = [max(v.co[k] for v in kit.body.data.vertices) for k in range(3)]
		print("AABB %s AABB(Vector3(%.3f, %.3f, %.3f), Vector3(%.3f, %.3f, %.3f))" % (kit.name, low[0], low[2], -high[1], high[0] - low[0], high[2] - low[2], high[1] - low[1]), flush=True)
		if stage == "draft":
			t.MODELS = os.path.join(t.ROOT, ".qa_logs", "c58")
		if stage != "mesh":
			kit.export()


if __name__ == "__main__":
	main()
