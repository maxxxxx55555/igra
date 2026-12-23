extends "res://scripts/tools/_gen_meshes.gd"
## B10 modeled assets (2026-11-16): reusable, close-range geometry for the
## three families the release packet asked for -- recessed masonry facade
## bays, a modeled creature shell and first-person hands. Extends the B9
## generator without editing it, so no existing citation or mesh moves.
##
##   godot --headless --path . res://scenes/tools/gen_meshes_b10_scene.tscn
##
## Every mesh carries ARRAY_VERTEX / NORMAL / TEX_UV / COLOR and tangents.
## The *_lod meshes keep the same silhouette with a fraction of the detail;
## the consumers switch between them with GeometryInstance3D visibility
## ranges. Project-owned geometry, no third-party art, no license needed.

const B10: Array[String] = [
	"mesh_facade_bay", "mesh_facade_bay_lod",
	"mesh_creature_shell", "mesh_creature_shell_lod",
	"mesh_hand_viewmodel", "mesh_hand_viewmodel_lod",
]

## Muted, low-chroma palette: dark unpowered streets, no vivid/magenta pixels.
const BRICK := Color(0.24, 0.22, 0.20)
const PLASTER := Color(0.30, 0.29, 0.26)
const METAL := Color(0.15, 0.15, 0.14)
const RECESS := Color(0.045, 0.050, 0.055)
const HIDE := Color(0.10, 0.10, 0.09)
const BONE := Color(0.19, 0.18, 0.15)
const GLOVE := Color(0.115, 0.093, 0.076)
const GLOVE_SEAM := Color(0.18, 0.145, 0.113)
const CLOTH := Color(0.096, 0.112, 0.105)
const FOLD := Color(0.142, 0.151, 0.130)
const CUFF := Color(0.070, 0.075, 0.073)

var _tint: Color = Color.WHITE
var _hand_pass := false
var _support := false

func _ready() -> void:
	_probe_winding()
	DirAccess.make_dir_recursive_absolute(OUT)
	var made: int = 0
	made += _facade_bay(false)
	made += _facade_bay(true)
	made += _creature_shell(false)
	made += _creature_shell(true)
	made += _hand_viewmodel(false)
	made += _hand_viewmodel(true)
	print("[mesh-b10] DONE generated=", made, "/", B10.size())
	_verify_b10()
	get_tree().quit(0 if made == B10.size() else 1)

func _begin() -> void:
	super._begin()
	_st.set_color(_tint)

func _col(c: Color) -> void:
	_tint = c
	_st.set_color(c)

func _verify_b10() -> void:
	for base in B10:
		var path: String = OUT + base + ".res"
		var m: ArrayMesh = ResourceLoader.load(path, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE)
		if m == null:
			printerr("[mesh-b10] verify FAIL missing ", path)
			continue
		var verts: int = 0
		var tris: int = 0
		var ok: bool = true
		for s in m.get_surface_count():
			var arr: Array = m.surface_get_arrays(s)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var us: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			verts += vs.size()
			tris += (ix.size() / 3) if ix != null else (vs.size() / 3)
			ok = ok and ns.size() == vs.size() and us.size() == vs.size() and cs.size() == vs.size()
		print("[mesh-b10] verify ", base, " tris=", tris, " verts=", verts,
				" uv/normal/color=", ok, " aabb=", m.get_aabb().size.snappedf(0.01))

# ---------------- reusable masonry facade bay ----------------

