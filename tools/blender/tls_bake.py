"""Shared headless helpers of the 1980s kit: geometry, weathering nodes and high-to-low Cycles bakes.

Written against Blender 5.3.1. Blender space: +X is a car's nose, -Y is the front of a prop, +Z is up; the glTF
exporter turns that into Godot's +X, +Z and +Y. All lengths are metres, all colours are written as sRGB.
"""
import math
import os
import sys
import time

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MODELS = os.path.join(ROOT, "assets", "models", "period_1980s")
TEXTURES = os.path.join(ROOT, "assets", "textures", "pbr")
THREADS = 4  # the PC is shared with a second session
MUD = (0.27, 0.225, 0.18)
RUST = (0.33, 0.165, 0.085)
ASIDE = 2.6  # a part further out along +X stands there for the bake alone and is cut off before the export
SHAPES_ONLY = False  # shape checks need neither weathering nor the parts that only the bake sees


def option(name, default=None):
	"""A value behind `--` on the command line, such as `--only sedan`."""
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	return args[args.index("--" + name) + 1] if "--" + name in args else default


def reset(samples):
	bpy.ops.wm.read_factory_settings(use_empty=True)
	scene = bpy.context.scene
	scene.render.engine = "CYCLES"
	scene.cycles.device = "CPU"
	scene.cycles.samples = samples
	scene.cycles.use_adaptive_sampling = False
	scene.cycles.use_denoising = False
	scene.render.threads_mode = "FIXED"
	scene.render.threads = THREADS
	return scene


def linear(rgb):
	return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb)


# ---------------------------------------------------------------- geometry

def placed(bm, matrix):
	bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
	if matrix.determinant() < 0.0:
		bmesh.ops.reverse_faces(bm, faces=bm.faces)
	return bm


def at(x=0.0, y=0.0, z=0.0, rx=0.0, ry=0.0, rz=0.0):
	turn = Matrix.Rotation(math.radians(rz), 4, "Z") @ Matrix.Rotation(math.radians(ry), 4, "Y") @ Matrix.Rotation(math.radians(rx), 4, "X")
	return Matrix.Translation((x, y, z)) @ turn


def bevel(bm, width, angle=30.0, segments=1):
	edges = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(angle)]
	bmesh.ops.bevel(bm, geom=edges, offset=width, segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True)
	return bm


def box(size, where=None, edge=0.0):
	bm = bmesh.new()
	bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((*size, 1.0)))
	if edge > 0.0:
		bevel(bm, edge)
	return placed(bm, where) if where is not None else bm


def loft(rings, caps=True):
	"""Closed rings of equal length, joined in order."""
	bm = bmesh.new()
	skin = [[bm.verts.new(p) for p in ring] for ring in rings]
	count = len(rings[0])
	for a, b in zip(skin, skin[1:]):
		for i in range(count):
			quad = [a[i], a[(i + 1) % count], b[(i + 1) % count], b[i]]
			bm.faces.new(quad)
	if caps:
		bm.faces.new(list(reversed(skin[0])))
		bm.faces.new(skin[-1])
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return bm


def prism(outline, depth, where=None, edge=0.0):
	"""A (y, z) outline extruded along X, centred on it."""
	bm = loft([[(-depth / 2, y, z) for y, z in outline], [(depth / 2, y, z) for y, z in outline]])
	if edge > 0.0:
		bevel(bm, edge)
	return placed(bm, where) if where is not None else bm


def lathe(profile, sides, where=None):
	"""(radius, height) points turned round Z. A zero radius closes to a point."""
	bm = bmesh.new()
	rings = []
	for r, z in profile:
		if r <= 1e-6:
			rings.append([bm.verts.new((0.0, 0.0, z))])
		else:
			rings.append([bm.verts.new((r * math.cos(math.tau * i / sides), r * math.sin(math.tau * i / sides), z)) for i in range(sides)])
	for a, b in zip(rings, rings[1:]):
		for i in range(sides):
			j = (i + 1) % sides
			face = [a[0], b[j], b[i]] if len(a) == 1 else ([a[i], a[j], b[0]] if len(b) == 1 else [a[i], a[j], b[j], b[i]])
			bm.faces.new(face)
	for ring in (rings[0], rings[-1]):
		if len(ring) > 1:
			bm.faces.new(ring)
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return placed(bm, where) if where is not None else bm


