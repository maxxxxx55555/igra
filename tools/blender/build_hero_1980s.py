"""Builds, bakes and exports the 1980s hero kit.

blender --background --factory-startup --threads 4 --python tools/blender/build_hero_1980s.py -- [--only taksofon] [--stage mesh|draft|final]

mesh: shapes and their checks alone. draft: quarter-size bake. final: the shipped GLB and WebP files.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bmesh  # noqa: E402
import tls_bake as t  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

at, box, w = t.at, t.box, t.weathered
MIRROR = Matrix.Diagonal((1.0, -1.0, 1.0, 1.0))
ONE = Matrix.Identity(4)
BOTH = (ONE, MIRROR)

GAME_LIGHT = 0.27  # the districts are lit for dark albedo: at full value white enamel burns out under a street lamp

def dark(name, tint=(0.05, 0.048, 0.046), rough=0.9):
	return w(name, tint, rough=rough, grime=0.0, vary=0.1, bump=0.0)


def screws(kit, spots, radius, look, matrix=ONE):
	for x, y, z in spots:
		kit.detail(t.lathe([(0.0, 0.0), (radius, 0.0), (radius * 0.8, radius * 0.5), (0.0, radius * 0.6)], 8, matrix @ at(x, y, z, rx=90)), look)


# ---------------------------------------------------------------- taksofon

def dusty_pane(mat):
	"""How much of the dark each pane hides: dirt gathers along the bars; one pane of the door is a rim of shards."""
	if t.SHAPES_ONLY:
		return
	g = t.GRAPHS[mat.name]
	x, y, z = g.xyz[0], g.xyz[1], g.xyz[2]
	rim = g.step(g.ao(0.05), 0.92, 0.55)
	film = g.step(g.noise(7.0, 6.0, 0.6), 0.34, 0.70)
	drip = g.step(g.noise(1.0, 3.0, 0.5, (52.0, 52.0, 1.8)), 0.50, 0.74)
	veil = g.add(0.34, g.mul(0.36, rim), g.mul(0.20, film), g.mul(0.12, drip))
	inside = 1.0
	for d in (g.math("SUBTRACT", x, -0.367), g.math("SUBTRACT", -0.143, x), g.math("SUBTRACT", z, 0.969), g.math("SUBTRACT", 1.386, z)):
		inside = g.math("MINIMUM", inside, d)
	cells = g.node("ShaderNodeTexVoronoi", Vector=g.pos, Scale=17.0).outputs["Color"]
	teeth = g.mul(0.085, g.node("ShaderNodeSeparateColor", Color=cells).outputs[0])
	gone = g.mul(g.step(g.math("SUBTRACT", inside, teeth), 0.0, 0.0015), g.step(y, -0.39, -0.395))
	g.channels["cover"] = g.mul(veil, g.flip(gone))


def taksofon():
	kit = t.Kit("taksofon_1980s")
	enamel = w("enamel", (0.300, 0.062, 0.050), rough=0.62, wear=0.62, under=(0.42, 0.40, 0.37), rust=0.62, streaks=0.45, mud=(0.08, 0.40, 0.55), dust=0.30, radius=0.006)
	concrete = w("concrete", (0.37, 0.36, 0.34), rough=0.93, vary=0.3, mud=(0.0, 0.10, 0.7), bump=0.0012, grit=70.0)
	plate = w("plate", (0.55, 0.52, 0.44), rough=0.60, wear=0.35, under=(0.10, 0.09, 0.085), rust=0.25, streaks=0.55, grime=0.9, dust=0.25)
	letter = w("letter", (0.095, 0.075, 0.07), rough=0.62, wear=0.42, under=(0.42, 0.39, 0.33), vary=0.2, grime=0.2)
	steel = w("steel", (0.30, 0.31, 0.32), rough=0.44, metal=0.72, wear=0.4, under=(0.42, 0.43, 0.44), under_metal=0.8, rust=0.2, dust=0.35, grime=0.9)
	black = w("bakelite", (0.055, 0.052, 0.05), rough=0.46, wear=0.25, under=(0.17, 0.16, 0.15), dust=0.28, grime=0.4)
	white = w("dial_plate", (0.60, 0.58, 0.52), rough=0.55, grime=0.8, dust=0.3)
	hole, print_ = dark("hole"), dark("print", (0.10, 0.09, 0.085))
	pane = w("pane", (0.17, 0.165, 0.15), rough=0.36, vary=0.3, grime=0.0, streaks=0.35, dust=0.6)
	red = ("body", enamel)
	turns = [at(rz=a) for a in (0, 90, -90)]
	four = turns + [at(rz=180)]

	kit.add(box((0.90, 0.90, 0.08), at(z=0.04), 0.012), ("body", concrete), 0.6)
	kit.add(box((0.075, 0.075, 2.08), at(0.4025, -0.4025, 1.12), 0.012), red, 0.8, [at(rz=a) for a in (0, 90, 180, 270)])
	# A door leaf and two glazed sides: kick plate, two bars across, two upright.
	kick = box((0.735, 0.038, 0.46), at(0, -0.402, 0.31), 0.008)
	kit.add(kick, red, 0.9, turns)
	for z, h in ((0.955, 0.028), (1.40, 0.028), (1.875, 0.045)):
		kit.add(box((0.735, 0.036, h), at(0, -0.402, z)), red, 0.9, turns)
	for x in (-0.13, 0.13):
		kit.add(box((0.026, 0.034, 1.33), at(x, -0.402, 1.205)), red, 0.9, turns)
	for m in turns:
		kit.detail(t.placed(box((0.60, 0.010, 0.31), at(0, -0.4215, 0.31), 0.0045), m), enamel)
		screws(kit, [(sx * 0.345, -0.4215, z) for sx in (-1, 1) for z in (0.12, 0.31, 0.50)], 0.007, steel, m)
	# Back wall: one pressed sheet that carries the instrument.
	kit.add(box((0.735, 0.038, 1.82), at(0, 0.402, 0.99), 0.008), red, 0.75)
	for x in (-0.24, 0.0, 0.24):
		kit.detail(box((0.17, 0.008, 1.55), at(x, 0.4225, 0.98), 0.0035), enamel)
	# Header with a sunk plate on every side, then the stepped roof.
	head = box((0.80, 0.055, 0.235), at(0, -0.412, 2.015), 0.008)
	head.faces.ensure_lookup_table()
	front = min(head.faces, key=lambda f: f.calc_center_median().y)
	bmesh.ops.inset_region(head, faces=[front], thickness=0.026, depth=-0.007, use_even_offset=True)
	front.material_index = 1
	kit.add(head, [red, ("body", plate)], 1.9, four)
	for m in four:
		kit.detail(t.lettering("ТАКСОФОН", 0.105, 0.005, m @ at(0, -0.4345, 2.015), 0.655, 0.022), letter)
		screws(kit, [(sx * 0.345, -0.4325, 2.015 + sz * 0.06) for sx in (-1, 1) for sz in (-1, 1)], 0.006, steel, m)
	kit.add(box((0.945, 0.945, 0.05), at(z=2.158), 0.012), red, 0.8)
	cap = t.loft([[(sx * a, sy * a, z) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for a, z in ((0.43, 2.176), (0.425, 2.215), (0.36, 2.255), (0.10, 2.285))])
	kit.add(cap, red, 0.6)
	# Dusty glass; the door has lost one pane, so it has texels of its own.
	dusty_pane(pane)
	for places in ([ONE], turns[1:]):
		kit.add(box((0.735, 0.008, 1.33), at(0, -0.402, 1.205)), ("glass", pane), 0.62, places, high=False)
	for m in turns:
		kit.detail(box((0.735, 0.008, 1.33), m @ at(0, -0.402, 1.205)), pane, True)
	kit.add(box((0.03, 0.05, 0.20), at(0.335, -0.437, 1.13), 0.006), ("body", steel), 1.2)

	# AMT coin box: sloped steel front, dial, slot, return cup.
	case = t.prism([(0.386, 1.14), (0.262, 1.14), (0.232, 1.18), (0.232, 1.45), (0.285, 1.60), (0.386, 1.60)], 0.27, None, 0.009)
	kit.add(case, ("body", steel), 1.7)
	dial = at(0.035, 0.232, 1.335, rx=90)
	kit.add(t.lathe([(0.0, -0.004), (0.056, -0.004), (0.056, 0.006), (0.050, 0.014), (0.020, 0.016), (0.017, 0.021), (0.0, 0.022)], 16, dial), ("body", black), 4.2)
	kit.detail(t.lathe([(0.018, 0.0150), (0.047, 0.0156), (0.047, 0.0166), (0.018, 0.0176)], 24, dial), steel)
	for i, digit in enumerate("1234567890"):
		a = math.radians(62 + i * 30)
		x, y = 0.0345 * math.cos(a), 0.0345 * math.sin(a)
		kit.detail(t.lathe([(0.0, 0.0165), (0.0068, 0.0165), (0.0068, 0.0182), (0.0, 0.0182)], 12, dial @ at(x, y, 0)), white)
		kit.detail(t.lettering(digit, 0.0078, 0.0006, dial @ at(x, y, 0.0188, rx=-90), 0.009, 0.03), print_)
	kit.add(box((0.066, 0.014, 0.022), at(0.045, 0.262, 1.525, rx=-19.5)), ("body", steel), 3.0)
	kit.detail(box((0.034, 0.004, 0.0035), at(0.045, 0.2535, 1.5225, rx=-19.5)), hole)
	kit.add(box((0.085, 0.022, 0.055), at(-0.055, 0.226, 1.205), 0.006), ("body", steel), 2.4)
	kit.detail(box((0.060, 0.004, 0.032), at(-0.055, 0.2145, 1.203)), hole)
	kit.detail(t.lettering("2 КОП.", 0.017, 0.0012, at(-0.045, 0.2622, 1.527, rx=-19.5), 0.050, 0.02), print_)
	screws(kit, [(sx * 0.118, 0.2315, z) for sx in (-1, 1) for z in (1.20, 1.43)], 0.006, steel)
	# Handset on its hook, and the coiled cord back into the box.
	kit.add(box((0.05, 0.035, 0.045), at(-0.155, 0.300, 1.475), 0.006), ("body", steel), 1.5)
	line = [(-0.192, 0.252, 1.560), (-0.192, 0.246, 1.545), (-0.194, 0.254, 1.515), (-0.197, 0.283, 1.485), (-0.198, 0.288, 1.41), (-0.197, 0.283, 1.335), (-0.194, 0.256, 1.305), (-0.192, 0.246, 1.275), (-0.192, 0.252, 1.262)]
	kit.add_round(lambda n: t.tube(line, [0.018, 0.029, 0.027, 0.017, 0.0155, 0.017, 0.027, 0.030, 0.018], n), 8, ("body", black), 2.2, fine=24)
	sag = t.curve([(-0.194, 0.262, 1.266), (-0.20, 0.262, 1.12), (-0.165, 0.250, 0.985), (-0.105, 0.262, 0.99), (-0.080, 0.300, 1.09), (-0.078, 0.318, 1.150)], 6)
	kit.add(t.tube(sag, [0.0095 if i % 2 else 0.0062 for i in range(len(sag))], 5), ("body", black), 1.8, high=False)
	coil = []
	fine = t.curve(sag, 14)
	for i, p in enumerate(fine):
		a = i * 0.62
		coil.append(p + Vector((math.cos(a), math.sin(a) * 0.6, math.sin(a) * 0.5)) * 0.0062)
	kit.detail(t.tube(coil, 0.0030, 6), black)
	kit.detail(t.tube(fine, 0.0050, 8), black)
	kit.add(box((0.52, 0.17, 0.026), at(0.02, 0.300, 0.935), 0.006), ("body", steel), 0.9)
	card = at(0.250, 0.3795, 1.42)
	kit.detail(box((0.150, 0.006, 0.235), card, 0.002), plate)
	for i, words in enumerate(("ПОЖАР 01", "МИЛИЦИЯ 02", "СКОРАЯ 03", "ГОРГАЗ 04", "СПРАВКА 09")):
		kit.detail(t.lettering(words, 0.0155, 0.001, card @ at(0, -0.0036, 0.075 - i * 0.037), 0.125, 0.02), letter)
	return kit, 1800, dict(size=1024, reach=0.012, alpha=True, margin=0.0035)


# ---------------------------------------------------------------- vehicles

def rings_of(stations):
	"""Half sections (y >= 0, bottom middle to top middle) closed over to the other side."""
	return [[(x, y, z) for y, z in half] + [(x, -y, z) for y, z in reversed(half[1:-1])] for x, half in stations]


def window(bm, picks, thickness, depth):
	"""Sinks the picked cells; the pane is material 1, the rubber round it 2."""
	bm.faces.ensure_lookup_table()
	for pick in picks:
		faces = [f for f in bm.faces if f.material_index == 0 and pick(f.calc_center_median(), f.normal)]
		assert faces, "no cell for a window"
		bmesh.ops.inset_region(bm, faces=faces, thickness=thickness, depth=0.0, use_even_offset=True)
		sunk = bmesh.ops.inset_region(bm, faces=faces, thickness=thickness * 0.30, depth=-depth, use_even_offset=True)["faces"]
		for f in faces:
			f.material_index = 1
		for f in sunk:
			f.material_index = 2


def wheel(kit, radius, width, spots, tyre, rim, cap, sides=16):
	"""One closed turning: flat back, tread, side wall, then the dished steel disc and its hub cap."""
	h = width / 2
	turn = at(rx=-90)  # the outer side looks along +Y before it is mirrored

	def turned(n):
		bm = t.lathe([(radius * 0.88, -h), (radius, -h * 0.62), (radius, h * 0.62), (radius * 0.87, h), (radius * 0.62, h * 0.90), (radius * 0.44, h * 0.42), (radius * 0.24, h * 0.70), (0.0, h * 0.80)], n)
		for f in bm.faces:
			c = f.calc_center_median()
			f.material_index = 1 if c.z > 0.0 and Vector((c.x, c.y)).length < radius * 0.60 else 0
		return t.placed(bm, turn)
	places = [m @ at(x, y, radius) for x, y in spots for m in BOTH]
	kit.add_round(turned, sides, [("trim", tyre), ("trim", rim)], 0.95, places, 48)
	for m in places:
		for i in range(40):
			kit.detail(box((0.011, width * 0.62, 0.008), m @ at(ry=i * 9.0) @ at(0, 0, radius * 0.9985)), cap)
		for i in range(8):
			a = math.tau * (i + 0.5) / 8
			kit.detail(t.lathe([(0.0, h * 0.30), (radius * 0.050, h * 0.30), (radius * 0.050, h * 0.60), (0.0, h * 0.60)], 10, m @ turn @ at(math.cos(a) * radius * 0.40, math.sin(a) * radius * 0.40, 0)), cap)


def sweep(path, section):
	"""A bar of the given (out, up) section bent round a car's end, y >= 0 first."""
	rings = []
	for i, (x, y) in enumerate(path):
		a, b = Vector(path[max(i - 1, 0)]), Vector(path[min(i + 1, len(path) - 1)])
		along = (b - a).normalized()
		out = Vector((-along.y, along.x))
		rings.append([(x + out.x * o, y + out.y * o, z) for o, z in section])
	return t.loft(rings)


