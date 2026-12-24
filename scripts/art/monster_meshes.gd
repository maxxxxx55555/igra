extends RefCounted
## Anatomical ridges carry the silhouette; unbroken hide spends fewer triangles.
## Preserves exact primitive envelopes, pivots, and vertex-color skull sockets so hitboxes,
## rigs, animations, and hit-flash checks remain 100% compatible.

const SIDES: int = 10
const LIMB_SIDES: int = 6
const SOCKET: float = 0.08


static func build(spec: Array, form: Dictionary, head: bool, distant := false) -> ArrayMesh:
	form = form.duplicate()
	form["fine"] = not distant
	var base := _base(spec, form, head)
	if distant:
		return _reach(base, float(spec[2]), form) if String(spec[0]) == "arm" else base
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(base, 0, Transform3D.IDENTITY)
	var kind := String(spec[0])
	if kind in ["leg", "arm"]:
		_extremity(st, kind, float(spec[1]), float(spec[2]), form)
	elif head:
		_cranium(st, base, form)
	else:
		_thorax(st, base, form)
		_socket_sleeves(st, base, form)
	var result := st.commit()
	return _reach(result, float(spec[2]), form) if kind == "arm" else result


# The left and right copies use the same authored pivot, like the production
# gait. A lateral spiral in body space sweeps the outside wrist well beyond
# its shoulder while tucking the opposite claw across the sternum. Deform
# the whole mesh (digits included), keeping the proximal shoulder still.
static func _reach(mesh: ArrayMesh, length: float, form: Dictionary) -> ArrayMesh:
	if form.get("cut") != &"sickle" or length <= 0.0:
		return mesh
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var skew := Vector3(-0.19, -0.035, -0.21)
	for i in verts.size():
		var u := clampf((0.42 - verts[i].y / length) / 0.90, 0.0, 1.0)
		var w := u * u * (3.0 - 2.0 * u)
		var slope := -6.0 * u * (1.0 - u) / 0.90
		verts[i] += length * skew * w
		var n := normals[i]
		n.y = (n.y - slope * (skew.x * n.x + skew.z * n.z)) / (1.0 + skew.y * slope)
		normals[i] = n.normalized()
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var shaped := ArrayMesh.new()
	shaped.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return shaped


static func _base(spec: Array, form: Dictionary, head: bool) -> ArrayMesh:
	var a: float = spec[1]
	var b: float = spec[2]
	var c: float = spec[3]
	match String(spec[0]):
		"arm":
			return _limb(false, a, b, form)
		"leg":
			return _limb(true, a, b, form)
		"sph":
			return _skull(a * 0.92, a, a * 2.0, form, 0.0)
		"cyl":
			if form.has("cloak") or form.has("faceless"):
				return _funnel(a, b, c, form)
			return _torso(a, b, a * float(form.get("depth", 0.7)), b * float(form.get("depth", 0.7)), c, form)
	if head:
		if form.get("cut") in [&"molt", &"hackles"] or (c > b * 1.15 and c > a):
			return _muzzle(a, b * (0.87 if form.get("cut") == &"molt" else 1.0), c, form)
		return _skull(a * 0.5, c * 0.5, b, form, 1.0)
	if c > b * 1.3 and c > a * 1.2:
		return _quad(a, b, c, form)
	var pelvis: float = form.get("pelvis", 0.62)
	return _torso(a * 0.5, a * 0.5 * pelvis, c * 0.5, c * 0.45, b, form)


static func _sides(base: int, form: Dictionary) -> int:
	return base + (6 if form.get("fine", false) else 0)


static func _bump(t: float, at: float, width: float) -> float:
	return exp(-pow((t - at) / width, 2.0))


static func _torso(tx: float, bx: float, tf: float, bf: float, h: float, form: Dictionary) -> ArrayMesh:
	var shoulder: float = form.get("shoulder", 1.2)
	var waist: float = form.get("waist", 0.85)
	var belly: float = form.get("belly", 0.0)
	var hunch: float = form.get("hunch", 0.0)
	var plates: float = form.get("plates", 0.0)
	var rings: Array = []
	for i in 13:
		var t: float = float(i) / 11.0
		var pinch: float = 1.0 - (1.0 - waist) * _bump(t, 0.30, 0.20)
		var rib_swell: float = 0.86 + 0.24 * _bump(t, 0.66, 0.24)
		var fat: float = 1.0 + belly * _bump(t, 0.38, 0.22)
		var plate_ridge: float = 1.0 + 0.20 * plates * _bump(t, 0.86, 0.09)
		var wx: float = lerpf(bx, tx, minf(t, 1.0)) * (1.0 + (shoulder - 1.0) * pow(minf(t, 1.0), 2.2)) * pinch * fat * rib_swell * plate_ridge
		var wf: float = lerpf(bf, tf, minf(t, 1.0)) * (1.0 - (1.0 - waist) * 0.45 * _bump(t, 0.30, 0.20)) * fat * rib_swell
		# Pinch the waist, narrow into the trapezius, and pull one side of
		# the sternum forward: an actual pear/rib volume, not a capped barrel.
		wx *= 0.83 + 0.19 * _bump(t, 0.73, 0.23) - 0.24 * _bump(t, 0.30, 0.15)
		wf *= 0.85 + 0.19 * _bump(t, 0.62, 0.25)
		if t > 0.86:
			wx *= lerpf(1.0, 0.45, clampf((t - 0.86) / 0.18, 0.0, 1.0))
			wf *= lerpf(1.0, 0.61, clampf((t - 0.86) / 0.18, 0.0, 1.0))
		var shade_val: float = lerpf(0.48, 1.0, clampf(t, 0.0, 1.0))
		if i == 12:
			t = 1.07
			wx = tx * 0.29
			wf = tf * 0.38
			shade_val = 0.72
		rings.append([Vector3(float(form.get("cant", 0.0)) * tx * sin(t * PI) * 0.77, (t - 0.5) * h, -hunch * t * t), wx, wf, shade_val, 0.035 if (t > 0.35 and t < 0.85) else 0.0])
	return _loft(rings, _sides(SIDES, form), Callable(), 0.06, &"shoulder", form)


## Sculpted draped tattered cloak for Shadow entity (organic vertical folds, dark hem, narrow cowl — never a flat cone!)
static func _funnel(top: float, bottom: float, h: float, form: Dictionary) -> ArrayMesh:
	var mantle := form.has("faceless")
	var hem: float = form.get("hem", 0.22)
	var rings: Array = []
	for i in 12:
		var t: float = float(i) / 10.0
		if i == 11:
			rings.append([Vector3(0.0, 0.57 * h, -0.02), top * 1.25, top * 1.15, 0.58, 0.0])
			continue
		# Draped silhouette: flared tattered skirt -> cinched tattered waist -> hunched cloak shoulders
		var r: float = lerpf(bottom * 0.87, top * 1.19, pow(t, 0.72)) + 0.14 * _bump(t, 0.84, 0.14) - 0.06 * _bump(t, 0.48, 0.18)
		if mantle:
			# Mantle over broad shoulders with a tucked belt, not the Shadow's cowl.
			r *= 0.86 + 0.38 * _bump(t, 0.80, 0.17)
		var drape_fold: float = hem * (1.0 - t * 1.45) if t < 0.65 else 0.04
		var shade_val: float = lerpf(0.42, 0.88, t)
		rings.append([Vector3(0.0, (t - 0.5) * h, -0.05 * t * t), r, r * (0.70 if mantle else 0.88), shade_val, drape_fold])
	return _loft(rings, (36 if form.get("fine", false) else SIDES + 4), Callable(), 0.12, &"mantle" if mantle else &"drape", form)


