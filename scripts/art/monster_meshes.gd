extends RefCounted
## Anatomical ridges carry the silhouette; unbroken hide spends fewer triangles.
## Preserves exact primitive envelopes, pivots, and vertex-color skull sockets so hitboxes,
## rigs, animations, and hit-flash checks remain 100% compatible.

const SIDES: int = 10
const LIMB_SIDES: int = 6
const SOCKET: float = 0.08


static func build(spec: Array, form: Dictionary, head: bool, distant := false) -> ArrayMesh:
	var base := _base(spec, form, head)
	if distant:
		return base
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(base, 0, Transform3D.IDENTITY)
	var kind := String(spec[0])
	if kind in ["leg", "arm"]:
		_extremity(st, kind, float(spec[1]), float(spec[2]), form)
	elif head:
		_cranium(st, base.get_aabb(), form)
	else:
		_thorax(st, base, form)
	return st.commit()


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
		return _muzzle(a, b, c, form) if c > b * 1.15 and c > a else _skull(a * 0.5, c * 0.5, b, form, 1.0)
	if c > b * 1.3 and c > a * 1.2:
		return _quad(a, b, c, form)
	var pelvis: float = form.get("pelvis", 0.62)
	return _torso(a * 0.5, a * 0.5 * pelvis, c * 0.5, c * 0.45, b, form)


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
	return _loft(rings, SIDES, Callable(), 0.06, &"shoulder")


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
	return _loft(rings, SIDES + 4, Callable(), 0.12, &"mantle" if mantle else &"drape")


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
	return _loft(rings, SIDES, shade, 0.03, &"veil" if blind else (&"orbital" if one else &"socket"))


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
	return _loft(rings, LIMB_SIDES + 2, shade, 0.04, &"socket")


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
	return _loft(rings, SIDES, Callable(), 0.06, &"carapace" if abdomen > chest else &"haunch")


static func _limb(leg: bool, r: float, length: float, form: Dictionary) -> ArrayMesh:
	var bend: float = float(form.get("leg_bend" if leg else "arm_bend", 0.0))
	var claw: float = float(form.get("claw", 0.0))
	var fist: float = float(form.get("fist", 1.0))
	var rows: Array = [
		[0.0, 0.88, 0.0],
		[0.14, 1.14, -0.02],
		[0.34, 0.90, -0.14 * bend],
		[0.50, 0.64, -0.22 * bend],
		[0.66, 0.84, -0.18 * bend],
		[0.86, 0.44, 0.10 * bend if leg else -0.10 * bend],
		[1.0, 0.64 * fist, 0.0],
	]
	var rings: Array = []
	for row in rows:
		var s: float = row[0]
		rings.append([Vector3(0.0, length * (0.5 - s), length * row[2] * 0.5), r * row[1], r * row[1] * (1.23 if not leg else 1.0), lerpf(0.95, 0.68, s), 0.0])
	if leg:
		var foot: Array = rings[rings.size() - 1]
		foot[1] = r * 0.82
		foot[2] = r * 1.61
		foot[0] = Vector3(0.0, -length * 0.5, -r * 1.0)
		foot.append(Vector3.DOWN)
	else:
		rings.append([Vector3(0.0, -length * 0.5 - claw * length * 0.42, -claw * length), r * 0.14, r * 0.14, 0.62, 0.0])
	return _loft(rings, LIMB_SIDES, Callable(), 0.03, &"joint")