def auto_paint(mud):
	return w("paint", (0.5, 0.5, 0.5), rough=0.52, wear=0.40, under=(0.34, 0.31, 0.28), rust=0.42, streaks=0.22, mud=mud, dust=0.34, grime=0.80, radius=0.007, reach=0.07, bump=0.0002, overlay=True)


def auto_trim():
	return dict(
		glass=w("glass", (0.050, 0.060, 0.066), rough=0.30, vary=0.3, grime=0.35, dust=0.42, streaks=0.10, bump=0.0),
		rubber=w("rubber", (0.055, 0.055, 0.056), rough=0.92, grime=0.3, dust=0.35, mud=(0.0, 0.55, 0.45)),
		chrome=w("chrome", (0.36, 0.365, 0.37), rough=0.40, metal=0.70, wear=0.45, under=(0.25, 0.20, 0.17), rust=0.45, grime=0.8, dust=0.35, mud=(0.16, 0.62, 0.50)),
		tyre=w("tyre", (0.070, 0.069, 0.068), rough=0.95, vary=0.25, grime=0.4, mud=(0.0, 0.62, 0.62), bump=0.0010),
		rim=w("rim", (0.33, 0.335, 0.335), rough=0.55, metal=0.45, wear=0.4, under=(0.22, 0.19, 0.17), rust=0.5, mud=(0.05, 0.60, 0.55), grime=0.9),
		under=w("underside", (0.075, 0.070, 0.065), rough=0.95, mud=(0.1, 0.6, 0.6), rust=0.3),
		lens=w("lens", (0.44, 0.43, 0.38), rough=0.30, dust=0.45, grime=0.7, bump=0.0),
		red=w("lens_red", (0.32, 0.045, 0.040), rough=0.32, dust=0.38, grime=0.7, bump=0.0),
		amber=w("lens_amber", (0.42, 0.20, 0.05), rough=0.32, dust=0.38, grime=0.7, bump=0.0),
		number=w("number", (0.52, 0.52, 0.49), rough=0.6, dust=0.4, mud=(0.2, 0.7, 0.5)),
		gap=dark("gap"),
	)