## A 3.4 m wide, 3.5 m high street-level bay. Front plane is local z = 0,
## facing +Z (toward the street); recesses push into -Z. Origin at the
## pavement. Both LOD and full meshes share the exact same envelope.
func _facade_bay(lod: bool) -> int:
	_begin()
	_col(PLASTER)
	var door := Rect2(-0.50, 0.0, 1.0, 2.20)
	var win_a := Rect2(-1.48, 2.38, 0.72, 0.78)
	var win_b := Rect2(0.76, 2.38, 0.72, 0.78)
	var holes: Array[Rect2] = [door, win_a, win_b]
	_wall_holes(0.0, 1.0, -1.70, 1.70, 0.0, 3.40, holes)
	_col(RECESS)
	_recess(door.position.x, door.end.x, 0.0, door.end.y, 0.0, 0.24, true)
	_recess(win_a.position.x, win_a.end.x, win_a.position.y, win_a.end.y, 0.0, 0.20, true)
	_recess(win_b.position.x, win_b.end.x, win_b.position.y, win_b.end.y, 0.0, 0.20, true)
	# plinth, string course and cornice give the wall a real profile
	_col(PLASTER)
	_box(Vector3(0.0, 0.10, 0.09), Vector3(3.60, 0.20, 0.30))
	_box(Vector3(0.0, 2.30, 0.075), Vector3(3.52, 0.10, 0.24))
	_box(Vector3(0.0, 3.46, 0.13), Vector3(3.74, 0.14, 0.36))
	# door jambs, lintel, sill and window heads
	_col(BRICK)
	for sx: float in [-1.0, 1.0]:
		_box(Vector3(sx * 0.60, 1.12, 0.11), Vector3(0.16, 2.34, 0.26))
	_box(Vector3(0.0, 2.24, 0.13), Vector3(1.36, 0.16, 0.30))
	for w in [win_a, win_b]:
		var cx: float = (w.position.x + w.end.x) * 0.5
		_box(Vector3(cx, w.position.y - 0.07, 0.14), Vector3(w.size.x + 0.24, 0.11, 0.28))
		_box(Vector3(cx, w.end.y + 0.07, 0.12), Vector3(w.size.x + 0.22, 0.12, 0.26))
	if not lod:
		# brick courses, damaged plaster patches, ironwork and a downpipe
		_col(BRICK)
		for row: int in 11:
			var y: float = 0.34 + float(row) * 0.27
			if y > 2.24:
				break
			for seg: float in [-1.28, 0.0, 1.28]:
				if absf(seg) < 0.1 and y < 2.20:
					continue
				_box(Vector3(seg, y, 0.045), Vector3(1.10, 0.024, 0.045))
		_col(PLASTER)
		_box(Vector3(-1.42, 1.05, 0.032), Vector3(0.44, 0.62, 0.035))
		_box(Vector3(1.30, 2.86, 0.030), Vector3(0.52, 0.36, 0.035))
		_col(METAL)
		_box(Vector3(0.0, 2.42, 0.30), Vector3(1.52, 0.06, 0.52))
		for sx2: float in [-0.62, 0.62]:
			_box(Vector3(sx2, 2.34, 0.52), Vector3(0.045, 0.18, 0.44))
		_tube(Vector3(1.58, 0.22, 0.16), Vector3.UP, 0.045, 0.045, 3.12, 8, false, true)
		_box(Vector3(1.58, 1.60, 0.21), Vector3(0.12, 0.06, 0.06))
		# recessed door panels read as depth, not a flat dark quad
		_col(RECESS)
		_box(Vector3(-0.24, 1.12, -0.225), Vector3(0.40, 1.74, 0.02))
		_box(Vector3(0.24, 1.12, -0.225), Vector3(0.40, 1.74, 0.02))
	return _commit("mesh_facade_bay_lod") if lod else _commit("mesh_facade_bay")

# ---------------- reusable modeled creature shell ----------------

## A hunched humanoid silhouette: carapace, shoulder plates, spine ridges,
## skull with recessed sockets, jaw and claws. Built around y = 0 so it can
## be parented to the existing animated Torso without changing hitboxes.
func _creature_shell(lod: bool) -> int:
	_begin()
	_col(HIDE)
	_tube(Vector3(0.0, -0.52, 0.0), Vector3.UP, 0.30, 0.22, 0.98, 10 if not lod else 6, true, true)
	_col(BONE)
	# shoulder plates slope forward, so the silhouette is not a capsule
	_slab(Vector3(-0.20, 0.36, -0.16), Vector3(0.20, 0.36, -0.16),
			Vector3(0.34, 0.20, -0.10), Vector3(-0.34, 0.20, -0.10),
			Vector3(0.0, 0.06, 0.16).normalized(), 0.09)
	if not lod:
		_col(HIDE)
		for i: int in 5:
			var y: float = -0.36 + float(i) * 0.17
			_box(Vector3(0.0, y, -0.28), Vector3(0.14 - float(i) * 0.012, 0.055, 0.10))
		_col(BONE)
		for sx: float in [-1.0, 1.0]:
			_box(Vector3(sx * 0.30, 0.18, 0.02), Vector3(0.13, 0.34, 0.22))
			_box(Vector3(sx * 0.34, -0.16, -0.02), Vector3(0.09, 0.42, 0.11))
	# skull, brow, jaw and two dark recessed sockets
	_col(BONE)
	_dome(Vector3(0.0, 0.46, 0.02), 0.25, 0.30, 10 if not lod else 6, 3)
	_box(Vector3(0.0, 0.43, 0.235), Vector3(0.42, 0.09, 0.09))
	_box(Vector3(0.0, 0.29, 0.16), Vector3(0.34, 0.11, 0.28))
	_col(RECESS)
	for sx2: float in [-1.0, 1.0]:
		_box(Vector3(sx2 * 0.105, 0.47, 0.262), Vector3(0.115, 0.085, 0.045))
	if not lod:
		_col(BONE)
		for sx3: float in [-1.0, 1.0]:
			for k: int in 3:
				_tube(Vector3(sx3 * (0.30 + float(k) * 0.035), -0.52, 0.10),
						Vector3(0.0, -0.55, -0.84).normalized(), 0.026, 0.004, 0.20, 5, false, false)
	return _commit("mesh_creature_shell_lod") if lod else _commit("mesh_creature_shell")