static func _skull(rx: float, rf: float, h: float, form: Dictionary, boxy: float) -> ArrayMesh:
	var jaw: float = form.get("jaw", 0.25)
	var rings: Array = []
	for i in 11:
		var t: float = float(i) / 10.0
		var u: float = t * 2.0 - 1.0
		var s: float = maxf(pow(maxf(1.0 - u * u, 0.0), 0.61 - 0.20 * boxy), 0.17)
		var chin: float = clampf((0.44 - t) / 0.44, 0.0, 1.0)
		var brow: float = 1.0 + 0.14 * _bump(t, 0.64, 0.12)
		var cheek: float = 1.0 + 0.08 * _bump(t, 0.46, 0.10)
		rings.append([Vector3(0.0, (t - 0.5) * h, -jaw * rf * chin), rx * s * cheek * (1.0 - 0.43 * chin), rf * s * brow * (1.0 - 0.34 * chin), lerpf(0.70, 1.0, t), 0.0])
	var one: bool = form.has("eye")
	var blind: bool = form.has("faceless")
	var shade := func(p: Vector3) -> float:
		if blind or p.z > -rf * 0.35:
			return 1.0
		var low: float = h * (-0.12 if one else 0.0)
		var hole: bool = (absf(p.x) < rx * 0.34 and p.y > low and p.y < h * 0.32) if one else (absf(p.x) > rx * 0.16 and absf(p.x) < rx * 0.72 and p.y > -h * 0.02 and p.y < h * 0.24)
		return SOCKET if hole or (p.y < -h * 0.18 and absf(p.x) < rx * 0.32) else 1.0
	return _loft(rings, _sides(SIDES + 2, form), shade, 0.03, &"veil" if blind else (&"orbital" if one else &"socket"), form)


static func _muzzle(w: float, h: float, d: float, form: Dictionary) -> ArrayMesh:
	var jaw: float = form.get("jaw", 0.35)
	var rings: Array = []
	for i in 10:
		var t: float = float(i) / 9.0
		var taper: float = lerpf(1.0, 0.42, pow(t, 1.4))
		var brow: float = 1.0 + 0.18 * _bump(t, 0.28, 0.16)
		rings.append([Vector3(0.0, -h * 0.08 * t + h * 0.06 * _bump(t, 0.25, 0.18), (0.5 - t) * d), w * 0.5 * taper, h * 0.5 * taper * brow, lerpf(0.78, 1.0, 1.0 - t * 0.4), 0.0, Vector3.FORWARD])
	var shade := func(p: Vector3) -> float:
		if p.z > -d * 0.15 and p.z < d * 0.2 and p.y > h * 0.04 and absf(p.x) > w * 0.16:
			return SOCKET
		if p.z < -d * 0.15 and p.y < -h * 0.14 * jaw:
			return SOCKET
		return 1.0
	return _loft(rings, _sides(LIMB_SIDES + 2, form), shade, 0.04, &"muzzle", form)


static func _quad(w: float, h: float, d: float, form: Dictionary) -> ArrayMesh:
	var loin: float = form.get("loin", 0.55)
	var chest: float = form.get("chest", 1.1)
	var abdomen: float = form.get("abdomen", 0.8)
	var arch: float = form.get("arch", 0.2)
	var rings: Array = []
	for i in 11:
		var t: float = float(i) / 10.0
		var sx: float = lerpf(abdomen, chest, t) * (1.0 - (1.0 - loin) * _bump(t, 0.35, 0.22))
		var sy: float = lerpf(abdomen, chest, t) * (1.0 - (1.0 - loin) * 0.7 * _bump(t, 0.35, 0.22))
		var y: float = arch * h * sin(t * PI)
		rings.append([Vector3(0.0, y, (0.5 - t) * d), w * 0.5 * sx, h * 0.5 * sy, lerpf(0.75, 1.0, t), 0.03, Vector3.FORWARD])
	return _loft(rings, _sides(SIDES, form), Callable(), 0.06, &"carapace" if abdomen > chest else &"haunch", form)


static func _limb(leg: bool, r: float, length: float, form: Dictionary) -> ArrayMesh:
	var bend: float = float(form.get("leg_bend" if leg else "arm_bend", 0.0))
	var claw: float = float(form.get("claw", 0.0))
	var fist: float = float(form.get("fist", 1.0))
	var fine: bool = form.get("fine", false)
	var folded: bool = form.get("cut") in [&"molt", &"hackles"]
	# One closed muscle from the rounded socket to the distal tendon. Bend
	# the whole centreline; a detached elbow or knee wedge cannot occur.
	var rows := [
		[-0.065, 0.38], [-0.02, 0.83], [0.06, 1.07], [0.16, 1.09],
		[0.30, 0.91], [0.42, 0.68], [0.49, 0.70], [0.55, 0.72],
		[0.63, 0.85], [0.73, 0.76], [0.84, 0.49], [0.92, 0.43], [1.0, 0.54],
	]
	# Broader hips taper along a longer thigh, rather than two lobes joined
	# by a narrow pinch. Do not move the knee, gait pivot or sole plane.
	if leg and form.get("cut") in [&"scutes", &"cleft"]:
		rows = [
			[-0.065, 0.42], [-0.02, 0.80], [0.06, 0.96], [0.16, 1.00],
			[0.30, 0.93], [0.42, 0.79], [0.49, 0.73], [0.55, 0.71],
			[0.63, 0.79], [0.73, 0.73], [0.84, 0.49], [0.92, 0.43], [1.0, 0.54],
		]
	var rings: Array = []
	for row: Array in rows:
		var t: float = row[0]
		var u := clampf(t, 0.0, 1.0)
		var w: float = row[1]
		var z := length * bend * (-0.115 * _bump(u, 0.50, 0.21) + (0.085 if leg else -0.02) * _bump(u, 0.82, 0.17))
		var y := length * (0.5 - t)
		if leg:
			# The last transverse ring sits flat on the inherited sole plane.
			z -= r * pow(u, 11.0) * (1.12 if folded else 0.87)
		var end_flare := _bump(u, 1.0, 0.055)
		var wx := r * w * (1.0 + end_flare * (0.42 if leg else (0.55 * fist)))
		var wz := r * w * (1.10 + (1.60 if leg else -0.28) * end_flare)
		rings.append([Vector3(0.0, y, z), wx, wz, lerpf(0.98, 0.71, u), 0.0, Vector3.DOWN])
	if not leg and claw > 0.0:
		rings.append([Vector3(0.0, -0.5 * length - 0.22 * claw * length, -0.39 * claw * length), 0.21 * r, 0.23 * r, 0.65, 0.0, Vector3.DOWN])
	return _loft(rings, LIMB_SIDES + (4 if fine else 0), Callable(), 0.045, &"joint", form)


# A curved three- or four-sided cross-section. The dark root and bright outer
# lip are vertex colours in the same opaque skin, never extra light sources.
static func _stroke(st: SurfaceTool, points: Array, radii: Array, width: float, thick: float, sides: int, value := 0.93, tissue := false, pigment := Color.WHITE) -> void:
	var rings: Array = []
	for j in points.size():
		var r := maxf(float(radii[j]), 0.014)
		rings.append([points[j], width * r, thick * r, value * (0.48 if j == 0 else (0.78 if j == points.size() - 1 else 1.0)), 0.0])
	st.append_from(_loft(rings, sides, Callable(), 0.0, &"", {}, tissue, pigment), 0, Transform3D.IDENTITY)