def side_plate(tree, x0, x1, z0, z1, steps):
	"""A thin closed plate that follows the flank of the body (y > 0)."""
	outer, inner = [], []
	for i in range(steps + 1):
		x = x0 + (x1 - x0) * i / steps
		row = [tree.ray_cast(Vector((x, 2.0, z)), Vector((0, -1, 0)))[0] for z in (z0, (z0 + z1) / 2, z1)]
		outer.append([p + Vector((0, 0.004, 0)) for p in row])
		inner.append([p - Vector((0, 0.012, 0)) for p in row])
	return t.loft([o + list(reversed(i)) for o, i in zip(outer, inner)])


def beacon(kit, x, z, look):
	kit.add(t.lathe([(0.0, -0.02), (0.082, -0.02), (0.082, 0.022), (0.068, 0.030), (0.066, 0.105), (0.050, 0.140), (0.0, 0.152)], 9, at(x, 0, z)), ("beacon", look["blue"]), 1.2, aside=True)
	kit.detail(t.lathe([(0.070, -0.02), (0.086, -0.02), (0.086, 0.026), (0.070, 0.028)], 24, kit.aside @ at(x, 0, z)), look["rubber"])


def livery_looks(look):
	look["blue"] = w("lens_blue", (0.045, 0.085, 0.24), rough=0.30, dust=0.36, grime=0.5, bump=0.0)
	look["band_blue"] = w("band_blue", (0.060, 0.115, 0.27), rough=0.55, wear=0.35, under=(0.40, 0.33, 0.13), dust=0.3, mud=(0.28, 0.62, 0.40))
	look["band_red"] = w("band_red", (0.40, 0.065, 0.055), rough=0.55, wear=0.32, under=(0.48, 0.47, 0.43), dust=0.3, mud=(0.40, 0.85, 0.35))
	look["white"] = w("band_white", (0.56, 0.55, 0.51), rough=0.58, wear=0.3, under=(0.2, 0.19, 0.18), dust=0.3)
	return look


