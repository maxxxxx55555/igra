class_name SovietVehicles
extends RefCounted
## Uncovered, 100% watertight Soviet/post-Soviet vehicle kit (Cycle 53).
## Replaces cloth-covered car_sedan.glb and gap-ridden mesh_car.res across all 11 districts.
## Welded multi-surface ArrayMesh: body paint, dark dusty glass, matte black rubber tires,
## dusty steel rims/bumpers/grille, headlights/taillights. Zero gaps, grounded strictly at y = 0.0.

enum Variant { SEDAN, POLICE, AMBULANCE, VAN }

const WHEEL_RADIUS := 0.315
const WHEEL_WIDTH := 0.21
const PAINT_PALETTE := [
	Color(0.065, 0.095, 0.072), # faded dark olive-moss green
	Color(0.055, 0.078, 0.115), # dusty dark Soviet navy
	Color(0.115, 0.048, 0.044), # oxidized dark burgundy
	Color(0.115, 0.102, 0.078), # weathered dull khaki-ochre
	Color(0.078, 0.088, 0.098), # slate charcoal grey
]

static var _cache: Dictionary = {}
static var _mats: Dictionary = {}

static func clear_cache() -> void:
	_cache.clear()
	_mats.clear()

static func variant_for_district(district_id: StringName, index: int = 0) -> Variant:
	match district_id:
		&"police":
			return Variant.POLICE if index % 2 == 0 else Variant.SEDAN
		&"hospital":
			return Variant.AMBULANCE if index % 2 == 0 else Variant.SEDAN
		&"warehouses", &"industrial", &"substation", &"power_station":
			return Variant.VAN if index % 2 == 0 else Variant.SEDAN
		_:
			return Variant.SEDAN

static func target_aabb(kind: Variant) -> AABB:
	if kind == Variant.AMBULANCE or kind == Variant.VAN:
		return AABB(Vector3(-2.35, 0.0, -0.98), Vector3(4.70, 2.02, 1.96))
	return AABB(Vector3(-2.10, 0.0, -0.90), Vector3(4.20, 1.48, 1.80))

static func build_mesh(kind: Variant = Variant.SEDAN, paint_index: int = 0) -> ArrayMesh:
	var key := "%d_%d" % [int(kind), paint_index % PAINT_PALETTE.size()]
	if _cache.has(key):
		return _cache[key] as ArrayMesh
	var st_body := _new_st()
	var st_trim := _new_st()
	var st_glass := _new_st()
	var st_tire := _new_st()
	var st_metal := _new_st()
	var st_head := _new_st()
	var st_tail := _new_st()
	var st_accent := _new_st()

	if kind == Variant.AMBULANCE or kind == Variant.VAN:
		_build_van(st_body, st_trim, st_glass, st_tire, st_metal, st_head, st_tail, st_accent, kind == Variant.AMBULANCE)
	else:
		_build_sedan(st_body, st_trim, st_glass, st_tire, st_metal, st_head, st_tail, st_accent, kind == Variant.POLICE)

	var body_col: Color = PAINT_PALETTE[paint_index % PAINT_PALETTE.size()]
	var accent_col := Color(0.18, 0.16, 0.15)
	if kind == Variant.POLICE:
		body_col = Color(0.050, 0.078, 0.125)
		accent_col = Color(0.24, 0.18, 0.045)
	elif kind == Variant.AMBULANCE:
		body_col = Color(0.105, 0.118, 0.110)
		accent_col = Color(0.19, 0.042, 0.038)
	elif kind == Variant.VAN:
		body_col = [Color(0.062, 0.076, 0.066), Color(0.095, 0.075, 0.056), Color(0.058, 0.072, 0.092)][paint_index % 3]
		accent_col = Color(0.040, 0.044, 0.048)

	var mesh := ArrayMesh.new()
	var buckets := [
		[st_body, _body_mat(body_col)],
		[st_trim, _matte_mat("trim", Color(0.048, 0.050, 0.054), 0.86, 0.12)],
		[st_glass, _glass_mat()],
		[st_tire, _matte_mat("tire", Color(0.030, 0.032, 0.034), 0.94, 0.02)],
		[st_metal, _matte_mat("metal", Color(0.18, 0.19, 0.20), 0.62, 0.45)],
		[st_head, _lens_mat("head", Color(0.28, 0.27, 0.23), 0.28)],
		[st_tail, _lens_mat("tail", Color(0.22, 0.042, 0.038), 0.32)],
		[st_accent, _body_mat(accent_col)],
	]
	for pair: Array in buckets:
		var st := pair[0] as SurfaceTool
		var surf := st.commit()
		if surf != null and surf.get_surface_count() > 0:
			var idx := mesh.get_surface_count()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surf.surface_get_arrays(0))
			mesh.surface_set_material(idx, pair[1] as Material)
	_cache[key] = mesh
	return mesh