# Skin bridges use the original skeletal anchors, not guessed offsets from
# a bounding box. Buried tapered ends keep the shoulder, groin and neck
# continuous without introducing a second moving joint.
static func _socket_sleeves(st: SurfaceTool, base: ArrayMesh, form: Dictionary) -> void:
	var box := base.get_aabb()
	var c := box.get_center()
	var e := box.size * 0.5
	var cut: StringName = form.get("cut", &"")
	var shape: Vector4 = form.get("sculpt", Vector4.ZERO)
	var low := cut in [&"molt", &"hackles"]
	for sock: Array in form.get("sockets", []):
		var end: Vector3 = sock[0]
		var r: float = sock[1]
		var arm: bool = sock[2]
		var side := signf(end.x)
		var start := Vector3(c.x + end.x * 0.22, clampf(end.y, c.y - 0.56 * e.y, c.y + 0.42 * e.y), clampf(end.z, c.z - 0.50 * e.z, c.z + 0.50 * e.z))
		var arch := r * (0.44 if arm else 0.25)
		var mass := 1.0
		if arm and shape.x * side > 0.0:
			arch += r * absf(shape.x) * (1.55 if cut == &"scutes" else 0.80)
			mass += absf(shape.x) * (0.60 if cut == &"scutes" else 0.24)
		var ridge := start.lerp(end, 0.49) + Vector3(0.0, arch, r * (0.22 if low else 0.0))
		if not arm and cut in [&"scutes", &"cleft", &"crown"]:
			# A folded hip, not an exposed ball: the skirt turns under the
			# moving thigh and buries its last ring inside the muscle.
			var side_seam := end + Vector3(-side * r * 0.12, -r * 0.26, 0)
			var lining := Color(0.34, 0.36, 0.43) if cut == &"crown" else Color(0.91, 0.86, 0.85)
			_stroke(st, [start, ridge, end, side_seam, end - Vector3.UP * r * 0.91],
					[0.63, 0.93, 0.87, 0.72, 0.36], r, r * 1.03, 8, 0.86, false, lining)
		else:
			_stroke(st, [start, ridge, end + Vector3(0, 0.13 * r, 0), end - Vector3.UP * r * 0.38], [0.75, mass, 0.90, 0.43], r * 1.02, r * 1.10, 8, 0.90)
	if not form.has("neck_target"):
		return
	var neck: Vector3 = form["neck_target"]
	var nw: float = form["head_width"]
	var root := c + Vector3(0.0, 0.55 if not low else 0.30, -0.64 if low else -0.14) * e
	var throat := neck + Vector3(0.0, -0.28 * nw, 0.22 * nw)
	var crest := root.lerp(throat, 0.52) + Vector3(0.0, nw * (0.51 if low else 0.16), nw * 0.22)
	_stroke(st, [root, crest, throat], [1.18, 1.0, 0.75], nw * (0.90 if low else 0.73), nw * 0.84, 9, 0.92)


# Trace from outside toward the torso, rather than suspending strips in
# the air above a concave waist or a quadruped's tucked abdomen.
static func _hide_point(origin: Vector3, radial: Vector3, faces: PackedVector3Array, lift: float) -> Vector3:
	var start := origin + radial * 2.8
	var chosen := origin + radial
	var best := INF
	for j in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(start, origin - radial * 0.15, faces[j], faces[j + 1], faces[j + 2])
		if hit != null:
			var gap := start.distance_squared_to(hit)
			if gap < best:
				best = gap
				chosen = hit
	return chosen + radial.normalized() * lift


static func _thorax(st: SurfaceTool, base: ArrayMesh, form: Dictionary) -> void:
	var box := base.get_aabb()
	var faces := base.get_faces()
	var c := box.get_center()
	var e := box.size * 0.5
	var cut: StringName = form["cut"]
	var count: int = form["ribs"]
	var low := cut in [&"molt", &"hackles"]
	var cant: float = form["cant"]
	if cut in [&"streamers", &"crown"]:
		# The garment itself is the folded, notched mantle. No floating ribbons
		# or ribs over the cloth. The Architect's oxide gorget lies at its neck.
		if cut == &"crown":
			_gorget(st, c, e, faces)
		return
	for i in count:
		var t := float(i) / maxf(1.0, count - 1.0)
		var taper := 0.73 + 0.22 * sin(t * 2.3)
		for sign_x: float in [-1.0, 1.0]:
			var a := -0.42 + 1.03 * t
			var curve: Array = []
			for v: Vector3 in [Vector3(0.24, a + 0.18, 0.61), Vector3(0.78, a + 0.05, 0.60), Vector3(0.99, a - 0.17, -0.05), Vector3(0.67, a - 0.22, -0.79), Vector3(0.21, a - 0.03, -0.86)]:
				var q := Vector3(v.x * sign_x * taper, v.y + sign_x * cant * 0.27, v.z)
				if low:
					q = Vector3(q.x, v.z * 0.78 + 0.08, -v.y)
				var slice := Vector3(0.0, 0.0, q.z) if low else Vector3(0.0, q.y, 0.0)
				var relief := -0.018 if cut == &"cleft" else 0.025
				curve.append(_hide_point(c + slice * e, (q - slice) * e, faces, minf(e.x, e.z) * relief))
			if cut == &"cleft":
				# Keep the distended flank, but let each rib sink into the
				# sternum before the diagonal clavicle tendon crosses it.
				_stroke(st, curve, [0.27, 0.82, 0.91, 0.53, 0.06], e.x * 0.086, minf(e.y, e.z) * 0.096, 5, 0.84, true, Color(0.92, 0.77, 0.73))
			else:
				_stroke(st, curve, [0.40, 1.0, 1.1, 0.76, 0.16], e.x * 0.113, minf(e.y, e.z) * 0.152, 4, 0.87, cut == &"ribs", Color(0.96, 0.78, 0.70))
	if low:
		# Bulging haunch and shoulder slip forward independently of the
		# ventral ribs. Four separate roots meet the four gait pivots.
		for s: float in [-1.0, 1.0]:
			for d: float in [-1.0, 1.0]:
				var hip := c + Vector3(s * 0.56, 0.40, d * 0.58) * e
				var knee := c + Vector3(s * 0.87, -0.84, d * 0.57) * e
				_stroke(st, [hip, hip + Vector3(s * 0.24, 0.03, -0.08 * d) * e, knee.lerp(hip, 0.34), knee], [0.43, 1.0, 0.79, 0.33], e.x * 0.29, e.z * 0.15, 5)
	var spines: int = form["vertebrae"]
	for i in spines:
		var t := (i + 0.5) / spines
		var seat := Vector3(cant * cos(t * PI), -0.76 + 1.54 * t, 0.70)
		var tip := seat + Vector3(cant * 0.41, 0.24, 0.40 + t * 0.25)
		if low:
			seat = Vector3(cant * sin(PI * t), 0.70, -0.91 + 1.71 * t)
			tip = seat + Vector3(0.10, 0.58 if cut == &"hackles" else 0.33, 0.24)
		_stroke(st, [c + seat * e, c + (seat.lerp(tip, 0.47) + Vector3(0.10, 0.0, 0.0)) * e, c + tip * e], [0.94, 0.72, 0.06], e.x * 0.14, minf(e.y, e.z) * 0.18, 3, 0.84)
	if cut == &"collar":
		# A continuous folded hood grows from the sides of the cranial mask.
		# Keep the thin chest unobscured here.
		return
	elif cut in [&"pauldrons", &"scutes", &"cinder"]:
		for i in (7 if cut == &"cinder" else 4):
			var angle := i * 2.39 + (0.36 if cut == &"pauldrons" else 0.0)
			var outward := Vector3(cos(angle), 0.0, sin(angle))
			var seat := c + (outward * (0.72 + 0.12 * sin(i)) + Vector3.UP * (0.56 - 0.26 * (i % 3))) * e
			var end := seat + (outward * (0.50 if cut == &"pauldrons" else 0.34) + Vector3.DOWN * 0.47) * e
			if cut == &"scutes":
				# Seat the shoulder plate on the actual asymmetric hide. Its
				# trailing lip overlaps the skin instead of ending in mid-air.
				seat = _hide_point(Vector3(c.x, seat.y, c.z), outward * e, faces, -e.z * 0.09)
				end = _hide_point(Vector3(c.x, end.y, c.z), outward * e, faces, -e.z * 0.025)
			_stroke(st, [seat, seat + outward * e * (0.23 if cut == &"scutes" else 0.34) + Vector3.UP * e.y * 0.09, end], [0.72, 1.0, 0.26], e.x * 0.34, e.z * 0.23, 4, 0.63 if cut == &"cinder" else 1.0)
			if cut != &"cinder":
				var stud := seat + outward * e * (0.22 if cut == &"scutes" else 0.35)
				_stroke(st, [stud, stud + outward * e * 0.13], [1.0, 0.50], e.x * 0.08, e.z * 0.08, 3)
	elif not low:
		# A crossed tendon pulls the left clavicle off line; the torn side
		# on the Hunter and the distended right flank on Tvar read in profile.
		var tendon: Array = []
		for uv: Vector3 in [Vector3(-0.90, 0.64, 0.05), Vector3(-0.64, 0.87, -0.38), Vector3(cant, 0.29, -1.02), Vector3(0.49, -0.19, -0.77)]:
			var pt := c + uv * e
			if cut == &"cleft":
				pt = _hide_point(Vector3(c.x, pt.y, c.z), Vector3(uv.x * e.x, 0, uv.z * e.z), faces, -0.042 * e.z)
			tendon.append(pt)
		if cut == &"cleft":
			_stroke(st, tendon, [0.14, 0.88, 0.53, 0.06], e.x * 0.115, e.z * 0.093, 5)
		else:
			_stroke(st, tendon, [0.18, 1.0, 0.66, 0.11], e.x * 0.16, e.z * 0.15, 4)