def sedan():
	kit = t.Kit("soviet_sedan_1980s")
	paint, look = auto_paint((0.20, 0.66, 0.85)), livery_looks(auto_trim())

	def section(x, wide, low, top, crease=0.665):
		return (x, [(0, low), (wide * 0.80, low), (wide * 0.955, low + 0.045), (wide * 0.995, low + 0.20), (wide, crease), (wide * 0.975, crease + 0.035), (wide * 0.955, top - 0.030), (wide * 0.915, top), (0, top + 0.012)])
	hull = t.loft(rings_of([
		section(-2.050, 0.745, 0.36, 0.810), section(-2.005, 0.790, 0.30, 0.866), section(-1.68, 0.818, 0.235, 0.882), section(-1.20, 0.832, 0.225, 0.892),
		section(-0.85, 0.835, 0.225, 0.892), section(0.80, 0.835, 0.225, 0.888), section(1.24, 0.830, 0.230, 0.868), section(1.72, 0.815, 0.250, 0.842),
		section(1.985, 0.790, 0.310, 0.812), section(2.045, 0.755, 0.365, 0.765),
	]))
	for x in (-1.24, 1.25):
		for side in (-1, 1):
			arch = t.lathe([(0.372, -0.19), (0.372, 0.30)], 16, at(x, side * 0.74, 0.318, rx=-90 * side))
			hull = t.cut_out(hull, arch)
	hull = t.cut_out(hull, box((0.10, 1.40, 0.205), at(2.045, 0, 0.600)))
	hull_tree = BVHTree.FromBMesh(hull)
	for f in hull.faces:
		c = f.calc_center_median()
		f.material_index = 1 if c.z < 0.262 or (abs(c.y) < 0.60 and c.z < 0.62 and abs(f.normal.y) > 0.8) else 0
	half_hull = t.slim(t.half(hull))
	kit.add(half_hull, [("paint", paint), ("trim", look["under"])], 1.0, BOTH)

	def cabin(z, front, rear, wide):
		pillar = 0.075
		return [(front, 0, z), (front - 0.015, wide * 0.875, z), (front - 0.10, wide, z), (-0.155, wide * 1.004, z), (-0.155 - pillar, wide * 1.004, z), (rear + 0.27, wide * 0.985, z), (rear + 0.035, wide * 0.86, z), (rear, 0, z)]
	levels = [cabin(0.86, 0.86, -1.36, 0.765), cabin(0.905, 0.815, -1.325, 0.757), cabin(1.335, 0.315, -0.965, 0.655), cabin(1.385, 0.245, -0.915, 0.628), cabin(1.418, 0.10, -0.79, 0.50)]
	top = t.loft([[p for p in ring] + [(x, -y, z) for x, y, z in reversed(ring[1:-1])] for ring in levels])
	mid = lambda c: 0.93 < c.z < 1.33  # noqa: E731
	window(top, [
		lambda c, n: mid(c) and n.x > 0.5 and abs(c.y) < 0.45, lambda c, n: mid(c) and n.x < -0.5 and abs(c.y) < 0.45,
		*[lambda c, n, s=s, a=a, b=b: mid(c) and n.y * s > 0.8 and a < c.x < b for s in (-1, 1) for a, b in ((-0.10, 0.60), (-0.80, -0.25))],
	], 0.034, 0.016)
	kit.add(t.slim(t.half(top)), [("paint", paint), ("trim", look["glass"]), ("trim", look["rubber"])], 1.0, BOTH)

	bar = [(-0.030, 0.375), (0.018, 0.372), (0.030, 0.392), (0.030, 0.465), (0.018, 0.485), (-0.030, 0.482)]
	bend = [(1.90, 0.845), (2.055, 0.820), (2.105, 0.700), (2.118, 0.0), (2.105, -0.700), (2.055, -0.820), (1.90, -0.845)]
	ends = (bend, [(-x, -y) for x, y in bend])
	for path in ends:
		kit.add(t.half(sweep(path, bar)), ("trim", look["chrome"]), 1.0, BOTH)
	for x in (2.150, -2.150):
		kit.add(box((0.045, 0.060, 0.155), at(x * 0.992, 0.46, 0.430)), ("trim", look["rubber"]), 1.0, BOTH)
		kit.add(box((0.014, 0.52 / 2, 0.112), at(x * (0.9995 if x > 0 else 0.957), 0.13, 0.430 if x > 0 else 0.600)), ("trim", look["number"]), 1.6, BOTH)
	# Nose: sunk grille between two square lamps, turn signals under the bumper line.
	kit.add(box((0.03, 0.40, 0.195), at(1.992, 0.20, 0.600)), ("trim", look["gap"]), 1.4, BOTH)
	for i in range(8):
		for m in BOTH:
			kit.detail(box((0.020, 0.400, 0.0085), m @ at(2.010, 0.20, 0.516 + i * 0.024)), look["chrome"])
	kit.add(box((0.055, 0.250, 0.180), at(2.010, 0.540, 0.602), 0.012), ("trim", look["chrome"]), 1.4, BOTH)
	for m in BOTH:
		kit.detail(box((0.010, 0.215, 0.146), m @ at(2.0385, 0.540, 0.602), 0.004), look["lens"])
		for i in range(9):
			kit.detail(box((0.004, 0.0045, 0.140), m @ at(2.0445, 0.450 + i * 0.0225, 0.602)), look["lens"])
	# Tail: three-colour lamp clusters and the boot lock.
	kit.add(box((0.050, 0.340, 0.165), at(-2.036, 0.545, 0.660), 0.012), ("trim", look["red"]), 1.3, BOTH)
	for m in BOTH:
		kit.detail(box((0.010, 0.088, 0.135), m @ at(-2.0615, 0.655, 0.660), 0.003), look["amber"])
		kit.detail(box((0.010, 0.070, 0.135), m @ at(-2.0615, 0.425, 0.660), 0.003), look["lens"])
		for y in (0.466, 0.606):
			kit.detail(box((0.012, 0.007, 0.160), m @ at(-2.062, y, 0.660)), look["rubber"])
	for x in (-0.055, -0.90):
		kit.add(box((0.135, 0.024, 0.026), at(x, 0.838, 0.758)), ("trim", look["chrome"]), 1.4, BOTH)
	kit.add(box((0.050, 0.115, 0.085), at(0.560, 0.845, 0.955), 0.012), ("trim", look["rubber"]), 1.2, BOTH)
	kit.add(t.tube([(0.815, 0.06, 0.898), (0.735, 0.30, 0.985), (0.655, 0.54, 1.050)], 0.007, 4), ("trim", look["rubber"]), 0.8, BOTH)
	kit.add(t.tube([(-1.95, -0.46, 0.245), (-2.13, -0.46, 0.235)], 0.024, 7), ("trim", look["rim"]), 1.0)
	wheel(kit, 0.305, 0.175, [(1.25, 0.735), (-1.24, 0.735)], look["tyre"], look["rim"], look["gap"])

	# Shut lines, sill and waist strips on the smooth flank.
	def line(points, ray, width=0.011):
		if t.SHAPES_ONLY:
			return
		groove = t.ribbon(hull_tree, points, ray, width)
		for m in BOTH:
			kit.detail(t.placed(groove.copy(), m), look["gap"])
	aside = (0, -1, 0)
	line([(0.655, 2, 0.300), (0.655, 2, 0.60), (0.700, 2, 0.872)], aside)
	line([(-0.190, 2, 0.290), (-0.190, 2, 0.872)], aside)
	line([(-0.975, 2, 0.872), (-0.940, 2, 0.74), (-0.800, 2, 0.60), (-0.790, 2, 0.300)], aside)
	line([(0.655, 2, 0.300), (-0.790, 2, 0.300)], aside)
	line([(-1.62, 2, 0.700), (-1.62, 2, 0.800), (-1.49, 2, 0.800), (-1.49, 2, 0.700), (-1.62, 2, 0.700)], aside, 0.007)
	down = (0, 0, -1)
	line([(0.875, 0.0, 2), (0.875, 0.700, 2), (1.40, 0.700, 2), (1.94, 0.668, 2), (1.965, 0.0, 2)], down)
	line([(-1.400, 0.0, 2), (-1.400, 0.690, 2), (-1.96, 0.672, 2), (-1.985, 0.0, 2)], down)
	for a, b in ((0.83, -0.82), (-1.66, -1.96), (1.94, 1.66)):
		strip = t.ribbon(hull_tree, [(a, 2, 0.545), (b, 2, 0.545)], aside, 0.030, 0.007, -0.002)
		for m in BOTH:
			kit.detail(t.placed(strip.copy(), m), look["chrome"])

	kit.add(side_plate(hull_tree, -0.775, 0.640, 0.330, 0.525, 4), ("militia", look["band_blue"]), 1.7, (ONE, at(-0.135, 0, 0, rz=180)), aside=True)
	kit.detail(t.lettering("МИЛИЦИЯ", 0.120, 0.004, kit.aside @ at(-0.0675, 0.8385, 0.425, rz=180), 0.92, 0.02), look["white"])
	beacon(kit, -0.30, 1.425, look)
	return kit, 2600, dict(size=1024, reach=0.014, alpha=True, margin=0.0030)