# A curved three- or four-sided cross-section. The dark root and bright outer
# lip are vertex colours in the same opaque skin, never extra light sources.
static func _stroke(st: SurfaceTool, points: Array, radii: Array, width: float, thick: float, sides: int, value := 0.93) -> void:
	var rings: Array = []
	for j in points.size():
		var r := maxf(float(radii[j]), 0.014)
		rings.append([points[j], width * r, thick * r, value * (0.48 if j == 0 else (0.78 if j == points.size() - 1 else 1.0)), 0.0])
	st.append_from(_loft(rings, sides, Callable(), 0.0), 0, Transform3D.IDENTITY)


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
				curve.append(_hide_point(c + slice * e, (q - slice) * e, faces, minf(e.x, e.z) * 0.025))
			_stroke(st, curve, [0.40, 1.0, 1.1, 0.76, 0.16], e.x * 0.113, minf(e.y, e.z) * 0.152, 3)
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
	if cut in [&"streamers", &"collar", &"crown"]:
		var panels := 7 if cut == &"crown" else (6 if cut == &"streamers" else 4)
		for i in panels:
			var angle := TAU * (i + 0.16) / panels
			var height := 1.98 if cut == &"crown" else (1.88 if cut == &"streamers" else 1.20)
			_lappet(st, c, e, angle, height - 0.33 * fposmod(i * 0.618, 1.0), (0.69 if cut == &"crown" else 0.83), i)
	elif cut in [&"pauldrons", &"scutes", &"cinder"]:
		for i in (7 if cut == &"cinder" else 4):
			var angle := i * 2.39 + (0.36 if cut == &"pauldrons" else 0.0)
			var outward := Vector3(cos(angle), 0.0, sin(angle))
			var seat := c + (outward * (0.72 + 0.12 * sin(i)) + Vector3.UP * (0.56 - 0.26 * (i % 3))) * e
			var end := seat + (outward * (0.50 if cut == &"pauldrons" else 0.34) + Vector3.DOWN * 0.47) * e
			_stroke(st, [seat, seat + outward * e * 0.34 + Vector3.UP * e.y * 0.09, end], [0.72, 1.0, 0.26], e.x * 0.34, e.z * 0.23, 4, 0.63 if cut == &"cinder" else 1.0)
			if cut != &"cinder":
				var stud := seat + outward * e * 0.35
				_stroke(st, [stud, stud + outward * e * 0.13], [1.0, 0.50], e.x * 0.08, e.z * 0.08, 3)
	elif not low:
		# A crossed tendon pulls the left clavicle off line; the torn side
		# on the Hunter and the distended right flank on Tvar read in profile.
		_stroke(st, [c + Vector3(-0.90, 0.64, 0.05) * e, c + Vector3(-0.64, 0.87, -0.38) * e, c + Vector3(cant, 0.29, -1.02) * e, c + Vector3(0.49, -0.19, -0.77) * e], [0.18, 1.0, 0.66, 0.11], e.x * 0.16, e.z * 0.15, 4)


# Three fluted columns with unequal endings: real notches and negative space
# between skirt panels, instead of alpha cards or a painted hem.
static func _lappet(st: SurfaceTool, center: Vector3, ext: Vector3, angle: float, drop: float, spread: float, panel: int) -> void:
	var cloth := SurfaceTool.new()
	cloth.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in 4:
		var t := row / 3.0
		for col in 3:
			var u := col - 1.0
			var twist := angle + u * spread * (0.46 - t * 0.19) + t * (0.18 + 0.13 * sin(panel * 2.1))
			var radius := 0.72 + t * (0.33 + 0.19 * sin(panel * 2.7)) + (0.17 if col == 1 else 0.0) + 0.15 * sin(t * PI)
			var y := 0.66 - t * drop + 0.14 * sin(2.0 * angle)
			if row == 3:
				y += 0.56 if col == (panel % 3) else -0.12
			cloth.set_color(Color.WHITE * (0.83 if col == 1 else 0.38) * (1.0 - 0.2 * t))
			cloth.set_uv(Vector2(col * 0.5, t))
			cloth.add_vertex(center + Vector3(cos(twist) * radius, y, sin(twist) * radius) * ext)
	for row in 3:
		for col in 2:
			var j := row * 3 + col
			for v: int in [j, j + 3, j + 1, j + 1, j + 3, j + 4]:
				cloth.add_index(v)
	cloth.generate_normals()
	st.append_from(cloth.commit(), 0, Transform3D.IDENTITY)