# Oxidised collar: overlapping facets over a cloth ground, not floating
# panels. Front makes a definite V, separate from the pale ossified face.
static func _gorget(st: SurfaceTool, c: Vector3, e: Vector3, faces: PackedVector3Array) -> void:
	for side: float in [-1.0, 1.0]:
		var lap: Array = []
		for uv: Vector3 in [Vector3(side * 0.70, 0.59, 0.05), Vector3(side * 0.66, 0.65, -0.54), Vector3(side * 0.33, 0.35, -0.78), Vector3(-side * 0.025, 0.18, -0.76)]:
			var under := 0.055 if side < 0.0 else 0.015
			lap.append(_hide_point(c + Vector3.UP * uv.y * e.y, Vector3(uv.x * e.x, 0, uv.z * e.z), faces, -e.z * under))
		_stroke(st, lap, [0.47, 1.0, 0.75, 0.22], e.x * 0.26, e.z * 0.21, 6, 0.88, false, Color(0.56, 0.68, 0.57))


# Relief patches have a buried skirt and a lifted, beveled face. Cast the
# patch onto the sculpt instead of laying a card in front of the head.
static func _mask_point(box: AABB, faces: PackedVector3Array, uv: Vector2) -> Vector3:
	var e := box.size * 0.5
	var c := box.get_center()
	var unit := uv
	for attempt in 5:
		var sample := c + Vector3(e.x * unit.x, e.y * unit.y, 0.0)
		var start := Vector3(sample.x, sample.y, box.position.z - 0.02)
		var end := Vector3(sample.x, sample.y, box.end.z + 0.02)
		var best := INF
		for j in range(0, faces.size(), 3):
			var hit: Variant = Geometry3D.segment_intersects_triangle(start, end, faces[j], faces[j + 1], faces[j + 2])
			if hit is Vector3:
				best = minf(best, (hit as Vector3).z)
		if best < INF:
			return Vector3(sample.x, sample.y, best)
		unit *= 0.82
	return c


static func _mask(st: SurfaceTool, box: AABB, faces: PackedVector3Array, polygon: Array, lift: float, tint: Color, wet := false) -> void:
	var at := Vector2.ZERO
	var signed_area := 0.0
	for i in polygon.size():
		at += polygon[i] as Vector2
		signed_area += (polygon[i] as Vector2).cross(polygon[(i + 1) % polygon.size()] as Vector2)
	at /= float(polygon.size())
	var skin := SurfaceTool.new()
	skin.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := polygon.size()
	var depth := 0.5 * box.size.z
	for row in 2:
		for v: Vector2 in polygon:
			var q := v if row == 0 else v.lerp(at, 0.30)
			var point := _mask_point(box, faces, q)
			point.z -= depth * (-0.015 if row == 0 else lift * 0.83)
			skin.set_uv(Vector2(0.5 + q.x * 0.42, _finish_v(0.5 + q.y * 0.40, wet)))
			skin.set_color(tint.darkened(0.36 if row == 0 else 0.09))
			skin.add_vertex(point)
	var center := _mask_point(box, faces, at)
	center.z -= depth * lift
	skin.set_uv(Vector2(0.5 + at.x * 0.42, _finish_v(0.5 + at.y * 0.40, wet)))
	skin.set_color(tint)
	skin.add_vertex(center)
	for i in n:
		var j := (i + 1) % n
		var face := [i, j, i + n, j, j + n, i + n, i + n, j + n, 2 * n]
		for k in range(0, face.size(), 3):
			skin.add_index(face[k])
			skin.add_index(face[k + (1 if signed_area > 0.0 else 2)])
			skin.add_index(face[k + (2 if signed_area > 0.0 else 1)])
	skin.generate_normals()
	st.append_from(skin.commit(), 0, Transform3D.IDENTITY)


static func _cranium(st: SurfaceTool, base: ArrayMesh, form: Dictionary) -> void:
	var box := base.get_aabb()
	var faces := base.get_faces()
	var e := box.size * 0.5
	var c := box.get_center()
	var cut: StringName = form["cut"]
	var bank: float = form["cant"]
	var shade := Color(0.23, 0.22, 0.22)
	var bone := Color(0.96, 0.88, 0.74)
	var flesh := Color(0.77, 0.49, 0.49)
	var stone := Color(0.75, 0.79, 0.78)
	if cut in [&"hackles", &"molt"]:
		# Flat nose pad on a low tapered muzzle, with jaw-straps that flow
		# rearward into the neck. Hound ears and crawler mandibles differ.
		_mask(st, box, faces, [Vector2(-0.49, 0.16), Vector2(0.45, 0.13), Vector2(0.32, -0.34), Vector2(-0.31, -0.36)], 0.12, shade, true)
		for side: float in [-1.0, 1.0]:
			var brow := c + Vector3(side * 0.64, 0.48, 0.39) * e
			var tip := Vector3(side * 0.85, 1.52 + bank * side, 0.89) if cut == &"hackles" else Vector3(side * 1.05, -0.69, -1.26)
			_stroke(st, [brow, c + Vector3(side * 0.88, 0.67 if cut == &"hackles" else -0.13, 0.30) * e, c + tip * e], [1.0, 0.91, 0.05], e.x * 0.34, e.z * 0.22, 6, 0.90, cut == &"molt", bone if cut == &"molt" else Color(0.63, 0.53, 0.52))
		return
	if cut == &"collar" or cut == &"streamers":
		# One connected, horseshoe-shaped hood edge. It arches *around*
		# the Watcher's central aperture rather than covering the glint.
		var hood: Array = []
		var radii: Array = []
		for uv: Vector2 in [Vector2(-0.44, -0.74), Vector2(-0.82, -0.21), Vector2(-0.78, 0.40), Vector2(-0.43, 0.78), Vector2(0.0, 0.86), Vector2(0.43, 0.73), Vector2(0.79, 0.39), Vector2(0.76, -0.31), Vector2(0.39, -0.80)]:
			hood.append(_mask_point(box, faces, uv) + Vector3.FORWARD * e.z * 0.06)
			radii.append(0.55 + 0.40 * (1.0 + uv.y) * 0.5)
		_stroke(st, hood, radii, 0.22 * e.x, 0.31 * e.z, 7, 0.98, false, Color(0.43, 0.44, 0.54))
		if cut == &"collar":
			_mask(st, box, faces, [Vector2(-0.59, 0.24), Vector2(-0.27, 0.49), Vector2(0.27, 0.46), Vector2(0.55, 0.19), Vector2(0.20, 0.31), Vector2(-0.18, 0.32)], 0.18, bone)
		return
	if cut == &"crown":
		# A long porcelain nose and two *empty* asymmetric orbital cuts. The
		# low broken jaw/temples do the character work, without depending on horns.
		for side: float in [-1.0, 1.0]:
			var delta := side * 0.065
			_mask(st, box, faces, [Vector2(side * 0.09, 0.31), Vector2(side * 0.49, 0.48 + delta), Vector2(side * 0.72, 0.34), Vector2(side * 0.54, 0.04 + delta), Vector2(side * 0.17, 0.11)], 0.035, Color(0.12, 0.13, 0.17))
			_mask(st, box, faces, [Vector2(side * 0.19, 0.08), Vector2(side * 0.70, 0.26), Vector2(side * 0.77, -0.14), Vector2(side * 0.40, -0.35), Vector2(side * 0.19, -0.68)], 0.24, bone)
		_mask(st, box, faces, [Vector2(-0.16, 0.61), Vector2(0.20, 0.62), Vector2(0.11, 0.17), Vector2(0.17, -0.26), Vector2(0.02, -0.43), Vector2(-0.11, -0.28)], 0.38, Color(1.0, 0.97, 0.89))
		_mask(st, box, faces, [Vector2(-0.26, -0.58), Vector2(0.20, -0.54), Vector2(0.06, -0.67), Vector2(-0.18, -0.64)], 0.07, shade)
		return
	for side: float in [-1.0, 1.0]:
		var skew := side * bank
		var brow := [Vector2(side * 0.08, 0.31), Vector2(side * 0.45, 0.60 + skew), Vector2(side * 0.79, 0.43 + skew * 0.4), Vector2(side * 0.60, 0.22), Vector2(side * 0.21, 0.17)]
		var high := 0.32 if cut in [&"pauldrons", &"scutes", &"visor"] else 0.15
		_mask(st, box, faces, brow, high, stone if cut == &"pauldrons" else bone)
		var damaged := (side < 0.0 and cut in [&"ribs", &"sickle"]) or (side > 0.0 and cut == &"cleft")
		var cheek := [Vector2(side * 0.68, 0.18), Vector2(side * 0.85, -0.03), Vector2(side * 0.53, -0.45 - skew), Vector2(side * 0.17, -0.63), Vector2(side * 0.45, -0.09)]
		_mask(st, box, faces, cheek, 0.045 if damaged else 0.24, flesh if damaged else stone, damaged)
	if cut == &"sickle" or cut == &"visor":
		var edge := -1.0 if cut == &"sickle" else 1.0
		_stroke(st, [c + Vector3(0.11 * edge, 0.40, -0.62) * e, c + Vector3(0.67 * edge, 0.52, -0.49) * e, c + Vector3(edge, 0.81, 0.09) * e, c + Vector3(1.43 * edge, 1.20, 0.62) * e], [0.34, 1.0, 0.74, 0.03], e.y * 0.25, e.z * 0.22, 5, 0.92, false, bone)
	elif cut == &"cinder":
		for i in 4:
			var t := i / 3.0
			var x := -0.51 + 0.92 * t
			var y := 0.30 - 0.75 * t
			_mask(st, box, faces, [Vector2(x - 0.14, y + 0.12), Vector2(x + 0.07, y + 0.21), Vector2(x + 0.20, y - 0.03), Vector2(x - 0.02, y - 0.20)], 0.15 + 0.10 * t, Color(0.35, 0.31, 0.30))
			_mask(st, box, faces, [Vector2(x - 0.04, y + 0.15), Vector2(x + 0.03, y + 0.05), Vector2(x + 0.06, y - 0.08), Vector2(x - 0.04, y - 0.03)], 0.27, Color(0.85, 0.38, 0.30), true)


