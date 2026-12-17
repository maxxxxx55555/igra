class_name NativePbrEnterableBuilder
extends RefCounted

## Anti-Slop v2.0 Batched Architectural Enterable Building Builder.
## - True world-rotated AABB eliminates overlapping buildings sealing doorways/windows.
## - Shared per-district material cache lets EnterableBuildingBuilder.batch_visuals() merge
##   ALL buildings in a district into 1 draw call per material bucket (mobile DC_MAX <= 125).
## - Sets Layer 1 + LOCAL_RECEIVER_LAYER + MOON_RECEIVER_LAYER so exterior & interior always light properly.

const WALL_T: float = 0.30
const DOOR_W: float = 1.72
const DOOR_H: float = 2.44
const ROOM_H: float = 3.55
const EPS: float = 0.018
const CULL_DIST: float = 34.0
const TRIM_CULL_DIST: float = 20.0

const SHADER_TRIPLANAR: String = "res://shaders/overhaul/triplanar_native_pbr.gdshader"
const SHADER_SHADOW: String = "res://shaders/overhaul/soft_contact_shadow_skirt.gdshader"

const TEX_BRICK_ALB: String = "res://assets/textures/pbr/painted_brick_albedo.webp"
const TEX_BRICK_NRM: String = "res://assets/textures/pbr/painted_brick_normal.webp"
const TEX_BRICK_RGH: String = "res://assets/textures/pbr/painted_brick_rough.webp"

const TEX_CONC_ALB: String = "res://assets/textures/pbr/cracked_concrete_albedo.webp"
const TEX_CONC_NRM: String = "res://assets/textures/pbr/cracked_concrete_normal.webp"
const TEX_CONC_RGH: String = "res://assets/textures/pbr/cracked_concrete_rough.webp"

const TEX_WOOD_ALB: String = "res://assets/textures/pbr/plywood_albedo.webp"
const TEX_WOOD_NRM: String = "res://assets/textures/pbr/plywood_normal.webp"
const TEX_WOOD_RGH: String = "res://assets/textures/pbr/plywood_rough.webp"

const TEX_METAL_ALB: String = "res://assets/textures/pbr/rusted_metal_albedo.webp"
const TEX_METAL_NRM: String = "res://assets/textures/pbr/rusted_metal_normal.webp"
const TEX_METAL_RGH: String = "res://assets/textures/pbr/rusted_metal_rough.webp"

const DISTRICT_PROFILES: Array[Dictionary] = [
	{"mat": "brick", "tint": Color(0.52, 0.53, 0.51), "parapet_h": 0.28},
	{"mat": "brick", "tint": Color(0.46, 0.49, 0.50), "parapet_h": 0.38},
	{"mat": "metal", "tint": Color(0.50, 0.45, 0.41), "parapet_h": 0.20},
	{"mat": "conc",  "tint": Color(0.46, 0.51, 0.54), "parapet_h": 0.42},
	{"mat": "brick", "tint": Color(0.45, 0.50, 0.48), "parapet_h": 0.30},
	{"mat": "brick", "tint": Color(0.54, 0.48, 0.42), "parapet_h": 0.36},
	{"mat": "metal", "tint": Color(0.46, 0.48, 0.50), "parapet_h": 0.22},
	{"mat": "conc",  "tint": Color(0.49, 0.53, 0.54), "parapet_h": 0.44},
	{"mat": "conc",  "tint": Color(0.46, 0.48, 0.51), "parapet_h": 0.36},
	{"mat": "metal", "tint": Color(0.49, 0.46, 0.44), "parapet_h": 0.28},
	{"mat": "brick", "tint": Color(0.52, 0.50, 0.46), "parapet_h": 0.48},
]

const MATERIAL_CACHE: StringName = &"_native_room_materials"


static func clear_cache(owner: Node) -> void:
	if is_instance_valid(owner) and owner.has_meta(MATERIAL_CACHE):
		owner.remove_meta(MATERIAL_CACHE)