static func _cranium(st: SurfaceTool, box: AABB, form: Dictionary) -> void:
	var c := box.get_center()
	var e := box.size * 0.5
	var cut: StringName = form["cut"]
	var cant: float = form["cant"]
	for side: float in [-1.0, 1.0]:
		var low := cant * side
		var eye := 0.30 if cut == &"collar" else 0.51
		_stroke(st, [c + Vector3(side * 0.15, eye, -0.77) * e, c + Vector3(side * 0.69, 0.51 + low, -0.86) * e, c + Vector3(side * 0.98, 0.22, -0.54) * e, c + Vector3(side * 0.75, -0.26, -0.81) * e], [0.30, 1.0, 0.91, 0.20], e.x * 0.21, e.y * 0.15, 4)
		if cut in [&"crown", &"hackles", &"visor", &"sickle"]:
			var length := 1.06 if cut == &"crown" else (0.64 if cut == &"hackles" else 0.43 + side * cant)
			_stroke(st, [c + Vector3(side * 0.65, 0.48, 0.12) * e, c + Vector3(side * 0.85, 0.78, 0.23) * e, c + Vector3(side * 1.16, 0.89 + length, 0.48) * e, c + Vector3(side * 0.94, 1.06 + length, 0.51) * e], [1.0, 0.84, 0.42, 0.03], e.x * 0.20, e.z * 0.19, 4)
	if cut == &"crown":
		for i in 3:
			var x := (i - 1.0) * 0.43
			_stroke(st,[c + Vector3(x, 0.72, 0.38) * e, c + Vector3(x * 1.5 - 0.11, 1.19, 0.52) * e, c + Vector3(x * 1.62 + 0.11, 1.86 - absf(x), 0.84) * e], [0.94, 0.54, 0.02], e.x * 0.12, e.z * 0.12, 3)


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
		_stroke(st, [c + Vector3(side * 0.76, -0.07, -0.05) * e, c + Vector3(side * 0.88, -0.65, -0.43) * e, c + Vector3(side * 0.64, -1.18 - skew, -0.97) * e, c + end * e], [0.72, 1.0, 0.74, 0.52], e.x * 0.25, e.y * 0.18, 4)
		for k in 3:
			var t := k / 3.0
			var p := c + Vector3(side * (0.74 - t * 0.38), -1.02 - skew, -0.83 - 0.42 * t) * e
			_stroke(st, [p, p + Vector3(-side * 0.05, 0.36 + 0.17 * sin(k + side), -0.13) * e], [1.0, 0.03], e.x * 0.09, e.z * 0.09, 3)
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
	_stroke(st, [Vector3(-r * 0.50, h * 0.42, 0.0), Vector3(-r * 0.88, h * 0.24, -r * 0.65), Vector3(-r * 0.31, -h * 0.05, -r * (0.58 + bend)), Vector3(r * 0.11, -h * 0.39, -r * 0.49)], [0.20, 1.0, 0.73, 0.13], r * 0.23, r * 0.20, 3)
	for k in 4:
		var u := (k - 1.5) / 1.5
		var extent := minf(h * 0.29, r * (1.7 + float(form.get("claw", 0.12)) * 4.2)) * (1.0 - 0.23 * absf(u))
		var root := Vector3(u * r * 0.68, -h * 0.45, -r * 0.16)
		_stroke(st, [root, root + Vector3(u * r * 0.40, -extent * 0.45, -extent * 0.28), root + Vector3(u * r * 0.45, -extent * 0.80, -extent * 0.63), root + Vector3(u * r * 0.36, -extent * 0.71, -extent * 0.96)], [0.94, 0.81, 0.58, 0.03], r * 0.18, r * 0.21, 3)


## Smooth weighted-normal loft with cylindrical UVs and subtle organic muscle/cloth folds.
static func _loft(rings: Array, sides: int, shade: Callable = Callable(), fold_amp: float = 0.05, detail: StringName = &"") -> ArrayMesh:
	# Reserve topology for an actual rib, finger or strip, not extra circles.
	if rings.size() > 8:
		var sparse: Array = []
		for i in rings.size():
			if i % 2 == 0 or i == rings.size() - 1:
				sparse.append(rings[i])
		rings = sparse
	var n: int = rings.size()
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
			verts.append(p)
			uvs.append(Vector2(float(k) / float(sides), v_coord))
			var v_col: float = clampf(float(ring[3]) * (1.0 - 0.14 * maxf(0.0, -harmonic)) * (float(shade.call(p)) if shade.is_valid() else 1.0), 0.05, 1.0)
			# The organic atlas supplies pore structure. These larger, fixed
			# bruises and oil-dark recesses follow muscle, not UV seams.
			var stain := _bump(v_coord, 0.46 + 0.20 * cos(a + 1.1), 0.16) * clampf(0.45 + 0.55 * sin(a * 2.0 - v_coord * 3.4), 0.0, 1.0)
			var colour := Color(v_col, v_col, v_col)
			if detail in [&"shoulder", &"haunch", &"joint", &"carapace", &"socket"]:
				colour *= Color(1.0 - 0.19 * stain, 1.0 - 0.68 * stain, 1.0 - 0.48 * stain)
			cols.append(colour)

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
		var v_col: float = float(ring[3])
		verts.append(ring[0])
		uvs.append(Vector2(0.5, 0.0 if cap == 0 else 1.0))
		cols.append(Color(v_col, v_col, v_col))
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