static func mandible(box: AABB, form: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var e := box.size * 0.5
	var c := box.get_center()
	var cut: StringName = form["cut"]
	var snout := cut in [&"molt", &"hackles"]
	for side: float in [-1.0, 1.0]:
		var skew: float = side * float(form["cant"])
		var end := Vector3(side * 0.23 + skew, -1.21 - skew, -1.43 if snout else -1.22)
		_stroke(st, [c + Vector3(side * 0.76, -0.07, -0.05) * e, c + Vector3(side * 0.88, -0.65, -0.43) * e, c + Vector3(side * 0.64, -1.18 - skew, -0.97) * e, c + end * e], [0.72, 1.0, 0.74, 0.52], e.x * 0.25, e.y * 0.18, 6, 0.84, true, Color(0.88, 0.72, 0.66))
		for k in 3:
			var t := k / 3.0
			var p := c + Vector3(side * (0.74 - t * 0.38), -1.02 - skew, -0.83 - 0.42 * t) * e
			_stroke(st, [p, p + Vector3(-side * 0.05, 0.36 + 0.17 * sin(k + side), -0.13) * e], [1.0, 0.03], e.x * 0.09, e.z * 0.09, 4, 0.99, true, Color(1.0, 0.92, 0.79))
	return st.commit()


static func _extremity(st: SurfaceTool, kind: String, r: float, h: float, form: Dictionary) -> void:
	if kind == "leg":
		if form["cut"] in [&"hackles", &"molt"]:
			# Independent hooked toes. Tips stay on the inherited sole plane.
			for k in 3:
				var u := k - 1.0
				var root := Vector3(u * r * 0.41, -h * 0.5 + r * 0.27, -r * 1.32)
				_stroke(st, [root, root + Vector3(u * r * 0.18, r * 0.03, -r * 0.86), root + Vector3(u * r * 0.27, -r * 0.24, -r * (1.80 - 0.22 * absf(u)))], [1.0, 0.86, 0.06], r * 0.31, r * 0.19, 3)
		return
	var bend: float = form.get("arm_bend", 0.0)
	if form.get("cut") == &"visor":
		# A backward-pointing edge seated along the ulna: the existing
		# asymmetrical bracing pose actually turns this edge toward the beam.
		_stroke(st, [Vector3(0.29 * r, -0.37 * h, 0.19 * r), Vector3(0.74 * r, -0.21 * h, 0.63 * r), Vector3(0.89 * r, -0.06 * h, 0.97 * r), Vector3(1.19 * r, 0.15 * h, 2.10 * r)], [0.36, 1.0, 0.78, 0.03], r * 0.55, r * 0.35, 5, 0.93, true, Color(0.87, 0.88, 0.73))
	_stroke(st, [Vector3(-r * 0.50, h * 0.42, 0.0), Vector3(-r * 0.88, h * 0.24, -r * 0.65), Vector3(-r * 0.31, -h * 0.05, -r * (0.58 + bend)), Vector3(r * 0.11, -h * 0.39, -r * 0.49)], [0.20, 1.0, 0.73, 0.13], r * 0.23, r * 0.20, 3)
	for k in 4:
		var u := (k - 1.5) / 1.5
		var extent := minf(h * (0.44 if form.get("cut") == &"sickle" else 0.29), r * (1.7 + float(form.get("claw", 0.12)) * 4.2)) * (1.0 - 0.23 * absf(u))
		if form.get("cut") == &"sickle":
			extent *= 1.48
			u *= 1.44
		var root := Vector3(u * r * 0.55, -h * 0.45, -r * 0.16)
		_stroke(st, [root, root + Vector3(u * r * 0.40, -extent * 0.45, -extent * 0.28), root + Vector3(u * r * 0.45, -extent * 0.80, -extent * 0.63), root + Vector3(u * r * 0.36, -extent * 0.71, -extent * 0.96)], [0.94, 0.81, 0.58, 0.03], r * 0.18, r * 0.21, 5, 0.85, true, Color(0.93, 0.81, 0.72))


# Nonoverlapping padded roughness bands, shared with MonsterOrganicMaterialPass.
# Ordinary skin and cartilage keep independent texels in a single opaque draw.
static func _finish_v(t: float, tissue: bool) -> float:
	return lerpf(0.80, 0.97, t) if tissue else lerpf(0.035, 0.71, t)


## Smooth weighted-normal loft with cylindrical UVs and subtle organic muscle/cloth folds.
static func _loft(rings: Array, sides: int, shade: Callable = Callable(), fold_amp: float = 0.05, detail: StringName = &"", form: Dictionary = {}, tissue := false, pigment := Color.WHITE) -> ArrayMesh:
	# Reserve topology for an actual rib, finger or strip, not extra circles.
	if rings.size() > 8 and not form.get("fine", false):
		var sparse: Array = []
		for i in rings.size():
			if i % 2 == 0 or i == rings.size() - 1:
				sparse.append(rings[i])
		rings = sparse
	var n: int = rings.size()
	var cut: StringName = form.get("cut", &"")
	var shape: Vector4 = form.get("sculpt", Vector4.ZERO)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()

	for i in n:
		var ring: Array = rings[i]
		var c: Vector3 = ring[0]
		var t_dir: Vector3 = ring[5] if ring.size() > 5 else ((rings[mini(i + 1, n - 1)][0] as Vector3) - (rings[maxi(i - 1, 0)][0] as Vector3)).normalized()
		if t_dir.length_squared() < 0.0001:
			t_dir = Vector3.UP
		var s_vec: Vector3 = (Vector3.RIGHT - t_dir * t_dir.x)
		if s_vec.length_squared() < 0.0001:
			s_vec = Vector3.FORWARD
		s_vec = s_vec.normalized()
		var f_vec: Vector3 = s_vec.cross(t_dir).normalized()
		var v_coord: float = float(i) / maxf(1.0, float(n - 1))
		for k in sides:
			var a: float = TAU * float(k) / float(sides)
			# Smooth organic muscle/cloak drape harmonics + subtle raggedness (no sharp origami spikes)
			var harmonic: float = sin(a * 3.0 + v_coord * 2.4) * 0.6 + cos(a * 5.0 - v_coord * 1.7) * 0.4
			# The shoulder blade fades into the oblique ribs. A narrow crest beside
			# a hollow reads under moving side light, not just as painted stripes.
			var rib := 0.0
			if detail in [&"shoulder", &"carapace", &"haunch"]:
				var sidewall := absf(cos(a))
				var ribs := sin(v_coord * TAU * 3.2 + 1.45 * sin(a))
				rib = 0.08 * ribs * sidewall * _bump(v_coord, 0.59, 0.24)
				rib += 0.115 * _bump(v_coord, 0.76 + 0.07 * cos(a), 0.085) * sidewall
			var jag: float = rib + float(ring[4]) * harmonic + fold_amp * sin(a * 4.0) * sin(v_coord * PI)
			# Subtle spine ridge along +Z back
			var spine_ridge: float = 0.07 * pow(maxf(0.0, sin(a)), 6.0) * sin(v_coord * PI)
			var p: Vector3 = c + (s_vec * cos(a) * float(ring[1]) + f_vec * sin(a) * float(ring[2])) * (1.0 + jag + spine_ridge)
			p.y += float(ring[4]) * 0.25 * cos(a * 3.0)
			if detail == &"shoulder":
				p.x += float(ring[1]) * 0.12 * sin(v_coord * PI) * sin(1.3 + v_coord * PI)
				p.z += float(ring[2]) * 0.18 * sin(v_coord * PI * 1.8)
			elif detail == &"drape" or detail == &"mantle":
				var hem_weight := pow(1.0 - v_coord, 2.8)
				var tear := pow(maxf(0.0, cos(a * 3.0 + 0.55 * sin(a * 2.0))), 3.0)
				var h: float = absf((rings[n - 1][0] as Vector3).y - (rings[0][0] as Vector3).y)
				p.y += h * hem_weight * (tear * 0.115 + 0.04 * sin(a))
				p.x += float(ring[1]) * 0.10 * hem_weight
			var front := maxf(0.0, -sin(a))
			var side := cos(a)
			var side_mass := maxf(0.0, side * signf(shape.x))
			if detail == &"shoulder":
				var high := _bump(v_coord, 0.78, 0.20)
				var width: float = ring[1]
				p.y += width * shape.x * side * high * (0.88 if cut == &"scutes" else 0.46)
				p.x += width * shape.x * _bump(v_coord, 0.46, 0.30) * (0.85 if cut == &"cleft" else 0.19)
				p.z += width * side_mass * high * (0.57 if cut == &"scutes" else 0.16)
				if cut == &"cinder":
					var blister := maxf(0.0, sin(5.0 * a + v_coord * 18.0)) * _bump(v_coord, 0.64, 0.31)
					p += (p - c) * (blister * blister * 0.24)
				elif cut == &"pauldrons":
					p += (p - c) * (0.14 * signf(sin(3.0 * a + floorf(v_coord * 7.0))) * high)
			elif detail == &"carapace" and cut == &"molt":
				var hind := pow(1.0 - v_coord, 1.5)
				p.x = c.x + (p.x - c.x) * (1.0 - 0.54 * hind)
				p.y -= float(ring[2]) * hind * 0.60
			elif detail in [&"socket", &"orbital", &"veil"]:
				var cheek := _bump(v_coord, 0.40, 0.17)
				var jaw := _bump(v_coord, 0.20, 0.22)
				var hollow := shape.y * cheek * (0.35 + 0.65 * side_mass) * front
				p.x = c.x + (p.x - c.x) * (1.0 - hollow * 0.67)
				p.z += float(ring[2]) * hollow * (1.13 if cut == &"ribs" else 0.67)
				p.x += float(ring[1]) * shape.z * jaw
				p.z -= float(ring[2]) * shape.w * pow(front, 7.0) * _bump(v_coord, 0.46, 0.17)
				if cut == &"crown":
					p.x = c.x + (p.x - c.x) * (0.65 + 0.35 * smoothstep(0.13, 0.65, v_coord))
					p.y -= absf(float(ring[1])) * 0.31 * jaw
			elif detail == &"muzzle":
				p.y -= float(ring[2]) * shape.w * v_coord * 0.63
				p.z -= float(ring[1]) * shape.w * v_coord * 0.42
			elif detail in [&"drape", &"mantle"]:
				var tail := pow(1.0 - v_coord, 2.35)
				var phase := 7.0 * a + sin(a * 3.0 + 2.1 * v_coord) * 0.68 + v_coord
				var depth := 0.16 * cos(phase) + 0.06 * cos(phase * 2.0)
				p += (p - c) * depth * (0.35 + 0.65 * (1.0 - v_coord))
				var total_h: float = absf((rings[n - 1][0] as Vector3).y - (rings[0][0] as Vector3).y)
				p.y += total_h * tail * (0.29 * pow(maxf(0.0, cos(phase)), 5.0) - 0.07 * cos(3.0 * a))
			verts.append(p)
			uvs.append(Vector2(float(k) / float(sides), _finish_v(v_coord, tissue)))
			var v_col: float = clampf(float(ring[3]) * (1.0 - 0.14 * maxf(0.0, -harmonic)) * (float(shade.call(p)) if shade.is_valid() else 1.0), 0.05, 1.0)
			# The organic atlas supplies pore structure. These larger, fixed
			# bruises and oil-dark recesses follow muscle, not UV seams.
			var stain := _bump(v_coord, 0.46 + 0.20 * cos(a + 1.1), 0.16) * clampf(0.45 + 0.55 * sin(a * 2.0 - v_coord * 3.4), 0.0, 1.0)
			var colour := Color(v_col, v_col, v_col)
			if detail in [&"shoulder", &"haunch", &"joint", &"carapace", &"socket"]:
				colour *= Color(1.0 - 0.19 * stain, 1.0 - 0.68 * stain, 1.0 - 0.48 * stain)
			if cut == &"crown":
				colour *= Color(1.0, 0.95, 0.83) if detail == &"veil" else Color(0.34, 0.36, 0.43)
			elif cut == &"cinder" and detail in [&"shoulder", &"joint", &"socket"]:
				var split := pow(maxf(0.0, cos(a * 3.0 + v_coord * 12.0 + sin(a * 5.0))), 13.0)
				colour *= Color(0.50, 0.52, 0.51).lerp(Color(0.95, 0.39, 0.29), split)
			cols.append(colour * pigment)

	for i in n - 1:
		for k in sides:
			var k1: int = (k + 1) % sides
			var a: int = i * sides + k
			var b: int = i * sides + k1
			var c_i: int = (i + 1) * sides + k1
			var d_i: int = (i + 1) * sides + k
			idx.append_array([a, b, c_i, a, c_i, d_i])

	for cap in 2:
		var ring: Array = rings[0] if cap == 0 else rings[n - 1]
		var base: int = 0 if cap == 0 else (n - 1) * sides
		var cap_color := Color(0.0, 0.0, 0.0, 0.0)
		for k in sides:
			cap_color += cols[base + k]
		verts.append(ring[0])
		uvs.append(Vector2(0.5, _finish_v(0.0 if cap == 0 else 1.0, tissue)))
		cols.append(cap_color / float(sides))
		var mid: int = verts.size() - 1
		for k in sides:
			var k1: int = (k + 1) % sides
			if cap == 1:
				idx.append_array([mid, base + k, base + k1])
			else:
				idx.append_array([mid, base + k1, base + k])

	# Scale relief by distance to the original bounding planes. Each extremal
	# coordinate stays fixed, including on bent rigs. Bake cavities into the
	# existing vertex colour, not a second outline or an emission map.
	if detail != &"":
		var bounds := AABB(verts[0], Vector3.ZERO)
		for point in verts:
			bounds = bounds.expand(point)
		for i in n:
			var v := float(i) / float(n - 1)
			for k in sides:
				var j := i * sides + k
				var p := verts[j]
				var room := (p - bounds.position).min(bounds.end - p)
				var angle := TAU * float(k) / float(sides)
				var occlusion := 1.0
				match detail:
					&"shoulder":
						p.y += room.y * cos(angle) * _bump(v, 0.78, 0.2) * 0.38
						p.x += room.x * _bump(v, 0.67, 0.24) * 0.14
						# Fold under the clavicle, asymmetric weight on the shoulder.
						occlusion -= 0.25 * _bump(v, 0.75, 0.095) * maxf(0.0, -sin(angle))
					&"carapace":
						# A crawler carries its mass behind the waist.
						var keel := _bump(v, 0.24, 0.25) * maxf(0.0, sin(angle))
						p.y += room.y * keel * 0.50
						occlusion -= 0.24 * _bump(v, 0.40, 0.09)
					&"haunch":
						# The lean hound tucks underneath a high forequarter.
						var tuck := _bump(v, 0.39, 0.21) * maxf(0.0, -sin(angle))
						p.y += room.y * tuck * 0.54
						occlusion -= 0.33 * tuck
					&"joint":
						var hinge := _bump(v, 0.46, 0.11)
						p.z += room.z * hinge * 0.22
						occlusion -= 0.27 * hinge * maxf(0.0, -sin(angle))
					&"drape", &"mantle":
						occlusion -= 0.21 * maxf(0.0, -cos(angle * 5.0 - v * 2.0))
						p.y += room.y * sin(angle * 3.0 + v) * (1.0 - v) * 0.48
						p.z += room.z * sin(angle * 5.0 - v * 2.0) * 0.20
					&"socket", &"orbital", &"veil":
						var front := maxf(0.0, -sin(angle))
						var jaw := _bump(v, 0.28, 0.16)
						var cheek := _bump(v, 0.53, 0.11)
						if detail == &"veil":
							# The Architect's sealed face is a bowed, folded membrane,
							# not a sphere with a pair of missing eyes.
							var pleat := cos(angle * 5.0 + v * 2.2)
							p.z -= room.z * front * (0.38 * pleat * _bump(v, 0.43, 0.32) + jaw * 0.25)
							p.x += room.x * sin(v * TAU) * 0.16
							occlusion -= front * maxf(0.0, -pleat) * 0.33
						else:
							# A broken orbital ridge and unequal zygomatic arches.
							var brow := _bump(v, 0.70 + cos(angle) * 0.043, 0.085)
							var nose := pow(front, 9.0) * _bump(v, 0.46, 0.23)
							p.z -= room.z * (front * (brow * 0.75 + jaw * 0.28) + nose * (0.08 if detail == &"orbital" else 0.76))
							p.x += signf(cos(angle)) * room.x * cheek * front * 0.67
							occlusion -= front * _bump(v, 0.33, 0.11) * 0.52
						if detail != &"veil" and shade.call(p) == SOCKET:
							var center: Vector3 = rings[i][0]
							p += (center - p).sign() * room * 0.30
				verts[j] = p
				cols[j] = cols[j].darkened(1.0 - occlusion)

	# Compute smooth area-weighted vertex normals across shared vertices (kills flat paper-cone look!)
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	for j in range(0, idx.size(), 3):
		var i0: int = idx[j]
		var i1: int = idx[j + 1]
		var i2: int = idx[j + 2]
		var fn: Vector3 = (verts[i2] - verts[i0]).cross(verts[i1] - verts[i0])
		# Corner angles reduce the diagonal seam between the two triangles of a quad.
		var e01 := verts[i1] - verts[i0]
		var e12 := verts[i2] - verts[i1]
		var e20 := verts[i0] - verts[i2]
		norms[i0] += fn * e01.angle_to(-e20)
		norms[i1] += fn * e12.angle_to(-e01)
		norms[i2] += fn * e20.angle_to(-e12)
	for v_i in norms.size():
		norms[v_i] = norms[v_i].normalized() if norms[v_i].length_squared() > 1e-18 else Vector3.UP

	# Split just the longitudinal UV seam *after* welding the normals.
	# The last triangle strip should sample the last few texels of the
	# pore atlas, not stretch the full texture across the right cheek.
	var seam := verts.size()
	for i in n:
		var j := i * sides
		verts.append(verts[j])
		norms.append(norms[j])
		cols.append(cols[j])
		uvs.append(Vector2(1.0, uvs[j].y))
	for i in n - 1:
		var face := (i * sides + sides - 1) * 6
		idx[face + 1] = seam + i
		idx[face + 2] = seam + i + 1
		idx[face + 4] = seam + i + 1

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Seat an almond-shaped lens on the actual sculpt instead of putting two
## glowing balls at fixed world offsets. Watcher has one aperture; boss none.
static func ocular_surface(head: Mesh, single: bool) -> ArrayMesh:
	var bounds := head.get_aabb()
	var faces := head.get_faces()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for side in ([0.0] if single else [-1.0, 1.0]):
		var x := bounds.get_center().x + float(side) * bounds.size.x * 0.21
		var y := bounds.get_center().y + bounds.size.y * 0.105
		var width := minf(0.038, bounds.size.x * (0.13 if single else 0.088))
		var height := width * (0.66 if single else 0.43)
		var lens_center := _surface_point(x, y, bounds, faces) + Vector3.FORWARD * width * 0.29
		var edge := PackedVector3Array()
		for k in 8:
			var a := TAU * k / 8.0
			edge.append(_surface_point(x + width * cos(a), y + height * sin(a) + float(side) * width * 0.12 * cos(a), bounds, faces))
		for k in 8:
			st.add_vertex(lens_center)
			st.add_vertex(edge[k])
			st.add_vertex(edge[(k + 1) % 8])
	st.generate_normals()
	st.index()
	return st.commit()


static func _surface_point(x: float, y: float, bounds: AABB, faces: PackedVector3Array) -> Vector3:
	var front := Vector3(x, y, bounds.position.z - 0.1)
	var back := Vector3(x, y, bounds.end.z + 0.1)
	var z := back.z
	for i in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(front, back, faces[i], faces[i + 1], faces[i + 2])
		if hit is Vector3:
			z = minf(z, (hit as Vector3).z)
	return Vector3(x, y, (z if z < back.z else bounds.position.z) - 0.001)


# ---- Sculpts ---------------------------------------------------------------
# assets/mesh/sculpt_<id>.res keeps a creature or a pair of hands as planar delta streams: a near and a far mesh, one
# relief map, the pivots of the joints and the lenses of the eyes. Unpacked once, then shared by every instance.

const SCULPT_PATH := "res://assets/mesh/sculpt_%s.res"


static func has_sculpt(id: StringName) -> bool:
	return ResourceLoader.exists(SCULPT_PATH % id)


static func sculpt(id: StringName) -> Dictionary:
	var store := ResourceLoader.load(SCULPT_PATH % id, "", ResourceLoader.CACHE_MODE_IGNORE)
	if store == null or not store.has_meta(&"near"):
		return {}
	var out := {"span": float(store.get_meta(&"span", 10.0))}
	var image := Image.new()
	if image.load_webp_from_buffer(store.get_meta(&"relief")) == OK:
		image.generate_mipmaps()
		out["relief"] = ImageTexture.create_from_image(image)
	for part: String in ["near", "far"]:
		if store.has_meta(part):
			var raw := (store.get_meta(part) as PackedByteArray).decompress(int(store.get_meta(part + "_size")), FileAccess.COMPRESSION_BROTLI)
			var piece := _unpack(raw)
			out[part] = piece["mesh"]
			if part == "near":
				out["pivots"] = piece["pivots"]
				out["eyes"] = piece["eyes"]
	return out


## One pose of the player's hands (scripts/art/viewmodel_arms.gd): the same stream without a skeleton. The supporting hand was made
## APART from the other so that the two never fuse; UV2.y marks it and it is set back here.
const APART := Vector3(1.5, 0.0, 0.0)


static func hands(store: Resource, id: String) -> Dictionary:
	if store == null or not store.has_meta(id):
		return {}
	var out := _unpack((store.get_meta(id) as PackedByteArray).decompress(int(store.get_meta(id + "_size")), FileAccess.COMPRESSION_BROTLI), true)
	var image := Image.new()
	if store.has_meta(id + "_relief") and image.load_webp_from_buffer(store.get_meta(id + "_relief")) == OK:
		image.generate_mipmaps()
		out["relief"] = ImageTexture.create_from_image(image)
	return out


static func _oct(x: float, y: float) -> Vector3:
	var z := 1.0 - absf(x) - absf(y)
	if z < 0.0:
		var side := (1.0 - absf(y)) * (-1.0 if x < 0.0 else 1.0)
		y = (1.0 - absf(x)) * (-1.0 if y < 0.0 else 1.0)
		x = side
	return Vector3(x, y, z).normalized()


static func _unpack(b: PackedByteArray, rigid := false) -> Dictionary:
	var n := b.decode_u16(0)
	var corners := b.decode_u16(2) * 3
	var charts := b.decode_u16(4)
	var wide := b.decode_u16(6)
	var count := b.decode_u16(8)
	var low := Vector3(b.decode_float(12), b.decode_float(16), b.decode_float(20))
	var step := b.decode_float(24)
	var texel := b.decode_float(28)
	var at := 32
	# Points: all that a corner has in common in every chart it belongs to.
	var spots := PackedVector3Array()
	var turns := PackedVector3Array()
	var tints := PackedColorArray()
	var ties := PackedInt32Array()
	spots.resize(n)
	turns.resize(n)
	tints.resize(n)
	ties.resize(n)
	var x := 0
	var y := 0
	var z := 0
	var s := PackedInt32Array()
	s.resize(10)
	for i in n:
		var k := at + i
		var d := b[k] | b[k + n] << 8
		x += -((d + 1) >> 1) if d & 1 else d >> 1
		d = b[k + n * 2] | b[k + n * 3] << 8
		y += -((d + 1) >> 1) if d & 1 else d >> 1
		d = b[k + n * 4] | b[k + n * 5] << 8
		z += -((d + 1) >> 1) if d & 1 else d >> 1
		k += n * 6
		for c in 10:
			s[c] = (s[c] + b[k + n * c]) & 255
		spots[i] = low + Vector3(x, y, z) * step
		turns[i] = _oct(float(s[0]) / 31.0 - 1.0, float(s[1]) / 31.0 - 1.0)
		var red := float(s[3] - 64) * 4.0
		var blue := float(s[4] - 64) * 4.0
		var green := float(s[2]) * 3.0 + 1.5 - (red + blue) * 0.25
		tints[i] = Color((green + red) / 255.0, green / 255.0, (green + blue) / 255.0, float(s[5]) / 31.0).clamp()
		ties[i] = s[6] | s[7] << 8 | s[8] << 16 | s[9] << 24
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var loose := PackedVector2Array()
	var rest := PackedFloat32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var index := PackedInt32Array()
	verts.resize(count)
	norms.resize(count)
	cols.resize(count)
	uvs.resize(count)
	loose.resize(count)
	rest.resize(count * 3)
	if not rigid:
		bones.resize(count * 4)
		weights.resize(count * 4)
	index.resize(corners)
	var owner := PackedInt32Array()
	var slot := PackedInt32Array()
	owner.resize(n)
	owner.fill(-1)
	slot.resize(n)
	at += n * 16
	var table := at + corners * 2
	var top := 0
	var made := 0
	var i := 0
	for c in charts:
		var q := table + c
		var plain := b[q + charts * 2] == 1 or wide == 0
		var along := Vector3.ZERO
		var down := Vector3.ZERO
		var shift := Vector2.ONE * (3.5 / maxf(float(wide), 512.0))
		if not plain:
			var out := _oct(float(b[q + charts * 3]) / 127.0 - 1.0, float(b[q + charts * 4]) / 127.0 - 1.0)
			var side := out.cross(Vector3(0.13, 0.95, 0.2)).normalized()
			var up := out.cross(side)
			var turn := float(b[q + charts * 5]) * TAU / 256.0
			var gain := pow(2.0, (float(b[q + charts * 6]) - 128.0) / 32.0) / (texel * float(wide))
			along = (side * cos(turn) + up * sin(turn))
			down = out.cross(along) * gain
			along *= gain
			shift = Vector2(float(b[q + charts * 7] | b[q + charts * 8] << 8), float(b[q + charts * 9] | b[q + charts * 10] << 8)) / 16.0 - Vector2(1024.0, 1024.0)
			shift /= float(wide)
		for _t in b[q] | b[q + charts] << 8:
			for corner in 3:
				var back := b[at + i + corner] | b[at + corners + i + corner] << 8
				var p := top - back
				if back == 0:
					top += 1
				if owner[p] != c:
					owner[p] = c
					slot[p] = made
					var v := spots[p]
					verts[made] = v
					norms[made] = turns[p]
					cols[made] = tints[p]
					uvs[made] = Vector2(along.dot(v), down.dot(v)) + shift
					rest[made * 3] = v.x
					rest[made * 3 + 1] = v.y
					rest[made * 3 + 2] = v.z
					var tie := ties[p]
					if rigid:
						loose[made] = Vector2(float(tie >> 24 & 255) / 15.0, float(tie & 255))
						if tie & 255:
							verts[made] = v - APART
					else:
						bones[made * 4] = tie & 255
						bones[made * 4 + 1] = tie >> 8 & 255
						var w := float(tie >> 16 & 255) / 31.0
						weights[made * 4] = 1.0 - w
						weights[made * 4 + 1] = w
						loose[made] = Vector2(float(tie >> 24 & 255) / 15.0, 0.0)
					made += 1
				# Godot winds a front face clockwise.
				index[i + (0 if corner == 0 else 3 - corner)] = slot[p]
			i += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = loose
	arrays[Mesh.ARRAY_CUSTOM0] = rest
	if not rigid:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var tail := table + charts * 11
	var eyes: Array[PackedFloat32Array] = []
	for e in b.decode_u16(tail):
		eyes.append(b.slice(tail + 2 + e * 28, tail + 30 + e * 28).to_float32_array())
	tail += 2 + eyes.size() * 28
	var pivots := PackedVector3Array()
	for e in b.decode_u16(tail):
		pivots.append(Vector3(b.decode_float(tail + 2 + e * 12), b.decode_float(tail + 6 + e * 12), b.decode_float(tail + 10 + e * 12)))
	return {"mesh": mesh, "eyes": eyes, "pivots": pivots}


## Two shallow domes over the sockets, in the space of the head that carries them.
static func lens_mesh(eyes: Array[PackedFloat32Array], into: Transform3D) -> ArrayMesh:
	if eyes.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for eye in eyes:
		var out := (into.basis * Vector3(eye[3], eye[4], eye[5])).normalized()
		var side := out.cross(Vector3.UP).normalized()
		var up := side.cross(out)
		var r := eye[6]
		var at := into * Vector3(eye[0], eye[1], eye[2])
		for k in 8:
			for j: int in [-1, k + 1, k]:
				var dir := out
				if j >= 0:
					var a := TAU * j / 8.0
					dir = (out * 0.55 + side * cos(a) + up * sin(a) * 0.8).normalized()
				st.set_normal(dir)
				st.add_vertex(at + dir * r * 1.05)
	st.index()
	return st.commit()