def van():
	kit = t.Kit("soviet_van_1980s")
	paint, look = auto_paint((0.24, 0.80, 0.85)), livery_looks(auto_trim())

	def full(x, k=1.0, low=0.300, lift=0.0):
		return (x, [(0, low), (0.78 * k, low), (0.915 * k, low + 0.06), (0.950 * k, 0.62), (0.955 * k, 1.040), (0.930 * k, 1.085), (0.868 * k, 1.630 + lift), (0.835 * k, 1.735 + lift), (0.715 * k, 1.860 + lift), (0.50 * k, 1.922 + lift), (0, 1.945 + lift)])
	nose = (2.150, [(0, 0.360), (0.76, 0.360), (0.890, 0.42), (0.925, 0.64), (0.915, 1.030), (0.890, 1.060), (0.868, 1.072), (0.852, 1.078), (0.836, 1.084), (0.60, 1.096), (0, 1.106)])
	tip = (2.215, [(0, 0.420), (0.70, 0.420), (0.820, 0.48), (0.850, 0.66), (0.840, 0.970), (0.810, 1.000), (0.785, 1.010), (0.765, 1.018), (0.745, 1.024), (0.55, 1.034), (0, 1.044)])
	brow = (1.735, [(0, 0.300), (0.78, 0.300), (0.912, 0.36), (0.948, 0.62), (0.953, 1.040), (0.930, 1.085), (0.872, 1.560), (0.846, 1.615), (0.800, 1.668), (0.58, 1.700), (0, 1.712)])
	body = t.loft(rings_of([
		(-2.265, [(0, 0.40), (0.70, 0.40), (0.830, 0.46), (0.870, 0.66), (0.875, 1.02), (0.850, 1.075), (0.795, 1.600), (0.760, 1.690), (0.650, 1.790), (0.46, 1.835), (0, 1.850)]),
		full(-2.205, 0.972, 0.330, -0.015), full(-1.98), full(-1.12), full(-0.98), full(-0.16), full(-0.02), full(0.72), full(0.86), full(1.46, 1.0, 0.300, -0.035), brow, nose, tip,
	]))
	mid = lambda c: 1.12 < c.z < 1.58  # noqa: E731
	window(body, [
		lambda c, n: 1.74 < c.x < 2.12 and c.z > 1.2 and n.x > 0.4 and abs(c.y) < 0.60,
		*[lambda c, n, s=s, a=a, b=b: mid(c) and n.y * s > 0.8 and a < c.x < b for s in (-1, 1) for a, b in ((-1.9, -1.2), (-0.9, -0.2), (0.05, 0.65), (0.95, 1.40))],
	], 0.036, 0.016)
	for x in (-1.36, 1.34):
		for side in (-1, 1):
			body = t.cut_out(body, t.lathe([(0.415, -0.21), (0.415, 0.30)], 16, at(x, side * 0.84, 0.362, rx=-90 * side)))
	tree = BVHTree.FromBMesh(body)
	for f in body.faces:
		c = f.calc_center_median()
		if f.material_index == 0 and (c.z < 0.335 or (abs(c.y) < 0.72 and c.z < 0.72 and abs(f.normal.y) > 0.8)):
			f.material_index = 3
	kit.add(t.slim(t.half(body)), [("paint", paint), ("trim", look["glass"]), ("trim", look["rubber"]), ("trim", look["under"])], 1.0, BOTH)

	bar = [(-0.030, 0.415), (0.020, 0.412), (0.032, 0.435), (0.032, 0.530), (0.020, 0.552), (-0.030, 0.548)]
	kit.add(t.half(sweep([(2.02, 0.960), (2.205, 0.920), (2.262, 0.780), (2.285, 0.0), (2.262, -0.780), (2.205, -0.920), (2.02, -0.960)], bar)), ("trim", look["chrome"]), 0.9, BOTH)
	kit.add(t.half(sweep([(-2.05, -0.960), (-2.235, -0.920), (-2.285, -0.780), (-2.300, 0.0), (-2.285, 0.780), (-2.235, 0.920), (-2.05, 0.960)], bar)), ("trim", look["chrome"]), 0.9, BOTH)
	kit.add(box((0.05, 0.36, 0.150), at(2.200, 0.18, 0.735), 0.0), ("trim", look["gap"]), 1.2, BOTH)
	for i in range(6):
		for m in BOTH:
			kit.detail(box((0.020, 0.36, 0.009), m @ at(2.229, 0.18, 0.678 + i * 0.023)), look["chrome"])
	lamp = at(2.150, 0.610, 0.745, ry=90)
	kit.add(t.lathe([(0.0, 0.0), (0.118, 0.0), (0.118, 0.078), (0.094, 0.086), (0.0, 0.098)], 13, lamp), ("trim", look["chrome"]), 1.4, BOTH)
	for m in BOTH:
		kit.detail(t.lathe([(0.0, 0.080), (0.090, 0.0815), (0.050, 0.0965), (0.0, 0.101)], 28, m @ lamp), look["lens"])
	kit.add(box((0.030, 0.110, 0.060), at(2.205, 0.760, 0.600)), ("trim", look["amber"]), 1.2, BOTH)
	kit.add(box((0.014, 0.26, 0.112), at(2.318, 0.13, 0.480)), ("trim", look["number"]), 1.4, BOTH)
	# Back: two leaves with a window each, lamps low on the corners.
	pane = box((0.030, 0.560, 0.430), at(-2.265, 0.335, 1.350), 0.0)  # proud of the leaf, so the sunk glass clears it
	pane.faces.ensure_lookup_table()
	face = min(pane.faces, key=lambda f: f.calc_center_median().x)
	bmesh.ops.inset_region(pane, faces=[face], thickness=0.030, depth=-0.010, use_even_offset=True)
	for f in pane.faces:
		f.material_index = 1
	face.material_index = 0
	kit.add(pane, [("trim", look["glass"]), ("trim", look["rubber"])], 1.0, BOTH)
	kit.add(box((0.050, 0.110, 0.240), at(-2.255, 0.745, 0.780), 0.010), ("trim", look["red"]), 1.2, BOTH)
	for m in BOTH:
		kit.detail(box((0.010, 0.085, 0.070), m @ at(-2.2805, 0.745, 0.850), 0.003), look["amber"])
	kit.add(box((0.014, 0.26, 0.112), at(-2.262, 0.13, 0.700)), ("trim", look["number"]), 1.4, BOTH)
	kit.add(box((0.030, 0.016, 0.150), at(-2.272, 0.060, 0.985)), ("trim", look["chrome"]), 1.0)
	kit.add(box((0.125, 0.024, 0.026), at(0.930, 0.958, 0.960)), ("trim", look["chrome"]), 1.2, BOTH)
	kit.add(box((0.060, 0.030, 0.230), at(1.700, 1.010, 1.300), 0.0), ("trim", look["rubber"]), 1.0, BOTH)
	kit.add(t.tube([(1.700, 0.90, 1.130), (1.700, 1.005, 1.215)], 0.010, 4), ("trim", look["rubber"]), 0.8, BOTH)
	kit.add(t.tube([(2.115, 0.10, 1.128), (2.000, 0.34, 1.265), (1.915, 0.56, 1.375)], 0.008, 4), ("trim", look["rubber"]), 0.8, BOTH)
	wheel(kit, 0.345, 0.195, [(1.34, 0.835), (-1.36, 0.835)], look["tyre"], look["rim"], look["gap"])

	def line(points, ray, width=0.012, look_=None):
		if t.SHAPES_ONLY:
			return
		groove = t.ribbon(tree, points, ray, width)
		for m in BOTH:
			kit.detail(t.placed(groove.copy(), m), look_ or look["gap"])
	aside = (0, -1, 0)
	line([(1.520, 2, 1.700), (1.520, 2, 1.10), (1.560, 2, 0.80)], aside)
	line([(0.800, 2, 1.720), (0.800, 2, 0.420), (0.92, 2, 0.420)], aside)
	line([(1.520, 2, 1.700), (0.800, 2, 1.720)], aside)
	line([(-0.090, 2, 1.720), (-0.090, 2, 0.420), (0.760, 2, 0.420)], aside)
	line([(-1.900, 2, 0.420), (-1.80, 2, 0.420)], aside)
	line([(-3, 0.0, 1.76), (-3, 0.0, 0.450)], (1, 0, 0), 0.016)
	line([(-3, 0.0, 1.76), (-3, 0.640, 1.735), (-3, 0.690, 0.450), (-3, 0.0, 0.450)], (1, 0, 0), 0.012)
	for z in (1.062, 0.560):
		for a, b in ((0.88, -0.90), (-1.82, -2.16), (2.05, 1.80)) if z < 1.0 else ((2.05, -2.16),):
			strip = t.ribbon(tree, [(a, 2, z), (b, 2, z)], aside, 0.030, 0.007, -0.002)
			for m in BOTH:
				kit.detail(t.placed(strip.copy(), m), look["rubber"])
	for i in range(5):
		groove = t.ribbon(tree, [(-1.95 + i * 0.0, 0.10 + i * 0.13, 3), (1.35, 0.10 + i * 0.13, 3)], (0, 0, -1), 0.030, 0.008, -0.003)
		for m in BOTH:
			kit.detail(t.placed(groove.copy(), m), paint)

	# Ambulance: a red belt with the words on it and a cross on the panel behind the cab.
	flip = at(0, 0, 0, rz=180)
	kit.add(side_plate(tree, -0.90, 0.90, 0.700, 0.900, 3), ("medical", look["band_red"]), 1.3, (ONE, flip), aside=True)
	kit.detail(t.lettering("СКОРАЯ ПОМОЩЬ", 0.115, 0.004, kit.aside @ at(0.110, 0.9595, 0.800, rz=180), 1.42, 0.02), look["white"])
	kit.detail(box((0.200, 0.006, 0.066), kit.aside @ at(-0.760, 0.9590, 0.800)), look["white"])
	kit.detail(box((0.066, 0.006, 0.200 * 0.94), kit.aside @ at(-0.760, 0.9595, 0.800)), look["white"])
	beacon(kit, 1.10, 1.900, look)
	return kit, 2400, dict(size=1024, reach=0.014, alpha=True, margin=0.0030)


