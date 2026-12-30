"""Bakes the seamless surface sets and the muddy threshold decal from modelled geometry.

blender --background --factory-startup --threads 4 --python tools/blender/bake_tileable_pbr_1980s.py -- [--only birch_bark] [--stage draft|final]

Every tile is built as pieces (planks, pavers, boards) or as a displaced skin, repeated past its own border, so
occlusion, bevels and normals run on across the seam. The noise lives on a torus and closes by itself. Nothing is
lit: albedo, occlusion, roughness, metal and height are read from the surface, never from a lamp.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy  # noqa: E402
import numpy as np  # noqa: E402
import tls_bake as t  # noqa: E402

at, box = t.at, t.box
SIZE = 1024


# ---------------------------------------------------------------- periodic fields

def fbm(cycles, seed, octaves=5, gain=0.5, size=SIZE):
	"""Gradient noise that closes on itself; `cycles` = whole periods across (u, v). About -1..1."""
	rng = np.random.default_rng(seed)
	total, weight, norm = np.zeros((size, size), np.float32), 1.0, 0.0
	fu, fv = cycles
	for _ in range(octaves):
		if max(fu, fv) > size / 3:
			break
		angle = rng.uniform(0, math.tau, (fv, fu))
		gx, gy = np.cos(angle).astype(np.float32), np.sin(angle).astype(np.float32)
		u, v = np.arange(size) * fu / size, np.arange(size) * fv / size
		iu, iv = np.floor(u).astype(int), np.floor(v).astype(int)
		du, dv = (u - iu).astype(np.float32)[None, :], (v - iv).astype(np.float32)[:, None]
		wu, wv = du ** 3 * (du * (du * 6 - 15) + 10), dv ** 3 * (dv * (dv * 6 - 15) + 10)

		def corner(a, b):
			row, col = np.ix_((iv + b) % fv, (iu + a) % fu)
			return gx[row, col] * (du - a) + gy[row, col] * (dv - b)
		total += weight * 1.5 * ((corner(0, 0) * (1 - wu) + corner(1, 0) * wu) * (1 - wv) + (corner(0, 1) * (1 - wu) + corner(1, 1) * wu) * wv)
		norm += weight
		weight *= gain
		fu, fv = fu * 2, fv * 2
	return total / math.sqrt(norm)


def ramp(x, low, high):
	k = np.clip((x - low) / (high - low), 0.0, 1.0)
	return k * k * (3 - 2 * k)


def wrapped(u0, v0, wide, tall):
	"""Signed distance in metres from a point to every texel, the short way round."""
	u = (np.arange(SIZE) + 0.5) / SIZE * wide
	v = (np.arange(SIZE) + 0.5) / SIZE * tall
	return ((u - u0 + wide / 2) % wide - wide / 2)[None, :], ((v - v0 + tall / 2) % tall - tall / 2)[:, None]


def cracks(cells, seed, warp):
	"""Distance to the border of a wrapped, bent Voronoi pattern, in cells."""
	rng = np.random.default_rng(seed)
	pts = rng.random((cells * cells, 2)).astype(np.float32)
	small = 512
	grid = (np.arange(small) + 0.5) / small
	u = (grid[None, :] + warp[::2, ::2]).astype(np.float32)
	v = (grid[:, None] + np.roll(warp, SIZE // 3, 0)[::2, ::2]).astype(np.float32)
	first, second = np.full((small, small), 9.0, np.float32), np.full((small, small), 9.0, np.float32)
	for pu, pv in pts:
		d = np.hypot((u - pu + 0.5) % 1 - 0.5, (v - pv + 0.5) % 1 - 0.5)
		second = np.minimum(second, np.maximum(d, first))
		first = np.minimum(first, d)
	return np.kron((second - first) * cells, np.ones((2, 2), np.float32))


# ---------------------------------------------------------------- tile space

class Tile(t.Graph):
	"""A graph whose noise repeats with the tile; frequencies are cycles across it."""

	def __init__(self, name, wide, tall):
		super().__init__(name)
		self.wide, self.tall = wide, tall
		ring = []
		for axis, span in ((0, wide), (1, tall)):
			turn = self.math("MULTIPLY", self.xyz[axis], math.tau / span)
			ring += [self.math("COSINE", turn), self.math("SINE", turn)]
		self.ring = ring

	def noise(self, cycles, detail=4.0, rough=0.55, seed=0.0):
		cu, cv = cycles if isinstance(cycles, tuple) else (cycles, cycles * self.tall / self.wide)
		a, b, c, d = (self.add(self.mul(r, k / math.tau), seed) for r, k in zip(self.ring, (cu, cu, cv, cv)))
		spot = self.node("ShaderNodeCombineXYZ", X=a, Y=b, Z=c).outputs[0]
		return self.node("ShaderNodeTexNoise", {"noise_dimensions": "4D"}, Vector=spot, W=d, Scale=1.0, Detail=detail, Roughness=rough).outputs[0]

	def picture(self, field):
		image = bpy.data.images.new("field", SIZE, SIZE, float_buffer=True, alpha=False)
		image.colorspace_settings.name = "Non-Color"
		full = np.ones((SIZE, SIZE, 4), np.float32)
		full[..., :3] = field[..., None] if field.ndim == 2 else field
		image.pixels.foreach_set(full.ravel())
		spot = self.node("ShaderNodeCombineXYZ", X=self.math("DIVIDE", self.xyz[0], self.wide), Y=self.math("DIVIDE", self.xyz[1], self.tall)).outputs[0]
		return self.node("ShaderNodeTexImage", {"image": image, "extension": "REPEAT"}, Vector=spot).outputs[0]

	def tone(self, k):
		"""One of three random numbers that a piece carries."""
		pick = self.node("ShaderNodeAttribute", {"attribute_name": "tone"}).outputs["Color"]
		return self.node("ShaderNodeSeparateColor", Color=pick).outputs[k]

	def crest(self):
		"""Proud points of a dense skin, for worn crowns."""
		return self.step(self.geo.outputs["Pointiness"], 0.49, 0.56)

	def bumped(self, height, distance, radius=None):
		base = self.node("ShaderNodeBevel", {"samples": 6}, Radius=radius).outputs[0] if radius else self.geo.outputs["Normal"]
		return self.node("ShaderNodeBump", Strength=1.0, Distance=distance, Height=height, Normal=base).outputs[0]

	def level(self, low, high):
		return self.math("DIVIDE", self.math("SUBTRACT", self.xyz[2], low), high - low, clamp=True)


def piece(bm, mat, tone, name="piece"):
	layer = bm.verts.layers.float_color.new("tone")
	for v in bm.verts:
		v[layer] = (*tone, 1.0)
	return t.to_object(bm, name, [mat])


def skin(height, wide, tall, mat, dense=640, spare=40):
	"""The field as real relief: a grid that runs on past the tile on all sides."""
	n = dense + 2 * spare
	k = np.arange(n) - spare
	pick = ((k + 0.5) / dense * SIZE).astype(int) % SIZE
	z = height[np.ix_(pick, pick)]
	x, y = np.meshgrid((k + 0.5) / dense * wide, (k + 0.5) / dense * tall)
	mesh = bpy.data.meshes.new("skin")
	mesh.vertices.add(n * n)
	mesh.vertices.foreach_set("co", np.stack([x, y, z], -1).astype(np.float32).ravel())
	i = (np.arange(n - 1)[:, None] * n + np.arange(n - 1)[None, :]).ravel()
	quads = np.stack([i, i + 1, i + n + 1, i + n], -1).astype(np.int32)
	mesh.loops.add(quads.size)
	mesh.polygons.add(len(quads))
	mesh.loops.foreach_set("vertex_index", quads.ravel())
	mesh.polygons.foreach_set("loop_start", np.arange(len(quads), dtype=np.int32) * 4)
	mesh.update(calc_edges=True)
	mesh.shade_smooth()
	mesh.materials.append(mat)
	obj = bpy.data.objects.new("skin", mesh)
	bpy.context.collection.objects.link(obj)
	return obj


# ---------------------------------------------------------------- the sets

def wood_slats():
	side = 1.0 / 0.56
	g = Tile("slats", side, side)
	rng = random.Random(56)
	fibre, long_ = g.noise((190, 5), 4.0, 0.6), g.noise((62, 2), 3.0, 0.5)
	age, damp = g.noise((9, 3), 5.0), g.noise((26, 7), 5.0, 0.6)
	knot = g.step(g.noise((30, 9), 1.5, 0.4, 3.0), 0.72, 0.80)
	near, arris = g.ao(0.030, 10), g.edge(0.004)[0]
	brown = g.mix(g.tone(0), (0.34, 0.235, 0.150), (0.43, 0.315, 0.215))
	grey = g.mix(g.tone(1), (0.355, 0.315, 0.265), (0.40, 0.355, 0.30))
	colour = g.mix(g.step(g.add(age, g.mul(0.25, g.tone(2))), 0.42, 0.82), brown, grey)
	colour = g.shade(colour, g.add(0.62, g.mul(0.36, fibre), g.mul(0.34, long_), g.mul(0.12, damp)))
	colour = g.mix(g.mul(0.70, knot), colour, (0.17, 0.105, 0.065))
	colour = g.mix(g.mul(0.55, g.mul(arris, g.step(damp, 0.40, 0.62))), colour, (0.50, 0.44, 0.36))
	colour = g.mix(g.mul(0.88, g.step(near, 0.86, 0.25)), colour, (0.075, 0.060, 0.048))
	rise = g.add(g.mul(0.6, fibre), g.mul(0.5, long_), g.mul(-0.5, knot))
	mat = g.finish(colour, g.add(0.84, g.mul(0.09, fibre)), 0.0, g.add(0.12, g.mul(0.88, near)), g.bumped(rise, 0.0030, 0.003), 1.0, g.level(-0.034, 0.005))
	nail = Tile("nail", side, side)
	nail_mat = nail.finish(nail.mix(nail.noise(60, 3.0), (0.10, 0.085, 0.075), (0.27, 0.15, 0.09)), 0.80, 0.25, 1.0, None, 1.0, 0.95)
	pitch = side / 16
	pieces = [piece(box((side + 1.0, side + 1.0, 0.004), at(side / 2, side / 2, -0.034)), mat, (0.2, 0.2, 0.2))]
	for i in range(16):
		tone = [rng.random() for _ in range(3)]
		joint = rng.random() * side if i % 3 == 0 else None
		z, lean, wide = rng.uniform(-0.0030, 0.0015), rng.uniform(-1.3, 1.3), 0.0965 + rng.uniform(-0.002, 0.002)
		for k in (-1, 0, 1):
			x = (i + 0.5 + k * 16) * pitch
			if not -0.2 < x < side + 0.2:
				continue
			for turn in (-1, 0, 1):
				if joint is None:
					if turn == 0:
						pieces.append(piece(box((wide, side + 0.8, 0.022), at(x, side / 2, z - 0.011, ry=lean), 0.0035), mat, tone))
				else:
					pieces.append(piece(box((wide, side - 0.004, 0.022), at(x, joint + side / 2 + turn * side, z - 0.011, ry=lean), 0.0035), mat, tone))
			for y in (0.25, 0.75):
				pieces.append(piece(t.lathe([(0.0, -0.002), (0.0042, -0.002), (0.0036, 0.0008), (0.0, 0.0014)], 10, at(x + (0.5 - tone[0]) * 0.012, side * y, z)), nail_mat, tone))
	return side, side, pieces, dict(mean=(0.066, 0.043, 0.0285))


def wet_brick():
	side = 1.25
	g = Tile("brick", side, side)
	rng = random.Random(1980)
	broad, patch, fine = g.noise(3, 4.0), g.noise(17, 5.0, 0.6), g.noise(150, 3.0, 0.6)
	near, arris = g.ao(0.018, 10), g.edge(0.004)[0]
	low = g.level(-0.013, 0.004)
	clay = g.mix(g.tone(0), (0.36, 0.150, 0.105), (0.47, 0.215, 0.145))
	clay = g.mix(g.step(g.tone(1), 0.80, 0.92), clay, (0.27, 0.145, 0.130))
	clay = g.shade(clay, g.add(0.70, g.mul(0.32, patch), g.mul(0.30, fine)))
	clay = g.mix(g.mul(0.42, g.mul(arris, g.step(patch, 0.40, 0.60))), clay, (0.54, 0.33, 0.25))
	clay = g.mix(g.mul(0.22, g.step(g.noise(9, 5.0, 0.6, 4.0), 0.58, 0.72)), clay, (0.50, 0.46, 0.42))
	# Rain stands in the joints and in the lower corner of the field.
	pool = g.step(g.add(low, g.mul(0.75, broad)), 1.18, 0.98)
	damp = g.step(g.add(low, g.mul(0.95, broad)), 1.50, 1.12)
	clay = g.shade(clay, g.add(1.0, g.mul(-0.30, damp), g.mul(-0.16, pool)))
	rough = g.blend(pool, g.blend(damp, g.add(0.80, g.mul(0.10, fine)), 0.46), 0.27)
	grit = g.add(g.mul(0.35, patch), g.mul(0.65, fine))
	brick = g.finish(clay, rough, 0.0, g.add(0.10, g.mul(0.90, near)), g.bumped(grit, 0.0013, 0.0045), 1.0, low)
	s = Tile("sand", side, side)
	grain = s.noise(210, 3.0, 0.7)
	bed = s.mix(grain, (0.115, 0.100, 0.085), (0.25, 0.22, 0.185))
	bed = s.mix(s.mul(0.55, s.step(s.noise(11, 4.0), 0.56, 0.68)), bed, (0.12, 0.15, 0.075))
	sand = s.finish(bed, s.blend(s.step(s.noise(3, 4.0), 0.62, 0.42), 0.86, 0.36), 0.0, s.add(0.10, s.mul(0.90, s.ao(0.018, 10))), s.bumped(grain, 0.0022), 1.0, s.level(-0.013, 0.004))
	pieces = [skin(-0.0095 + 0.0022 * fbm((40, 40), 7, 3), side, side, sand, 320, 20)]
	cols, rows = 6, 12
	looks = [[[rng.random() for _ in range(6)] for _ in range(cols)] for _ in range(rows)]
	for r in range(-1, rows + 1):
		for c in range(-1, cols + 1):
			a = looks[r % rows][c % cols]
			x, y = (c + 0.5 + (0.5 if r % 2 else 0.0)) * side / cols, (r + 0.5) * side / rows
			shape = box((side / cols - 0.0085 - a[5] * 0.002, side / rows - 0.0085, 0.05), at(x + (a[3] - 0.5) * 0.002, y, -0.025 + (a[3] - 0.6) * 0.0045, rx=(a[4] - 0.5) * 2.4, ry=(a[5] - 0.5) * 1.3, rz=(a[1] - 0.5) * 1.0), 0.0035 + a[2] * 0.0022)
			pieces.append(piece(shape, brick, a[:3]))
	return side, side, pieces, dict(mean=(0.078, 0.034, 0.024))


def sage_siding():
	side = 1.0 / 0.42
	g = Tile("siding", side, side)
	broad, patch, fibre = g.noise(4, 5.0), g.noise(24, 5.0, 0.62), g.noise((8, 230), 4.0, 0.6)
	drip = g.noise((90, 3), 3.0)
	near, arris = g.ao(0.045, 10), g.edge(0.004)[0]
	paint = g.mix(g.tone(0), (0.285, 0.350, 0.285), (0.325, 0.385, 0.315))
	paint = g.shade(paint, g.add(0.50, g.mul(0.40, broad), g.mul(0.34, patch), g.mul(0.26, fibre)))
	paint = g.mix(g.mul(0.30, g.step(drip, 0.54, 0.74)), paint, (0.20, 0.225, 0.180))
	bare = g.step(g.add(g.mul(0.46, arris), g.mul(0.66, patch), g.mul(0.24, fibre)), 0.655, 0.700)
	paint = g.mix(bare, paint, g.mix(fibre, (0.225, 0.205, 0.175), (0.40, 0.365, 0.31)))
	paint = g.mix(g.mul(0.80, g.step(near, 0.80, 0.20)), paint, (0.070, 0.075, 0.060))
	rise = g.add(g.mul(0.45, fibre), g.mul(-0.55, bare))
	mat = g.finish(paint, g.add(0.80, g.mul(0.08, patch), g.mul(0.05, bare)), 0.0, g.add(0.12, g.mul(0.88, near)), g.bumped(rise, 0.0016, 0.003), 1.0, g.level(-0.026, 0.006))
	pieces, rows = [], 12
	step = side / rows  # laps start half a row in, so no board edge lies on the border of the tile
	for r in range(-1, rows + 1):
		row = random.Random(r % rows)
		joint, tones = row.random() * side, [[row.random() for _ in range(3)] for _ in range(2)]
		lift = row.uniform(-0.001, 0.0015)
		for half in range(-2, 4):
			x0 = joint + half * side / 2
			lap = t.prism([(0.0, 0.0 + lift), (0.0, -0.016), (step + 0.02, -0.030), (step + 0.02, -0.016)], side / 2 - 0.003, at(x0, (r + 0.5) * step, 0.0), 0.0022)
			pieces.append(piece(lap, mat, tones[half % 2]))
	return side, side, pieces, dict(mean=(0.0195, 0.0275, 0.0190))


def cream_plaster():
	side = 1.0 / 0.38
	broad, trowel, fine = fbm((3, 3), 11, 5), fbm((9, 14), 12, 4), fbm((96, 96), 13, 3)
	warp = 0.035 * fbm((5, 5), 14, 5)
	where = ramp(fbm((3, 2), 15, 3), 0.02, 0.38)
	seam = ramp(cracks(5, 16, warp), 0.020, 0.004) * where
	lost = ramp(fbm((4, 4), 17, 5) + 0.10 * fbm((40, 40), 18, 3), 0.60, 0.635)
	height = 0.0022 * broad + 0.0010 * trowel + 0.00035 * fine - 0.0030 * seam - 0.0042 * lost + 0.0008 * lost * fbm((70, 70), 19, 3)
	g = Tile("plaster", side, side)
	marks = g.node("ShaderNodeSeparateColor", Color=g.picture(np.stack([seam, lost, ramp(broad, -0.7, 0.7)], -1))).outputs
	drip, patch = g.noise((70, 3), 3.0), g.noise(22, 5.0, 0.62)
	near = g.ao(0.02, 10)
	wash = g.shade((0.545, 0.520, 0.455), g.add(0.78, g.mul(0.20, marks[2]), g.mul(0.16, patch), g.mul(0.08, g.crest())))
	wash = g.mix(g.mul(0.34, g.step(drip, 0.52, 0.76)), wash, (0.375, 0.345, 0.285))
	wash = g.mix(marks[1], wash, g.mix(patch, (0.33, 0.31, 0.28), (0.43, 0.41, 0.375)))
	wash = g.mix(g.mul(0.80, marks[0]), wash, (0.16, 0.145, 0.125))
	wash = g.mix(g.mul(0.60, g.step(near, 0.90, 0.40)), wash, (0.20, 0.18, 0.15))
	mat = g.finish(wash, g.add(0.84, g.mul(0.09, patch)), 0.0, g.add(0.15, g.mul(0.85, near)), g.bumped(g.noise(260, 3.0, 0.7), 0.0008), 1.0, g.level(-0.009, 0.005))
	return side, side, [skin(height, side, side, mat)], dict(mean=(0.190, 0.176, 0.148))


def birch_bark():
	wide, tall = 0.911, 1.0 / 0.34
	rng = np.random.default_rng(1955)
	broad, warp = fbm((2, 5), 21, 5), fbm((3, 9), 22, 5)
	wrinkle = fbm((3, 110), 23, 3)
	dash = np.zeros((SIZE, SIZE), np.float32)
	for _ in range(620):
		du, dv = wrapped(rng.random() * wide, rng.random() * tall, wide, tall)
		long_, high = rng.uniform(0.006, 0.030) * (2.0 if rng.random() < 0.10 else 1.0), rng.uniform(0.0028, 0.0060)
		dash = np.maximum(dash, ramp(1.0 - np.hypot(du / long_, dv / high), 0.0, 0.45) * rng.uniform(0.55, 1.0))
	# Old wounds: black chevrons under lost limbs, split into a deep crust.
	scar = np.full((SIZE, SIZE), -9.0, np.float32)
	for k in range(9):
		du, dv = wrapped(rng.random() * wide, (k + rng.random() * 0.8) / 9 * tall, wide, tall)
		half, high = rng.uniform(0.09, 0.24), rng.uniform(0.05, 0.13)
		arch = dv + 0.42 * np.abs(du)
		scar = np.maximum(scar, 1.0 - np.sqrt((du / half) ** 2 + (arch / high) ** 2))
	scar = ramp(scar + 0.34 * warp + 0.18 * fbm((14, 30), 24, 4), 0.10, 0.30)
	crust = np.abs(fbm((12, 26), 25, 5))
	# Papery flaps that have let go along their lower lip.
	flap, under = np.zeros((SIZE, SIZE), np.float32), np.zeros((SIZE, SIZE), np.float32)
	for _ in range(46):
		du, dv = wrapped(rng.random() * wide, rng.random() * tall, wide, tall)
		half, high = rng.uniform(0.05, 0.17), rng.uniform(0.008, 0.022)
		taper = np.clip(1.0 - (du / half) ** 2, 0.0, 1.0) * high
		lip = dv + 0.010 * warp
		flap = np.maximum(flap, np.where((lip > 0) & (lip < taper), 1.0 - lip / np.maximum(taper, 1e-5), 0.0))
		under = np.maximum(under, np.where((lip <= 0) & (lip > -taper * 0.75), 1.0, 0.0))
	flap, under = flap * (1 - scar), under * (1 - scar)
	height = 0.0022 * broad + 0.00055 * wrinkle + 0.0010 * dash + 0.0034 * flap - 0.0012 * under + scar * (0.0010 + 0.0100 * (crust - 0.35))
	g = Tile("birch", wide, tall)
	marks = g.node("ShaderNodeSeparateColor", Color=g.picture(np.stack([dash * (1 - scar), scar, under], -1))).outputs
	more = g.node("ShaderNodeSeparateColor", Color=g.picture(np.stack([ramp(broad, -0.6, 0.6), ramp(crust, 0.05, 0.60), flap], -1))).outputs
	near = g.ao(0.016, 10)
	paper = g.mix(more[0], (0.455, 0.440, 0.415), (0.585, 0.570, 0.540))
	paper = g.shade(paper, g.add(0.82, g.mul(0.22, g.noise((5, 60), 4.0, 0.6)), g.mul(0.12, g.crest())))
	paper = g.mix(g.mul(0.30, g.step(g.noise((7, 16), 5.0), 0.52, 0.68)), paper, (0.325, 0.320, 0.290))
	paper = g.mix(g.mul(0.85, marks[2]), paper, (0.420, 0.300, 0.215))
	paper = g.mix(g.mul(0.86, marks[0]), paper, (0.155, 0.125, 0.105))
	paper = g.mix(marks[1], paper, g.mix(more[1], (0.070, 0.062, 0.057), (0.250, 0.230, 0.210)))
	paper = g.mix(g.mul(0.60, g.step(near, 0.85, 0.35)), paper, (0.10, 0.085, 0.075))
	mat = g.finish(paper, g.add(0.82, g.mul(0.12, marks[1]), g.mul(0.04, marks[0])), 0.0, g.add(0.15, g.mul(0.85, near)), g.bumped(g.noise((60, 240), 3.0, 0.6), 0.0005), 1.0, g.level(-0.009, 0.008))
	return wide, tall, [skin(height, wide, tall, mat)], dict(mean=(0.0550, 0.0512, 0.0450))


def alder_bark():
	wide, tall = 1.162, 1.0 / 0.34
	warp = fbm((3, 4), 31, 5)
	u = (np.arange(SIZE)[None, :] + (warp * 34).astype(int)) % SIZE
	rows = np.arange(SIZE)[:, None]
	ridge = (1.0 - np.abs(fbm((13, 9), 32, 4, 0.55)) * 1.9)[rows, u]
	cross = (1.0 - np.abs(fbm((9, 34), 33, 3)) * 2.2)[rows, u]
	plate = np.clip(ridge, 0, 1) ** 1.6
	furrow = ramp(plate, 0.62, 0.93)
	height = -0.0105 * furrow - 0.0032 * np.clip(cross, 0, 1) ** 4 * (1 - furrow) + 0.0016 * fbm((30, 60), 34, 4)
	g = Tile("alder", wide, tall)
	marks = g.node("ShaderNodeSeparateColor", Color=g.picture(np.stack([furrow, ramp(warp, -0.6, 0.6), ramp(fbm((8, 14), 35, 5), 0.30, 0.52) * (1 - furrow)], -1))).outputs
	fine, near = g.noise((90, 120), 4.0, 0.65), g.ao(0.022, 10)
	bark = g.shade(g.mix(marks[1], (0.265, 0.235, 0.195), (0.335, 0.305, 0.260)), g.add(0.62, g.mul(0.46, fine), g.mul(0.20, g.crest())))
	bark = g.mix(g.mul(0.46, marks[2]), bark, g.mix(fine, (0.36, 0.385, 0.325), (0.47, 0.48, 0.42)))
	bark = g.mix(g.mul(0.72, marks[0]), bark, (0.105, 0.085, 0.066))
	bark = g.mix(g.mul(0.70, g.step(near, 0.82, 0.25)), bark, (0.060, 0.050, 0.042))
	mat = g.finish(bark, g.add(0.86, g.mul(0.08, fine)), 0.0, g.add(0.12, g.mul(0.88, near)), g.bumped(fine, 0.0016), 1.0, g.level(-0.016, 0.004))
	return wide, tall, [skin(height, wide, tall, mat)], dict(mean=(0.034, 0.0285, 0.0215))


def metal_sheet(name, scale, dent, pore, seeds, chip_at):
	side = 1.0 / scale
	edge = fbm((7, 7), seeds, 6, 0.58) + 0.22 * fbm((64, 64), seeds + 1, 3)
	chip = ramp(edge, chip_at, chip_at + 0.018)
	core = ramp(edge, chip_at + 0.045, chip_at + 0.13)
	height = dent * fbm((3, 3), seeds + 2, 3) + pore * fbm((150, 150), seeds + 3, 2) - 0.0011 * chip + 0.0009 * core * (0.4 + fbm((80, 80), seeds + 4, 3))
	g = Tile(name, side, side)
	marks = g.node("ShaderNodeSeparateColor", Color=g.picture(np.stack([chip, core, ramp(edge, chip_at - 0.22, chip_at + 0.01)], -1))).outputs
	return side, height, g, marks


def red_enamel_metal():
	side, height, g, marks = metal_sheet("enamel_sheet", 0.62, 0.0030, 0.00006, 41, 0.50)
	broad, patch, near = g.noise(4, 5.0), g.noise(28, 5.0, 0.62), g.ao(0.01, 8)
	drip = g.noise((80, 3), 3.0)
	paint = g.shade((0.420, 0.110, 0.095), g.add(0.72, g.mul(0.30, broad), g.mul(0.20, patch)))
	paint = g.mix(g.mul(0.26, g.step(broad, 0.44, 0.70)), paint, (0.46, 0.27, 0.23))
	paint = g.mix(g.mul(0.42, marks[2]), paint, (0.235, 0.105, 0.060))
	paint = g.mix(g.mul(0.30, g.step(drip, 0.56, 0.76)), paint, (0.19, 0.075, 0.055))
	paint = g.mix(marks[0], paint, (0.36, 0.33, 0.295))
	paint = g.mix(marks[1], paint, g.mix(patch, (0.165, 0.085, 0.050), t.RUST))
	rough = g.blend(marks[0], g.add(0.36, g.mul(0.16, patch), g.mul(0.10, broad)), 0.86)
	mat = g.finish(paint, rough, g.mul(0.22, g.flip(marks[0])), g.add(0.30, g.mul(0.70, near)), g.bumped(g.noise(170, 3.0), 0.0002), 1.0, 0.5)
	return side, side, [skin(height, side, side, mat, 512, 24)], dict(mean=(0.120, 0.0165, 0.0135))


def cast_iron():
	side, height, g, marks = metal_sheet("iron_sheet", 0.68, 0.0016, 0.00030, 51, 0.62)
	broad, patch, fine, near = g.noise(4, 5.0), g.noise(26, 5.0, 0.62), g.noise(150, 3.0, 0.65), g.ao(0.008, 8)
	iron = g.shade(g.mix(broad, (0.165, 0.172, 0.182), (0.205, 0.208, 0.212)), g.add(0.30, g.mul(0.60, patch), g.mul(0.80, fine)))
	iron = g.mix(g.mul(0.34, g.step(patch, 0.54, 0.70)), iron, (0.235, 0.165, 0.120))
	iron = g.mix(g.mul(0.35, marks[2]), iron, (0.155, 0.100, 0.070))
	iron = g.mix(marks[1], iron, g.mix(patch, (0.155, 0.085, 0.052), (0.30, 0.165, 0.095)))
	mat = g.finish(iron, g.blend(marks[1], g.add(0.54, g.mul(0.16, patch)), 0.90), g.mul(0.62, g.flip(g.math("MAXIMUM", marks[1], g.mul(0.6, marks[2])))),
		g.add(0.30, g.mul(0.70, near)), g.bumped(fine, 0.0006), 1.0, 0.5)
	return side, side, [skin(height, side, side, mat, 512, 24)], dict(mean=(0.0215, 0.0215, 0.0225))


def sole(along, across, left):
	"""Outline and lugs of an army boot, 0.30 m long. `along` runs to the toe. Returns (inside 0..1, lug 0..1)."""
	k = np.clip((along + 0.15) / 0.30, 0.0, 1.0)
	bow = (0.010 if left else -0.010) * np.sin(k * math.pi)
	wide = 0.036 + 0.017 * ramp(k, 0.36, 0.72) - 0.006 * np.exp(-((k - 0.36) / 0.10) ** 2)
	ends = np.sqrt(np.clip(1.0 - np.clip(np.abs(k - 0.5) * 2 - 0.70, 0, 1) ** 2 / 0.09, 0.0, 1.0))
	gap = wide * ends - np.abs(across - bow)
	inside = ramp(gap, -0.001, 0.0035) * (np.abs(along) < 0.151)
	bar = ramp(np.abs(((along + 0.55 * np.abs(across - bow)) / 0.0235) % 1.0 - 0.5), 0.17, 0.25)
	border = ramp(np.abs((along / 0.0180) % 1.0 - 0.5), 0.13, 0.20)
	lug = np.where(gap < 0.013, border, bar) * ramp(np.abs(gap - 0.013), 0.0010, 0.0026)
	return inside, lug * (np.abs(k - 0.34) > 0.028)


def mud_threshold():
	"""Trodden mud before a door: one sheet with real prints pressed into it and a ragged, clean edge."""
	wide, tall = 2.30, 1.80
	u = (np.arange(SIZE) + 0.5) / SIZE * wide - wide / 2
	v = (np.arange(SIZE) + 0.5) / SIZE * tall - tall / 2
	u, v = np.meshgrid(u, v)
	clod, soft, fine = fbm((7, 6), 61, 5), fbm((3, 3), 62, 4), fbm((60, 48), 63, 3)
	crumb = fbm((22, 17), 67, 4)
	height = 0.0100 * clod + 0.0060 * soft + 0.0042 * crumb + 0.0020 * fine
	tread = np.zeros_like(height)
	steps = [(-0.62, -0.52, 8, 1), (-0.40, -0.24, 4, 0), (-0.56, 0.08, 12, 1), (-0.33, 0.40, 6, 0), (0.52, 0.50, 186, 1), (0.33, 0.20, 176, 0), (0.55, -0.10, 190, 1), (0.36, -0.42, 183, 0), (-0.02, -0.50, -22, 1), (0.05, 0.05, 30, 0), (0.80, 0.18, 214, 0), (-0.86, 0.28, -30, 1)]
	for x, y, turn, left in steps:
		a = math.radians(turn)
		along, across = (u - x) * math.sin(a) + (v - y) * math.cos(a), (u - x) * math.cos(a) - (v - y) * math.sin(a)
		inside, lug = sole(along, across, left)
		rim = np.exp(-((np.hypot(np.maximum(np.abs(along) - 0.135, 0) * 1.0, np.maximum(np.abs(across) - 0.044, 0)) - 0.012) / 0.012) ** 2) * (1 - inside)
		floor = -0.0130 + 0.0085 * (1 - lug) * ramp(crumb, -0.95, -0.25) + 0.0030 * crumb + 0.0016 * fine
		height = height * (1 - inside) + floor * inside + 0.0055 * rim * ramp(crumb, -0.45, 0.45)
		tread = np.maximum(tread, inside)
	away = np.hypot(u / (wide * 0.455), v / (tall * 0.455))
	rag = away + 0.20 * fbm((5, 5), 64, 4) + 0.055 * fbm((22, 18), 65, 3)
	cover = ramp(rag, 0.93, 0.74) * 0.96
	drops = ramp(fbm((26, 20), 66, 3), 0.42, 0.50) * ramp(away + 0.12 * soft, 1.02, 0.80)
	cover = np.maximum(cover, drops * 0.80) * ramp(np.maximum(np.abs(u) / (wide / 2), np.abs(v) / (tall / 2)), 0.995, 0.93)
	height -= 0.010 * (1 - cover)
	g = Tile("mud", wide, tall)
	marks = g.node("ShaderNodeSeparateColor", Color=g.picture(np.stack([cover, tread, ramp(clod, -0.6, 0.6)], -1))).outputs
	near, wide_ = g.ao(0.020, 12), g.ao(0.070, 12)
	low = g.level(-0.014, 0.016)
	mud = g.mix(low, (0.255, 0.195, 0.145), (0.475, 0.390, 0.300))
	mud = g.shade(mud, g.add(0.84, g.mul(0.20, g.noise(26, 4.0)), g.mul(0.12, g.crest())))
	mud = g.mix(g.mul(0.62, g.step(low, 0.30, 0.02)), mud, (0.130, 0.105, 0.088))
	mud = g.shade(mud, g.mul(g.add(0.30, g.mul(0.70, near)), g.add(0.45, g.mul(0.55, wide_))))
	mat = g.finish(mud, 0.9, 0.0, near, None, marks[0], low)
	return wide, tall, [skin(height.astype(np.float32), wide, tall, mat, 900, 10)], dict(decal=True)


SETS = {f.__name__: f for f in (wood_slats, wet_brick, sage_siding, cream_plaster, birch_bark, alder_bark, red_enamel_metal, cast_iron, mud_threshold)}
WITH_HEIGHT = ("wet_brick", "birch_bark", "alder_bark")  # the sets the game draws with parallax
WITH_ROUGH = ("sage_siding", "cream_plaster")  # skyline.gd reads this map by itself


def seam(picture):
	"""The step across the border against the step inside: 1.0 is a perfect tile."""
	def jump(axis):
		a = np.moveaxis(picture, axis, 0)
		return np.abs(a[0] - a[-1]).mean() / max(np.abs(a[1:] - a[:-1]).mean(), 1e-6)
	return jump(0), jump(1)


def main():
	stage, only = t.option("stage", "final"), t.option("only")
	size = SIZE if stage == "final" else SIZE // 2
	folder = t.TEXTURES if stage == "final" else os.path.join(t.ROOT, ".qa_logs", "c56")
	for name in only.split(",") if only else SETS:
		scene = t.reset(8 if stage == "final" else 5)
		t.GRAPHS.clear()
		wide, tall, pieces, how = SETS[name]()
		kit = t.Kit(name)
		kit.high = pieces
		kit.body = t.to_object(box((wide, tall, 0.0001), at(wide / 2, tall / 2)), name, [bpy.data.materials.new("tile")])
		mesh = kit.body.data
		layer = mesh.uv_layers.new(name="UVMap")
		for p in mesh.polygons:
			for i in p.loop_indices:
				spot = mesh.vertices[mesh.loops[i].vertex_index].co
				# Only the upper face takes part in the bake; the others lie outside the picture.
				layer.data[i].uv = (spot.x / wide, spot.y / tall) if p.normal.z > 0.5 else (3.0, 3.0)
		decal = how.get("decal", False)
		channels = ["albedo"] if decal else ["albedo", "orm", "normal"] + (["height"] if name in WITH_HEIGHT else [])
		maps = kit.bake(size, 0.05, channels, decal, False)
		albedo = maps["albedo"][..., :3]
		if decal:
			t.save(os.path.join(folder, "photo_decal_%s.webp" % name), t.encode(albedo), maps["cover"][..., 0], 90)
			continue
		albedo = albedo * (np.array(how["mean"], np.float32) / albedo.reshape(-1, 3).mean(0))
		orm, normal = maps["orm"][..., :3], maps["normal"][..., :3]
		stem = os.path.join(folder, "photo_" + name)
		t.save(stem + "_albedo.webp", t.encode(albedo), quality=90)
		t.save(stem + "_normal.webp", normal, quality=92)
		t.save(stem + "_orm.webp", orm, quality=88)
		if name in WITH_HEIGHT:
			t.save(stem + "_height.webp", maps["height"][..., :3], quality=90)
		if name in WITH_ROUGH:
			t.save(stem + "_rough.webp", np.repeat(orm[..., 1:2], 3, -1), quality=88)
		print("SET %s mean=%s orm=%s seam=%s normal_z=%.3f" % (name, np.round(albedo.reshape(-1, 3).mean(0), 4), np.round(orm.reshape(-1, 3).mean(0), 2),
			np.round(seam(albedo) + seam(normal), 2), normal[..., 2].mean()), flush=True)
		assert max(seam(albedo) + seam(normal)) < 1.6, "the tile shows its border"
	del scene


main()