static func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

static func _build_sedan(
	body: SurfaceTool, trim: SurfaceTool, glass: SurfaceTool,
	tire: SurfaceTool, metal: SurfaceTool, head: SurfaceTool,
	tail: SurfaceTool, accent: SurfaceTool, is_police: bool
) -> void:
	# Vehicle forward faces +X, width along Z (-0.90..+0.90), bottom of tires at y = 0.0.
	# Closed solid underpan & rocker sills so grass can NEVER poke through from below.
	_box(trim, Vector3(0.0, 0.26, 0.0), Vector3(3.96, 0.14, 1.56))
	# Solid wheel-well backing boxes prevent any see-through gaps behind wheels.
	for wx: float in [-1.26, 1.24]:
		_box(trim, Vector3(wx, 0.42, 0.0), Vector3(0.76, 0.36, 1.48))

	# Main lower body beltline (watertight core + gently tapered fenders/hood/trunk).
	_box(body, Vector3(0.0, 0.58, 0.0), Vector3(4.06, 0.46, 1.72))
	_prism_trap(body, Vector3(1.18, 0.85, 0.0), Vector3(1.66, 0.12, 1.66), Vector3(1.60, 0.12, 1.56), Vector3(0.0, 0.0, -2.5))
	_prism_trap(body, Vector3(-1.38, 0.83, 0.0), Vector3(1.26, 0.10, 1.66), Vector3(1.20, 0.10, 1.56), Vector3(0.0, 0.0, 2.0))
	# Subtle hood power bulge rib.
	_box(body, Vector3(1.26, 0.91, 0.0), Vector3(1.28, 0.04, 0.78))

	# Welded cabin greenhouse core (dark interior backing completely solid behind glass panes!).
	_prism_trap(trim, Vector3(-0.14, 1.15, 0.0), Vector3(1.94, 0.58, 1.48), Vector3(1.42, 0.58, 1.28))
	# Solid cabin roof panel + subtle drip rails.
	_box(body, Vector3(-0.15, 1.45, 0.0), Vector3(1.48, 0.075, 1.32))
	for sz: float in [-0.67, 0.67]:
		_box(metal, Vector3(-0.15, 1.455, sz), Vector3(1.50, 0.03, 0.03))
	# Thick solid A/B/C pillars wrapping seamlessly into beltline & roof.
	for sz: float in [-0.66, 0.66]:
		_box(body, Vector3(0.68, 1.14, sz), Vector3(0.11, 0.64, 0.10), Vector3(0, 0, 31))
		_box(body, Vector3(-0.14, 1.14, sz * 1.03), Vector3(0.12, 0.60, 0.09))
		_box(body, Vector3(-0.95, 1.14, sz), Vector3(0.24, 0.64, 0.11), Vector3(0, 0, -28))

	# Recessed dark dusty glass windows (windshield, rear, 4 side panes) — zero gaps!
	_box(glass, Vector3(0.71, 1.14, 0.0), Vector3(0.05, 0.56, 1.22), Vector3(0, 0, 31))
	_box(glass, Vector3(-0.98, 1.13, 0.0), Vector3(0.05, 0.54, 1.20), Vector3(0, 0, -28))
	for sz: float in [-0.695, 0.695]:
		_box(glass, Vector3(0.25, 1.13, sz), Vector3(0.68, 0.44, 0.04))
		_box(glass, Vector3(-0.54, 1.13, sz), Vector3(0.66, 0.44, 0.04))
	# Windshield wipers.
	for wz: float in [-0.28, 0.18]:
		_box(trim, Vector3(0.84, 0.93, wz), Vector3(0.03, 0.03, 0.42), Vector3(0, 0, 18))

	# Heavy Soviet bumpers with rubber overriders (front + rear).
	_box(metal, Vector3(2.07, 0.42, 0.0), Vector3(0.14, 0.14, 1.76))
	_box(metal, Vector3(-2.07, 0.42, 0.0), Vector3(0.14, 0.14, 1.76))
	for bz: float in [-0.55, 0.55]:
		_box(trim, Vector3(2.14, 0.42, bz), Vector3(0.07, 0.19, 0.09))
		_box(trim, Vector3(-2.14, 0.42, bz), Vector3(0.07, 0.19, 0.09))
	# Front radiator grille slats + recessed headlight bezels & lenses.
	_box(trim, Vector3(2.04, 0.64, 0.0), Vector3(0.05, 0.24, 1.56))
	for gy: float in [0.58, 0.64, 0.70]:
		_box(metal, Vector3(2.07, gy, 0.0), Vector3(0.03, 0.025, 0.78))
	for hz: float in [-0.58, 0.58]:
		_box(metal, Vector3(2.06, 0.65, hz), Vector3(0.04, 0.22, 0.28))
		_box(head, Vector3(2.085, 0.65, hz), Vector3(0.03, 0.16, 0.22))
		_box(tail, Vector3(-2.05, 0.64, hz), Vector3(0.04, 0.18, 0.30))
	# Side door handles, mirrors, license plates, exhaust pipe.
	for sz: float in [-0.87, 0.87]:
		_box(metal, Vector3(-0.08, 0.73, sz), Vector3(0.14, 0.035, 0.04))
		_box(metal, Vector3(-0.76, 0.73, sz), Vector3(0.14, 0.035, 0.04))
		_box(trim, Vector3(0.54, 0.90, sz * 1.07), Vector3(0.10, 0.09, 0.16))
	_box(metal, Vector3(2.11, 0.29, 0.0), Vector3(0.02, 0.11, 0.46))
	_box(metal, Vector3(-2.06, 0.54, 0.0), Vector3(0.02, 0.11, 0.46))
	_cyl(metal, Vector3(-2.06, 0.22, -0.48), 0.035, 0.035, 0.22, Vector3(0, 0, 90))
	# Flared wheel arch eyebrows (seals tire-to-fender joint visually).
	for wx: float in [-1.26, 1.24]:
		for sz: float in [-0.855, 0.855]:
			_box(trim, Vector3(wx, 0.68, sz), Vector3(0.76, 0.06, 0.05))
			_box(trim, Vector3(wx - 0.37, 0.47, sz), Vector3(0.07, 0.40, 0.05))
			_box(trim, Vector3(wx + 0.37, 0.47, sz), Vector3(0.07, 0.40, 0.05))

	if is_police:
		for sz: float in [-0.865, 0.865]:
			_box(accent, Vector3(0.0, 0.57, sz), Vector3(3.86, 0.12, 0.025))
		# Unpowered police lightbar housing (dark acrylic pods — 0 emission in blackout!).
		_box(metal, Vector3(-0.08, 1.54, 0.0), Vector3(0.24, 0.07, 0.96))
		_box(glass, Vector3(-0.08, 1.57, -0.32), Vector3(0.20, 0.09, 0.28))
		_box(tail, Vector3(-0.08, 1.57, 0.32), Vector3(0.20, 0.09, 0.28))

	_add_wheels(tire, metal, [-1.26, 1.24], 0.78, WHEEL_RADIUS, WHEEL_WIDTH)