def tube(line, radii, sides):
	"""A round bar along a line; one radius or one for each point."""
	line = [Vector(p) for p in line]
	radii = [radii] * len(line) if isinstance(radii, (int, float)) else radii
	rings = []
	across = Vector((1.0, 0.0, 0.0))
	for i, p in enumerate(line):
		axis = (line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]).normalized()
		across = across - axis * axis.dot(across)
		if across.length < 0.05:
			across = axis.orthogonal()
		across.normalize()
		side = axis.cross(across)
		rings.append([p + (across * math.cos(math.tau * k / sides) + side * math.sin(math.tau * k / sides)) * radii[i] for k in range(sides)])
	return loft(rings)


def curve(points, steps):
	"""A Catmull-Rom line through the points."""
	pts = [Vector(p) for p in points]
	pts = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
	out = []
	for i in range(1, len(pts) - 2):
		a, b, c, d = pts[i - 1:i + 3]
		for k in range(steps):
			t = k / steps
			out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
	return out + [pts[-2]]


def lettering(body, height, depth, where, width, bold=0.012):
	"""Raised letters that read along +X and look towards -Y, at most `width` long."""
	if SHAPES_ONLY:
		return bmesh.new()
	font = os.path.join(bpy.utils.system_resource("DATAFILES", path="fonts"), "Inter.woff2")
	cut = bpy.data.curves.new("letters", "FONT")
	cut.body = body
	cut.font = bpy.data.fonts.load(font, check_existing=True)
	cut.align_x, cut.align_y = "CENTER", "CENTER"
	cut.size, cut.extrude, cut.offset = 1.0, depth / 2, bold
	cut.resolution_u = 4
	holder = bpy.data.objects.new("letters", cut)
	bpy.context.collection.objects.link(holder)
	bpy.context.view_layer.update()
	mesh = bpy.data.meshes.new_from_object(holder.evaluated_get(bpy.context.evaluated_depsgraph_get()))
	bpy.data.objects.remove(holder)
	bm = bmesh.new()
	bm.from_mesh(mesh)
	bpy.data.meshes.remove(mesh)
	ys = [v.co.y for v in bm.verts]
	scale = height / (max(ys) - min(ys))
	squeeze = min(1.0, width / ((max(v.co.x for v in bm.verts) - min(v.co.x for v in bm.verts)) * scale))
	placed(bm, Matrix.Translation((0.0, -(max(ys) + min(ys)) / 2 * scale, 0.0)) @ Matrix.Diagonal((scale * squeeze, scale, 1.0, 1.0)))
	return placed(bm, where @ Matrix.Rotation(math.radians(90.0), 4, "X"))


def cut_out(bm, cutter):
	"""Boolean difference; both solids have to be closed."""
	slots = [bpy.data.materials.new("slot") for _ in range(4)]  # without slots the solver forgets which face is glass
	objects = [to_object(m, "bool", slots) for m in (bm, cutter)]
	mod = objects[0].modifiers.new("cut", "BOOLEAN")
	mod.object, mod.operation, mod.solver = objects[1], "DIFFERENCE", "EXACT"
	mesh = bpy.data.meshes.new_from_object(objects[0].evaluated_get(bpy.context.evaluated_depsgraph_get()))
	out = bmesh.new()
	out.from_mesh(mesh)
	for obj in objects:
		bpy.data.objects.remove(obj)
	bmesh.ops.remove_doubles(out, verts=out.verts, dist=0.0004)
	bmesh.ops.dissolve_degenerate(out, edges=out.edges, dist=0.0004)
	return out


def half(bm):
	"""Keeps y >= 0; the kit puts the mirrored side back on the same texels."""
	geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
	bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, 0), plane_no=(0, -1, 0), clear_outer=True, dist=0.0005)
	for v in bm.verts:
		if abs(v.co.y) < 0.0008:
			v.co.y = 0.0
	return bm


def slim(bm, angle=1.2):
	"""Dissolves the edges between cells that lie in one plane."""
	bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(angle), use_dissolve_boundaries=False, verts=bm.verts, edges=bm.edges, delimit={"MATERIAL"})
	return bm