# ---------------------------------------------------------------- street props

def mailbox():
	kit = t.Kit("mailbox_pochta_1980s")
	blue = w("blue", (0.095, 0.150, 0.240), rough=0.56, wear=0.58, under=(0.37, 0.35, 0.32), rust=0.60, streaks=0.70, dust=0.32, radius=0.006, mud=(0.0, 0.30, 0.45))
	white = w("white", (0.56, 0.55, 0.50), rough=0.55, wear=0.40, under=(0.075, 0.14, 0.25), streaks=0.35, dust=0.25, vary=0.12)
	steel = w("steel", (0.29, 0.29, 0.29), rough=0.50, metal=0.6, rust=0.5, wear=0.4)
	hole, print_ = dark("hole"), dark("print", (0.10, 0.09, 0.085))
	body = t.prism([(0.125, 0.880), (-0.105, 0.880), (-0.145, 0.925), (-0.145, 1.360), (0.125, 1.520)], 0.42, None, 0.012)
	one = ("body", blue)
	kit.add(body, one, 1.5)
	kit.add(t.prism([(-0.140, 1.345), (-0.205, 1.290), (-0.205, 1.278), (-0.140, 1.300)], 0.330, None, 0.0), one, 1.5)
	kit.add(t.prism([(0.140, 1.546), (-0.180, 1.358), (-0.180, 1.342), (0.140, 1.528)], 0.460, None, 0.005), one, 1.3)
	kit.add_round(lambda n: t.lathe([(0.0, 0.0), (0.125, 0.0), (0.125, 0.018), (0.052, 0.026), (0.036, 0.055), (0.036, 0.900), (0.0, 0.900)], n), 12, one, 1.0)
	kit.add(box((0.30, 0.060, 0.050), at(0, 0.0, 0.862), 0.008), one, 1.0)
	kit.add(box((0.350, 0.010, 0.125), at(0, -0.148, 1.190), 0.004), one, 2.6)
	kit.detail(t.lettering("ПОЧТА", 0.086, 0.004, at(0, -0.1545, 1.190), 0.300, 0.026), white)
	kit.detail(box((0.260, 0.006, 0.026), at(0, -0.1455, 1.289)), hole)
	kit.detail(box((0.150, 0.006, 0.105), at(0.085, -0.1475, 1.020), 0.002), white)
	for i, words in enumerate(("ВЫЕМКА ПИСЕМ", "9 · 13 · 18 ч")):
		kit.detail(t.lettering(words, 0.017, 0.001, at(0.085, -0.1512, 1.040 - i * 0.036), 0.128, 0.02), print_)
	kit.detail(box((0.345, 0.006, 0.006), at(0, -0.1455, 1.108)), hole)
	kit.detail(t.lathe([(0.0, 0.0), (0.016, 0.0), (0.014, 0.006), (0.0, 0.006)], 14, at(-0.105, -0.145, 1.020, rx=90)), steel)
	kit.detail(box((0.004, 0.003, 0.013), at(-0.105, -0.1525, 1.020)), hole)
	screws(kit, [(sx * 0.192, -0.1448, z) for sx in (-1, 1) for z in (0.945, 1.335)], 0.006, steel)
	return kit, 500, dict(size=512, reach=0.010, margin=0.006)