static func _build_van(
	body: SurfaceTool, trim: SurfaceTool, glass: SurfaceTool,
	tire: SurfaceTool, metal: SurfaceTool, head: SurfaceTool,
	tail: SurfaceTool, accent: SurfaceTool, is_ambulance: bool
) -> void:
	# Boxy UAZ/RAF Soviet utility van & ambulance (forward +X, grounded y = 0.0).
	_box(trim, Vector3(0.0, 0.28, 0.0), Vector3(4.42, 0.16, 1.72))
	for wx: float in [-1.38, 1.36]:
		_box(trim, Vector3(wx, 0.45, 0.0), Vector3(0.82, 0.38, 1.62))
	_box(body, Vector3(-0.22, 1.12, 0.0), Vector3(4.12, 1.48, 1.88))
	_box(body, Vector3(1.94, 0.80, 0.0), Vector3(0.56, 0.86, 1.86))
	_prism_trap(trim, Vector3(1.88, 1.50, 0.0), Vector3(0.62, 0.62, 1.76), Vector3(0.32, 0.62, 1.68))
	_box(body, Vector3(-0.10, 1.92, 0.0), Vector3(4.02, 0.12, 1.78))
	_box(body, Vector3(1.90, 1.54, 0.0), Vector3(0.14, 0.64, 0.12), Vector3(0, 0, 22))
	_box(glass, Vector3(2.04, 1.50, 0.0), Vector3(0.05, 0.54, 1.58), Vector3(0, 0, 22))
	for sz: float in [-0.945, 0.945]:
		_box(glass, Vector3(1.24, 1.46, sz), Vector3(0.76, 0.48, 0.04))
		if not is_ambulance:
			_box(trim, Vector3(-0.62, 1.30, sz), Vector3(2.38, 0.08, 0.04))
			# Ribbed cargo side molding & mud-skirt beltline to eliminate blank white panels.
			_box(accent, Vector3(-0.35, 0.62, sz * 1.005), Vector3(3.60, 0.18, 0.03))
			_box(trim, Vector3(-0.55, 1.00, sz * 1.008), Vector3(2.44, 0.045, 0.03))
			_box(trim, Vector3(-1.38, 1.12, sz * 1.008), Vector3(0.035, 1.24, 0.03))
			_box(trim, Vector3(-0.32, 1.12, sz * 1.008), Vector3(0.035, 1.24, 0.03))
		else:
			_box(accent, Vector3(0.0, 0.88, sz), Vector3(4.04, 0.15, 0.03))
			# Solid medical panel behind cab window with clean crimson cross (never overlaps glass!).
			_box(body, Vector3(-0.68, 1.40, sz * 0.995), Vector3(1.52, 0.62, 0.03))
			_box(accent, Vector3(-0.68, 1.40, sz * 1.02), Vector3(0.52, 0.16, 0.03))
			_box(accent, Vector3(-0.68, 1.40, sz * 1.02), Vector3(0.16, 0.52, 0.03))
	# Rear double doors seam & windows.
	_box(trim, Vector3(-2.29, 1.12, 0.0), Vector3(0.04, 1.34, 0.04))
	for rz: float in [-0.46, 0.46]:
		_box(glass, Vector3(-2.29, 1.46, rz), Vector3(0.04, 0.42, 0.58))
	_box(metal, Vector3(2.28, 0.44, 0.0), Vector3(0.16, 0.16, 1.92))
	_box(metal, Vector3(-2.31, 0.44, 0.0), Vector3(0.14, 0.16, 1.92))
	_box(trim, Vector3(2.23, 0.78, 0.0), Vector3(0.05, 0.30, 1.62))
	for hz: float in [-0.62, 0.62]:
		_box(head, Vector3(2.265, 0.78, hz), Vector3(0.03, 0.18, 0.24))
		_box(tail, Vector3(-2.30, 0.74, hz), Vector3(0.04, 0.22, 0.22))
	if is_ambulance:
		_box(metal, Vector3(1.16, 2.02, 0.0), Vector3(0.28, 0.09, 0.72))
		_box(glass, Vector3(1.16, 2.06, 0.0), Vector3(0.22, 0.10, 0.56))
	_add_wheels(tire, metal, [-1.38, 1.36], 0.85, 0.35, 0.24)