def ribbon(tree, points, ray, width, lift=0.003, dip=0.0025, step=0.03):
	"""A shut line laid on a body: a shallow V that the bake reads as a groove."""
	dense = []
	for a, b in zip(points, points[1:]):
		a, b = Vector(a), Vector(b)
		n = max(1, int((b - a).length / step))
		dense += [a.lerp(b, k / n) for k in range(n)]
	dense.append(Vector(points[-1]))
	hits = [h for h in (tree.ray_cast(p, Vector(ray)) for p in dense) if h[0] is not None]
	bm = bmesh.new()
	rows = []
	for i, hit in enumerate(hits):
		along = (hits[min(i + 1, len(hits) - 1)][0] - hits[max(i - 1, 0)][0]).normalized()
		out = hit[1] if hit[1].dot(Vector(ray)) < 0 else -hit[1]
		side = along.cross(out).normalized() * width / 2
		rows.append([bm.verts.new(hit[0] - side + out * lift), bm.verts.new(hit[0] + out * (lift - dip)), bm.verts.new(hit[0] + side + out * lift)])
	for a, b in zip(rows, rows[1:]):
		for k in range(2):
			bm.faces.new([a[k], a[k + 1], b[k + 1], b[k]])
	for f in bm.faces:
		f.normal_update()
		if f.normal.dot(Vector(ray)) > 0:
			f.normal_flip()
	return bm


def to_object(bm, name, materials):
	mesh = bpy.data.meshes.new(name)
	bm.to_mesh(mesh)
	for m in materials:
		mesh.materials.append(m)
	obj = bpy.data.objects.new(name, mesh)
	bpy.context.collection.objects.link(obj)
	return obj


# ---------------------------------------------------------------- weathering

class Graph:
	"""Short names for shader maths. Every value is a socket or a number."""

	def __init__(self, name):
		self.mat = bpy.data.materials.new(name)
		self.mat.use_nodes = True
		self.tree = self.mat.node_tree
		self.tree.nodes.clear()
		self.out = self.tree.nodes.new("ShaderNodeOutputMaterial")
		self.geo = self.tree.nodes.new("ShaderNodeNewGeometry")
		self.pos = self.geo.outputs["Position"]
		self.xyz = self.node("ShaderNodeSeparateXYZ", Vector=self.pos).outputs
		self.channels = {}

	def node(self, kind, props=None, **inputs):
		n = self.tree.nodes.new(kind)
		for k, v in (props or {}).items():
			setattr(n, k, v)
		for k, v in inputs.items():
			self.feed(n.inputs[k], v)
		return n

	def feed(self, socket, value):
		if isinstance(value, bpy.types.NodeSocket):
			self.tree.links.new(value, socket)
		elif isinstance(value, tuple) and len(value) == 3 and socket.type == "RGBA":
			socket.default_value = (*linear(value), 1.0)
		else:
			socket.default_value = value

	def math(self, op, a, b=0.0, c=None, clamp=False):
		n = self.tree.nodes.new("ShaderNodeMath")
		n.operation, n.use_clamp = op, clamp
		for i, v in enumerate((a, b) if c is None else (a, b, c)):
			self.feed(n.inputs[i], v)
		return n.outputs[0]

	def add(self, *parts):
		total = parts[0]
		for p in parts[1:]:
			total = self.math("ADD", total, p)
		return total

	def mul(self, *parts):
		total = parts[0]
		for p in parts[1:]:
			total = self.math("MULTIPLY", total, p)
		return total

	def flip(self, a):
		return self.math("SUBTRACT", 1.0, a, clamp=True)

	def step(self, value, low, high):
		"""0 below `low`, 1 above `high`; swap the two to turn it round."""
		n = self.tree.nodes.new("ShaderNodeMapRange")
		n.interpolation_type = "SMOOTHSTEP"
		turn = low > high
		for name, v in (("Value", value), ("From Min", min(low, high)), ("From Max", max(low, high)), ("To Min", 1.0 if turn else 0.0), ("To Max", 0.0 if turn else 1.0)):
			self.feed(n.inputs[name], v)
		return n.outputs[0]

	def mix(self, fac, a, b):
		n = self.tree.nodes.new("ShaderNodeMix")
		n.data_type = "RGBA"
		slot = {s.identifier: s for s in n.inputs}
		self.feed(slot["Factor_Float"], fac)
		self.feed(slot["A_Color"], a)
		self.feed(slot["B_Color"], b)
		return next(s for s in n.outputs if s.identifier == "Result_Color")

	def blend(self, fac, a, b):
		return self.add(self.mul(a, self.flip(fac)), self.mul(b, fac))

	def shade(self, colour, value):
		n = self.tree.nodes.new("ShaderNodeVectorMath")
		n.operation = "SCALE"
		if isinstance(colour, tuple):
			n.inputs[0].default_value = linear(colour)
		else:
			self.feed(n.inputs[0], colour)
		self.feed(n.inputs["Scale"], value)
		return n.outputs[0]

	def noise(self, scale, detail=4.0, rough=0.55, stretch=None, seed=0.0):
		spot = self.pos
		if stretch is not None or seed:
			spot = self.node("ShaderNodeMapping", Vector=self.pos, Location=(seed, seed * 1.7, seed * 2.3), Scale=stretch or (1.0, 1.0, 1.0)).outputs[0]
		return self.node("ShaderNodeTexNoise", Vector=spot, Scale=scale, Detail=detail, Roughness=rough).outputs[0]

	def ao(self, reach, samples=6):
		return self.node("ShaderNodeAmbientOcclusion", {"samples": samples}, Distance=reach).outputs["AO"]

	def edge(self, radius):
		"""How far a rounded normal leans off the flat one, for wear, and a tighter one for the normal map."""
		round_ = self.node("ShaderNodeBevel", {"samples": 8}, Radius=radius * 2.2).outputs[0]
		dot = self.tree.nodes.new("ShaderNodeVectorMath")
		dot.operation = "DOT_PRODUCT"
		self.feed(dot.inputs[0], round_)
		self.feed(dot.inputs[1], self.geo.outputs["Normal"])
		return self.step(self.flip(dot.outputs["Value"]), 0.001, 0.040), self.node("ShaderNodeBevel", {"samples": 6}, Radius=radius).outputs[0]

	def finish(self, colour, rough, metal, cavity, normal=None, cover=1.0, height=None):
		pack = self.node("ShaderNodeCombineColor", Red=cavity, Green=rough, Blue=metal).outputs[0]
		self.channels = {"albedo": colour, "orm": pack, "cover": cover, "height": height}
		self.glow = self.node("ShaderNodeEmission")
		self.skin = self.node("ShaderNodeBsdfPrincipled", Roughness=1.0)
		if normal is not None:
			self.feed(self.skin.inputs["Normal"], normal)
		self.mat["graph"] = True
		GRAPHS[self.mat.name] = self
		return self.mat

	def show(self, channel):
		if channel == "normal":
			self.tree.links.new(self.skin.outputs[0], self.out.inputs["Surface"])
			return
		value = self.channels[channel]
		if isinstance(value, bpy.types.NodeSocket):
			self.tree.links.new(value, self.glow.inputs["Color"])
		else:
			for link in list(self.glow.inputs["Color"].links):
				self.tree.links.remove(link)
			tint = linear(value) if isinstance(value, tuple) else (value or 0.0,) * 3
			self.glow.inputs["Color"].default_value = (*tint, 1.0)
		self.tree.links.new(self.glow.outputs[0], self.out.inputs["Surface"])