class _MeshBatcher:
	var buckets: Dictionary = {}

	func add_box(key: StringName, pos: Vector3, size: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
		var st := _get_st(key)
		var bm := BoxMesh.new()
		bm.size = size
		var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
		st.append_from(bm, 0, Transform3D(basis, pos))

	func add_cyl(key: StringName, pos: Vector3, r_top: float, r_bot: float, height: float, rot_deg: Vector3 = Vector3.ZERO) -> void:
		var st := _get_st(key)
		var cm := CylinderMesh.new()
		cm.top_radius = r_top
		cm.bottom_radius = r_bot
		cm.height = height
		cm.radial_segments = 10
		cm.rings = 1
		var basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
		st.append_from(cm, 0, Transform3D(basis, pos))

	func _get_st(key: StringName) -> SurfaceTool:
		if not buckets.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			buckets[key] = st
		return buckets[key] as SurfaceTool

	func commit_all(parent: Node3D, mats: Dictionary, shadow_keys: Array[StringName], cull_map: Dictionary) -> void:
		for key_var in buckets.keys():
			var key: StringName = key_var as StringName
			var st: SurfaceTool = buckets[key] as SurfaceTool
			var mesh: ArrayMesh = st.commit()
			if mesh == null or mesh.get_surface_count() == 0:
				continue
			var mi := MeshInstance3D.new()
			mi.name = "Batch_" + String(key)
			mi.mesh = mesh
			mi.material_override = mats[key] as Material
			mi.layers |= 1 | ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER | ShadowAndRestorationRig.MOON_RECEIVER_LAYER
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow_keys.has(key) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var cd: float = float(cull_map.get(key, 0.0))
			if cd > 0.0:
				mi.visibility_range_end = cd
			parent.add_child(mi)


static func is_lot_clear(origin: Vector3, footprint: Vector2, existing_aabbs: Array, road_half_width: float = 4.9) -> bool:
	var hx: float = footprint.x * 0.5 + 1.35
	var hz: float = footprint.y * 0.5 + 1.35
	if absf(origin.x) < (road_half_width + hx * 0.62) and absf(origin.z) < (road_half_width + hz * 0.62):
		return false
	var cand: AABB = AABB(Vector3(origin.x - hx, -0.5, origin.z - hz), Vector3(hx * 2.0, ROOM_H + 3.0, hz * 2.0))
	for item in existing_aabbs:
		if item is AABB and cand.intersects(item as AABB):
			return false
	return true


static func _shared_mats(owner: Node, di: int, prof: Dictionary, gy: float) -> Dictionary:
	# One cache per district instance. Rooms still share material identities for batching,
	# but a visit cannot keep an earlier district's shaders and textures alive.
	var cache: Dictionary = owner.get_meta(MATERIAL_CACHE, {})
	var cache_key: String = "%d_%d" % [di, int(roundf(gy * 10.0))]
	if cache.has(cache_key):
		return cache[cache_key] as Dictionary
	var ext_kind: String = String(prof["mat"])
	var district_tint: Color = prof["tint"] as Color
	var ext_tint := district_tint.lerp(Color("#394644"), 0.65)
	var ext_mat: Material
	if ext_kind == "metal":
		ext_mat = _triplanar(TEX_METAL_ALB, TEX_METAL_NRM, TEX_METAL_RGH, ext_tint, 0.72, 1.10, 1.14, 0.22, gy, 0.0)
	elif ext_kind == "conc":
		ext_mat = _triplanar(TEX_CONC_ALB, TEX_CONC_NRM, TEX_CONC_RGH, ext_tint, 0.62, 1.10, 1.14, 0.0, gy, 0.0)
	else:
		ext_mat = _triplanar(TEX_BRICK_ALB, TEX_BRICK_NRM, TEX_BRICK_RGH, ext_tint, 0.68, 1.20, 1.08, 0.0, gy, 0.0)

	var int_mat: Material = _triplanar(TEX_CONC_ALB, TEX_CONC_NRM, TEX_CONC_RGH, Color("#5c6764"), 0.58, 1.06, 1.16, 0.0, gy + 0.18, 1.0)
	var floor_wood: Material = _triplanar(TEX_WOOD_ALB, TEX_WOOD_NRM, TEX_WOOD_RGH, Color(0.36, 0.30, 0.24), 0.64, 1.20, 0.94, 0.04, gy + 0.18, 0.0)
	var conc_mat: Material = _triplanar(TEX_CONC_ALB, TEX_CONC_NRM, TEX_CONC_RGH, Color("#566563"), 0.64, 1.12, 1.12, 0.0, gy, 0.0)
	var metal_mat: Material = _triplanar(TEX_METAL_ALB, TEX_METAL_NRM, TEX_METAL_RGH, Color("#455354"), 0.76, 1.08, 1.12, 0.24, gy, 0.0)

	# Shared batches outlive a room's power state. Only real lights should catch the glass.
	var win_glass_mat: StandardMaterial3D = StandardMaterial3D.new()
	win_glass_mat.albedo_color = Color(0.012, 0.016, 0.020)
	win_glass_mat.roughness = 0.14
	win_glass_mat.metallic = 0.18
	win_glass_mat.metallic_specular = 0.85
	win_glass_mat.emission_enabled = false
	win_glass_mat.emission_energy_multiplier = 0.0

	var bulb_mat: StandardMaterial3D = StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(0.18, 0.16, 0.14)
	bulb_mat.roughness = 0.54
	bulb_mat.metallic = 0.25
	bulb_mat.emission_enabled = false
	bulb_mat.emission_energy_multiplier = 0.0

	var pack: Dictionary = {
		&"ext": ext_mat,
		&"int": int_mat,
		&"wood": floor_wood,
		&"shutter": floor_wood,
		&"conc": conc_mat,
		&"metal": metal_mat,
		&"interior_metal": metal_mat,
		&"glass": win_glass_mat,
		&"bulb": bulb_mat,
	}
	cache[cache_key] = pack
	owner.set_meta(MATERIAL_CACHE, cache)
	return pack


static func build(
	parent: Node3D,
	room_name: String,
	origin: Vector3,
	yaw_rad: float,
	width_m: float,
	depth_m: float,
	theme_id: String,
	district_index_1_based: int = 1
) -> Dictionary:
	var w: float = clampf(width_m, 6.2, 10.6)
	var d: float = clampf(depth_m, 5.6, 9.4)
	var inner_d: float = d - WALL_T * 2.0 - EPS
	var hw: float = w * 0.5
	var hd: float = d * 0.5

	var root: Node3D = Node3D.new()
	root.name = "Enterable_%s" % room_name
	root.position = origin
	root.rotation.y = yaw_rad
	root.add_to_group("enterable_buildings")
	parent.add_child(root)

	var di: int = clampi(district_index_1_based - 1, 0, DISTRICT_PROFILES.size() - 1)
	var prof: Dictionary = DISTRICT_PROFILES[di]
	var parapet_h: float = float(prof["parapet_h"])
	var mats: Dictionary = _shared_mats(parent, di, prof, origin.y)

	var batch := _MeshBatcher.new()
	var col_body := StaticBody3D.new()
	col_body.name = "BuildingColliders"
	col_body.collision_layer = 1
	col_body.collision_mask = 0
	root.add_child(col_body)

	_shadow_skirt(root, "GroundContactShadow", Vector3(0.0, 0.016, 0.0), Vector2(w + 2.4, d + 2.4), 0.40)

	_add_solid(batch, col_body, &"wood", Vector3(0.0, 0.09, 0.0), Vector3(w - 0.06, 0.18, d - 0.06))
	_add_solid(batch, col_body, &"conc", Vector3(0.0, 0.04, hd + 0.36), Vector3(DOOR_W + 0.88, 0.08, 0.68))
	_add_solid(batch, col_body, &"conc", Vector3(0.0, 0.11, hd + 0.18), Vector3(DOOR_W + 0.56, 0.08, 0.36))

	var wy: float = 0.18 + (ROOM_H - 0.18) * 0.5
	var wh: float = ROOM_H - 0.18
	var front_z: float = hd - WALL_T * 0.5
	var side_w: float = maxf(0.85, (w - DOOR_W) * 0.5)

	_add_solid(batch, col_body, &"ext", Vector3(0.0, wy, -(hd - WALL_T * 0.5)), Vector3(w, wh, WALL_T))
	_add_solid(batch, col_body, &"ext", Vector3(-(hw - WALL_T * 0.5), wy, 0.0), Vector3(WALL_T, wh, inner_d))
	_add_solid(batch, col_body, &"ext", Vector3(hw - WALL_T * 0.5, wy, 0.0), Vector3(WALL_T, wh, inner_d))
	_add_solid(batch, col_body, &"ext", Vector3(-(DOOR_W * 0.5 + side_w * 0.5), wy, front_z), Vector3(side_w, wh, WALL_T))
	_add_solid(batch, col_body, &"ext", Vector3(DOOR_W * 0.5 + side_w * 0.5, wy, front_z), Vector3(side_w, wh, WALL_T))
	var lintel_h: float = maxf(0.42, ROOM_H - DOOR_H)
	_add_solid(batch, col_body, &"ext", Vector3(0.0, DOOR_H + lintel_h * 0.5, front_z), Vector3(DOOR_W - EPS, lintel_h, WALL_T))

	var in_w: float = w - WALL_T * 2.0 - 0.04
	var in_d: float = d - WALL_T * 2.0 - 0.04
	batch.add_box(&"int", Vector3(0.0, wy, -(hd - WALL_T - 0.02)), Vector3(in_w, wh - 0.04, 0.03))
	batch.add_box(&"int", Vector3(-(hw - WALL_T - 0.02), wy, 0.0), Vector3(0.03, wh - 0.04, in_d - 0.04))
	batch.add_box(&"int", Vector3(hw - WALL_T - 0.02, wy, 0.0), Vector3(0.03, wh - 0.04, in_d - 0.04))

	_add_solid(batch, col_body, &"metal", Vector3(0.0, ROOM_H + 0.12, 0.0), Vector3(w + 0.34, 0.24, d + 0.34))
	batch.add_box(&"conc", Vector3(0.0, ROOM_H - 0.02, hd + 0.10), Vector3(w + 0.38, 0.14, 0.22))
	batch.add_box(&"conc", Vector3(0.0, ROOM_H + 0.24 + parapet_h * 0.5, hd + 0.04), Vector3(w + 0.32, parapet_h, 0.16))
	batch.add_box(&"metal", Vector3(0.0, ROOM_H + 0.24 + parapet_h + 0.04, hd + 0.04), Vector3(w + 0.40, 0.08, 0.24))
	batch.add_box(&"conc", Vector3(0.0, ROOM_H + 0.24 + parapet_h * 0.5, -hd - 0.04), Vector3(w + 0.32, parapet_h, 0.16))

	for cx in [-1.0, 1.0]:
		for cz in [-1.0, 1.0]:
			var px: float = cx * (hw + 0.04)
			var pz: float = cz * (hd + 0.04)
			batch.add_box(&"conc", Vector3(px, wy, pz), Vector3(0.28, wh + 0.14, 0.28))
			batch.add_box(&"conc", Vector3(px, 0.32, pz), Vector3(0.36, 0.64, 0.36))
			batch.add_box(&"metal", Vector3(px, ROOM_H - 0.06, pz), Vector3(0.36, 0.16, 0.36))

	batch.add_box(&"conc", Vector3(-hw - 0.05, 0.28, 0.0), Vector3(0.10, 0.56, d + 0.06))
	batch.add_box(&"conc", Vector3(hw + 0.05, 0.28, 0.0), Vector3(0.10, 0.56, d + 0.06))
	batch.add_box(&"conc", Vector3(0.0, 0.28, -hd - 0.05), Vector3(w + 0.06, 0.56, 0.10))

	if side_w >= 1.9:
		for sx in [-1.0, 1.0]:
			var wx: float = sx * (DOOR_W * 0.5 + side_w * 0.52)
			batch.add_box(&"conc", Vector3(wx, 2.42, hd + 0.09), Vector3(1.44, 0.14, 0.22))
			batch.add_box(&"conc", Vector3(wx, 1.06, hd + 0.12), Vector3(1.42, 0.10, 0.26))
			batch.add_box(&"metal", Vector3(wx, 1.74, hd + 0.04), Vector3(1.24, 1.28, 0.08))
			batch.add_box(&"glass", Vector3(wx, 1.74, hd + 0.072), Vector3(1.06, 1.10, 0.04))
			for bx in [-0.30, 0.0, 0.30]:
				batch.add_box(&"metal", Vector3(wx + bx, 1.74, hd + 0.115), Vector3(0.035, 1.12, 0.035))
			for by in [1.48, 1.96]:
				batch.add_box(&"metal", Vector3(wx, by, hd + 0.115), Vector3(1.08, 0.035, 0.035))
			batch.add_box(&"shutter", Vector3(wx - 0.72, 1.74, hd + 0.06), Vector3(0.24, 1.22, 0.05))
			batch.add_box(&"shutter", Vector3(wx + 0.72, 1.74, hd + 0.06), Vector3(0.24, 1.22, 0.05))

	batch.add_box(&"metal", Vector3(-DOOR_W * 0.5 + 0.06, 0.18 + (DOOR_H - 0.18) * 0.5, front_z), Vector3(0.14, DOOR_H - 0.18, WALL_T + 0.14))
	batch.add_box(&"metal", Vector3(DOOR_W * 0.5 - 0.06, 0.18 + (DOOR_H - 0.18) * 0.5, front_z), Vector3(0.14, DOOR_H - 0.18, WALL_T + 0.14))
	batch.add_box(&"metal", Vector3(0.0, DOOR_H - 0.05, front_z), Vector3(DOOR_W + 0.28, 0.14, WALL_T + 0.14))
	batch.add_box(&"metal", Vector3(0.0, DOOR_H + 0.24, hd + 0.50), Vector3(DOOR_W + 0.92, 0.08, 1.02), Vector3(8.0, 0.0, 0.0))
	batch.add_box(&"metal", Vector3(0.0, DOOR_H + 0.16, hd + 0.98), Vector3(DOOR_W + 0.92, 0.12, 0.06))
	for sx in [-1.0, 1.0]:
		batch.add_box(&"metal", Vector3(sx * (DOOR_W * 0.5 + 0.28), DOOR_H - 0.06, hd + 0.36), Vector3(0.06, 0.06, 0.82), Vector3(-34.0, 0.0, 0.0))

	batch.add_cyl(&"metal", Vector3(hw - 0.28, wy, hd + 0.10), 0.055, 0.055, wh)
	batch.add_box(&"metal", Vector3(-(DOOR_W * 0.5 + 0.34), 1.48, hd + 0.09), Vector3(0.32, 0.44, 0.14))
	batch.add_cyl(&"metal", Vector3(-(DOOR_W * 0.5 + 0.34), 2.38, hd + 0.06), 0.022, 0.022, 1.45)

	batch.add_box(&"metal", Vector3(0.0, DOOR_H + 0.18, hd + 0.28), Vector3(0.32, 0.05, 0.20))
	batch.add_box(&"bulb", Vector3(0.0, DOOR_H + 0.14, hd + 0.28), Vector3(0.22, 0.05, 0.12))
	batch.add_box(&"bulb", Vector3(0.0, ROOM_H - 0.06, -0.25), Vector3(0.46, 0.06, 0.16))

	for bz in [-in_d * 0.26, 0.0, in_d * 0.26]:
		batch.add_box(&"wood", Vector3(0.0, ROOM_H - 0.09, bz), Vector3(in_w, 0.16, 0.18))
	batch.add_box(&"wood", Vector3(0.0, 0.25, -(hd - WALL_T - 0.05)), Vector3(in_w, 0.14, 0.06))
	batch.add_box(&"wood", Vector3(-(hw - WALL_T - 0.05), 0.25, 0.0), Vector3(0.06, 0.14, in_d))
	batch.add_box(&"wood", Vector3(hw - WALL_T - 0.05, 0.25, 0.0), Vector3(0.06, 0.14, in_d))

	var loot_local: Array[Vector3] = []
	var tbl_pos: Vector3 = Vector3(-w * 0.24, 0.18, -d * 0.20)
	# The back-wall furnishing leaves the full central doorway aisle clear.
	# The tabletop stays below the standing eye and crouch movement capsule.
	_build_table(batch, col_body, tbl_pos, 1.65, 0.78, 0.74)
	var lamp_base := tbl_pos + Vector3(-0.56, 0.74, -0.14)
	batch.add_cyl(&"interior_metal", lamp_base + Vector3(0.0, 0.02, 0.0), 0.09, 0.11, 0.04)
	batch.add_cyl(&"interior_metal", lamp_base + Vector3(0.0, 0.20, 0.0), 0.014, 0.016, 0.34)
	batch.add_cyl(&"interior_metal", lamp_base + Vector3(0.07, 0.36, 0.0), 0.04, 0.12, 0.10, Vector3(0.0, 0.0, -24.0))
	batch.add_cyl(&"bulb", lamp_base + Vector3(0.09, 0.32, 0.0), 0.045, 0.045, 0.04)
	for ci in 3:
		var cp := tbl_pos + Vector3(0.06 + float(ci) * 0.24, 0.74, -0.04 + float(ci % 2) * 0.09)
		batch.add_box(&"interior_metal", cp + Vector3(0.0, 0.03, 0.0), Vector3(0.16, 0.06, 0.14))
		batch.add_cyl(&"interior_metal", cp + Vector3(0.0, 0.11, 0.0), 0.048, 0.052, 0.12)
		batch.add_cyl(&"bulb", cp + Vector3(0.0, 0.175, 0.0), 0.022, 0.022, 0.025)
	loot_local.append(tbl_pos + Vector3(0.0, 0.80, 0.0))

	var rack_pos: Vector3 = Vector3(w * 0.30, 0.18, -d * 0.26)
	_build_rack(batch, col_body, rack_pos, 1.45, 0.46, 1.85)
	# theme_id names a shop or a house; the architect's district index
	# is what tells us whether that shop serves a school or a power plant.
	var district := DistrictSceneFactory.DISTRICTS[di]
	var bay := Vector3(hw - 0.99, 0.18, 0.52)
	# The ward cot and a supply case split the approach. The open route
	# skirts the curtain on the right; the direct passage is 0.94 m wide.
	if district == &"hospital":
		bay.x = 0.58
	_furnish(batch, col_body, district, bay, rack_pos, room_name.to_int())
	loot_local.append(rack_pos + Vector3(-0.35, 0.96, 0.0))

	var crate_pos: Vector3 = Vector3(0.50, 0.18 + 0.38, 0.65)
	if district == &"school":
		crate_pos.x = hw - 1.33
	elif district == &"hospital":
		crate_pos.x = -1.20
	_add_solid(batch, col_body, &"wood", crate_pos, Vector3(0.84, 0.76, 0.78))
	batch.add_box(&"metal", crate_pos, Vector3(0.87, 0.12, 0.81))

	var shadow_keys: Array[StringName] = [&"ext"]
	var cull_map: Dictionary = {
		&"int": CULL_DIST,
		&"wood": TRIM_CULL_DIST,
		&"interior_metal": TRIM_CULL_DIST,
		&"bulb": TRIM_CULL_DIST,
		&"conc": TRIM_CULL_DIST,
		&"glass": TRIM_CULL_DIST,
		&"metal": 28.0,
	}
	batch.commit_all(root, mats, shadow_keys, cull_map)

	var area: Area3D = Area3D.new()
	area.name = "InteriorZone"
	area.set_meta("theme_id", theme_id)
	area.set_meta("is_interior", true)
	area.add_to_group("district_interiors")
	var sh_node: CollisionShape3D = CollisionShape3D.new()
	sh_node.name = "CollisionShape3D"
	var sh_box: BoxShape3D = BoxShape3D.new()
	sh_box.size = Vector3(in_w - 0.2, ROOM_H - 0.3, in_d - 0.2)
	sh_node.shape = sh_box
	sh_node.position = Vector3(0.0, 0.18 + (ROOM_H - 0.3) * 0.5, 0.0)
	area.add_child(sh_node)
	root.add_child(area)

	var xf: Transform3D = root.global_transform
	var loot_world: Array[Vector3] = []
	for lp in loot_local:
		loot_world.append(xf * lp)

	var c_yaw: float = absf(cos(yaw_rad))
	var s_yaw: float = absf(sin(yaw_rad))
	var world_hx: float = c_yaw * hw + s_yaw * hd + 0.65
	var world_hz: float = s_yaw * hw + c_yaw * hd + 0.65

	return {
		"root": root,
		"theme_id": theme_id,
		"doorway_world": xf * Vector3(0.0, 0.18, hd + 1.15),
		"interior_center": xf * Vector3(0.0, 0.18, 0.15),
		"loot_points": loot_world,
		"aabb": AABB(origin - Vector3(world_hx, 0.0, world_hz), Vector3(world_hx * 2.0, ROOM_H + 0.6, world_hz * 2.0)),
	}


static func _add_solid(batch: _MeshBatcher, col_body: StaticBody3D, mat_key: StringName, pos: Vector3, size: Vector3) -> void:
	batch.add_box(mat_key, pos, size)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	col.position = pos
	col_body.add_child(col)


static func _build_table(batch: _MeshBatcher, col_body: StaticBody3D, base_pos: Vector3, tw: float, td: float, th: float) -> void:
	_add_solid(batch, col_body, &"wood", base_pos + Vector3(0.0, th - 0.04, 0.0), Vector3(tw, 0.08, td))
	batch.add_box(&"wood", base_pos + Vector3(0.0, th - 0.13, 0.0), Vector3(tw - 0.14, 0.10, td - 0.14))
	var lx: float = tw * 0.5 - 0.08
	var lz: float = td * 0.5 - 0.08
	for idx in range(4):
		var sx: float = -lx if (idx % 2 == 0) else lx
		var sz: float = -lz if (idx < 2) else lz
		batch.add_box(&"interior_metal", base_pos + Vector3(sx, (th - 0.08) * 0.5, sz), Vector3(0.07, th - 0.08, 0.07))


static func _build_rack(batch: _MeshBatcher, col_body: StaticBody3D, base_pos: Vector3, rw: float, rd: float, rh: float) -> void:
	var lx: float = rw * 0.5 - 0.04
	var lz: float = rd * 0.5 - 0.04
	for idx in range(4):
		var sx: float = -lx if (idx % 2 == 0) else lx
		var sz: float = -lz if (idx < 2) else lz
		batch.add_box(&"interior_metal", base_pos + Vector3(sx, rh * 0.5, sz), Vector3(0.05, rh, 0.05))
	for lvl in [0.18, 0.88, 1.56]:
		_add_solid(batch, col_body, &"wood", base_pos + Vector3(0.0, lvl, 0.0), Vector3(rw - 0.06, 0.045, rd - 0.04))


# Most furniture faces the aisle from the right bay. The classroom
# and ward instead frame the approach from the door to the worktop.
static func _furnish(batch: _MeshBatcher, body: StaticBody3D, district: StringName, bay: Vector3, rack: Vector3, room: int) -> void:
	var stagger: float = [-0.12, 0.12, -0.055, 0.055][posmod(room - 1, 4)]
	var iron := &"interior_metal"
	var shelf := rack + Vector3(0.0, 0.2025, 0.0)
	match district:
		&"school":
			# Slate, chalk ledge, fading lesson and a pair of writing desks.
			batch.add_box(&"wood", bay + Vector3(0.59, 1.52, 0.0), Vector3(0.14, 1.16, 2.26))
			batch.add_box(iron, bay + Vector3(0.51, 1.52, 0.0), Vector3(0.035, 1.02, 2.12))
			batch.add_box(&"wood", bay + Vector3(0.45, 0.99, 0.0), Vector3(0.16, 0.05, 2.14))
			for row in 3:
				batch.add_box(&"int", bay + Vector3(0.49, 1.78 - row * 0.16, -0.33 + stagger), Vector3(0.008, 0.019, 0.86 - row * 0.14))
			for side: float in [-1.0, 1.0]:
				# Staggered inside corners frame the diagonal to the relay.
				var seat := Vector3(-0.92 + side * 1.30, bay.y, 0.76 + side * 0.24 + stagger)
				_build_table(batch, body, seat, 0.64, 0.84, 0.68)
				batch.add_box(&"int", seat + Vector3(0.0, 0.70, 0.0), Vector3(0.26, 0.04, 0.35), Vector3(0, side * room * 6, 0))
			for book in 5:
				batch.add_box(&"wood", shelf + Vector3(-0.43 + book * 0.09, 0.17, 0), Vector3(0.074, 0.34, 0.22))
		&"hospital":
			_build_table(batch, body, bay, 0.84, 1.87, 0.65)
			batch.add_box(&"int", bay + Vector3(0.0, 0.72, 0.0), Vector3(0.82, 0.14, 1.85))
			batch.add_box(&"int", bay + Vector3(stagger, 0.84, -0.67), Vector3(0.52, 0.10, 0.32))
			for side: float in [-1.0, 1.0]:
				batch.add_cyl(iron, bay + Vector3(0.50, 0.95, 1.02 * side), 0.025, 0.025, 1.9)
			batch.add_box(iron, bay + Vector3(0.50, 1.9, 0.0), Vector3(0.05, 0.055, 2.08))
			for fold in range(4 + room % 3):
				batch.add_box(&"int", bay + Vector3(0.49, 1.20, -0.93 + fold * 0.14), Vector3(0.045, 1.35, 0.16), Vector3(0, 22 if fold % 2 else -22, 0))
			var cabinet := shelf + Vector3(0.26, 0.30, 0.0)
			batch.add_box(&"int", cabinet, Vector3(0.64, 0.6, 0.34))
			batch.add_box(iron, cabinet + Vector3(0, 0, 0.18), Vector3(0.32, 0.09, 0.02))
			batch.add_box(iron, cabinet + Vector3(0, 0, 0.18), Vector3(0.09, 0.32, 0.02))
		&"police":
			# A narrow pass-through in the grille above the duty counter.
			_add_solid(batch, body, &"wood", bay + Vector3.UP * 0.5, Vector3(0.72, 1.0, 2.08))
			batch.add_box(iron, bay + Vector3(0.0, 1.04, 0.0), Vector3(0.90, 0.08, 2.20))
			for n in range(-5, 6):
				var h := 1.03 if absi(n) < 2 else 1.4
				batch.add_cyl(iron, bay + Vector3(0.16, 2.48 - h * 0.5, n * 0.20), 0.023, 0.023, h)
			for h: float in [1.45, 2.48]:
				batch.add_box(iron, bay + Vector3(0.16, h, 0.0), Vector3(0.065, 0.064, 2.12))
			for file in range(3 + room % 4):
				batch.add_box(&"wood", shelf + Vector3(-0.42 + file * 0.16, 0.22, 0.0), Vector3(0.14, 0.44, 0.32))
		&"gas_station":
			_add_solid(batch, body, iron, bay + Vector3(0, 0.44, 0), Vector3(0.76, 0.88, 1.92))
			batch.add_box(&"wood", bay + Vector3(0, 0.93, 0), Vector3(0.94, 0.1, 2.04))
			var till := bay + Vector3(0.0, 0.98, stagger * 4.0)
			batch.add_box(iron, till + Vector3(0.0, 0.08, 0.0), Vector3(0.46, 0.16, 0.42))
			batch.add_box(iron, till + Vector3(0.12, 0.23, 0.0), Vector3(0.15, 0.18, 0.36))
			batch.add_box(&"bulb", till + Vector3(0.035, 0.26, 0.0), Vector3(0.02, 0.034, 0.21))
			for n in 3:
				var drum := shelf + Vector3((n - 1) * 0.42, 0.0, 0.0)
				batch.add_cyl(iron, drum + Vector3.UP * 0.27, 0.165, 0.165, 0.54)
				for h: float in [0.08, 0.46]:
					batch.add_cyl(&"wood", drum + Vector3.UP * h, 0.18, 0.18, 0.03)
		&"warehouses", &"industrial", &"substation", &"power_station":
			_control_bay(batch, body, district, bay, rack, room)
		_:
			# Kitchen table, splayed hooks and a coat left on the peg.
			_build_table(batch, body, bay + Vector3(0, 0, -0.45), 0.93, 1.16, 0.76)
			var peg := bay + Vector3(stagger, 0, 0.80)
			batch.add_cyl(iron, peg + Vector3.UP * 0.03, 0.18, 0.26, 0.06)
			batch.add_cyl(&"wood", peg + Vector3.UP * 0.94, 0.035, 0.05, 1.76)
			for side: float in [-1.0, 1.0]:
				batch.add_box(&"wood", peg + Vector3(0.12 * side, 1.57, 0), Vector3(0.32, 0.045, 0.045), Vector3(0, 0, side * 34))
			batch.add_box(iron, peg + Vector3(-0.20, 1.18, 0), Vector3(0.14, 0.94, 0.34))
			var settings := 1 if district == &"suburbs" else (2 if district == &"residential" else 3)
			for n in settings:
				var place := bay + Vector3(stagger, 0.76, -0.78 + n * 0.32)
				batch.add_cyl(&"int", place + Vector3.UP * 0.02, 0.13, 0.09, 0.04)
				batch.add_cyl(iron, place + Vector3(0.21, 0.065, 0), 0.05, 0.046, 0.13)
			batch.add_box(&"wood", shelf + Vector3(stagger, 0.19, 0.0), Vector3(0.55, 0.38, 0.33))


static func _control_bay(batch: _MeshBatcher, body: StaticBody3D, district: StringName, bay: Vector3, rack: Vector3, room: int) -> void:
	var iron := &"interior_metal"
	var banks := 2 + [&"warehouses", &"industrial", &"substation", &"power_station"].find(district)
	var desk := bay + Vector3(0, 0.43, -0.43)
	_add_solid(batch, body, iron, desk, Vector3(0.76, 0.86, 1.34))
	batch.add_box(&"wood", desk + Vector3(0, 0.53, 0), Vector3(0.91, 0.10, 1.42), Vector3(0, 0, 14))
	batch.add_box(iron, desk + Vector3(0.33, 0.91, 0), Vector3(0.13, 1.05, 1.30))
	for n in banks:
		var z := -0.54 + (n + 0.5) * 1.08 / banks
		batch.add_box(&"int", desk + Vector3(0.25, 1.2, z), Vector3(0.04, 0.21, 0.19))
		batch.add_box(iron, desk + Vector3(0.19, 0.91, z), Vector3(0.15, 0.055, 0.052), Vector3(0, 0, 20 if n == room % banks else -20))
		batch.add_box(&"bulb", desk + Vector3(0.22, 1.2, z), Vector3(0.022, 0.032, 0.11))
	var axle := bay + Vector3(0, 0.36, 0.68)
	var crosswise := Vector3(0, 0, 90)
	batch.add_cyl(iron, axle, 0.27, 0.27, 0.68, crosswise)
	for side: float in [-1.0, 1.0]:
		batch.add_cyl(&"wood", axle + Vector3.RIGHT * side * 0.34, 0.36, 0.36, 0.065, crosswise)
		batch.add_cyl(iron, axle + Vector3.RIGHT * side * 0.38, 0.08, 0.08, 0.08, crosswise)
	batch.add_box(iron, rack + Vector3(-0.30 + posmod(room - 1, 4) * 0.2, 0.4425, 0.0), Vector3(0.68, 0.48, 0.35))


static func _triplanar(alb_p: String, nrm_p: String, rgh_p: String, tint: Color, uv_s: float, n_depth: float, r_scale: float, met: float, gy: float, ceil_ao: float) -> Material:
	if ResourceLoader.exists(SHADER_TRIPLANAR) and ResourceLoader.exists(alb_p) and ResourceLoader.exists(nrm_p) and ResourceLoader.exists(rgh_p):
		var sh: Shader = load(SHADER_TRIPLANAR) as Shader
		var alb: Texture2D = load(alb_p) as Texture2D
		var nrm: Texture2D = load(nrm_p) as Texture2D
		var rgh: Texture2D = load(rgh_p) as Texture2D
		if sh != null and alb != null and nrm != null and rgh != null:
			var sm: ShaderMaterial = ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("albedo_tex", alb)
			sm.set_shader_parameter("normal_tex", nrm)
			sm.set_shader_parameter("roughness_tex", rgh)
			sm.set_shader_parameter("tint_color", tint)
			sm.set_shader_parameter("uv_scale", uv_s)
			sm.set_shader_parameter("normal_depth", n_depth)
			sm.set_shader_parameter("roughness_scale", r_scale)
			sm.set_shader_parameter("metallic_amount", met)
			sm.set_shader_parameter("night_fill_strength", 0.0)
			sm.set_shader_parameter("masonry", alb_p == TEX_BRICK_ALB or alb_p == TEX_CONC_ALB)
			sm.set_shader_parameter("ground_y", gy)
			sm.set_shader_parameter("ceiling_ao_enable", ceil_ao)
			return sm
	var std: StandardMaterial3D = StandardMaterial3D.new()
	std.albedo_color = tint * 0.34
	std.roughness = clampf(0.80 * r_scale, 0.6, 0.96)
	std.metallic_specular = 0.22
	std.metallic = met
	return std


static func _shadow_skirt(parent: Node3D, node_name: String, pos: Vector3, size_xz: Vector2, opacity: float) -> void:
	if not ResourceLoader.exists(SHADER_SHADOW):
		return
	var sh: Shader = load(SHADER_SHADOW) as Shader
	if sh == null:
		return
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.position = pos
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = size_xz
	mi.mesh = pm
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("shadow_opacity", opacity)
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = CULL_DIST + 16.0
	parent.add_child(mi)
