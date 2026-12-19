extends RefCounted
## High-detail sculpted organic monster meshes (smooth weighted normals + UVs + 18-side rings).
## Preserves exact primitive envelopes, pivots, and vertex-color skull sockets so hitboxes,
## rigs, animations, and hit-flash checks remain 100% compatible.

const SIDES: int = 18
const LIMB_SIDES: int = 12
const SOCKET: float = 0.08


static func build(spec: Array, form: Dictionary, head: bool) -> ArrayMesh:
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
		var rib_swell: float = 1.0 + 0.09 * _bump(t, 0.64, 0.14)
		var fat: float = 1.0 + belly * _bump(t, 0.38, 0.22)
		var plate_ridge: float = 1.0 + 0.20 * plates * _bump(t, 0.86, 0.09)
		var wx: float = lerpf(bx, tx, minf(t, 1.0)) * (1.0 + (shoulder - 1.0) * pow(minf(t, 1.0), 2.2)) * pinch * fat * rib_swell * plate_ridge
		var wf: float = lerpf(bf, tf, minf(t, 1.0)) * (1.0 - (1.0 - waist) * 0.45 * _bump(t, 0.30, 0.20)) * fat * rib_swell
		var shade_val: float = lerpf(0.62, 1.0, clampf(t, 0.0, 1.0))
		if i == 12:
			t = 1.07
			wx = tx * 0.42
			wf = tf * 0.48
			shade_val = 0.72
		rings.append([Vector3(0.0, (t - 0.5) * h, -hunch * t * t), wx, wf, shade_val, 0.035 if (t > 0.35 and t < 0.85) else 0.0])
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
		var r: float = lerpf(bottom * 0.94, top * 1.45, pow(t, 0.72)) + 0.14 * _bump(t, 0.84, 0.14) - 0.06 * _bump(t, 0.48, 0.18)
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
		var s: float = maxf(pow(maxf(1.0 - u * u, 0.0), 0.5 - 0.28 * boxy), 0.28)
		var chin: float = clampf((0.44 - t) / 0.44, 0.0, 1.0)
		var brow: float = 1.0 + 0.14 * _bump(t, 0.64, 0.12)
		var cheek: float = 1.0 + 0.08 * _bump(t, 0.46, 0.10)
		rings.append([Vector3(0.0, (t - 0.5) * h, -jaw * rf * chin), rx * s * cheek * (1.0 - 0.26 * chin), rf * s * brow, lerpf(0.70, 1.0, t), 0.0])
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
		rings.append([Vector3(0.0, length * (0.5 - s), length * row[2] * 0.5), r * row[1], r * row[1] * (1.12 if not leg else 1.0), lerpf(0.95, 0.68, s), 0.0])
	if leg:
		var foot: Array = rings[rings.size() - 1]
		foot[1] = r * 0.82
		foot[2] = r * 2.05
		foot[0] = Vector3(0.0, -length * 0.5, -r * 1.0)
		foot.append(Vector3.DOWN)
	else:
		rings.append([Vector3(0.0, -length * 0.5 - claw * length * 0.42, -claw * length), r * 0.14, r * 0.14, 0.62, 0.0])
	var palm := _loft(rings, LIMB_SIDES, Callable(), 0.03, &"joint")
	if leg:
		return palm
	# Two curled, jointed outside digits share the hand's surface and pivot.
	var hand := SurfaceTool.new()
	hand.begin(Mesh.PRIMITIVE_TRIANGLES)
	hand.append_from(palm, 0, Transform3D.IDENTITY)
	for side: float in [-1.0, 1.0]:
		var length_m := minf(length * 0.17, r * (1.12 + claw * 2.0)) * (0.83 if side < 0.0 else 1.0)
		var fingers: Array = []
		for j in 5:
			var t := j * 0.25
			var rad := r * lerpf(0.27, 0.027, t)
			var offset := Vector3(side * r * (0.42 + 0.16 * sin(t * PI)), -length * 0.47 - length_m * t, -length_m * (0.22 * t + t * t * 0.72))
			fingers.append([offset, rad, rad * 0.8, 0.76 - t * 0.19, 0.0])
		hand.append_from(_loft(fingers, 6), 0, Transform3D.IDENTITY)
	return hand.commit()


## Smooth weighted-normal loft with cylindrical UVs and subtle organic muscle/cloth folds.
static func _loft(rings: Array, sides: int, shade: Callable = Callable(), fold_amp: float = 0.05, detail: StringName = &"") -> ArrayMesh:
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
			cols.append(Color(v_col, v_col, v_col))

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
							p.x += signf(cos(angle)) * room.x * cheek * front * 0.30
							occlusion -= front * _bump(v, 0.33, 0.08) * 0.29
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