GRAPHS = {}


def weathered(name, base, rough=0.82, metal=0.0, vary=0.16, wear=0.0, under=(0.36, 0.33, 0.30), under_metal=0.0, rust=0.0, streaks=0.0,
		mud=None, grime=0.75, reach=0.10, bump=0.0004, grit=120.0, radius=0.004, grain=None, overlay=False, dust=0.0, each=0.0,
		foot=0.0, weep=None):
	"""Paint, iron, rubber, wood or glass that has stood outside for ten winters.

	wear: 0..1 chipped arrises. rust: 0..1 blooms under the chips and at the foot. mud: (from, to, amount) in height.
	overlay: the albedo holds the dirt alone and `cover` says where, so the paint below takes any tint.
	foot: the height from which rust climbs. weep: (top, length, tint) of the long stains that run down from a ledge.
	each: how far loose pieces of one mesh, such as bricks, differ in tone.
	"""
	if SHAPES_ONLY:
		return bpy.data.materials.new(name)
	g = Graph(name)
	broad, patch, fine = g.noise(2.6, 5.0), g.noise(13.0, 5.0, 0.62), g.noise(64.0, 4.0, 0.65)
	if grain is not None:
		fine = g.noise(1.0, 6.0, 0.62, grain)
	arris, round_ = g.edge(radius)
	near = g.ao(reach)
	wide = g.ao(reach * 5.0)
	open_ = g.step(near, 0.45, 0.80)
	tone = g.add(1.0 - vary, g.mul(vary, broad), g.mul(vary * 0.8, patch), g.mul(vary * 0.7, fine))
	if each > 0.0:
		tone = g.mul(tone, g.add(1.0 - 0.5 * each, g.mul(each, g.geo.outputs["Random Per Island"])))
	colour = g.shade(base, tone)
	paint, cover = colour, 0.0
	gloss, shine = g.add(rough - 0.05, g.mul(0.10, patch)), metal

	def lay(tint, fac, r, m):
		nonlocal paint, cover, gloss, shine
		if overlay:
			total = g.flip(g.mul(g.flip(cover), g.flip(fac)))
			paint = g.mix(g.math("DIVIDE", fac, g.math("MAXIMUM", total, 0.001), clamp=True), paint, tint)
			cover = total
		else:
			paint = g.mix(fac, paint, tint)
		gloss, shine = g.blend(fac, gloss, r), g.blend(fac, shine, m)

	if dust > 0.0:
		lay((0.40, 0.375, 0.34), g.mul(dust, g.step(g.add(g.mul(0.6, broad), g.mul(0.4, fine)), 0.30, 0.72)), 0.90, 0.0)
	if streaks > 0.0:
		run = g.mul(g.step(g.noise(1.0, 3.0, 0.5, (46.0, 46.0, 1.5)), 0.52, 0.72), g.step(broad, 0.42, 0.62))
		lay((0.24, 0.135, 0.085), g.mul(streaks, run), 0.92, 0.0)
	if wear > 0.0:
		chip = g.add(g.mul(0.62, g.mul(arris, open_)), g.mul(0.42, patch), g.mul(0.24, fine))
		limit = 0.98 - 0.42 * wear
		lay(under, g.step(chip, limit, limit + 0.035), 0.78, under_metal)
		if rust > 0.0:
			lay(g.mix(fine, tuple(c * 0.55 for c in RUST), RUST), g.mul(min(1.0, 0.5 + rust), g.step(chip, limit + 0.045, limit + 0.11)), 0.95, 0.0)
	if rust > 0.0:
		foot = g.add(g.mul(0.42, g.step(g.xyz[2], foot + 0.34, foot)), g.mul(0.80, patch), g.mul(0.25, g.flip(near)))
		lay(g.mix(patch, tuple(c * 0.6 for c in RUST), RUST), g.mul(rust, g.step(foot, 0.72, 0.92)), 0.95, 0.0)
	if weep is not None:
		top, length, tint = weep
		tongue = g.add(g.noise(1.0, 3.0, 0.55, (31.0, 31.0, 0.55)), g.mul(0.34, g.step(g.xyz[2], top - length, top)), g.mul(0.14, patch))
		lay(tint, g.mul(0.78, g.step(tongue, 0.80, 1.00), g.step(g.xyz[2], top - length, top - 0.55 * length)), 0.90, 0.0)
	lay((0.085, 0.072, 0.060), g.mul(grime, g.step(g.add(near, g.mul(0.22, patch)), 0.98, 0.42)), 0.92, 0.0)
	if mud is not None:
		low, high, amount = mud
		splash = g.add(g.xyz[2], g.mul((high - low) * 0.9, g.math("SUBTRACT", patch, 0.5)), g.mul((high - low) * 0.5, g.math("SUBTRACT", fine, 0.5)))
		lay(g.mix(fine, tuple(c * 0.72 for c in MUD), MUD), g.mul(amount, g.step(splash, high, low)), 0.94, 0.0)
	rise = g.add(g.mul(0.7, fine), g.mul(0.3, g.noise(grit, 2.0)))
	bumped = g.node("ShaderNodeBump", Strength=1.0, Distance=bump, Height=rise, Normal=round_).outputs[0]
	cavity = g.math("MINIMUM", g.add(0.25, g.mul(0.75, near)), g.add(0.40, g.mul(0.60, wide)))
	return g.finish(paint, g.math("MINIMUM", gloss, 0.98), shine, cavity, bumped, cover if overlay else 1.0)