static func _add_wheels(tire: SurfaceTool, metal: SurfaceTool, xs: Array[float], z_off: float, radius: float, width: float) -> void:
	for wx: float in xs:
		for side: float in [-1.0, 1.0]:
			var center := Vector3(wx, radius, side * z_off)
			_cyl(tire, center, radius, radius, width, Vector3(90, 0, 0), 16)
			_cyl(metal, center + Vector3(0, 0, side * 0.025), radius * 0.56, radius * 0.56, width * 0.90, Vector3(90, 0, 0), 12)
			_cyl(metal, center + Vector3(0, 0, side * (width * 0.45)), radius * 0.26, radius * 0.20, 0.06, Vector3(90, 0, 0), 10)

static func _box(st: SurfaceTool, center: Vector3, size: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), center)
	st.append_from(bm, 0, xf)

static func _cyl(st: SurfaceTool, center: Vector3, r_top: float, r_bot: float, height: float, rot_deg: Vector3 = Vector3.ZERO, segs: int = 12) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = height
	cm.radial_segments = segs
	cm.rings = 1
	var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), center)
	st.append_from(cm, 0, xf)

static func _prism_trap(st: SurfaceTool, center: Vector3, bot: Vector3, top: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var hx0 := bot.x * 0.5
	var hz0 := bot.z * 0.5
	var hx1 := top.x * 0.5
	var hz1 := top.z * 0.5
	var hy := bot.y * 0.5
	var p := [
		Vector3(-hx0, -hy, -hz0), Vector3(hx0, -hy, -hz0), Vector3(hx0, -hy, hz0), Vector3(-hx0, -hy, hz0),
		Vector3(-hx1, hy, -hz1), Vector3(hx1, hy, -hz1), Vector3(hx1, hy, hz1), Vector3(-hx1, hy, hz1),
	]
	var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), center)
	var quads := [
		[0, 3, 2, 1], [4, 5, 6, 7],
		[0, 1, 5, 4], [2, 3, 7, 6],
		[1, 2, 6, 5], [3, 0, 4, 7],
	]
	for q: Array in quads:
		var a := xf * (p[q[0]] as Vector3)
		var b := xf * (p[q[1]] as Vector3)
		var c := xf * (p[q[2]] as Vector3)
		var d := xf * (p[q[3]] as Vector3)
		var n := (c - a).cross(b - a).normalized()
		for v: Vector3 in [a, b, c, a, c, d]:
			# Subtle lower-sill road grime & oxidized roof/panel variation via vertex color.
			var sill_dirt := clampf((v.y - 0.18) / 0.62, 0.0, 1.0)
			var grime := lerpf(0.60, 1.0, sill_dirt) * (0.94 + 0.06 * sin(v.x * 2.7 + v.z * 3.1))
			st.set_color(Color(grime, grime * 0.97, grime * 0.92, 1.0))
			st.set_normal(n)
			st.set_uv(Vector2(v.x * 0.5 + 0.5, v.y * 0.5 + v.z * 0.5))
			st.add_vertex(v)