def pump():
	kit = t.Kit("fuel_pump_1980s")
	red = w("red", (0.300, 0.062, 0.050), rough=0.55, wear=0.52, under=(0.40, 0.38, 0.35), rust=0.50, streaks=0.45, dust=0.32, mud=(0.05, 0.36, 0.55), radius=0.006)
	cream = w("cream", (0.52, 0.49, 0.41), rough=0.55, wear=0.42, under=(0.25, 0.21, 0.18), rust=0.35, streaks=0.60, dust=0.30, radius=0.006)
	iron = w("iron", (0.19, 0.19, 0.195), rough=0.60, metal=0.45, wear=0.5, under=(0.32, 0.31, 0.30), under_metal=0.6, rust=0.25, mud=(0.0, 0.16, 0.6))
	steel = w("steel", (0.36, 0.36, 0.36), rough=0.42, metal=0.7, wear=0.4, under=(0.24, 0.20, 0.17), rust=0.3, dust=0.3)
	rubber = w("hose", (0.060, 0.058, 0.056), rough=0.90, dust=0.35, grime=0.3)
	face = w("dial_face", (0.115, 0.112, 0.105), rough=0.38, dust=0.35, grime=0.8, bump=0.0001)
	drum = w("drum", (0.050, 0.049, 0.048), rough=0.45, dust=0.15, grime=0.5, bump=0.0)
	white = w("figures", (0.58, 0.565, 0.50), rough=0.50, vary=0.1, grime=0.35, dust=0.2, bump=0.0)
	hole = dark("hole")
	kit.add(box((0.72, 0.48, 0.12), at(z=0.06), 0.014), ("body", iron), 0.8)
	kit.add(box((0.60, 0.37, 0.80), at(z=0.51), 0.014), ("body", red), 0.9)
	kit.add(box((0.62, 0.39, 0.035), at(z=0.918), 0.006), ("body", steel), 0.7)
	head = box((0.60, 0.37, 0.56), at(z=1.205), 0.022)
	head.faces.ensure_lookup_table()
	for sign in (-1, 1):
		front = max(head.faces, key=lambda f, s=sign: f.calc_center_median().y * s + f.calc_area())
		bmesh.ops.inset_region(head, faces=[front], thickness=0.050, depth=0.0, use_even_offset=True)
		bmesh.ops.inset_region(head, faces=[front], thickness=0.010, depth=-0.026, use_even_offset=True)
		front.material_index = 1
		front.select_set(True)
	kit.add(head, [("body", cream), ("body", face)], 1.5)
	kit.add(box((0.66, 0.43, 0.055), at(z=1.510), 0.014), ("body", red), 0.8)
	for m in (ONE, at(rz=180)):
		sunk = m @ at(0, -0.1595, 1.205)
		for row, (label, value) in enumerate((("ЛИТРЫ", "0402"), ("РУБЛИ", "0308"))):
			z = 0.105 - row * 0.150
			kit.detail(t.lettering(label, 0.028, 0.001, sunk @ at(-0.115, -0.0006, z + 0.061), 0.17, 0.02), white)
			kit.detail(box((0.365, 0.004, 0.086), sunk @ at(0.0, -0.001, z), 0.0015), steel)
			for i, figure in enumerate(value):
				cell = sunk @ at(-0.129 + i * 0.086, 0, z)
				kit.detail(box((0.078, 0.004, 0.074), cell @ at(0, -0.0030, 0), 0.0012), drum)
				kit.detail(t.lettering(figure, 0.054, 0.001, cell @ at(0, -0.0052, 0.004 if (i + row) % 2 else -0.003), 0.062, 0.02), white)
		kit.detail(box((0.115, 0.006, 0.060), sunk @ at(0.150, -0.001, -0.170), 0.002), steel)
		kit.detail(t.lettering("А-76", 0.036, 0.0012, sunk @ at(0.150, -0.0045, -0.170), 0.10, 0.03), hole)
		kit.detail(t.lathe([(0.0, 0.0), (0.020, 0.0), (0.018, 0.005), (0.0, 0.006)], 16, sunk @ at(-0.150, 0, -0.170, rx=90)), steel)
		kit.detail(box((0.50, 0.006, 0.62), m @ at(0, -0.1865, 0.50), 0.003), red)
		for i in range(6):
			kit.detail(box((0.30, 0.004, 0.012), m @ at(0, -0.1905, 0.235 + i * 0.026)), hole)
		screws(kit, [(sx * 0.225, -0.1895, z) for sx in (-1, 1) for z in (0.225, 0.775)], 0.007, steel, m)
	# Hose from the head down in a slack loop and up to the nozzle in its cradle.
	hose = t.curve([(0.298, 0.05, 1.300), (0.362, 0.05, 1.290), (0.412, 0.045, 1.05), (0.425, 0.02, 0.55), (0.405, -0.035, 0.285), (0.372, -0.085, 0.42), (0.352, -0.100, 0.70)], 5)
	kit.add_round(lambda n: t.tube(hose, 0.0165, n), 6, ("body", rubber), 0.8, fine=16)
	kit.add(t.lathe([(0.0, 0.0), (0.030, 0.0), (0.030, 0.045), (0.0, 0.045)], 8, at(0.296, 0.05, 1.300, ry=90)), ("body", steel), 0.9)
	kit.add(box((0.045, 0.085, 0.130), at(0.318, -0.100, 0.905), 0.008), ("body", iron), 1.0)
	kit.add_round(lambda n: t.tube([(0.352, -0.100, 0.690), (0.354, -0.100, 0.760), (0.358, -0.100, 0.860), (0.362, -0.108, 0.935), (0.366, -0.150, 0.985), (0.366, -0.215, 0.965)],
		[0.022, 0.026, 0.028, 0.022, 0.014, 0.012], n), 7, ("body", steel), 1.3, fine=24)
	kit.add(t.tube([(0.357, -0.128, 0.930), (0.356, -0.158, 0.860), (0.354, -0.132, 0.765)], 0.0065, 4), ("body", iron), 1.0)
	return kit, 900, dict(size=512, reach=0.012, margin=0.006)


def sag(p):
	"""A bough hangs in a shallow arc."""
	return Vector((p.x, p.y, p.z + 0.10 * p.x - 0.55 * p.x * p.x))


def bough(kit, where, long, needles, bark, rng):
	"""One real spruce bough: a stem, side twigs that shorten to the tip, and a brush of needles on each."""
	twigs = [((0.0, 0.0), (long * 0.97, 0.0), 1.0)]
	for i in range(13):
		x = 0.035 + i * 0.030
		for side in (-1, 1):
			reach = 0.195 * (1.0 - 0.72 * (x / long) ** 1.3) * rng.uniform(0.82, 1.06) * (0.62 if i == 0 else 1.0)
			a = math.radians(rng.uniform(40, 54))
			twigs.append(((x, 0.0), (min(x + reach * math.cos(a), long * 0.985), side * reach * math.sin(a)), 0.86))
	brushes = [bmesh.new() for _ in needles]
	for (ax, ay), (bx, by), length in twigs:
		a, b = Vector((ax, ay, 0)), Vector((bx, by, 0))
		kit.detail(t.placed(t.tube([sag(a), sag(a.lerp(b, 0.5)), sag(b)], [0.0034 * length, 0.0026 * length, 0.0016], 5), where), bark)
		along = (b - a).normalized()
		side, up = Vector((-along.y, along.x, 0)), Vector((0, 0, 1))
		for k in range(int((b - a).length / 0.0021)):
			turn = k * 2.39996
			out = side * math.cos(turn) + up * math.sin(turn) * 0.55
			root = a + along * (k * 0.0021)
			tip = root + (along * 0.72 + out * 0.80).normalized() * 0.0250 * length * rng.uniform(0.75, 1.1)
			across = (tip - root).cross(up if abs(out.z) < 0.4 else side).normalized() * 0.00190
			brush = brushes[0 if k % 5 else rng.randrange(3)]
			brush.faces.new([brush.verts.new(sag(p)) for p in (root - across, root + across, tip + across * 0.35, tip - across * 0.35)])
	for brush, look in zip(brushes, needles):
		kit.detail(t.placed(brush, where), look)