# ---------------------------------------------------------------- kit

class Kit:
	"""Parts of one model. A part is unwrapped once; its copies and its mirror image share those texels."""

	def __init__(self, name):
		self.name = name
		self.low = []
		self.aside = Matrix.Translation((6.0, 0.0, 0.0))
		self.high = []
		self.see_through = []

	def add(self, bm, skins, density=1.0, copies=(Matrix.Identity(4),), high=True, aside=False, unseen=()):
		"""skins: one (slot, material) for the whole part or a list that the faces index.

		unseen: directions whose faces nobody can look at; they get a fifth of the texels.
		aside: the part is baked from a stand-in, `kit.aside`, so that it leaves no print on what it covers.
		"""
		skins = skins if isinstance(skins, list) else [skins]
		if aside:
			self.detail(placed(bm.copy(), self.aside), [s[1] for s in skins])
			copies, high = [self.aside, *copies], False
		bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
		self.low.append((bm, skins, density, copies, unseen))
		if SHAPES_ONLY:
			spot = sum((v.co for v in bm.verts), Vector()) / max(len(bm.verts), 1)
			print("PART %4d x%d %s at %.2f %.2f %.2f" % (len(bm.faces), len(copies), skins[0][0], *spot))
			return
		if high:
			for m in copies:
				self.detail(placed(bm.copy(), m), [s[1] for s in skins])

	def add_round(self, turned, sides, skins, density=1.0, copies=(Matrix.Identity(4),), fine=40, unseen=()):
		"""`turned(sides)` builds the same round part coarse for the game and fine for the bake."""
		self.add(turned(sides), skins, density, copies, high=False, unseen=unseen)
		if not SHAPES_ONLY:
			for m in copies:
				smooth = placed(turned(fine), m)
				for f in smooth.faces:
					f.smooth = True
				for e in smooth.edges:
					e.smooth = len(e.link_faces) == 2 and e.calc_face_angle(0.0) < math.radians(28.0)
				self.detail(smooth, [s[1] for s in skins] if isinstance(skins, list) else skins[1])

	def detail(self, bm, materials, glassy=False):
		"""Seen by the bake only."""
		if SHAPES_ONLY:
			return
		materials = materials if isinstance(materials, list) else [materials]
		(self.see_through if glassy else self.high).append(to_object(bm, self.name + "_high", materials))

	def assemble(self, margin, **pack):
		"""pack: more options for the island packer; the plain one takes minutes on hundreds of small islands."""
		slots = []
		parts = []
		for bm, skins, density, copies, _ in self.low:
			for slot, _ in skins:
				if slot not in slots:
					slots.append(slot)
			obj = to_object(bm, "part", [])
			obj.data.shade_smooth()
			obj.data.set_sharp_from_angle(angle=math.radians(47.0))
			parts.append(obj)
		mats = [bpy.data.materials.new(s) for s in slots]
		for obj in parts:
			obj.select_set(True)
		bpy.context.view_layer.objects.active = parts[0]
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_all(action="SELECT")
		bpy.ops.uv.smart_project(angle_limit=math.radians(58.0), island_margin=0.0, scale_to_bounds=False)
		bpy.ops.object.mode_set(mode="OBJECT")
		for obj, (_, _, density, _, unseen) in zip(parts, self.low):
			uv = obj.data.uv_layers.active.data
			flat = np.empty(len(uv) * 2, np.float32)
			uv.foreach_get("uv", flat)
			# The projection has normalised each part: put one texel size back on all of them.
			tri = flat.reshape(-1, 3, 2)
			a, b = tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]
			plan = np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]).sum() / 2
			skin = sum(p.area for p in obj.data.polygons)
			flat *= math.sqrt(skin / max(plan, 1e-9)) * density
			for p in obj.data.polygons:
				if any(p.normal.dot(Vector(way)) > 0.95 for way in unseen):
					flat[p.loop_start * 2:(p.loop_start + p.loop_total) * 2] *= 0.2
			uv.foreach_set("uv", flat)
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_all(action="SELECT")
		bpy.ops.uv.select_all(action="SELECT")
		bpy.ops.uv.pack_islands(rotate=True, scale=True, margin_method="FRACTION", margin=margin, **pack)
		bpy.ops.object.mode_set(mode="OBJECT")
		pieces = []
		for obj, (_, skins, _, copies, _) in zip(parts, self.low):
			for k, m in enumerate(copies):
				bm = bmesh.new()
				bm.from_mesh(obj.data)
				placed(bm, m)
				uv = bm.loops.layers.uv.active
				for f in bm.faces:
					f.material_index = slots.index(skins[min(f.material_index, len(skins) - 1)][0])
					for loop in f.loops:
						loop[uv].uv.x += 1.0 if k else 0.0
				pieces.append(to_object(bm, "piece", mats))
			bpy.data.objects.remove(obj)
		self.body = joined(pieces, self.name)
		mod = self.body.modifiers.new("even", "WEIGHTED_NORMAL")
		mod.keep_sharp = True
		mesh = bpy.data.meshes.new_from_object(self.body.evaluated_get(bpy.context.evaluated_depsgraph_get()))
		self.body.modifiers.clear()
		self.body.data = mesh
		mesh.name = self.name
		return self.body

	def drop_stand_ins(self):
		mesh = self.body.data
		out = [v.co.x > ASIDE for v in mesh.vertices]
		if not any(out):
			return
		bpy.ops.object.select_all(action="DESELECT")
		self.body.select_set(True)
		bpy.context.view_layer.objects.active = self.body
		mesh.polygons.foreach_set("select", [False] * len(mesh.polygons))
		mesh.edges.foreach_set("select", [out[a] for a, _ in (e.vertices for e in mesh.edges)])
		mesh.vertices.foreach_set("select", out)
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_mode(type="VERT")
		bpy.ops.mesh.delete(type="VERT")
		bpy.ops.object.mode_set(mode="OBJECT")

	def bake(self, size, reach, channels=("albedo", "orm", "normal"), alpha=False, standing=True):
		"""standing: the prop has the ground under it, which darkens its foot. A tile is a surface by itself."""
		high = joined(self.high, self.name + "_high")
		sources = [high]
		if self.see_through:
			panes = joined(self.see_through, self.name + "_panes")
			panes.visible_shadow = False  # a pane must not darken what stands behind it
			sources.append(panes)
		if standing:
			ground = to_object(box((8.0, 8.0, 0.02), at(z=-0.0101)), "ground", [weathered("ground", (0.3, 0.3, 0.3))])
		maps = {}
		for channel in list(channels) + (["cover"] if alpha else []):
			start = time.time()
			image = bpy.data.images.new(channel, size, size, float_buffer=True, alpha=True)
			image.colorspace_settings.name = "Non-Color"
			for mat in self.body.data.materials:
				mat.use_nodes = True
				node = mat.node_tree.nodes.new("ShaderNodeTexImage")
				node.image = image
				mat.node_tree.nodes.active = node
			for graph in GRAPHS.values():
				graph.show(channel)
			bpy.ops.object.select_all(action="DESELECT")
			for obj in sources + [self.body]:
				obj.select_set(True)
			bpy.context.view_layer.objects.active = self.body
			bpy.ops.object.bake(type="NORMAL" if channel == "normal" else "EMIT", use_selected_to_active=True, cage_extrusion=reach, max_ray_distance=reach * 2.6,
				margin=0 if channel == "cover" else 12, margin_type="EXTEND", normal_space="TANGENT", use_clear=True)
			maps[channel] = pixels(image)
			print("BAKED %s %s %.1fs" % (self.name, channel, time.time() - start), flush=True)
		if standing:
			bpy.data.objects.remove(ground)
		self.maps = maps
		self.high, self.see_through = [high], []
		return maps

	def export(self):
		"""Back onto one UV tile, plain named slots, no pictures: the game binds its own compressed maps."""
		mesh = self.body.data
		uv = mesh.uv_layers.active.data
		flat = np.empty(len(uv) * 2, np.float32)
		uv.foreach_get("uv", flat)
		flat = flat.reshape(-1, 2)
		flat[flat[:, 0] > 1.0 + 1e-5, 0] -= 1.0
		uv.foreach_set("uv", flat.ravel())
		slots = [mat.name.split(".")[0] for mat in mesh.materials]
		for mat in bpy.data.materials:
			mat.name = "baked"  # a high-poly skin may hold the plain name, and the slot would leave as "paint.001"
		for mat, slot in zip(mesh.materials, slots):
			mat.name = slot
			assert mat.name == slot, mat.name
			mat.node_tree.nodes.clear()
			out = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
			skin = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
			mat.node_tree.links.new(skin.outputs[0], out.inputs["Surface"])
		bpy.ops.object.select_all(action="DESELECT")
		self.body.select_set(True)
		bpy.context.view_layer.objects.active = self.body
		path = os.path.join(MODELS, self.name + ".glb")
		bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_normals=True, export_tangents=True,
			export_texcoords=True, export_materials="EXPORT", export_image_format="NONE", export_animations=False, export_skins=False, export_morph=False,
			export_cameras=False, export_lights=False)
		return path

	def check(self, budget, open_slots=()):
		"""Triangles, a foot at zero, closed skins and outward normals; raises when one is wrong."""
		mesh = self.body.data
		mesh.calc_loop_triangles()
		co = np.array([v.co for v in mesh.vertices])
		tris = np.array([t.vertices for t in mesh.loop_triangles])
		slot = np.array([t.material_index for t in mesh.loop_triangles])
		names = [m.name.split(".")[0] for m in mesh.materials]
		solid = tris[[names[s] not in open_slots for s in slot]]
		_, key = np.unique(np.round(co, 4), axis=0, return_inverse=True)
		key = key.reshape(-1)[solid]
		key = key[(key[:, 0] != key[:, 1]) & (key[:, 1] != key[:, 2]) & (key[:, 0] != key[:, 2])]
		edges = np.concatenate([key[:, [0, 1]], key[:, [1, 2]], key[:, [2, 0]]])
		span = int(edges.max()) + 1
		there, n_there = np.unique(edges[:, 0] * span + edges[:, 1], return_counts=True)
		back, n_back = np.unique(edges[:, 1] * span + edges[:, 0], return_counts=True)
		leaks = np.setxor1d(there, back).size + int((n_there != n_back).sum() if there.size == back.size else 0)
		a, b, c = (co[solid[:, i]] for i in range(3))
		volume = float((np.cross(a, b) * c).sum() / 6.0)
		low, high = co.min(0), co.max(0)
		print("CHECK %s tris=%d/%d min_y=%.4f open_edges=%d volume=%.4f size=%.3fx%.3fx%.3f slots=%s" % (
			self.name, len(tris), budget, low[2], leaks, volume, *(high - low), names), flush=True)
		assert len(tris) <= budget, "over the triangle budget"
		assert abs(low[2]) < 0.0005, "does not stand on the ground"
		assert leaks == 0, "the skin is open"
		assert volume > 0.0, "the skin is inside out"