static func _body_mat(col: Color) -> StandardMaterial3D:
	var key := "body_%s" % col.to_html(false)
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	# Cycle 55: Matte weathered oxidized Soviet automotive enamel with subtle cast-iron grain
	# (zero blinding white/pastel flashlight or streetlamp blowout!).
	var mat := StandardMaterial3D.new()
	preload("res://scripts/world/pbr_sets.gd").apply(mat, "photo_cast_iron")
	mat.albedo_texture = null
	mat.albedo_color = col
	mat.vertex_color_use_as_albedo = false
	mat.metallic = 0.06
	mat.metallic_specular = 0.10
	mat.roughness = 0.88
	mat.normal_scale = 0.35
	mat.uv1_scale = Vector3(1.6, 1.6, 1.6)
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.clearcoat_enabled = false
	_mats[key] = mat
	return mat

static func _matte_mat(tag: String, col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var key := "m_%s" % tag
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	mat.metallic_specular = 0.22 if rough > 0.7 else 0.55
	_mats[key] = mat
	return mat

static func _glass_mat() -> StandardMaterial3D:
	if _mats.has("glass"):
		return _mats["glass"] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.035, 0.045, 0.060, 1.0)
	mat.roughness = 0.11
	mat.metallic = 0.18
	mat.metallic_specular = 0.90
	_mats["glass"] = mat
	return mat

static func _lens_mat(tag: String, col: Color, rough: float) -> StandardMaterial3D:
	var key := "lens_%s" % tag
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = 0.08
	mat.metallic_specular = 0.80
	mat.emission_enabled = false
	_mats[key] = mat
	return mat
