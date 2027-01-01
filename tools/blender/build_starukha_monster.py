"""Sculpts, rigs and bakes the Starukha, the legless old woman who crawls on her hands. Original work of this project.

blender --background --factory-startup --threads 4 --python tools/blender/build_starukha_monster.py -- [--stage shape|draft|final]

shape: the sculpt and the game mesh, checked and photographed into .qa_logs/c57, no bake. draft: a half-size bake into
.qa_logs/c57. final: assets/models/monsters/starukha.glb and the three maps.

The high-poly pieces (face, arms, eyes, shawl, housecoat) are signed distance fields turned into skins by OpenVDB and then
creased vertex by vertex. The game mesh is the union of the same pieces, cut off at the ground and thinned out, so it is
closed by construction. She faces +Y here, which the glTF exporter turns into Godot's -Z. Metres, +Z up, ground at 0.
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy  # noqa: E402
import numpy as np  # noqa: E402
import openvdb  # noqa: E402
import tls_bake as t  # noqa: E402
from mathutils import Vector  # noqa: E402

BUDGET = 3200
SIZE = 1024
SHARES = (("all", 26000), ("face", 800), ("hand_r", 340), ("hand_l", 340), ("arms", 300), ("cloth", 1620))  # triangles, pass by pass
GAME_LIGHT = 0.27  # the districts are lit for very dark surfaces, see build_hero_1980s.py
MODELS = os.path.join(t.ROOT, "assets", "models", "monsters")
DRAFTS = os.path.join(t.ROOT, ".qa_logs", "c57")

# The joints of the bind pose: hunched over, both hands planted in front of her.
ROOT = (0.0, -0.20, 0.0)
PELVIS, SPINE, CHEST = (0.0, -0.24, 0.16), (0.0, -0.09, 0.34), (0.0, 0.07, 0.51)
NECK, HEAD = (0.0, 0.245, 0.585), (0.0, 0.335, 0.600)
SKULL = np.array((0.0, 0.400, 0.622), np.float32)  # the middle of the head
NOD = math.radians(-9.0)
SHOULDER, ELBOW, WRIST, TIPS = (0.165, 0.130, 0.555), (0.350, 0.140, 0.420), (0.235, 0.480, 0.082), (0.215, 0.650, 0.020)
HEM = (0.0, -0.30, 0.0)
HIP, STUMP = (0.080, -0.190, 0.115), (0.104, 0.080, 0.057)  # taken off high: a hand's breadth shows from under the gown


# ---------------------------------------------------------------- distance fields

class Field:
	"""A block of space sampled on a regular grid; every shape is a signed distance over it, in metres."""

	def __init__(self, low, high, cell):
		self.low, self.cell = np.array(low, np.float32), cell
		axes = [np.arange(int(math.ceil((b - a) / cell)) + 1, dtype=np.float32) * cell + a for a, b in zip(low, high)]
		self.x, self.y, self.z = axes[0][:, None, None], axes[1][None, :, None], axes[2][None, None, :]

	def ball(self, c, r):
		return np.sqrt((self.x - c[0]) ** 2 + (self.y - c[1]) ** 2 + (self.z - c[2]) ** 2) - r

	def egg(self, c, r, x=None, y=None, z=None):
		x, y, z = self.x if x is None else x, self.y if y is None else y, self.z if z is None else z
		near = np.sqrt(((x - c[0]) / r[0]) ** 2 + ((y - c[1]) / r[1]) ** 2 + ((z - c[2]) / r[2]) ** 2)
		slope = np.sqrt(((x - c[0]) / r[0] ** 2) ** 2 + ((y - c[1]) / r[1] ** 2) ** 2 + ((z - c[2]) / r[2] ** 2) ** 2)
		return near * (near - 1.0) / np.maximum(slope, 1e-5)

	def bone(self, a, b, ra, rb):
		"""A capsule whose radius runs from ra to rb."""
		ab = [q - p for p, q in zip(a, b)]
		k = np.clip(((self.x - a[0]) * ab[0] + (self.y - a[1]) * ab[1] + (self.z - a[2]) * ab[2]) / max(sum(v * v for v in ab), 1e-9), 0.0, 1.0)
		return np.sqrt((self.x - a[0] - k * ab[0]) ** 2 + (self.y - a[1] - k * ab[1]) ** 2 + (self.z - a[2] - k * ab[2]) ** 2) - (ra + (rb - ra) * k)

	def skin(self, d):
		"""The surface d = 0 as points and quads that turn outward."""
		wide = self.cell * 3.0
		grid = openvdb.FloatGrid(wide)
		grid.copyFromArray(np.clip(d, -wide, wide).astype(np.float32))
		grid.transform = openvdb.createLinearTransform(self.cell)
		points, quads = grid.convertToQuads(0.0)
		points, quads = points.astype(np.float32) + self.low, quads.astype(np.int64)
		a, b, c = (points[quads[:, i]] for i in range(3))
		if (np.cross(a, b) * c).sum() < 0.0:
			quads = quads[:, ::-1]
		return points, quads


def join(a, b, k=0.0):
	if k <= 0.0:
		return np.minimum(a, b)
	h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return b * (1.0 - h) + a * h - k * h * (1.0 - h)


def cut(a, b, k=0.0):
	return -join(-a, b, k)


def ramp(x, low, high):
	k = np.clip((x - low) / (high - low), 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)


def noise(p, seed=0):
	"""Gradient noise at points (n, 3), one cell per unit, about -1..1."""
	rng = np.random.default_rng(seed + 77)
	lean = rng.normal(size=(512, 3)).astype(np.float32)
	lean /= np.linalg.norm(lean, axis=1, keepdims=True)
	order = np.tile(rng.permutation(512), 3)
	cell = np.floor(p).astype(np.int64)
	f = (p - cell).astype(np.float32)
	cell &= 511
	w = f ** 3 * (f * (f * 6 - 15) + 10)
	total = np.zeros(len(p), np.float32)
	for i in (0, 1):
		for j in (0, 1):
			for k in (0, 1):
				g = lean[order[order[order[cell[:, 0] + i] + cell[:, 1] + j] + cell[:, 2] + k] & 511]
				share = np.abs(1 - i - w[:, 0]) * np.abs(1 - j - w[:, 1]) * np.abs(1 - k - w[:, 2])
				total += share * (g[:, 0] * (f[:, 0] - i) + g[:, 1] * (f[:, 1] - j) + g[:, 2] * (f[:, 2] - k))
	return total * 1.55


def fbm(p, seed=0, octaves=4, gain=0.5):
	return sum(noise(p * 2.0 ** i, seed + i) * gain ** i for i in range(octaves))


def folds(p, seed, sharp=1.6):
	"""Rounded ridges with narrow valleys, 0..1: cloth that hangs."""
	return np.clip(1.0 - np.abs(noise(p, seed)) * 1.5, 0.0, 1.0) ** sharp


def normals(points, quads):
	face = np.cross(points[quads[:, 2]] - points[quads[:, 0]], points[quads[:, 3]] - points[quads[:, 1]])
	out = np.zeros_like(points)
	for i in range(4):
		for axis in range(3):
			out[:, axis] += np.bincount(quads[:, i], face[:, axis], len(points)).astype(np.float32)
	return out / np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)


def creased(points, quads, height):
	"""Move the skin along its normals, never through the ground it lies on."""
	n = normals(points, quads)
	moved = points + n * height[:, None]
	floor = points[:, 2] < 0.004
	moved[floor] = points[floor]
	moved[:, 2] = np.maximum(moved[:, 2], 0.0)
	return moved


# ---------------------------------------------------------------- the sculpt

def turned(p):
	"""World points in the frame of her face: +y out of the face, +z to the crown."""
	q = p - SKULL
	c, s = math.cos(NOD), math.sin(NOD)
	return np.stack([q[:, 0], q[:, 1] * c + q[:, 2] * s, -q[:, 1] * s + q[:, 2] * c], -1)


def head_shapes():
	f = Field((-0.125, 0.155, 0.440), (0.125, 0.560, 0.770), 0.0016)
	c, s = math.cos(NOD), math.sin(NOD)
	wy, wz = f.y - SKULL[1], f.z - SKULL[2]
	world = f.x, f.y, f.z
	f.x, f.y, f.z = f.x, wy * c + wz * s, -wy * s + wz * c
	d = f.egg((0, -0.012, 0.036), (0.072, 0.092, 0.080))
	d = join(d, f.egg((0, 0.028, -0.034), (0.053, 0.060, 0.082)), 0.030)
	for side in (-1, 1):
		d = join(d, f.ball((side * 0.045, 0.053, -0.014), 0.017), 0.020)
		d = join(d, f.bone((side * 0.050, 0.026, -0.060), (side * 0.016, 0.066, -0.098), 0.012, 0.013), 0.018)
	d = join(d, f.ball((0.002, 0.074, -0.108), 0.0165), 0.018)
	d = join(d, f.bone((-0.041, 0.071, 0.030), (0.041, 0.071, 0.030), 0.011, 0.011), 0.014)
	for side in (-1, 1):
		d = cut(d, f.egg((side * 0.0305, 0.093, 0.005), (0.0240, 0.034, 0.0190)), 0.012)
		d = cut(d, f.egg((side * 0.061, 0.058, -0.056), (0.022, 0.034, 0.030)), 0.022)
		d = cut(d, f.egg((side * 0.076, 0.030, 0.040), (0.018, 0.030, 0.026)), 0.020)
	# A long hooked nose, a little off the middle as if it had been broken once.
	d = join(d, f.bone((0.0, 0.080, 0.020), (0.003, 0.113, -0.022), 0.0075, 0.0098), 0.010)
	d = join(d, f.bone((0.003, 0.113, -0.022), (0.004, 0.110, -0.040), 0.0100, 0.0066), 0.006)
	for side in (-1, 1):
		d = join(d, f.ball((side * 0.0118 + 0.003, 0.096, -0.034), 0.0074), 0.006)
	# No teeth left: the mouth has sunk in and hangs open on one side.
	d = cut(d, f.egg((0.0, 0.104, -0.068), (0.036, 0.022, 0.018)), 0.014)
	d = join(d, f.bone((-0.021, 0.073, -0.0625), (0.021, 0.073, -0.0615), 0.0052, 0.0052), 0.007)
	d = join(d, f.bone((-0.019, 0.072, -0.0850), (0.019, 0.072, -0.0830), 0.0062, 0.0062), 0.007)
	gape = f.egg((0.003, 0.074, 0.0), (0.0200, 0.034, 0.0092), z=f.z + 0.0735 + f.x * 0.10)
	d = cut(d, gape, 0.004)
	for side in (-1, 1):  # heavy upper lids
		lid = np.maximum(f.ball((side * 0.0305, 0.0655, 0.0040), 0.0152), -(f.z - 0.0108 + side * f.x * 0.20))
		d = join(d, lid, 0.004)
		d = join(d, f.bone((side * 0.020, 0.0775, -0.0085), (side * 0.042, 0.0730, -0.0070), 0.0032, 0.0028), 0.006)
	f.x, f.y, f.z = world
	d = join(d, f.bone((0, 0.350, 0.585), (0, 0.190, 0.555), 0.043, 0.055), 0.030)
	for side in (-1, 1):
		d = join(d, f.bone((side * 0.040, 0.375, 0.575), (side * 0.018, 0.255, 0.490), 0.0075, 0.0070), 0.012)
	p, q = f.skin(d)
	# Wrinkles, in the frame of the face.
	h = turned(p)
	x, y, z = h[:, 0], h[:, 1], h[:, 2]
	side = np.abs(x)
	front = ramp(y, 0.015, 0.055)
	wob = noise(h * 42.0, 3)
	deep = np.zeros(len(p), np.float32)
	deep -= 0.00125 * (0.5 + 0.5 * np.sin(z * math.tau / 0.0098 + wob * 1.5 + side * 20.0)) * ramp(z, 0.036, 0.046) * ramp(z, 0.092, 0.074) * front
	turn = np.arctan2(z - 0.002, side - 0.030)
	far = np.hypot(side - 0.030, z - 0.004)
	fan = ramp(far, 0.019, 0.025) * ramp(far, 0.050, 0.032) * ramp(side, 0.034, 0.044)
	deep -= 0.00110 * (0.5 + 0.5 * np.sin(turn * 17.0 + wob)) * fan
	bags = np.exp(-((far - 0.0225 - 0.0022 * wob) / 0.0016) ** 2) + 0.8 * np.exp(-((far - 0.0285 - 0.0022 * wob) / 0.0017) ** 2)
	deep -= 0.00150 * bags * ramp(z, 0.000, -0.008) * ramp(side, 0.050, 0.036) * front

	def crease(a, b, c, wide):
		best = np.full(len(p), 9.0, np.float32)
		for i in range(25):
			k = i / 24.0
			spot = (1 - k) ** 2 * np.array(a) + 2 * k * (1 - k) * np.array(b) + k * k * np.array(c)
			best = np.minimum(best, np.hypot(side - spot[0], z - spot[1]))
		return np.exp(-(best / wide) ** 2) * front
	deep -= 0.0027 * crease((0.017, -0.026), (0.034, -0.040), (0.033, -0.074), 0.0027)
	deep -= 0.0020 * crease((0.028, -0.076), (0.031, -0.090), (0.025, -0.104), 0.0024)
	deep -= 0.0014 * crease((0.040, -0.030), (0.052, -0.050), (0.045, -0.078), 0.0026)
	deep -= 0.0013 * crease((0.006, 0.030), (0.008, 0.040), (0.005, 0.052), 0.0017)
	lips = np.hypot(x * 0.8, z + 0.0725)
	deep -= 0.00095 * (0.5 + 0.5 * np.sin(np.arctan2(z + 0.0725, x * 0.8) * 30.0 + wob)) * ramp(lips, 0.0105, 0.014) * ramp(lips, 0.034, 0.021) * front
	deep -= 0.00080 * folds(np.stack([x * 48, y * 48, z * 130 + side * 40], -1), 5, 2.0) * ramp(z, 0.030, 0.0)
	deep += 0.00055 * fbm(h * 120.0, 9, 3)
	warts = np.array(((0.031, -0.045), (-0.021, -0.100), (-0.036, 0.046), (0.0165, -0.014)))
	for (wx, wz), r in zip(warts, (0.0030, 0.0024, 0.0026, 0.0020)):
		deep += r * 0.95 * np.exp(-(((x - wx) ** 2 + (z - wz) ** 2) / (r * r))) * front
	return creased(p, q, deep), q


def eye_shapes():
	f = Field((-0.055, 0.420, 0.585), (0.055, 0.500, 0.665), 0.0016)
	spots = [Vector((side * 0.0305, 0.0655, 0.0030)) for side in (-1, 1)]
	d = None
	for s in spots:
		c, sn = math.cos(NOD), math.sin(NOD)
		at = (SKULL[0] + s.x, SKULL[1] + s.y * c - s.z * sn, SKULL[2] + s.y * sn + s.z * c)
		ball = f.ball(at, 0.0132)
		d = ball if d is None else join(d, ball)
	return f.skin(d)


FINGERS = {  # knuckle, middle joint, last joint, tip: +x is away from her body, the tips lie on the ground
	"fore": ((-0.030, 0.085, -0.012), (-0.052, 0.140, 0.004), (-0.064, 0.178, -0.026), (-0.068, 0.198, -0.068)),
	"long": ((-0.009, 0.094, -0.008), (-0.014, 0.158, 0.010), (-0.018, 0.203, -0.022), (-0.020, 0.224, -0.068)),
	"ring": ((0.013, 0.089, -0.013), (0.024, 0.148, 0.004), (0.031, 0.188, -0.026), (0.035, 0.207, -0.069)),
	"small": ((0.032, 0.076, -0.022), (0.056, 0.118, -0.012), (0.068, 0.146, -0.036), (0.074, 0.160, -0.070)),
	"thumb": ((-0.030, 0.028, -0.024), (-0.062, 0.062, -0.030), (-0.080, 0.092, -0.046), (-0.088, 0.110, -0.070)),
}


def arm_shapes(side):
	"""One arm from the middle of the upper arm to the nails. The two hands stand a little differently."""
	f = Field((0.095, 0.060, -0.004) if side > 0 else (-0.440, 0.060, -0.004), (0.440, 0.730, 0.580) if side > 0 else (-0.095, 0.730, 0.580), 0.0021)
	def s(p):
		return (p[0] * side, p[1], p[2])
	d = f.bone(s(SHOULDER), s(ELBOW), 0.034, 0.029)
	d = join(d, f.ball(s((0.357, 0.126, 0.424)), 0.029), 0.016)
	d = join(d, f.ball(s((0.340, 0.160, 0.405)), 0.024), 0.014)
	middle = tuple(a + (b - a) * 0.34 for a, b in zip(ELBOW, WRIST))
	d = join(d, f.bone(s(ELBOW), s(middle), 0.030, 0.036), 0.020)
	d = join(d, f.bone(s(middle), s(WRIST), 0.036, 0.0225), 0.020)
	d = join(d, f.ball(s((WRIST[0] + 0.019, WRIST[1] - 0.016, WRIST[2] + 0.010)), 0.0115), 0.010)
	for lift, off in ((0.019, -0.012), (0.021, 0.003), (0.016, 0.016)):  # tendons from the elbow to the knuckles
		d = join(d, f.bone(s((middle[0] + off * 1.1, middle[1] + 0.02, middle[2] + 0.018)), s((WRIST[0] + off, WRIST[1], WRIST[2] + lift * 0.86)), 0.0070, 0.0046), 0.008)
	palm = (WRIST[0] - 0.002, WRIST[1] + 0.046, WRIST[2] - 0.018)
	d = join(d, f.egg(s(palm), (0.0410, 0.058, 0.0200)), 0.018)
	nails = None
	for k, (name, chain) in enumerate(FINGERS.items()):
		lean = 0.006 * math.sin(k * 2.1 + side * 1.3)
		spots = [(WRIST[0] + p[0] + lean * i, WRIST[1] + p[1] + lean * 0.7 * i * side, max(WRIST[2] + p[2], 0.0115 if i == 3 else 0.02)) for i, p in enumerate(chain)]
		thick = 1.06 if name in ("long", "thumb") else 0.86 if name == "small" else 1.0
		limb = f.bone(s(spots[0]), s(spots[1]), 0.0105 * thick, 0.0084 * thick)
		limb = join(limb, f.bone(s(spots[1]), s(spots[2]), 0.0088 * thick, 0.0074 * thick), 0.004)
		limb = join(limb, f.bone(s(spots[2]), s(spots[3]), 0.0076 * thick, 0.0062 * thick), 0.004)
		for i, r in ((0, 0.0150), (1, 0.0128), (2, 0.0100)):  # swollen joints
			limb = join(limb, f.ball(s((spots[i][0], spots[i][1], spots[i][2] + 0.0018)), r * thick), 0.006)
		if name != "thumb":
			limb = join(limb, f.bone(s((WRIST[0] + chain[0][0] * 0.35, WRIST[1] + 0.008, WRIST[2] + 0.014)), s((spots[0][0], spots[0][1], spots[0][2] + 0.008)), 0.0045, 0.0052), 0.006)
		d = join(d, limb, 0.009)
		along = [b - a for a, b in zip(spots[2], spots[3])]
		size = math.sqrt(sum(v * v for v in along))
		unit = [v / size for v in along]
		tip = (spots[3][0] + unit[0] * 0.004, spots[3][1] + unit[1] * 0.006 + 0.0046, max(spots[3][2] + 0.002, 0.0075))
		base = (spots[3][0] - unit[0] * 0.010, spots[3][1] - unit[1] * 0.010 + 0.0050, spots[3][2] - unit[2] * 0.010 + 0.0030)
		claw = f.bone(s(base), s(tip), 0.0052 * thick, 0.0034 * thick)
		nails = claw if nails is None else join(nails, claw)
	nail = nails
	p, q = f.skin(np.maximum(join(d, nail, 0.0015), -f.z))
	w = np.stack([p[:, 0] * side, p[:, 1], p[:, 2]], -1)
	hand = ramp(w[:, 1], WRIST[1] - 0.05, WRIST[1] + 0.02)
	across = np.stack([w[:, 0] * 30, w[:, 1] * 30, w[:, 2] * 30], -1)
	line = np.stack([w[:, 0] * 90, (w[:, 1] - w[:, 2]) * 20, (w[:, 1] + w[:, 2]) * 20], -1)
	deep = 0.0022 * fbm(across, 21 + side, 3) * (1 - 0.6 * hand) - 0.0016 * folds(line, 25 + side, 2.0)
	wrist_far = np.linalg.norm(w - np.array(WRIST), axis=1)
	deep -= 0.0012 * (0.5 + 0.5 * np.sin(wrist_far * math.tau / 0.0075)) * ramp(wrist_far, 0.045, 0.020)
	for name, chain in FINGERS.items():
		for i in (0, 1, 2):
			c = np.array([WRIST[k] + chain[i][k] for k in range(3)])
			far = np.linalg.norm(w - c, axis=1)
			deep -= 0.0010 * (0.5 + 0.5 * np.sin((w[:, 1] - c[1]) * math.tau / 0.0052)) * ramp(far, 0.018, 0.010)
	# 1 on a nail: the sculpted claw, read back from the field.
	k = [np.clip(((p[:, a] - f.low[a]) / f.cell).round().astype(int), 0, nail.shape[a] - 1) for a in range(3)]
	claw = ramp(nail[k[0], k[1], k[2]], 0.0020, 0.0002)
	return creased(p, q, deep * (1.0 - claw)), q, claw


def rag(angle, seed, size, sharp=0.0):
	"""A torn edge as a function of the way round it."""
	p = np.stack([np.cos(angle) * 2.2, np.sin(angle) * 2.2, np.zeros_like(angle)], -1).reshape(-1, 3).astype(np.float32)
	soft = fbm(p * 1.7, seed, 4, 0.62)
	tear = np.clip(noise(p * 3.1, seed + 9) - 0.18, 0.0, 1.0) ** 0.7
	return (size * (soft + sharp * tear)).reshape(angle.shape).astype(np.float32)


def shawl_shapes():
	"""A thick wool shawl over the bowed head, knotted under the chin; its point hangs down her back."""
	f = Field((-0.330, -0.370, 0.180), (0.330, 0.560, 0.860), 0.0030)
	d = f.egg((0, 0.366, 0.650), (0.101, 0.128, 0.131))
	d = join(d, f.bone((0, 0.330, 0.600), (0, 0.120, 0.575), 0.100, 0.150), 0.070)
	for side in (-1, 1):
		d = join(d, f.bone((side * 0.03, 0.170, 0.585), (side * 0.215, 0.118, 0.520), 0.110, 0.072), 0.060)
		d = join(d, f.bone((side * 0.215, 0.118, 0.520), (side * 0.290, 0.128, 0.440), 0.070, 0.064), 0.040)
	d = join(d, f.ball((0, 0.010, 0.560), 0.172), 0.060)
	d = join(d, f.bone((0, -0.010, 0.545), (0, -0.290, 0.300), 0.166, 0.120), 0.060)
	# The lower edge: across the chest, over the upper arms and to a point on the back.
	turn = np.arctan2(f.x[:, :, 0], f.y[:, :, 0] - 0.10)
	edge = rag(turn, 31, 0.030, 1.35)[:, :, None]
	back = f.y - (-0.300 + 0.98 * np.abs(f.x) + edge * 0.9)
	down = f.z - (0.425 + 0.16 * ramp(f.y, 0.22, 0.34) + edge)
	d = cut(d, join(back, down + 0.30 * ramp(f.y, 0.02, -0.10), 0.03), 0.010)
	# The ends below the knot.
	d = join(d, f.egg((0.004, 0.440, 0.492), (0.034, 0.030, 0.027)), 0.016)
	for a, b, c in (((0.010, 0.438, 0.482), (0.036, 0.452, 0.390), (0.030, 0.430, 0.285)), ((-0.006, 0.438, 0.482), (-0.032, 0.448, 0.410), (-0.050, 0.420, 0.345))):
		strip = join(f.bone(a, b, 0.016, 0.026), f.bone(b, c, 0.026, 0.017), 0.012)
		d = join(d, np.maximum(strip, np.abs(f.y - b[1] + 0.06 * (b[2] - f.z)) - 0.0105), 0.010)
	# The opening for the face: an oval that runs back into the hood.
	c, s = math.cos(NOD), math.sin(NOD)
	hy, hz = (f.y - SKULL[1]) * c + (f.z - SKULL[2]) * s, -(f.y - SKULL[1]) * s + (f.z - SKULL[2]) * c
	wob = 0.004 * np.sin(np.arctan2(f.x, hz + 0.012) * 5.0 + 0.7)
	oval = np.sqrt((f.x / 0.0665) ** 2 + ((hz + 0.022) / 0.096) ** 2) * 0.072 - 0.072 + wob
	d = cut(d, np.maximum(oval, 0.020 - hy), 0.012)
	# Moth holes and tears, put on the cloth wherever a ray from inside leaves it.
	rng = np.random.default_rng(5)
	inside = np.array((0.0, 0.06, 0.56))
	for turn_, lift, r in ((0.55, 0.45, 0.014), (-0.75, 0.62, 0.017), (2.75, 0.30, 0.018), (-2.55, 0.66, 0.013), (1.75, 0.15, 0.016), (-1.60, 0.10, 0.018), (3.05, 0.05, 0.020), (-2.95, 0.95, 0.011), (2.30, 0.80, 0.011)):
		way = np.array((math.sin(turn_) * math.cos(lift), math.cos(turn_) * math.cos(lift), math.sin(lift)))
		track = inside + way * np.arange(0.02, 0.40, 0.003)[:, None]
		k = np.clip(((track - f.low) / f.cell).round().astype(int), 0, np.array(d.shape) - 1)
		hit = track[np.argmax(d[k[:, 0], k[:, 1], k[:, 2]] > 0.0)]
		for _ in range(4):
			spot = hit + rng.normal(size=3) * r * (0.55, 0.55, 1.0)
			d = cut(d, f.ball(spot, r * rng.uniform(0.45, 0.85)), 0.004)
	p, q = f.skin(d)
	around = np.arctan2(p[:, 0], p[:, 1] - 0.13)
	out = np.hypot(p[:, 0], p[:, 1] - 0.13)
	hood = ramp(p[:, 1], 0.24, 0.36)
	drape = np.stack([around * 3.6, out * 2.2, p[:, 2] * 2.4], -1)
	deep = 0.0200 * (folds(drape + 0.5 * noise(p * 6.0, 2)[:, None], 41) - 0.42) * (1 - 0.35 * hood)
	deep += 0.0075 * (folds(drape * np.array((2.5, 1.6, 1.6)), 43) - 0.40)
	deep += 0.0135 * (folds(np.stack([p[:, 0] * 3.0, p[:, 1] * 11.0, p[:, 2] * 11.0], -1), 47, 1.2) - 0.45) * hood
	deep += 0.0035 * fbm(p * 26.0, 45, 3)
	rim = np.abs(turned(p)[:, 1] - 0.045)
	deep *= 1.0 - 0.55 * ramp(rim, 0.03, 0.0) * hood
	return creased(p, q, deep), q


def stump_shapes():
	"""What is left of her legs: two thighs that end above the knee. The right one is bound in rags and tied with
	string, the left one has lost its rag and shows the round healed end with the scar drawn in across it."""
	f = Field((-0.270, -0.300, -0.008), (0.270, 0.310, 0.260), 0.0026)
	d = None
	for side in (-1, 1):
		hip, end = (side * HIP[0], HIP[1], HIP[2]), (side * STUMP[0] + 0.006 * side, STUMP[1] + 0.022 * side, STUMP[2])
		leg = join(f.bone(hip, end, 0.080, 0.0530), f.ball((end[0], end[1] + 0.012, end[2] - 0.003), 0.0515), 0.016)
		if side > 0:
			k = ((f.x - hip[0]) * (end[0] - hip[0]) + (f.y - hip[1]) * (end[1] - hip[1])) / ((end[0] - hip[0]) ** 2 + (end[1] - hip[1]) ** 2)
			for spot, deep in ((0.62, 0.0055), (0.90, 0.0050)):  # the string cuts in
				leg = leg + deep * np.exp(-(((k - spot) * 0.27 + 0.10 * (f.z - 0.08)) / 0.0075) ** 2)
		else:
			fold = f.bone((end[0] - 0.033, end[1] + 0.049, end[2] - 0.003), (end[0] + 0.033, end[1] + 0.049, end[2] - 0.009), 0.0038, 0.0038)
			leg = cut(leg, fold, 0.012)
		d = leg if d is None else join(d, leg, 0.012)
	p, q = f.skin(np.maximum(d, -f.z))
	right = p[:, 0] > 0
	side = np.sign(p[:, 0])
	end = np.stack([side * (STUMP[0] + 0.006), STUMP[1] + 0.022 * side, np.full(len(p), STUMP[2])], -1)
	k = (p[:, 1] - HIP[1]) / (STUMP[1] - HIP[1])
	edge = 0.06 * fbm(p * 20.0, 11, 2)
	bound = np.where(right, ramp(k + edge, 0.50, 0.57), ramp(k + edge, 0.44, 0.49) * ramp(k + edge, 0.72, 0.68))
	turn = np.arctan2(p[:, 2] - 0.066, p[:, 0] - side * 0.098)
	wrap = (k * 11.0 + turn * side * 0.55 + 0.35 * noise(p * 9.0, 4)) % 1.0  # strips that overlap like shingles
	deep = bound * (0.0035 + 0.0052 * wrap + 0.0035 * (folds(np.stack([turn * 3.0, k * 22.0, side], -1), 13) - 0.4))
	over = ramp(p[:, 1], end[:, 1] + 0.013, end[:, 1] + 0.029) * right  # and cross over the end
	slant = ((p[:, 0] - end[:, 0]) * 19.0 + (p[:, 2] - end[:, 2]) * 24.0 + 0.3 * noise(p * 12.0, 12)) % 1.0
	deep = deep * (1.0 - over) + over * (0.0035 + 0.0060 * slant)
	# The skin is drawn together along the scar.
	scar = np.exp(-((p[:, 2] - end[:, 2] + 0.006) / 0.015) ** 2) * ramp(np.abs(p[:, 0] - end[:, 0]), 0.044, 0.034) * ramp(p[:, 1], end[:, 1] + 0.034, end[:, 1] + 0.045) * ~right
	deep -= scar * 0.0018 * (0.5 + 0.5 * np.sin((p[:, 0] - end[:, 0]) * math.tau / 0.0100 + 2.0 * noise(p * 50.0, 19)))
	deep += (1.0 - bound) * (0.0030 * fbm(p * 24.0, 15, 3) - 0.0018 * folds(np.stack([p[:, 0] * 60, p[:, 1] * 18, p[:, 2] * 60], -1), 17, 2.0))
	return creased(p, q, deep), q, np.where(scar > 0.05, 1.0 + scar, bound)


def coat_shapes():
	"""A nightgown on a wasted body, and over it the housecoat, hung on the shoulders like a cloak: open in front, torn to
	strips along the ground behind her."""
	f = Field((-0.480, -0.700, -0.008), (0.480, 0.330, 0.760), 0.0038)
	# The cloak: from the hump straight down, wider toward the ground.
	d = f.bone((0, -0.010, 0.535), (0, -0.215, 0.180), 0.150, 0.190)
	d = join(d, f.ball((0, -0.020, 0.545), 0.140), 0.05)
	d = join(d, f.bone((0, -0.215, 0.180), (0, -0.270, 0.0), 0.190, 0.235), 0.06)
	for side in (-1, 1):
		d = join(d, f.bone((side * 0.140, 0.085, 0.535), (side * 0.225, -0.060, 0.240), 0.085, 0.070), 0.06)
		d = join(d, f.bone((side * 0.225, -0.060, 0.240), (side * 0.290, -0.075, 0.0), 0.070, 0.085), 0.05)
	for i in range(6):  # her spine shows through the cloth
		k = i / 5.0
		d = join(d, f.ball((0.004 * math.sin(i * 2.0), -0.285 + 0.17 * k, 0.375 + 0.245 * k ** 0.8), 0.018), 0.024)
	turn = np.arctan2(f.x[:, :, 0], -(f.y[:, :, 0] + 0.10))
	# Torn strips: slits that climb from the ground, and ends of uneven length.
	slits = np.zeros_like(turn)
	rng = np.random.default_rng(31)
	for c in np.linspace(-2.15, 2.15, 13) + rng.uniform(-0.10, 0.10, 13):
		slits = np.maximum(slits, rng.uniform(0.35, 1.0) * np.exp(-((turn - c) / rng.uniform(0.030, 0.055)) ** 2))
	climb = np.clip(1.0 - f.z / (0.05 + 0.20 * slits[:, :, None]), 0.0, 1.0)
	d = d + 0.070 * slits[:, :, None] * climb
	d = d + rag(turn, 71, 0.030, 1.5)[:, :, None] * np.clip(1.0 - f.z / 0.16, 0.0, 1.0)
	# Open in front: the hollow between the two edges, where her body is.
	hollow = np.sqrt((f.x / 0.215) ** 2 + ((f.y - 0.175) / 0.285) ** 2) * 0.215 - 0.215
	hollow = hollow + (0.010 * np.sin(f.z * 31.0) + 0.006 * np.sin(f.z * 67.0 + 1.0))
	d = cut(d, np.maximum(hollow, f.z - 0.450), 0.016)
	body = f.bone((0, -0.160, 0.175), (0, -0.060, 0.340), 0.128, 0.108)
	body = join(body, f.bone((0, -0.060, 0.340), (0, 0.070, 0.500), 0.108, 0.132), 0.05)
	body = join(body, f.bone((0, 0.070, 0.500), (0, 0.190, 0.550), 0.132, 0.105), 0.05)
	# The gown ends over the hips in a torn edge.
	ring = np.arctan2(f.x[:, :, 0], f.y[:, :, 0] + 0.10)
	lap = f.egg((0, -0.090, 0.130), (0.200, 0.190, 0.120))
	lap = np.maximum(lap, 0.078 + rag(ring, 73, 0.026, 1.6)[:, :, None] - f.z)
	body = join(body, lap, 0.045)
	d = join(d, body, 0.006)
	for side in (-1, 1):
		arm = join(f.bone((side * 0.100, 0.120, 0.555), (side * SHOULDER[0], SHOULDER[1], SHOULDER[2]), 0.095, 0.070), f.bone((side * SHOULDER[0], SHOULDER[1], SHOULDER[2]), (side * ELBOW[0], ELBOW[1], ELBOW[2]), 0.062, 0.056), 0.03)
		along = ((side * f.x - SHOULDER[0]) * 0.185 + (f.z - SHOULDER[2]) * -0.135) / 0.2290
		ring = np.arctan2(f.y[0, :, :] - 0.135, f.z[0, :, :] - 0.47)
		d = join(d, cut(arm, 0.212 - along + rag(ring, 61 + side, 0.020, 1.6)[None, :, :], 0.006), 0.035)
	p, q = f.skin(np.maximum(d, -f.z))
	inner = ramp(np.sqrt((p[:, 0] / 0.215) ** 2 + ((p[:, 1] - 0.175) / 0.285) ** 2), 1.01, 0.96) * ramp(p[:, 2], 0.47, 0.43)
	around = np.arctan2(p[:, 0], -(p[:, 1] + 0.06))
	low = ramp(p[:, 2], 0.56, 0.20)
	fall = np.stack([around * 4.6, np.hypot(p[:, 0], p[:, 1]) * 1.2, p[:, 2] * 1.1], -1) + 0.25 * noise(p * 5.0, 8)[:, None]
	deep = 0.0300 * (folds(fall, 81) - 0.45) * low * (1.0 - 0.7 * inner)
	deep += 0.0110 * (folds(fall * np.array((2.5, 1.5, 1.5)), 83) - 0.42) * (0.3 + 0.7 * low)
	pull = np.stack([p[:, 0] * 5.0, (p[:, 1] + p[:, 2]) * 4.0, (p[:, 1] - p[:, 2]) * 13.0], -1)
	deep += 0.0090 * (folds(pull + 0.5 * noise(p * 8.0, 6)[:, None], 85) - 0.42) * np.maximum(1 - low, inner)
	deep += 0.0030 * fbm(p * 30.0, 87, 3)
	return creased(p, q, deep), q, inner


# ---------------------------------------------------------------- skins

def mesh_of(name, points, faces, materials):
	mesh = bpy.data.meshes.new(name)
	n, sides = len(faces), faces.shape[1]
	mesh.vertices.add(len(points))
	mesh.vertices.foreach_set("co", points.astype(np.float32).ravel())
	mesh.loops.add(n * sides)
	mesh.polygons.add(n)
	mesh.loops.foreach_set("vertex_index", faces.astype(np.int32).ravel())
	mesh.polygons.foreach_set("loop_start", np.arange(n, dtype=np.int32) * sides)
	mesh.update(calc_edges=True)
	mesh.validate()
	mesh.shade_smooth()
	for m in materials:
		mesh.materials.append(m)
	obj = bpy.data.objects.new(name, mesh)
	bpy.context.collection.objects.link(obj)
	return obj


def tagged(obj, name, values):
	layer = obj.data.attributes.new(name, "FLOAT", "POINT")
	layer.data.foreach_set("value", values.astype(np.float32))


def attr(g, name):
	return g.node("ShaderNodeAttribute", {"attribute_name": name}).outputs["Fac"]


def picture(g, name, pixels, per_metre, blend=0.25):
	"""A tile seen from three sides, so that no cloth needs an unwrap."""
	image = bpy.data.images.get(name)
	if image is None:
		image = bpy.data.images.new(name, pixels.shape[1], pixels.shape[0], float_buffer=True, alpha=False)
		image.colorspace_settings.name = "Non-Color"
		full = np.ones((*pixels.shape[:2], 4), np.float32)
		full[..., :3] = pixels
		image.pixels.foreach_set(full.ravel())
	spot = g.node("ShaderNodeMapping", Vector=g.pos, Scale=(per_metre,) * 3, Rotation=(0.0, 0.0, 0.35)).outputs[0]
	return g.node("ShaderNodeTexImage", {"image": image, "extension": "REPEAT", "projection": "BOX", "projection_blend": blend}, Vector=spot).outputs[0]


def chintz():
	"""A printed cotton of the seventies, painted here: loose five-petal flowers, buds and leaves. r = flower, g = leaf, b = eye."""
	n = 512
	v, u = np.meshgrid((np.arange(n) + 0.5) / n, (np.arange(n) + 0.5) / n, indexing="ij")
	out = np.zeros((n, n, 3), np.float32)
	rng = np.random.default_rng(1974)
	spots = []
	while len(spots) < 15:
		c = rng.random(2)
		if all(np.hypot(*((c - s + 0.5) % 1 - 0.5)) > 0.185 for s in spots):
			spots.append(c)
	for k, (cu, cv) in enumerate(spots):
		du, dv = (u - cu + 0.5) % 1 - 0.5, (v - cv + 0.5) % 1 - 0.5
		r, a = np.hypot(du, dv), np.arctan2(dv, du) + k * 1.3
		size = 0.088 if k % 3 else 0.060
		petal = size * (0.62 + 0.38 * np.abs(np.cos(a * 2.5)) ** 0.8)
		out[..., 0] = np.maximum(out[..., 0], ramp(r, petal, petal - 0.012) * (0.55 + 0.45 * ramp(r, 0.0, size)))
		out[..., 2] = np.maximum(out[..., 2], ramp(r, size * 0.30, size * 0.22))
		for way in (0.6, 2.9, 4.4):
			w = way + k
			lu, lv = du * math.cos(w) + dv * math.sin(w) - size * 1.35, -du * math.sin(w) + dv * math.cos(w)
			out[..., 1] = np.maximum(out[..., 1], ramp(np.hypot(lu / 0.055, lv / (0.019 * (1.0 - lu * 6.0)).clip(0.006)), 1.0, 0.8))
	out[..., 1] *= 1.0 - out[..., 0]
	return out


def plaid():
	"""The checked wool of the shawl. r = dark bars, g = light threads, b = twill."""
	n = 512
	v, u = np.meshgrid((np.arange(n) + 0.5) / n, (np.arange(n) + 0.5) / n, indexing="ij")

	def bars(x):
		return 0.55 * ramp(np.abs(x - 0.5), 0.17, 0.155) + 0.35 * ramp(np.abs(x - 0.5), 0.045, 0.030)

	def threads(x):
		return sum(ramp(np.abs(x - c), 0.011, 0.006) for c in (0.22, 0.78, 0.97))
	twill = 0.5 + 0.5 * np.sin((u + v) * math.tau * 32)
	return np.stack([1 - (1 - bars(u)) * (1 - bars(v)), np.clip(threads(u) + threads(v), 0, 1), twill], -1).astype(np.float32)


MUD_DARK, MUD_LIGHT = (0.165, 0.130, 0.100), (0.285, 0.232, 0.180)


def skin_look():
	"""Bloodless and blotched, grime in every line, the hands brown with dried mud."""
	g = t.Graph("skin")
	broad, patch, fine = g.noise(9.0, 4.0), g.noise(46.0, 5.0, 0.62), g.noise(330.0, 3.0, 0.6)
	near, tight = g.ao(0.030, 10), g.ao(0.009, 8)
	hand, claw = attr(g, "hand"), attr(g, "claw")
	skin = g.mix(g.step(broad, 0.36, 0.64), (0.545, 0.480, 0.425), (0.480, 0.435, 0.405))
	skin = g.mix(g.mul(0.55, g.step(patch, 0.56, 0.72)), skin, (0.455, 0.325, 0.290))
	skin = g.mix(g.mul(0.60, g.step(g.noise(85.0, 3.0), 0.64, 0.70)), skin, (0.315, 0.235, 0.190))  # age spots
	vein = g.step(g.math("ABSOLUTE", g.math("SUBTRACT", g.noise(26.0, 2.0, seed=4.0), 0.5)), 0.030, 0.0)
	skin = g.mix(g.mul(0.34, vein), skin, (0.300, 0.310, 0.335))
	skin = g.mix(g.mul(attr(g, "socket"), 0.90), skin, (0.170, 0.108, 0.105))
	skin = g.mix(g.mul(0.85, g.step(tight, 0.86, 0.45)), skin, (0.165, 0.120, 0.100))
	skin = g.mix(attr(g, "gum"), skin, (0.060, 0.030, 0.028))
	rag = g.step(attr(g, "bound"), 0.25, 0.60)
	scar = g.step(attr(g, "scar"), 0.10, 0.70)
	skin = g.mix(g.mul(0.60, scar), skin, (0.345, 0.245, 0.220))
	linen = g.shade(g.mix(broad, (0.420, 0.372, 0.305), (0.335, 0.290, 0.235)), g.add(0.66, g.mul(0.40, patch), g.mul(0.24, fine)))
	linen = g.mix(g.mul(0.75, g.step(g.add(patch, g.mul(0.5, broad)), 0.80, 0.98)), linen, (0.175, 0.090, 0.066))  # old blood, long dry
	linen = g.mix(g.mul(0.85, g.step(tight, 0.86, 0.45)), linen, (0.100, 0.078, 0.062))
	skin = g.mix(rag, skin, linen)
	caked = g.add(g.mul(0.95, hand), g.mul(0.55, g.math("SUBTRACT", patch, 0.5)), g.mul(0.30, g.math("SUBTRACT", fine, 0.5)))
	mud = g.step(caked, 0.48, 0.72)
	wet = g.mul(mud, g.step(g.add(g.xyz[2], g.mul(0.05, patch)), 0.060, 0.032))
	skin = g.mix(g.mul(0.88, mud), skin, g.mix(fine, MUD_DARK, MUD_LIGHT))
	skin = g.mix(g.mul(0.9, claw), skin, (0.205, 0.165, 0.120))
	rough = g.blend(wet, g.blend(mud, g.blend(rag, g.add(0.455, g.mul(0.14, patch)), 0.91), 0.62), g.add(0.20, g.mul(0.10, fine)))
	line = g.add(g.mul(0.6, fine), g.mul(0.4, g.noise(150.0, 4.0)))
	normal = g.node("ShaderNodeBump", Strength=1.0, Distance=0.00055, Height=line).outputs[0]
	return g.finish(skin, rough, 0.0, g.add(0.18, g.mul(0.52, near), g.mul(0.30, tight)), normal)


def eye_look():
	g = t.Graph("eye")
	front = g.node("ShaderNodeAttribute", {"attribute_name": "iris"}).outputs["Fac"]
	ball = g.mix(g.step(g.noise(160.0, 4.0), 0.50, 0.62), (0.215, 0.190, 0.165), (0.205, 0.085, 0.075))
	ball = g.mix(g.step(front, 0.0066, 0.0056), ball, (0.040, 0.034, 0.032))
	return g.finish(ball, 0.08, 0.0, g.add(0.30, g.mul(0.70, g.ao(0.02, 8))), g.geo.outputs["Normal"])


def wool_look():
	"""Damp grey-brown wool: a faded check, felted patches, a hem heavy with water."""
	g = t.Graph("wool")
	check = g.node("ShaderNodeSeparateColor", Color=picture(g, "plaid", plaid(), 1.0 / 0.210)).outputs
	broad, patch, fine = g.noise(5.0, 4.0), g.noise(28.0, 5.0, 0.62), g.noise(210.0, 3.0, 0.7)
	near, tight = g.ao(0.055, 10), g.ao(0.014, 8)
	wool = g.mix(broad, (0.345, 0.302, 0.262), (0.288, 0.258, 0.236))
	wool = g.mix(g.mul(0.80, check[0]), wool, (0.150, 0.118, 0.105))
	wool = g.mix(g.mul(0.55, check[1]), wool, (0.420, 0.345, 0.255))
	wool = g.shade(wool, g.add(0.62, g.mul(0.34, patch), g.mul(0.42, fine)))
	wool = g.mix(g.mul(0.5, g.step(patch, 0.60, 0.74)), wool, (0.205, 0.180, 0.158))
	wool = g.mix(g.mul(0.80, g.step(near, 0.72, 0.25)), wool, (0.085, 0.068, 0.056))
	damp = g.mul(0.5, g.step(g.add(broad, g.mul(0.3, patch)), 0.62, 0.82))
	wool = g.mix(damp, wool, (0.145, 0.122, 0.105))
	yarn = g.add(g.mul(0.55, fine), g.mul(0.30, check[2]), g.mul(0.15, g.noise(80.0, 4.0)))
	normal = g.node("ShaderNodeBump", Strength=1.0, Distance=0.0022, Height=yarn).outputs[0]
	return g.finish(wool, g.blend(damp, g.add(0.90, g.mul(0.08, patch)), 0.88), 0.0, g.add(0.15, g.mul(0.55, near), g.mul(0.30, tight)), normal)


def chintz_look():
	"""A housecoat washed a thousand times. The print has gone from the knees down; there it is all mud and water."""
	g = t.Graph("chintz")
	print_ = g.node("ShaderNodeSeparateColor", Color=picture(g, "chintz", chintz(), 1.0 / 0.340)).outputs
	broad, patch, fine = g.noise(4.2, 4.0), g.noise(24.0, 5.0, 0.62), g.noise(190.0, 3.0, 0.65)
	near, tight = g.ao(0.060, 10), g.ao(0.014, 8)
	cloth = g.mix(broad, (0.368, 0.352, 0.342), (0.318, 0.322, 0.335))
	worn = g.add(0.50, g.mul(0.50, g.step(patch, 0.62, 0.40)))
	cloth = g.mix(g.mul(worn, print_[0], 0.90), cloth, (0.345, 0.175, 0.165))
	cloth = g.mix(g.mul(worn, print_[1], 0.90), cloth, (0.185, 0.215, 0.145))
	cloth = g.mix(g.mul(worn, print_[2], 0.90), cloth, (0.470, 0.355, 0.160))
	cloth = g.mix(attr(g, "inner"), cloth, g.mix(broad, (0.330, 0.300, 0.250), (0.270, 0.242, 0.205)))  # the nightgown and the lining
	cloth = g.shade(cloth, g.add(0.78, g.mul(0.24, patch), g.mul(0.18, fine)))
	cloth = g.mix(g.mul(0.55, g.step(g.add(broad, g.mul(0.5, patch)), 0.72, 0.98)), cloth, (0.235, 0.190, 0.145))  # old stains
	cloth = g.mix(g.mul(0.80, g.step(near, 0.72, 0.22)), cloth, (0.090, 0.074, 0.062))
	# Water climbs up the cloth first, mud stays below it.
	rise = g.add(g.xyz[2], g.mul(0.10, g.math("SUBTRACT", patch, 0.5)), g.mul(0.14, g.math("SUBTRACT", broad, 0.5)), g.mul(0.03, g.math("SUBTRACT", fine, 0.5)))
	soak, mud = g.step(rise, 0.170, 0.070), g.step(rise, 0.072, 0.030)
	cloth = g.mix(g.mul(0.52, soak), cloth, (0.135, 0.112, 0.092))
	cloth = g.mix(g.mul(0.94, mud), cloth, g.mix(fine, MUD_DARK, MUD_LIGHT))
	rough = g.blend(soak, g.add(0.88, g.mul(0.08, patch)), 0.58)
	rough = g.blend(mud, rough, g.add(0.19, g.mul(0.13, fine)))
	# The fringe of the shawl lies on the coat just below its edge.
	fringe = attr(g, "fringe")
	strand = g.step(g.math("ABSOLUTE", g.math("SUBTRACT", g.math("FRACT", g.add(attr(g, "round"), g.mul(1.4, patch))), 0.5)), 0.24, 0.12)
	yarn = g.mul(strand, g.step(g.add(fringe, g.mul(0.35, patch)), 0.42, 0.62))
	cloth = g.mix(yarn, cloth, (0.300, 0.255, 0.215))
	rough = g.blend(yarn, rough, 0.92)
	line = g.add(g.mul(0.45, fine), g.mul(0.35, g.noise(95.0, 4.0)), g.mul(2.2, yarn), g.mul(0.9, mud, g.noise(60.0, 5.0, 0.7)))
	normal = g.node("ShaderNodeBump", Strength=1.0, Distance=0.0012, Height=line).outputs[0]
	return g.finish(cloth, rough, 0.0, g.add(0.15, g.mul(0.55, near), g.mul(0.30, tight)), normal)


# ---------------------------------------------------------------- the game mesh

PIECES = ("face", "eye", "arm_r", "arm_l", "shawl", "coat", "stumps")


def near_piece(shapes, points):
	"""Which sculpted piece each point lies on, from the nearest sculpted vertex."""
	from mathutils.kdtree import KDTree
	best, which = np.full(len(points), 9.0), np.zeros(len(points), int)
	for k, name in enumerate(PIECES):
		p = shapes[name][0][::3]
		tree = KDTree(len(p))
		for i, v in enumerate(p):
			tree.insert(v, i)
		tree.balance()
		far = np.array([tree.find(v)[2] for v in points])
		closer = far < best
		best[closer], which[closer] = far[closer], k
	return which


def game_mesh(shapes):
	cell, low = 0.0050, np.array((-0.50, -1.12, -0.06), np.float32)
	dims = tuple(int(v) for v in np.ceil((np.array((0.50, 0.78, 0.86)) - low) / cell))
	total = np.full(dims, cell * 3.0, np.float32)
	for name in PIECES:
		p, q = shapes[name]
		grid = openvdb.FloatGrid.createLevelSetFromPolygons((p - low).astype(np.float32), quads=q.astype(np.uint32), transform=openvdb.createLinearTransform(cell), halfWidth=3.0)
		block = np.full(dims, cell * 3.0, np.float32)
		grid.copyToArray(block, ijk=(0, 0, 0))
		total = np.minimum(total, block)
	f = Field(low, low + np.array(dims) * cell - cell, cell)
	total = np.maximum(total[:f.x.shape[0], :f.y.shape[1], :f.z.shape[2]], 0.0012 - f.z)
	p, q = f.skin(total)
	p[:, 2] = np.where(p[:, 2] < 0.0035, 0.0, p[:, 2])
	obj = mesh_of("starukha", p, q, [])
	# Only the one skin that holds her: a closed bubble inside the folds is not hers.
	keep_largest(obj)
	# Region by region, each to its own share of the budget: one pass over the whole skin starves the face.
	bpy.context.view_layer.objects.active = obj
	obj.select_set(True)
	for name, share in SHARES:
		co = points_of(obj)
		pick = region(co, name)
		tri = np.array([v.vertices[:] for v in triangles(obj)])
		here = int((pick[tri].sum(1) >= 2).sum())
		obj.data.vertices.foreach_set("select", pick)
		obj.data.edges.foreach_set("select", np.zeros(len(obj.data.edges), bool))
		obj.data.polygons.foreach_set("select", np.zeros(len(obj.data.polygons), bool))
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_mode(type="VERT")
		bpy.ops.mesh.decimate(ratio=share / here)
		bpy.ops.object.mode_set(mode="OBJECT")
		print("THIN %-6s %6d -> %d, all %d" % (name, here, share, len(triangles(obj))), flush=True)
	tidy(obj)
	return obj


def points_of(obj):
	flat = np.empty(len(obj.data.vertices) * 3, np.float32)
	obj.data.vertices.foreach_get("co", flat)
	return flat.reshape(-1, 3)


def triangles(obj):
	obj.data.calc_loop_triangles()
	return obj.data.loop_triangles


def region(co, name):
	h = turned(co)
	face = (h[:, 1] > 0.026) & (np.abs(h[:, 0]) < 0.070) & (np.abs(h[:, 2] + 0.022) < 0.100)
	hand = (co[:, 1] > WRIST[1] - 0.035) & (co[:, 2] < 0.16)
	a, b = np.array(ELBOW), np.array(WRIST)
	side = np.stack([np.abs(co[:, 0]), co[:, 1], co[:, 2]], -1)
	k = np.clip((side - a) @ (b - a) / ((b - a) @ (b - a)), 0.12, 1.0)
	arm = ~hand & (np.linalg.norm(side - a - k[:, None] * (b - a), axis=1) < 0.052) & (side[:, 1] > 0.16)
	return {"all": np.ones(len(co), bool), "face": face, "hand_r": hand & (co[:, 0] > 0), "hand_l": hand & (co[:, 0] < 0), "arms": arm, "cloth": ~(face | hand | arm)}[name]


def keep_largest(obj):
	import bmesh
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	left, best = set(bm.verts), []
	while left:
		stack, part = [left.pop()], []
		while stack:
			v = stack.pop()
			part.append(v)
			for e in v.link_edges:
				w = e.other_vert(v)
				if w in left:
					left.remove(w)
					stack.append(w)
		if len(part) > len(best):
			best, part = part, best
		if part:
			print("DROP a bubble of %d points" % len(part))
			bmesh.ops.delete(bm, geom=part, context="VERTS")
	bm.to_mesh(obj.data)
	bm.free()


def tidy(obj):
	import bmesh
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	for v in bm.verts:
		if v.co.z < 0.0025:
			v.co.z = 0.0
	# The decimation can pinch the skin along an edge. Cut a little more out round such a place each time, until the gap closes cleanly.
	for _ in range(6):
		torn = {f for e in bm.edges if len(e.link_faces) != 2 for v in e.verts for f in v.link_faces}
		if not torn:
			break
		bmesh.ops.delete(bm, geom=list(torn), context="FACES")
		bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
	bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
	bmesh.ops.triangulate(bm, faces=bm.faces)
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	if bm.calc_volume(signed=True) < 0.0:
		bmesh.ops.reverse_faces(bm, faces=bm.faces)
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.shade_smooth()


def unwrap(obj, which):
	"""Islands by direction, then one size per region: the face gets the most texels, the underside almost none."""
	mesh = obj.data
	mesh.uv_layers.new(name="UVMap")
	centre = np.array([p.center for p in mesh.polygons])
	normal = np.array([p.normal for p in mesh.polygons])
	kind = np.array([np.bincount(which[list(p.vertices)], minlength=7).argmax() for p in mesh.polygons])
	h = turned(centre.astype(np.float32))
	tilt = np.array((0.0, math.cos(NOD), math.sin(NOD)))
	face = (kind <= 1) & (normal @ tilt > -0.05) & (h[:, 1] > 0.022) & (np.abs(h[:, 0]) < 0.075)
	under = centre[:, 2] < 0.001
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	bpy.context.view_layer.objects.active = obj
	charts = [(~face & ~under, None), (under, 0.12)]
	for pick, _ in charts:
		mesh.polygons.foreach_set("select", pick)
		mesh.edges.foreach_set("select", np.zeros(len(mesh.edges), bool))
		mesh.vertices.foreach_set("select", np.isin(np.arange(len(mesh.vertices)), np.unique([v for p, on in zip(mesh.polygons, pick) if on for v in p.vertices])))
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_mode(type="FACE")
		bpy.ops.uv.smart_project(angle_limit=math.radians(64.0), island_margin=0.0, scale_to_bounds=False)
		bpy.ops.object.mode_set(mode="OBJECT")
	uv = mesh.uv_layers.active.data
	flat = np.empty(len(uv) * 2, np.float32)
	uv.foreach_get("uv", flat)
	tri = flat.reshape(-1, 3, 2)
	area = np.array([p.area for p in mesh.polygons])

	def sized(pick, density):
		a, b = tri[pick, 1] - tri[pick, 0], tri[pick, 2] - tri[pick, 0]
		plan = np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]).sum() / 2
		tri[pick] *= math.sqrt(area[pick].sum() / max(plan, 1e-9)) * density
	sized(~face & ~under, 1.0)
	sized(under, 0.10)
	# The face is seen from the front as one piece, its sides unrolled a little.
	index = np.array([p.vertices[:] for p in mesh.polygons])
	co = np.array([v.co for v in mesh.vertices], np.float32)
	g = turned(co)
	bow = np.arctan2(g[:, 0], g[:, 1] + 0.020) * 0.085
	tri[face, :, 0], tri[face, :, 1] = bow[index[face]], g[:, 2][index[face]]
	sized(face, 2.1)
	uv.foreach_set("uv", flat)
	# Hands want more than cloth: scale their islands around themselves before the packing.
	density = np.where(kind == 2, 1.45, np.where(kind == 3, 1.45, np.where(kind == 4, 1.10, 0.86)))
	scale_islands(mesh, tri, np.where(face | under, 1.0, density))
	uv.foreach_set("uv", flat)
	mesh.polygons.foreach_set("select", np.ones(len(mesh.polygons), bool))
	bpy.ops.object.mode_set(mode="EDIT")
	bpy.ops.mesh.select_all(action="SELECT")
	bpy.ops.uv.select_all(action="SELECT")
	bpy.ops.uv.pack_islands(rotate=True, scale=True, margin_method="FRACTION", margin=0.0055)
	bpy.ops.object.mode_set(mode="OBJECT")
	return kind, face, under


def scale_islands(mesh, tri, density):
	edges = {}
	for i, p in enumerate(mesh.polygons):
		for k in range(3):
			a, b = (p.vertices[k], tuple(np.round(tri[i, k], 5))), (p.vertices[(k + 1) % 3], tuple(np.round(tri[i, (k + 1) % 3], 5)))
			edges.setdefault(tuple(sorted((a, b))), []).append(i)
	root = np.arange(len(tri))

	def find(i):
		while root[i] != i:
			root[i] = root[root[i]]
			i = root[i]
		return i
	for who in edges.values():
		for other in who[1:]:
			root[find(other)] = find(who[0])
	home = np.array([find(i) for i in range(len(tri))])
	for island in np.unique(home):
		pick = home == island
		tri[pick] *= np.median(density[pick])
	print("ISLANDS", len(np.unique(home)))


# ---------------------------------------------------------------- rig

BONES = {  # name: (head, tail, parent)
	"root": (ROOT, (0.0, -0.20, 0.10), None),
	"pelvis": (PELVIS, SPINE, "root"),
	"hem": (HEM, (0.0, -0.55, 0.0), "root"),
	"spine": (SPINE, CHEST, "pelvis"),
	"chest": (CHEST, NECK, "spine"),
	"neck": (NECK, HEAD, "chest"),
	"head": (HEAD, tuple(float(v) for v in SKULL + np.array((0, 0.02, 0.10), np.float32)), "neck"),
}
for _name, _side in (("r", 1), ("l", -1)):
	BONES["stump_" + _name] = ((HIP[0] * _side, HIP[1], HIP[2]), (STUMP[0] * _side, STUMP[1], STUMP[2]), "root")
	_mirror = [(v[0] * _side, v[1], v[2]) for v in (SHOULDER, ELBOW, WRIST, TIPS)]
	BONES["shoulder_" + _name] = (_mirror[0], _mirror[1], "chest")
	BONES["elbow_" + _name] = (_mirror[1], _mirror[2], "shoulder_" + _name)
	BONES["hand_" + _name] = (_mirror[2], _mirror[3], "elbow_" + _name)


def weights(obj, which):
	"""Every point follows the bones that can move the piece it lies on, blended by distance and smoothed along the skin."""
	mesh = obj.data
	co = np.array([v.co for v in mesh.vertices], np.float32)
	names = list(BONES)
	far = np.zeros((len(co), len(names)), np.float32)
	for k, name in enumerate(names):
		a, b = (np.array(v, np.float32) for v in BONES[name][:2])
		s = np.clip(((co - a) @ (b - a)) / ((b - a) @ (b - a)), 0.0, 1.0)
		far[:, k] = np.linalg.norm(co - a - s[:, None] * (b - a), axis=1)
	allowed = np.zeros_like(far, bool)
	sets = {"face": ("head", "neck", "chest"), "eye": ("head",), "shawl": ("head", "neck", "chest", "spine", "shoulder_r", "shoulder_l"), "coat": ("pelvis", "spine", "chest", "hem", "root", "shoulder_r", "shoulder_l", "elbow_r", "elbow_l"),
		"stumps": ("stump_r", "stump_l"), "arm_r": ("shoulder_r", "elbow_r", "hand_r"), "arm_l": ("shoulder_l", "elbow_l", "hand_l")}
	for k, piece in enumerate(PIECES):
		for name in sets[piece]:
			allowed[which == k, names.index(name)] = True
	far = np.where(allowed, far, 9.0)
	near = far.min(1, keepdims=True)
	w = np.exp(-(far - near) / 0.020) * allowed
	h = turned(co)
	hood = np.isin(which, [PIECES.index("shawl")]) & (co[:, 1] > 0.30) & (co[:, 2] > 0.50)
	skull = (which <= 1) & (h[:, 1] > -0.02)
	for pick in (hood, skull):
		w[pick] = 0.0
		w[pick, names.index("head")] = 1.0
	# Cloth that lies on the ground stays there: only the root and the train may carry it.
	lying = which == PIECES.index("coat")
	share = ramp(co[:, 2], 0.240, 0.030) * lying
	rest = np.zeros_like(w)
	train = ramp(co[:, 1], -0.18, -0.38)
	rest[:, names.index("hem")], rest[:, names.index("root")] = train, 1.0 - train
	w = w / w.sum(1, keepdims=True)
	w = w * (1 - share[:, None]) + rest * share[:, None]
	# Smooth along the edges, but leave the face, the fingers and the ground as they are.
	a, b = np.array([e.vertices[:] for e in mesh.edges]).T
	still = skull | (w[:, names.index("hand_r")] + w[:, names.index("hand_l")] > 0.97) | (co[:, 2] < 0.002)
	for _ in range(3):
		total, count = np.zeros_like(w), np.zeros(len(co), np.float32)
		for i, j in ((a, b), (b, a)):
			np.add.at(total, i, w[j])
			np.add.at(count, i, 1.0)
		mean = total / np.maximum(count, 1)[:, None]
		w = np.where(still[:, None], w, 0.5 * w + 0.5 * mean)
	order = np.argsort(-w, axis=1)
	np.put_along_axis(w, order[:, 4:], 0.0, axis=1)
	w /= w.sum(1, keepdims=True)
	ground = co[:, 2] < 0.002
	held = [names.index(n) for n in ("root", "hem", "hand_r", "hand_l", "stump_r", "stump_l")]
	assert w[ground][:, held].sum(1).min() > 0.995, "a point on the ground hangs on a bone that lifts"
	return names, w


def armature(obj, names, w):
	data = bpy.data.armatures.new("StarukhaRig")
	rig = bpy.data.objects.new("StarukhaRig", data)
	bpy.context.collection.objects.link(rig)
	bpy.ops.object.select_all(action="DESELECT")
	rig.select_set(True)
	bpy.context.view_layer.objects.active = rig
	bpy.ops.object.mode_set(mode="EDIT")
	for name, (head, tail, parent) in BONES.items():
		bone = data.edit_bones.new(name)
		bone.head, bone.tail = head, tail
		if parent:
			bone.parent = data.edit_bones[parent]
	bpy.ops.object.mode_set(mode="OBJECT")
	for k, name in enumerate(names):
		group = obj.vertex_groups.new(name=name)
		for i in np.flatnonzero(w[:, k] > 0.002):
			group.add([int(i)], float(w[i, k]), "REPLACE")
	obj.modifiers.new("rig", "ARMATURE").object = rig
	obj.parent = rig
	return rig


def export(obj, rig, path):
	mesh = obj.data
	for mat in bpy.data.materials:
		mat.name = "baked"
	slot = bpy.data.materials.new("starukha")
	assert slot.name == "starukha"
	mesh.materials.clear()
	mesh.materials.append(slot)
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	rig.select_set(True)
	bpy.context.view_layer.objects.active = rig
	os.makedirs(os.path.dirname(path), exist_ok=True)
	bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_normals=True, export_tangents=True,
		export_texcoords=True, export_materials="EXPORT", export_image_format="NONE", export_animations=False, export_skins=True, export_morph=False,
		export_def_bones=False, export_cameras=False, export_lights=False)
	print("GLB %s %d B" % (path, os.path.getsize(path)))


# ---------------------------------------------------------------- pictures of the work

def photograph(name, shots, materials=None):
	"""Plain grey clay or the baked maps, lit from one side."""
	scene = bpy.context.scene
	scene.render.resolution_x, scene.render.resolution_y = 720, 620
	scene.cycles.samples = 12
	world = bpy.data.worlds.new("w")
	world.use_nodes = True
	world.node_tree.nodes["Background"].inputs[0].default_value = (0.05, 0.055, 0.065, 1)
	scene.world = world
	lamp = bpy.data.objects.new("lamp", bpy.data.lights.new("lamp", "AREA"))
	lamp.data.energy, lamp.data.size = 34, 0.35
	bpy.context.collection.objects.link(lamp)
	cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
	bpy.context.collection.objects.link(cam)
	scene.camera = cam
	floor = t.to_object(t.box((8.0, 8.0, 0.02), t.at(z=-0.0101)), "floor", [bpy.data.materials.new("floor")])
	scene.view_settings.view_transform = "Standard"
	for tag, spot, look, lens in shots:
		cam.location = spot
		cam.rotation_euler = (Vector(look) - Vector(spot)).to_track_quat("-Z", "Y").to_euler()
		cam.data.lens = lens
		lamp.location = Vector(spot) + Vector((0.55, 0.0, 0.75))
		lamp.rotation_euler = (Vector(look) - lamp.location).to_track_quat("-Z", "Y").to_euler()
		scene.render.filepath = os.path.join(DRAFTS, "%s_%s.png" % (name, tag))
		bpy.ops.render.render(write_still=True)
	for o in (lamp, cam, floor):
		bpy.data.objects.remove(o)


SHOTS = (("stumps", (0.10, 1.25, 0.34), (0.0, 0.05, 0.16), 50), ("front", (0.75, 1.75, 0.80), (0.0, 0.10, 0.34), 42), ("face", (0.14, 0.98, 0.66), (0.0, 0.42, 0.60), 62), ("side", (2.10, 0.05, 0.75), (0.0, -0.15, 0.30), 42), ("back", (-1.05, -1.75, 1.10), (0.0, -0.20, 0.28), 42), ("hand", (0.62, 1.05, 0.42), (0.22, 0.56, 0.06), 60))


def clay(objects):
	grey = bpy.data.materials.new("clay")
	grey.use_nodes = True
	grey.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.42, 0.40, 0.38, 1)
	grey.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.7
	for o in objects:
		o.data.materials.clear()
		o.data.materials.append(grey)


def textured(obj, maps):
	mat = bpy.data.materials.new("shown")
	mat.use_nodes = True
	tree = mat.node_tree
	skin = tree.nodes["Principled BSDF"]

	def image(name, pixels):
		im = bpy.data.images.new(name, pixels.shape[1], pixels.shape[0], float_buffer=True, alpha=False)
		im.colorspace_settings.name = "Non-Color"
		full = np.ones((*pixels.shape[:2], 4), np.float32)
		full[..., :3] = pixels[..., :3]
		im.pixels.foreach_set(full.ravel())
		node = tree.nodes.new("ShaderNodeTexImage")
		node.image = im
		return node.outputs[0]
	tree.links.new(image("a", maps["albedo"]), skin.inputs["Base Color"])
	parts = tree.nodes.new("ShaderNodeSeparateColor")
	tree.links.new(image("o", maps["orm"]), parts.inputs[0])
	tree.links.new(parts.outputs[1], skin.inputs["Roughness"])
	bump = tree.nodes.new("ShaderNodeNormalMap")
	tree.links.new(image("n", maps["normal"]), bump.inputs["Color"])
	tree.links.new(bump.outputs[0], skin.inputs["Normal"])
	obj.data.materials.clear()
	obj.data.materials.append(mat)


# ---------------------------------------------------------------- the run

def sculpt():
	shapes, extra = {}, {}
	for name, make in (("face", head_shapes), ("eye", eye_shapes), ("arm_r", lambda: arm_shapes(1)), ("arm_l", lambda: arm_shapes(-1)), ("shawl", shawl_shapes), ("coat", coat_shapes), ("stumps", stump_shapes)):
		start = time.time()
		made = make()
		shapes[name] = made[:2]
		if len(made) > 2:
			extra[name] = made[2]
		print("SCULPT %-6s %7d points %.1fs" % (name, len(made[0]), time.time() - start), flush=True)
	return shapes, extra


def dress(shapes, extra):
	"""The high-poly pieces with their looks and the masks that only the sculpt knows."""
	skin, eye, wool, print_ = skin_look(), eye_look(), wool_look(), chintz_look()
	pieces = []
	for name in PIECES:
		p, q = shapes[name]
		obj = mesh_of(name + "_high", p, q, [{"face": skin, "eye": eye, "shawl": wool, "coat": print_}.get(name, skin)])
		zero = np.zeros(len(p), np.float32)
		h = turned(p)
		masks = {"hand": zero, "claw": zero, "socket": zero, "gum": zero, "iris": zero, "fringe": zero, "round": zero, "inner": zero, "bound": zero, "scar": zero}
		if name == "face":
			masks["socket"] = np.exp(-((np.hypot(np.abs(h[:, 0]) - 0.0305, (h[:, 2] - 0.003) * 1.1) / 0.0225) ** 4)) * ramp(h[:, 1], 0.03, 0.05)
			masks["gum"] = ramp(h[:, 1], 0.0730, 0.0650) * ramp(np.hypot(h[:, 0] * 0.55, h[:, 2] + 0.0735), 0.0125, 0.0095) * ramp(h[:, 1], 0.02, 0.035)
			for side in (-1, 1):  # the nostrils are only stained: a hole this small breaks the bake
				masks["gum"] = np.maximum(masks["gum"], ramp(np.linalg.norm(h - np.array((side * 0.0068 + 0.004, 0.1030, -0.0440)), axis=1), 0.0062, 0.0038))
		elif name == "eye":
			masks["iris"] = np.hypot(np.abs(h[:, 0]) - 0.0295, h[:, 2] - 0.0015)
		elif name.startswith("arm"):
			low = np.linalg.norm(p * np.array((1, 1, 1)) - np.array(WRIST) * np.array((1 if name == "arm_r" else -1, 1, 1)), axis=1)
			masks["hand"] = np.maximum(ramp(low, 0.34, 0.04), ramp(p[:, 2], 0.11, 0.03)) * ramp(p[:, 1], 0.14, 0.34)
			masks["claw"] = extra[name]
		elif name == "stumps":
			masks["bound"], masks["scar"] = np.clip(extra[name], 0.0, 1.0), np.clip(extra[name] - 1.0, 0.0, 1.0)
			masks["bound"] = np.where(extra[name] > 1.0, 0.0, masks["bound"])
			masks["hand"] = 0.95 * ramp(p[:, 2], 0.085, 0.020)
		elif name == "coat":
			masks["inner"] = extra[name]
			masks["fringe"] = fringe_of(p, shapes["shawl"][0])
			masks["round"] = np.arctan2(p[:, 0], p[:, 1] - 0.05) * 26.0
		for key, values in masks.items():
			tagged(obj, key, values)
		pieces.append(obj)
	return pieces


def fringe_of(points, edge):
	"""1 at the edge of the shawl, 0 six centimetres below it."""
	from mathutils.kdtree import KDTree
	sample = edge[::9]
	tree = KDTree(len(sample))
	for i, v in enumerate(sample):
		tree.insert(v, i)
	tree.balance()
	out = np.zeros(len(points), np.float32)
	close = np.flatnonzero((points[:, 2] > 0.20) & (points[:, 1] > -0.48) & (np.abs(points[:, 0]) < 0.22))
	for i in close:
		out[i] = tree.find(points[i])[2]
	out[close] = ramp(out[close], 0.062, 0.006)
	return out


def measure(obj, maps, which):
	"""The surfaces against their brief, read back from the finished pictures at the points they belong to."""
	mesh, uv = obj.data, obj.data.uv_layers.active.data
	size = maps["orm"].shape[0]
	spot = np.empty(len(uv) * 2, np.float32)
	uv.foreach_get("uv", spot)
	k = np.clip((spot.reshape(-1, 2) * size).astype(int), 0, size - 1)
	owner = np.empty(len(uv), np.int32)
	mesh.loops.foreach_get("vertex_index", owner)
	rough, light = maps["orm"][k[:, 1], k[:, 0], 1], maps["albedo"][k[:, 1], k[:, 0], :3].max(1)
	co = np.array([v.co for v in mesh.vertices])[owner]
	kind = which[owner]
	rows = {"wool": kind == 4, "skin": kind == 0, "hem": (kind == 5) & (co[:, 2] < 0.02) & (co[:, 2] > 0.001)}
	for name, pick in rows.items():
		print("ROUGH %-5s p10 %.2f p50 %.2f p90 %.2f" % (name, *np.percentile(rough[pick], (10, 50, 90))))
	eyes = rough[kind == 1]
	print("ROUGH eye   min %.2f of %d points; albedo p50 %.3f max %.3f" % (rough.min(), eyes.size, np.median(light), light.max()))
	assert np.percentile(rough[rows["wool"]], 50) > 0.86 and np.percentile(rough[rows["hem"]], 50) < 0.34 and 0.42 < np.percentile(rough[rows["skin"]], 50) < 0.66
	assert maps["orm"][..., 2].max() < 0.02, "nothing on her is metal"


def main():
	stage = t.option("stage", "final")
	os.makedirs(DRAFTS, exist_ok=True)
	t.reset({"final": 20, "draft": 6}.get(stage, 8))
	shapes, extra = sculpt()
	body = game_mesh(shapes)
	co = np.array([v.co for v in body.data.vertices], np.float32)
	which = near_piece(shapes, co)
	kind, face, under = unwrap(body, which)
	print("REGIONS %s face=%d under=%d" % (dict(zip(PIECES, np.bincount(kind, minlength=7))), face.sum(), under.sum()))
	names, w = weights(body, which)
	kit = t.Kit("starukha")
	kit.body = body
	body.data.materials.append(bpy.data.materials.new("starukha"))
	kit.check(BUDGET)
	if stage == "shape":
		high = [mesh_of(n + "_high", *shapes[n], []) for n in PIECES]
		clay(high + [body])
		body.hide_render = True
		photograph("high", SHOTS)
		body.hide_render = False
		for o in high:
			o.hide_render = True
		photograph("low", SHOTS)
		return
	kit.high = dress(shapes, extra)
	maps = kit.bake(SIZE if stage == "final" else SIZE // 2, 0.011)
	hit = (maps["albedo"][..., :3].sum(-1) > 1e-4).astype(np.float32)  # under the nose a ray can pass the sculpt by
	print("FILLED %.2f%% of the picture" % (100.0 * (1.0 - hit.mean())))
	t.fill_gaps(maps, hit)
	measure(body, maps, which)
	folder = os.path.join(t.ROOT, "assets", "textures", "pbr") if stage == "final" else DRAFTS
	stem = os.path.join(folder, "starukha")
	t.save(stem + "_albedo.webp", t.encode(maps["albedo"][..., :3] * GAME_LIGHT), quality=90)
	t.save(stem + "_normal.webp", maps["normal"][..., :3], quality=93)
	t.save(stem + "_orm.webp", maps["orm"][..., :3], quality=90)
	rig = armature(body, names, w)
	kit.high[0].hide_render = True
	textured(body, maps)
	photograph("baked", SHOTS)
	export(body, rig, os.path.join(MODELS if stage == "final" else DRAFTS, "starukha.glb"))


main()