# ---------------- first-person hands ----------------

## Only the hands carry a UV2 follow mask. All other B10 families still use
## the base generator without extra attributes or changes to their binaries.
func _hand_vert(p: Vector3, n: Vector3, uv: Vector2) -> void:
	var w := 1.0 - smoothstep(-0.104, 0.167, p.z) if _support else 0.0
	_st.set_uv2(Vector2(w, 0.0))
	_st.set_normal(n)
	_st.set_uv(uv)
	_st.add_vertex(p)

func _tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	if not _hand_pass:
		super._tri(a, b, c, na, nb, nc, ua, ub, uc)
		return
	var cr := (b - a).cross(c - a)
	if cr.length_squared() < 1e-16:
		return
	_hand_vert(a, na, ua)
	if signf(cr.dot(na + nb + nc)) == _wind:
		_hand_vert(b, nb, ub)
		_hand_vert(c, nc, uc)
	else:
		_hand_vert(c, nc, uc)
		_hand_vert(b, nb, ub)
	_tris += 1

## Continuous elliptical sections following a bent stroke. The long axis is
## projected onto each section rather than turning each joint into a joint cap.
func _stitch(path: Array, radii: Array, swatches: Array, sides: int, width_axis: Vector3) -> void:
	var rings: Array = []
	var normals: Array = []
	var axes: Array[Vector3] = []
	for j: int in path.size():
		var center: Vector3 = path[j]
		var axis := Vector3(path[mini(j + 1, path.size() - 1)] - path[maxi(0, j - 1)]).normalized()
		var wide := width_axis.slide(axis).normalized()
		var up := axis.cross(wide).normalized()
		var r: Vector2 = radii[j]
		var ring := PackedVector3Array()
		var ns := PackedVector3Array()
		for k: int in sides:
			var th := TAU * float(k) / sides
			ring.append(center + wide * (cos(th) * r.x) + up * (sin(th) * r.y))
			ns.append((wide * cos(th) / r.x + up * sin(th) / r.y).normalized())
		rings.append(ring)
		normals.append(ns)
		axes.append(axis)
	for j: int in path.size() - 1:
		var start: Color = swatches[mini(j, swatches.size() - 1)]
		_col(start)
		for k: int in sides:
			var k2 := (k + 1) % sides
			var uv := Vector2(float(k) / sides, float(j) / (path.size() - 1))
			var end := Vector2(float(k + 1) / sides, float(j + 1) / (path.size() - 1))
			_quad_n(rings[j][k], rings[j][k2], rings[j + 1][k2], rings[j + 1][k],
					normals[j][k], normals[j][k2], normals[j + 1][k2], normals[j + 1][k],
					uv, Vector2(end.x, uv.y), end, Vector2(uv.x, end.y))
	for j: int in [0, path.size() - 1]:
		var n := -axes[j] if j == 0 else axes[j]
		_col(swatches[0] if j == 0 else swatches[-1])
		for k: int in sides:
			_tri_flat(path[j], rings[j][k], rings[j][(k + 1) % sides], n)

func _jacket(lod: bool, rear: Vector3, wrist: Vector3) -> void:
	var mid := rear.lerp(wrist, 0.48) + Vector3(0.004, -0.009, 0)
	var ridge := rear.lerp(wrist, 0.82)
	var lip := rear.lerp(wrist, 0.91)
	var pts := [rear, mid, ridge, lip, wrist]
	var rad := [Vector2(0.054, 0.046), Vector2(0.046, 0.040), Vector2(0.035, 0.030),
			Vector2(0.042, 0.035), Vector2(0.031, 0.027)]
	var colors := [CLOTH, CLOTH, FOLD, CUFF]
	if not lod:
		# A crease in the jacket and its turned-back cuff create real
		# silhouette breaks rather than a uniformly lit cylinder.
		pts.insert(2, rear.lerp(wrist, 0.61))
		rad.insert(2, Vector2(0.047, 0.037))
		colors.insert(2, CLOTH.lightened(0.018))
	_stitch(pts, rad, colors, 6 if lod else 10, Vector3.RIGHT)

