"""Bakes the four seamless micro-detail normal maps that the shaders lay over the large relief up close.

blender --background --factory-startup --threads 4 --python tools/blender/bake_micro_details.py -- [--only skin_cloth]

Each tile is real relief, pores, threads, sand, grain, standing on a torus so that it closes by itself, and Cycles reads its
tangent normals (OpenGL, +Y up). The pictures import as two-channel normal maps, which is why no roughness is packed beside
them: the shaders take it from the lean of the same texel, a steep grain scatters and a flat one shines.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
import bpy  # noqa: E402
import numpy as np  # noqa: E402
import tls_bake as t  # noqa: E402

SIZE = 256
DENSE = 512  # the relief is twice as fine as the picture
LEAN = 0.12  # DETAIL_LEAN of assets/shaders/micro_detail.gdshaderinc
BUDGET = 400_000  # bytes for all four


def fbm(cycles, seed, octaves=4, gain=0.55):
	"""Gradient noise with whole periods across (u, v)."""
	rng = np.random.default_rng(seed)
	total, norm = np.zeros((DENSE, DENSE), np.float32), 0.0
	for i in range(octaves):
		fu, fv = cycles[0] << i, cycles[1] << i
		if max(fu, fv) > DENSE // 4:
			break
		angle = rng.uniform(0, math.tau, (fv, fu))
		gx, gy = np.cos(angle), np.sin(angle)
		u, v = np.arange(DENSE) * fu / DENSE, np.arange(DENSE) * fv / DENSE
		iu, iv = u.astype(int), v.astype(int)
		du, dv = (u - iu)[None, :], (v - iv)[:, None]
		wu, wv = du * du * (3 - 2 * du), dv * dv * (3 - 2 * dv)

		def corner(a, b):
			spot = np.ix_((iv + b) % fv, (iu + a) % fu)
			return gx[spot] * (du - a) + gy[spot] * (dv - b)
		total += gain ** i * 1.5 * ((corner(0, 0) * (1 - wu) + corner(1, 0) * wu) * (1 - wv) + (corner(0, 1) * (1 - wu) + corner(1, 1) * wu) * wv).astype(np.float32)
		norm += gain ** i
	return total / norm


def bumps(count, low, high, seed, flat=1.0):
	"""Round grains or pits strewn over the torus: 0 beside them, up to 1 on their tops."""
	rng = np.random.default_rng(seed)
	out = np.zeros((DENSE, DENSE), np.float32)
	for _ in range(count):
		r = rng.uniform(low, high) * DENSE
		cu, cv, turn, long = rng.uniform(0, DENSE), rng.uniform(0, DENSE), rng.uniform(0, math.pi), rng.uniform(1.0, 1.6)
		reach = int(r * 1.7) + 2
		iu, iv = np.arange(int(cu) - reach, int(cu) + reach + 1), np.arange(int(cv) - reach, int(cv) + reach + 1)
		du, dv = (iu - cu)[None, :], (iv - cv)[:, None]
		a, b = (du * math.cos(turn) + dv * math.sin(turn)) / long, -du * math.sin(turn) + dv * math.cos(turn)
		dome = np.sqrt(np.clip(1.0 - (a * a + b * b) / (r * r), 0.0, 1.0)) ** flat * rng.uniform(0.6, 1.0)
		spot = np.ix_(iv % DENSE, iu % DENSE)
		out[spot] = np.maximum(out[spot], dome)
	return out


def grid():
	k = (np.arange(DENSE) + 0.5) / DENSE
	return k[None, :], k[:, None]


# Heights are in units of the tile's own side, so a slope of the field is a slope of the surface.

def skin_cloth():
	"""A loose weave worn into felt with pores between: it has to pass for damp wool and for old skin alike."""
	u, v = grid()
	bend = 0.0060 * fbm((5, 5), 1)
	warp = np.sin((u + bend) * math.tau * 26)
	weft = np.sin((v + bend.T) * math.tau * 26)
	thread = np.maximum(np.abs(warp) ** 0.7, np.abs(weft) ** 0.7)
	worn = np.clip(0.55 + 0.9 * fbm((4, 4), 2), 0.15, 1.0)
	return 0.0034 * thread * worn - 0.0046 * bumps(420, 0.006, 0.012, 3) + 0.0060 * fbm((18, 18), 4, 4, 0.7)


def plaster_brick():
	"""Sand in lime: single grains stand out, hollows are left where others have fallen out."""
	return 0.0105 * bumps(900, 0.005, 0.016, 11) - 0.0085 * bumps(150, 0.008, 0.024, 12, 0.6) + 0.0120 * fbm((7, 7), 13, 5, 0.62)


def wood_bark():
	"""Raised winter grain along v, split by checks; across the grain it is rough, along it smooth."""
	u, v = grid()
	wave = 0.020 * fbm((3, 2), 21, 3)
	rings = 0.5 + 0.5 * np.sin((u + wave) * math.tau * 15 + 1.6 * fbm((6, 1), 22, 3))
	fibre = fbm((56, 3), 23, 2, 0.6)
	check = np.clip(1.0 - np.abs(fbm((11, 1), 24, 2)) * 15.0, 0.0, 1.0) * np.clip(0.3 + 2.0 * fbm((4, 3), 25, 2), 0.0, 1.0)
	return 0.0095 * rings ** 1.6 + 0.0066 * fibre - 0.0150 * check + 0.0020 * fbm((40, 20), 26, 2)


def asphalt_grit():
	"""Crushed stone sitting in tar, its crowns polished by wheels."""
	stone = np.minimum(bumps(620, 0.010, 0.026, 31, 0.8), 0.72)
	return 0.0210 * stone + 0.0060 * bumps(1100, 0.004, 0.008, 32) + 0.0065 * fbm((16, 16), 33, 4, 0.65)


def levelled(height):
	"""Every tile leans alike on the whole, LEAN as a mean square, so that the shaders need one scale for depth and polish."""
	steep = ((np.roll(height, -1, 0) - np.roll(height, 1, 0)) ** 2 + (np.roll(height, -1, 1) - np.roll(height, 1, 1)) ** 2) * (DENSE / 2) ** 2
	low, high = 0.05, 20.0
	for _ in range(30):
		mid = (low * high) ** 0.5
		s = steep * mid * mid
		low, high = (mid, high) if (s / (1.0 + s)).mean() < LEAN else (low, mid)
	return height * mid


SETS = (skin_cloth, plaster_brick, wood_bark, asphalt_grit)


def relief(height):
	"""The tile as a mesh, run on past its own border so that nothing ends at the seam."""
	spare = 12
	pick = (np.arange(DENSE + 2 * spare + 1) - spare) % DENSE
	n = len(pick)
	k = (np.arange(n) - spare + 0.5) / DENSE
	x, y = np.meshgrid(k, k)
	mesh = bpy.data.meshes.new("relief")
	mesh.vertices.add(n * n)
	mesh.vertices.foreach_set("co", np.stack([x, y, height[np.ix_(pick, pick)]], -1).astype(np.float32).ravel())
	i = (np.arange(n - 1)[:, None] * n + np.arange(n - 1)[None, :]).ravel()
	quads = np.stack([i, i + 1, i + n + 1, i + n], -1).astype(np.int32)
	mesh.loops.add(quads.size)
	mesh.polygons.add(len(quads))
	mesh.loops.foreach_set("vertex_index", quads.ravel())
	mesh.polygons.foreach_set("loop_start", np.arange(len(quads), dtype=np.int32) * 4)
	mesh.update(calc_edges=True)
	mesh.shade_smooth()
	mesh.materials.append(t.Graph("relief").finish((0.5, 0.5, 0.5), 0.9, 0.0, 1.0))
	obj = bpy.data.objects.new("relief", mesh)
	bpy.context.collection.objects.link(obj)
	return obj


def seam(picture):
	"""The step across the border against the step inside: 1.0 is a perfect tile."""
	worst = 0.0
	for axis in (0, 1):
		a = np.moveaxis(picture, axis, 0)
		worst = max(worst, np.abs(a[0] - a[-1]).mean() / np.abs(a[1:] - a[:-1]).mean())
	return worst


def main():
	only, total = t.option("only"), 0
	for make in SETS:
		name = make.__name__
		path = os.path.join(t.TEXTURES, "detail_%s_normal.webp" % name)
		if not only or name in only.split(","):
			t.reset(16)
			t.GRAPHS.clear()
			kit = t.Kit(name)
			kit.high = [relief(levelled(make()))]
			kit.body = t.to_object(t.box((1.0, 1.0, 0.001), t.at(0.5, 0.5)), name, [bpy.data.materials.new("tile")])
			layer = kit.body.data.uv_layers.new(name="UVMap")
			for p in kit.body.data.polygons:
				for i in p.loop_indices:
					spot = kit.body.data.vertices[kit.body.data.loops[i].vertex_index].co
					layer.data[i].uv = (spot.x, spot.y) if p.normal.z > 0.5 else (3.0, 3.0)
			normal = kit.bake(SIZE, 0.06, ["normal"], False, False)["normal"][..., :3]
			lean = normal[..., :2] * 2.0 - 1.0
			print("DETAIL %-14s seam %.2f, mean lean %.3f %.3f, mean square %.4f" % (name, seam(normal), *lean.reshape(-1, 2).mean(0), (lean ** 2).sum(-1).mean()))
			assert abs((lean ** 2).sum(-1).mean() - LEAN) < 0.03, "the shaders expect another depth"
			assert seam(normal) < 1.5, "the tile shows its border"
			assert np.abs(lean.reshape(-1, 2).mean(0)).max() < 0.02, "the tile leans to one side"
			t.save(path, normal, quality=90)
		total += os.path.getsize(path)
	print("DETAIL total %d of %d B" % (total, BUDGET))
	assert total < BUDGET


main()