def joined(objects, name):
	bpy.ops.object.select_all(action="DESELECT")
	for obj in objects:
		obj.select_set(True)
	bpy.context.view_layer.objects.active = objects[0]
	if len(objects) > 1:
		bpy.ops.object.join()
	objects[0].name = name
	return objects[0]


# ---------------------------------------------------------------- pictures

def pixels(image):
	flat = np.empty(image.size[0] * image.size[1] * 4, np.float32)
	image.pixels.foreach_get(flat)
	return flat.reshape(image.size[1], image.size[0], 4)


def fill_gaps(maps, cover, rounds=24):
	"""Between the needles the bake saw nothing: spread the nearest colour there, or the smaller mip levels turn black."""
	known = cover > 0.5
	for name in ("albedo", "orm", "normal"):
		picture, seen = maps[name][..., :3].copy(), known.copy()
		for _ in range(rounds):
			total, count = np.zeros_like(picture), np.zeros(seen.shape, np.float32)
			for axis, by in ((0, 1), (0, -1), (1, 1), (1, -1)):
				near = np.roll(seen, by, axis)
				total += np.roll(picture, by, axis) * near[..., None]
				count += near
			fresh = ~seen & (count > 0)
			picture[fresh] = total[fresh] / count[fresh][:, None]
			seen |= fresh
		if name == "normal":
			picture[~seen] = (0.5, 0.5, 1.0)
		maps[name] = picture


def encode(rgb):
	rgb = np.clip(rgb, 0.0, 1.0)
	return np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.power(np.maximum(rgb, 1e-8), 1 / 2.4) - 0.055)


def save(path, rgb, alpha=None, quality=92):
	"""Values as they go into the file, rows from the bottom."""
	height, width = rgb.shape[:2]
	image = bpy.data.images.new("out", width, height, alpha=alpha is not None)
	image.colorspace_settings.name = "Non-Color"
	image.alpha_mode = "CHANNEL_PACKED" if alpha is not None else "NONE"
	full = np.ones((height, width, 4), np.float32)
	full[..., :3] = np.clip(rgb[..., :3], 0.0, 1.0)
	if alpha is not None:
		full[..., 3] = np.clip(alpha, 0.0, 1.0)
	image.pixels.foreach_set(full.ravel())
	image.file_format = "WEBP" if path.endswith(".webp") else "PNG"
	image.save(filepath=path, quality=quality)
	bpy.data.images.remove(image)
	print("SAVED %s %d B" % (os.path.relpath(path, ROOT), os.path.getsize(path)), flush=True)