def planter():
	kit = t.Kit("spruce_planter_1980s")
	grain_x, grain_z = (9.0, 60.0, 60.0), (60.0, 60.0, 9.0)
	plank = dict(rough=0.90, vary=0.55, wear=0.35, under=(0.44, 0.40, 0.35), grime=0.95, bump=0.0022, mud=(0.0, 0.22, 0.55), streaks=0.3)
	upright = w("upright", (0.335, 0.265, 0.200), grain=grain_z, **plank)
	level = w("level", (0.325, 0.258, 0.195), grain=grain_x, **plank)
	brace = w("brace", (0.285, 0.225, 0.170), grain=(24.0, 24.0, 24.0), **plank)
	iron = w("iron", (0.12, 0.115, 0.11), rough=0.75, rust=0.6)
	soil = w("soil", (0.115, 0.090, 0.068), rough=0.96, vary=0.5, bump=0.010, grit=40.0)
	bark = w("bark", (0.20, 0.155, 0.12), rough=0.95, vary=0.4, bump=0.003)
	quarter = [at(rz=a) for a in (0, 90, 180, 270)]
	kit.add(box((0.072, 0.072, 0.640), at(0.334, -0.334, 0.320), 0.010), ("wood", upright), 1.1, quarter)
	kit.add(box((0.60, 0.030, 0.500), at(0, -0.335, 0.330)), ("wood", upright), 1.2, quarter)
	for m in quarter:
		for i in range(6):
			kit.detail(box((0.0925, 0.032, 0.500), m @ at(-0.2475 + i * 0.099, -0.3355, 0.330, ry=(i % 3 - 1) * 0.3), 0.004), upright)
	for z in (0.095, 0.565):
		kit.add(box((0.60, 0.028, 0.070), at(0, -0.362, z)), ("wood", level), 1.1, quarter)
	slant = math.degrees(math.atan2(0.385, 0.590))
	kit.add(box((0.690, 0.020, 0.060), at(0, -0.360, 0.330, ry=slant)), ("wood", brace), 1.1, quarter)
	kit.add(box((0.690, 0.018, 0.060), at(0, -0.357, 0.330, ry=-slant)), ("wood", brace), 1.1, quarter)
	kit.add(box((0.600, 0.600, 0.050), at(z=0.555)), ("wood", soil), 0.7)
	for m in quarter:
		screws(kit, [(sx * 0.335, -0.3700, z) for sx in (-1, 1) for z in (0.095, 0.565)], 0.007, iron, m)
	kit.add(t.tube([(0.0, 0.0, 0.560), (0.012, 0.004, 0.95), (-0.006, 0.010, 1.40), (0.004, 0.0, 1.86)], [0.034, 0.026, 0.016, 0.004], 5), ("wood", bark), 0.9)
	# Whorls of boughs, wide and drooping below, short and lifted at the top. All of them wear one baked bough.
	rng = random.Random(1984)
	places = []
	for tier, (z, count, reach, pitch) in enumerate(((0.72, 9, 0.96, 24), (0.85, 9, 0.98, 20), (0.98, 9, 0.92, 16), (1.11, 8, 0.82, 12), (1.24, 8, 0.72, 7), (1.37, 7, 0.60, 0), (1.49, 6, 0.48, -10), (1.60, 6, 0.37, -24), (1.69, 4, 0.29, -42), (1.76, 3, 0.23, -60))):
		for i in range(count):
			turn = 360.0 * i / count + tier * 37.0 + rng.uniform(-13, 13)
			size = reach * rng.uniform(0.88, 1.10)
			places.append(at(0, 0, z + rng.uniform(-0.035, 0.035), rz=turn) @ at(0.012, ry=pitch + rng.uniform(-7, 7), rx=rng.choice((-1, 1)) * rng.uniform(8, 38)) @ Matrix.Scale(size, 4))
	long, wide = 0.46, 0.185
	card = bmesh.new()
	rows = [[card.verts.new(sag(Vector((long * i / 3, y, 0)))) for y in (-wide, wide)] for i in range(4)]
	for a, b in zip(rows, rows[1:]):
		card.faces.new([a[0], b[0], b[1], a[1]])
	needles = [w("needles_%d" % i, tint, rough=0.80, vary=0.5, grime=0.7, reach=0.02, bump=0.0) for i, tint in enumerate(((0.150, 0.225, 0.140), (0.195, 0.275, 0.160), (0.120, 0.190, 0.140)))]
	if not t.SHAPES_ONLY:
		bough(kit, kit.aside, long, needles, bark, rng)
	kit.add(card, ("boughs", needles[0]), 1.5, [kit.aside, *places], high=False)
	return kit, 900, dict(size=512, reach=0.016, margin=0.006, alpha=True)


def valve():
	kit = t.Kit("valve_wheel_1980s")
	red = w("red", (0.300, 0.062, 0.050), rough=0.60, wear=0.60, under=(0.30, 0.29, 0.28), under_metal=0.5, rust=0.50, dust=0.30, radius=0.005)
	iron = w("iron", (0.20, 0.205, 0.215), rough=0.62, metal=0.40, wear=0.5, under=(0.34, 0.33, 0.32), under_metal=0.6, rust=0.62, mud=(0.0, 0.22, 0.6), bump=0.0011, grit=160.0, streaks=0.4)
	steel = w("steel", (0.36, 0.355, 0.35), rough=0.42, metal=0.75, rust=0.2, grime=0.8)
	pipe = [(0.0, 0.0), (0.135, 0.0), (0.135, 0.030), (0.074, 0.042), (0.074, 0.400), (0.128, 0.410), (0.128, 0.468), (0.080, 0.482), (0.098, 0.560), (0.088, 0.660), (0.050, 0.735), (0.022, 0.760), (0.022, 1.010), (0.0, 1.010)]
	kit.add_round(lambda n: t.lathe(pipe, n), 8, ("body", iron), 0.9)
	kit.add(t.lathe([(0.0, 1.000), (0.050, 1.000), (0.050, 1.052), (0.030, 1.070), (0.0, 1.070)], 6), ("body", red), 1.2)

	def hoop(n):
		m = 5 if n < 40 else 14
		rim = bmesh.new()
		skin = [[rim.verts.new(((0.262 + 0.021 * math.cos(b)) * math.cos(a), (0.262 + 0.021 * math.cos(b)) * math.sin(a), 1.048 + 0.021 * math.sin(b)))
			for b in (math.tau * k / m for k in range(m))] for a in (math.tau * i / n for i in range(n))]
		for i in range(n):
			for k in range(m):
				rim.faces.new([skin[i][k], skin[(i + 1) % n][k], skin[(i + 1) % n][(k + 1) % m], skin[i][(k + 1) % m]])
		bmesh.ops.recalc_face_normals(rim, faces=rim.faces)
		return rim
	kit.add_round(hoop, 16, ("body", red), 1.2)
	kit.add_round(lambda n: t.tube([(0.030, 0, 1.028), (0.262, 0, 1.048)], [0.019, 0.014], n), 4, ("body", red), 1.2, [at(rz=a) for a in (0, 72, 144, 216, 288)])
	for z in (0.034, 0.4695):
		for i in range(8):
			a = math.radians(i * 45 + 22.5)
			r = 0.106 if z < 0.1 else 0.105
			kit.detail(t.lathe([(0.0, 0.0), (0.0125, 0.0), (0.0125, 0.0095), (0.0, 0.0095)], 6, at(r * math.cos(a), r * math.sin(a), z)), steel)
	kit.detail(t.lathe([(0.1285, 0.4365), (0.1300, 0.4365), (0.1300, 0.4405), (0.1285, 0.4405)], 40), dark("gap"))
	kit.detail(t.lathe([(0.0, 1.0695), (0.014, 1.0695), (0.014, 1.078), (0.0, 1.078)], 6), steel)
	for i, words in enumerate(("ОТКР.", "ЗАКР.")):
		kit.detail(t.lettering(words, 0.016, 0.002, at(0, 0, 0, rz=i * 180) @ at(0, -0.0995, 0.560), 0.075, 0.02), iron)
	return kit, 450, dict(size=512, reach=0.016, margin=0.006)


BUILDERS = {"taksofon": taksofon, "sedan": sedan, "van": van, "mailbox": mailbox, "pump": pump, "planter": planter, "valve": valve}


def main():
	stage, only = t.option("stage", "final"), t.option("only")
	for name in only.split(",") if only else BUILDERS:
		t.SHAPES_ONLY = stage == "mesh"
		t.reset({"final": 14, "draft": 6}.get(stage, 1))
		t.GRAPHS.clear()
		kit, budget, how = BUILDERS[name]()
		kit.assemble(how["margin"])
		if stage == "mesh":
			kit.drop_stand_ins()
			kit.check(budget, ("glass", "boughs"))
			continue
		size = how["size"] if stage == "final" else how["size"] // 2
		maps = kit.bake(size, how["reach"], alpha=how.get("alpha", False))
		folder = t.MODELS if stage == "final" else os.path.join(t.ROOT, ".qa_logs", "c56")
		stem = os.path.join(folder, kit.name)
		cover = maps["cover"][..., 0] if "cover" in maps else None
		if name == "planter":
			t.fill_gaps(maps, cover)
		t.save(stem + "_albedo.webp", t.encode(maps["albedo"][..., :3] * GAME_LIGHT), cover)
		t.save(stem + "_normal.webp", maps["normal"][..., :3], quality=94)
		t.save(stem + "_orm.webp", maps["orm"][..., :3])
		kit.drop_stand_ins()
		kit.check(budget, ("glass", "boughs"))
		kit.export()


main()