func _digit(points: Array, width: float, lod: bool, axis: Vector3) -> void:
	var radii := [Vector2(1.06, 0.91) * width, Vector2(1.10, 0.98) * width,
			Vector2(0.92, 0.84) * width, Vector2(0.63, 0.52) * width]
	if lod:
		_stitch([points[0], points[2], points[3]], [radii[0], radii[2], radii[3]],
				[GLOVE, GLOVE_SEAM.darkened(0.14)], 4, axis)
	else:
		_stitch(points, radii, [GLOVE, GLOVE_SEAM.darkened(0.14), GLOVE], 7, axis)

func _right_glove(lod: bool) -> void:
	_support = false
	var wrist := Vector3(0.037, -0.079, 0.038)
	_jacket(lod, Vector3(0.067, -0.149, 0.303), wrist)
	_stitch([wrist + Vector3(0, 0, 0.009), Vector3(0.034, -0.070, 0.023),
			Vector3(0.035, -0.061, 0.001), Vector3(0.031, -0.061, -0.020)],
			[Vector2(0.027, 0.021), Vector2(0.020, 0.035), Vector2(0.016, 0.039), Vector2(0.012, 0.034)],
			[CUFF, GLOVE, GLOVE], 6 if lod else 10, Vector3.RIGHT)
	# Separated, extended index and thumb frame the three shorter curled digits.
	_digit([Vector3(0.035, -0.033, -0.007), Vector3(0.034, -0.032, -0.033),
			Vector3(0.026, -0.029, -0.057), Vector3(0.024, -0.034, -0.074)], 0.0082, lod, Vector3.UP)
	for i: int in 3:
		var y := -0.049 - 0.019 * i
		var z := 0.004 * i
		var width := 0.0090 - 0.0006 * i
		_digit([Vector3(0.032, y, -0.009 + z), Vector3(0.023, y + 0.002, -0.028 + z),
				Vector3(-0.010, y - 0.002, -0.031 + z), Vector3(-0.023, y - 0.008, -0.016 + z)],
				width, lod, Vector3.UP)
	_digit([Vector3(0.032, -0.059, 0.024), Vector3(0.021, -0.040, 0.031),
			Vector3(-0.003, -0.033, 0.029), Vector3(-0.019, -0.039, 0.016)], 0.011, lod, Vector3.FORWARD)

func _support_glove(lod: bool) -> void:
	_support = true
	var wrist := Vector3(-0.031, -0.075, -0.105)
	_jacket(lod, Vector3(-0.091, -0.169, 0.169), wrist)
	_stitch([wrist + Vector3(-0.002, -0.004, 0.010), Vector3(-0.022, -0.059, -0.125),
			Vector3(-0.015, -0.051, -0.152), Vector3(-0.013, -0.050, -0.178)],
			[Vector2(0.027, 0.023), Vector2(0.032, 0.020), Vector2(0.035, 0.016), Vector2(0.027, 0.013)],
			[CUFF, GLOVE, GLOVE], 6 if lod else 10, Vector3.RIGHT)
	for i: int in 4:
		var z := -0.171 + 0.018 * i
		var rise := 0.007 - 0.002 * i
		_digit([Vector3(-0.034, -0.053, z), Vector3(-0.045 + 0.001 * i, -0.040, z - 0.004),
				Vector3(-0.040, -0.010, z - 0.005), Vector3(-0.030, rise, z - 0.010)],
				0.0089 - 0.0005 * i, lod, Vector3.BACK)
	_digit([Vector3(-0.006, -0.064, -0.118), Vector3(0.015, -0.047, -0.126),
			Vector3(0.031, -0.030, -0.135), Vector3(0.032, -0.016, -0.150)], 0.010, lod, Vector3.FORWARD)

func _hand_viewmodel(lod: bool) -> int:
	_begin()
	_hand_pass = true
	_right_glove(lod)
	_support_glove(lod)
	_support = false
	_hand_pass = false
	return _commit("mesh_hand_viewmodel_lod") if lod else _commit("mesh_hand_viewmodel")
