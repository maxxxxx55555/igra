extends Node3D
class_name D1ForestOutskirts
## Cycle 55 Block 2 — Unforgettable late-1970s/1980s forest outskirts opening in D1 (`suburbs`).
## Adds:
##   1. Dense multi-layer birch & dark bare alder woodland (`MultiMeshInstance3D`, 2 draws total, 0 X-quads).
##   2. Hero wooden Keeper's Booth (group `&"keeper_booth"`, modeled after owner photo 10): vertical timber slats,
##      overhanging roof fascia + rafters, matte dark metal door, recessed framed windows, slatted bin w/ liner,
##      wooden/iron park bench, X-braced planter, and wet mud/bootprint threshold decal.
##   3. Physical catenary warm-bulb EM garland trail between birch trunks/poles to the forest-edge `ТАКСОФОН`
##      payphone booth (0 per-bulb real-time lights, `energy = 0.0` in blackout, wired to `EMAnomalyDirector.EMITTERS`).
##   4. Forest-edge EM Rift marker node (group `EMAnomalyDirector.RIFTS` = `&"em_rifts"`).
##   5. Wet fallen leaves & muddy forest trail decals (`MultiMeshInstance3D`, 1 draw each).

const _TreeMeshes := preload("res://scripts/art/tree_meshes.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _GARLAND_SHADER := preload("res://assets/shaders/garland_bulb.gdshader")
const _Solids := preload("res://scripts/world/physics_props.gd")
const _GROUND_Y := 0.06
## A visibility range counts from the middle of a batch: a tile keeps its far trees within reach of it.
const TILE_M := 24.0
const TREE_RANGE_M := 66.0
const LEAF_RANGE_M := 42.0
## The trunk up to where a player or a shot can meet it. Boughs, leaves and decals carry nothing.
const TRUNK_M := 2.4
const TREE_GAP_M := 1.4
const MIST_LIGHT: Array[float] = [0.0, 0.25, 0.45, 0.70]

const _DEC_MUD := preload("res://assets/textures/pbr/photo_decal_mud_threshold.webp")
const _DEC_LEAVES := preload("res://assets/textures/pbr/photo_decal_wet_leaves.webp")
const _CREAK := preload("res://assets/audio/sfx/sfx_booth_creak_1980s.ogg")
const _DEC_POSTER := preload("res://assets/textures/pbr/photo_decal_poster_1980s.webp")

var _district_id: StringName = &"suburbs"
var _garland_mat: ShaderMaterial
var _sconce_mat: StandardMaterial3D
var _mist_mm: MultiMeshInstance3D
var _mist_mat: ShaderMaterial
var _booth_pos := Vector3.INF
var _bark_mats: Array[StandardMaterial3D] = []


func build(district_id: StringName, ground: Variant, sb: Node, clear: Array[Vector2], shadows: MultiMeshInstance3D) -> void:
	_district_id = district_id
	name = "D1ForestOutskirts"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("c55_d1_forest_outskirts")

	var roads: Array[Rect2] = sb.road_footprints() if sb.has_method(&"road_footprints") else []
	var walk_pad := float(sb.sidewalk_width) + 0.85
	var arrival: Vector3 = ground.arrival

	# 1. Hero wooden Keeper's Booth (visible right-forward on D1 arrival, off road & sidewalk!).
	var booth_at := _find_booth_site(arrival, ground, roads, walk_pad, clear)
	if booth_at.is_finite():
		_booth_pos = booth_at
		var booth_yaw := atan2(arrival.x - booth_at.x, arrival.z - booth_at.z)
		_build_keeper_booth(booth_at, booth_yaw, ground, shadows)
		_wind_creak_timer()
		# Keep-out apron covering entire booth, front doorway, bench, planter & notice-board clearance!
		var bbasis := Basis(Vector3.UP, booth_yaw)
		for ko: Vector3 in [Vector3.ZERO, Vector3(0.0, 0.0, 2.5), Vector3(0.0, 0.0, 4.4), Vector3(2.8, 0.0, 0.8), Vector3(-2.3, 0.0, 0.8)]:
			var kp := booth_at + bbasis * ko
			clear.append(Vector2(kp.x, kp.z))

	# 2. Dense Multi-Layer Birch & Bare Alder woodland flanking D1 clearing & yards (2 draws total!).
	var birch_xforms: Array[Transform3D] = []
	var alder_xforms: Array[Transform3D] = []
	var root_spots: Array[Vector3] = []
	var leaf_xforms: Array[Transform3D] = []
	_gather_woodland(rng, arrival, booth_at, ground, roads, walk_pad, clear, birch_xforms, alder_xforms, root_spots, leaf_xforms)

	if not birch_xforms.is_empty():
		_add_tree_mm("BirchGroveMM", _TreeMeshes.birch(0), _bark_mat("photo_birch_bark", Color(0.92, 0.90, 0.87), 0.88), birch_xforms, 0.15)
	if not alder_xforms.is_empty():
		_add_tree_mm("AlderGroveMM", _TreeMeshes.alder(0), _bark_mat("photo_alder_bark", Color(0.84, 0.82, 0.80), 0.90), alder_xforms, 0.19)
	if shadows != null and not root_spots.is_empty():
		shadows.stamp_all(root_spots, 0.95)
	if not leaf_xforms.is_empty():
		_add_decal_mm("ForestLeavesMM", _DEC_LEAVES, leaf_xforms, 0.92)

	# 3. Forest-edge EM Rift marker node (wires directly to EMAnomalyDirector.RIFTS = &"em_rifts").
	var rift_at := booth_at + Vector3(-5.2, 0.0, -4.4) if booth_at.is_finite() else arrival + Vector3(-9.0, 0.0, -14.0)
	rift_at.y = ground.height(rift_at)
	var rift := Node3D.new()
	rift.name = "ForestEmRift"
	rift.position = rift_at
	rift.add_to_group(EMAnomalyDirector.RIFTS)
	add_child(rift)

	# 4. Physical catenary warm-bulb garland trail (keeper's booth -> payphone / birch trunks; 0 real-time lights, 0.0 in blackout!).
	_build_forest_garland.call_deferred(arrival, booth_at, ground)

	# 5. Subtle low drifting cold ground mist cards around the birch clearing (hidden on Low tier / blackout-safe).
	_build_forest_mist(arrival, booth_at, ground)

	_apply_stage(PowerGrid.get_stage(_district_id))
	if EventBus != null and not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)
		EventBus.settings_changed.connect(_on_setting)


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)
		EventBus.settings_changed.disconnect(_on_setting)


func _on_setting(key: String, _value: Variant) -> void:
	if key in ["graphics_tier", "reduce_ui_motion"]:
		_apply_mist(PowerGrid.get_stage(_district_id))
	if key == "graphics_tier":
		_apply_bark_parallax()


func _apply_bark_parallax() -> void:
	var allow := _PBR.allow_parallax()
	for m in _bark_mats:
		if is_instance_valid(m):
			m.heightmap_enabled = allow and m.heightmap_texture != null


func _on_stage_changed(id: StringName, stage: int) -> void:
	if id == _district_id:
		_apply_stage(stage)


func _apply_stage(stage: int) -> void:
	var lit := stage > DistrictData.Stage.DARK
	if _garland_mat != null:
		_garland_mat.set_shader_parameter(&"energy", 1.15 if lit else 0.0)
	if _sconce_mat != null:
		_sconce_mat.emission_energy_multiplier = 1.15 if lit else 0.0
	_apply_mist(stage)


## The mist scatters the light of the street: none in a blackout, none on Low.
func _apply_mist(stage: int) -> void:
	if not is_instance_valid(_mist_mm):
		return
	var glow := MIST_LIGHT[clampi(stage, 0, 3)]
	_mist_mm.visible = glow > 0.0 and int(SettingsManager.get_setting("graphics_tier", 2)) >= 1
	_mist_mat.set_shader_parameter(&"air_light", glow)
	_mist_mat.set_shader_parameter(&"weather_motion", not bool(SettingsManager.get_setting("reduce_ui_motion", false)))


func _on_road(at: Vector3, roads: Array[Rect2], pad: float) -> bool:
	var p := Vector2(at.x, at.z)
	for r: Rect2 in roads:
		if r.grow(pad).has_point(p):
			return true
	return false


func _find_booth_site(arrival: Vector3, ground: Variant, roads: Array[Rect2], walk_pad: float, clear: Array[Vector2]) -> Vector3:
	# Prefer right-front of D1 arrival sightline (visible immediately on Frame-1 without blocking road/walk!).
	var candidates: Array[Vector3] = [
		arrival + Vector3(8.5, 0.0, -10.5),
		arrival + Vector3(9.5, 0.0, -13.0),
		arrival + Vector3(-8.5, 0.0, -11.5),
		arrival + Vector3(11.0, 0.0, -9.0),
		arrival + Vector3(-10.0, 0.0, -14.5),
	]
	# Keep the booth strictly clear of pre-placed yard crates/barrels too!
	for cand in candidates:
		if _on_road(cand, roads, walk_pad + 1.8):
			continue
		if _overlaps_existing_crates(cand) or _booth_blocked(cand, arrival):
			continue
		var ok := true
		for c in clear:
			if Vector2(cand.x, cand.z).distance_to(c) < 3.6:
				ok = false
				break
		if not ok:
			continue
		if get_parent().get_parent().is_room_reserved(cand):
			continue
		cand.y = ground.height(cand)
		return cand
	# Fallback survey ring around arrival
	for r_m: float in [11.0, 14.0, 18.0, 22.0]:
		for i in 16:
			var a := -PI * 0.5 + (float(i) / 16.0) * TAU
			var cand := arrival + Vector3(cos(a) * r_m, 0.0, sin(a) * r_m)
			if _on_road(cand, roads, walk_pad + 1.8):
				continue
			if get_parent().get_parent().is_room_reserved(cand) or _booth_blocked(cand, arrival):
				continue
			var clear_ok := true
			for c in clear:
				if Vector2(cand.x, cand.z).distance_to(c) < 3.4:
					clear_ok = false
					break
			if clear_ok:
				cand.y = ground.height(cand)
				return cand
	return Vector3.INF


func _pbr_mat(pbr_set: String, tint: Color, fallback_rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	_PBR.apply(m, pbr_set)
	m.albedo_color = tint
	if m.roughness_texture == null:
		m.roughness = fallback_rough
	if m.metallic_texture == null:
		m.metallic = metal
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED if fallback_rough > 0.80 else BaseMaterial3D.SPECULAR_SCHLICK_GGX
	return m


func _overlaps_existing_crates(at: Vector3) -> bool:
	var dd := get_parent()
	if dd == null:
		return false
	for bname: String in ["Crates", "Barrels", "Bins"]:
		var mm_node := dd.get_node_or_null(bname) as MultiMeshInstance3D
		if mm_node == null or mm_node.multimesh == null:
			continue
		for pose: Transform3D in mm_node.get_meta(&"spots", []):
			if Vector2(pose.origin.x - at.x, pose.origin.z - at.z).length() < 4.2:
				return true
	return false


## The booth with its bench and planter, turned to the arrival, against every body that stands already.
func _booth_blocked(at: Vector3, arrival: Vector3) -> bool:
	var turn := Basis(Vector3.UP, atan2(arrival.x - at.x, arrival.z - at.z))
	return get_parent()._is_solid(at + turn * Vector3(0.3, 1.35, 0.2), Vector3(6.4, 2.0, 3.4), turn)


func _weld_box_st(st: SurfaceTool, sz: Vector3, pos: Vector3, rot_deg := Vector3.ZERO) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), pos)
	st.append_from(bm, 0, xf)


func _weld_cyl_st(st: SurfaceTool, r_top: float, r_bot: float, h: float, segs: int, pos: Vector3, rot_deg := Vector3.ZERO) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	var xf := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), pos)
	st.append_from(cm, 0, xf)


func _add_col_box(body: StaticBody3D, sz: Vector3, pos: Vector3, rot_deg := Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	cs.position = pos
	cs.rotation_degrees = rot_deg
	body.add_child(cs)


func _build_keeper_booth(at: Vector3, yaw: float, ground: Variant, shadows: MultiMeshInstance3D) -> void:
	var booth := Node3D.new()
	booth.name = "KeeperBooth"
	booth.position = at
	booth.rotation.y = yaw
	booth.add_to_group(&"keeper_booth")
	add_child(booth)

	var body := StaticBody3D.new()
	body.name = "BoothBody"
	body.collision_layer = 1
	body.collision_mask = 0
	booth.add_child(body)
	# Concrete foundation pad + timber booth body (3.4m x 2.5m x 2.4m).
	_add_col_box(body, Vector3(3.60, 0.14, 2.70), Vector3(0.0, 0.07, 0.0))
	_add_col_box(body, Vector3(3.36, 2.38, 2.40), Vector3(0.0, 1.33, 0.0))
	_add_col_box(body, Vector3(1.60, 0.85, 0.60), Vector3(2.45, 0.42, 0.85), Vector3(0.0, -20.0, 0.0))
	_add_col_box(body, Vector3(0.74, 0.66, 0.74), Vector3(-2.30, 0.33, 0.88))
	_add_col_box(body, Vector3(0.40, 0.64, 0.40), Vector3(-0.78, 0.32, 1.48))

	var wood := _pbr_mat("photo_wood_slats", Color(0.46, 0.37, 0.30), 0.94)
	var dark_wood := _pbr_mat("photo_wood_slats", Color(0.24, 0.19, 0.15), 0.96)
	var iron := _pbr_mat("photo_cast_iron", Color(0.46, 0.47, 0.49), 0.80, 0.32)
	var frame_cream := _pbr_mat("photo_cream_plaster", Color(0.54, 0.51, 0.46), 0.90)
	var plinth := _pbr_mat("cracked_concrete", Color(0.32, 0.32, 0.30), 0.94)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.045, 0.055)
	glass.roughness = 0.30
	glass.metallic = 0.08
	glass.metallic_specular = 0.28
	var evergreen := StandardMaterial3D.new()
	evergreen.albedo_color = Color(0.045, 0.072, 0.045)
	evergreen.roughness = 0.97
	evergreen.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	# Merge ALL booth, bench, slatted bin & X-braced planter parts into ONE multi-surface ArrayMesh (~6 draws total instead of 40+!).
	var st_wood := SurfaceTool.new()
	st_wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_dark := SurfaceTool.new()
	st_dark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_iron := SurfaceTool.new()
	st_iron.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_cream := SurfaceTool.new()
	st_cream.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_plinth := SurfaceTool.new()
	st_plinth.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_glass := SurfaceTool.new()
	st_glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_pine := SurfaceTool.new()
	st_pine.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Concrete pad & booth body
	_weld_box_st(st_plinth, Vector3(3.60, 0.14, 2.70), Vector3(0.0, 0.07, 0.0))
	_weld_box_st(st_plinth, Vector3(1.18, 0.08, 0.42), Vector3(0.0, 0.04, 1.40))
	_weld_box_st(st_wood, Vector3(3.36, 2.38, 2.40), Vector3(0.0, 1.33, 0.0))
	for sx: float in [-1.69, 1.69]:
		for sz: float in [-1.21, 1.21]:
			_weld_box_st(st_dark, Vector3(0.09, 2.42, 0.09), Vector3(sx, 1.33, sz))
	# Overhanging sloped roof fascia + rafters + soffit (photo 10 silhouette!).
	_weld_box_st(st_dark, Vector3(4.10, 0.10, 3.35), Vector3(0.0, 2.66, 0.18), Vector3(-5.0, 0.0, 0.0))
	_weld_box_st(st_dark, Vector3(4.14, 0.28, 0.09), Vector3(0.0, 2.72, 1.82), Vector3(-5.0, 0.0, 0.0))
	_weld_box_st(st_wood, Vector3(3.96, 0.05, 0.85), Vector3(0.0, 2.54, 1.44), Vector3(-5.0, 0.0, 0.0))
	for rx: float in [-1.6, -0.8, 0.0, 0.8, 1.6]:
		_weld_box_st(st_dark, Vector3(0.07, 0.09, 0.92), Vector3(rx, 2.50, 1.38), Vector3(-5.0, 0.0, 0.0))
	# Matte dark metal door + handle
	_weld_box_st(st_iron, Vector3(1.04, 2.08, 0.08), Vector3(0.0, 1.18, 1.20))
	_weld_box_st(st_iron, Vector3(0.92, 1.98, 0.06), Vector3(0.0, 1.16, 1.22))
	_weld_box_st(st_cream, Vector3(0.12, 0.035, 0.07), Vector3(0.32, 1.10, 1.26))
	# Recessed framed multi-pane windows + side window
	for wx: float in [-1.06, 1.06]:
		_weld_box_st(st_cream, Vector3(0.82, 0.88, 0.09), Vector3(wx, 1.48, 1.19))
		_weld_box_st(st_glass, Vector3(0.68, 0.72, 0.04), Vector3(wx, 1.48, 1.22))
		_weld_box_st(st_cream, Vector3(0.70, 0.045, 0.055), Vector3(wx, 1.46, 1.235))
		_weld_box_st(st_cream, Vector3(0.045, 0.36, 0.055), Vector3(wx, 1.28, 1.235))
	_weld_box_st(st_cream, Vector3(0.09, 0.72, 0.78), Vector3(1.69, 1.48, 0.0))
	_weld_box_st(st_glass, Vector3(0.04, 0.58, 0.64), Vector3(1.72, 1.48, 0.0))
	# Slatted wooden trash bin with dark crumpled liner tucked right beside the door
	var bin_off := Vector3(-0.78, 0.0, 1.48)
	_weld_box_st(st_wood, Vector3(0.36, 0.56, 0.36), bin_off + Vector3(0.0, 0.28, 0.0))
	for sy: float in [0.12, 0.28, 0.44]:
		_weld_box_st(st_dark, Vector3(0.40, 0.035, 0.40), bin_off + Vector3(0.0, sy, 0.0))
	_weld_box_st(st_iron, Vector3(0.34, 0.12, 0.34), bin_off + Vector3(0.0, 0.58, 0.0))
	# Wooden-slat & dark iron park bench right next to the booth (tucked close to avoid yard crates)
	var bxf := Transform3D(Basis(Vector3.UP, -0.35), Vector3(2.45, 0.0, 0.85))
	for lx: float in [-0.72, 0.72]:
		st_iron.append_from(_make_box(Vector3(0.08, 0.46, 0.50)), 0, bxf * Transform3D(Basis.IDENTITY, Vector3(lx, 0.23, 0.0)))
		st_iron.append_from(_make_box(Vector3(0.08, 0.22, 0.50)), 0, bxf * Transform3D(Basis.IDENTITY, Vector3(lx, 0.55, 0.0)))
		st_iron.append_from(_make_box(Vector3(0.06, 0.48, 0.06)), 0, bxf * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-12.0)), Vector3(lx, 0.66, -0.22)))
	for sz: float in [-0.14, 0.0, 0.14]:
		st_wood.append_from(_make_box(Vector3(1.56, 0.045, 0.11)), 0, bxf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.44, sz)))
	for by: float in [0.64, 0.78]:
		st_wood.append_from(_make_box(Vector3(1.56, 0.10, 0.04)), 0, bxf * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-12.0)), Vector3(0.0, by, -0.24 - (by - 0.64) * 0.18)))
	# Weathered wooden X-braced planter box with multi-tier dark branching winter evergreen (NOT a party-hat cone!)
	var po := Vector3(-2.30, 0.0, 0.88)
	_weld_box_st(st_wood, Vector3(0.72, 0.64, 0.72), po + Vector3(0.0, 0.32, 0.0))
	for fx: float in [-0.365, 0.365]:
		_weld_box_st(st_dark, Vector3(0.04, 0.78, 0.05), po + Vector3(fx, 0.32, 0.0), Vector3(42.0, 0.0, 0.0))
		_weld_box_st(st_dark, Vector3(0.04, 0.78, 0.05), po + Vector3(fx, 0.32, 0.0), Vector3(-42.0, 0.0, 0.0))
	_weld_cyl_st(st_dark, 0.045, 0.06, 0.55, 6, po + Vector3(0.0, 0.84, 0.0))
	# 5 staggered irregular dark pine foliage bough tiers (realistic winter spruce silhouette!)
	for ti in 5:
		var ty := 0.86 + float(ti) * 0.21
		var r_bot := lerpf(0.38, 0.14, float(ti) / 4.0)
		var r_top := r_bot * 0.32
		_weld_cyl_st(st_pine, r_top, r_bot, 0.30, 7, po + Vector3(sin(ti * 1.9) * 0.03, ty, cos(ti * 2.1) * 0.03), Vector3(ti * 2.0 - 4.0, ti * 38.0, 0.0))

	var merged := ArrayMesh.new()
	for pair: Array in [
		[st_wood, wood], [st_dark, dark_wood], [st_iron, iron],
		[st_cream, frame_cream], [st_plinth, plinth], [st_glass, glass], [st_pine, evergreen],
	]:
		var st := pair[0] as SurfaceTool
		st.set_material(pair[1] as Material)
		st.commit(merged)
	var booth_mi := MeshInstance3D.new()
	booth_mi.name = "KeeperBoothMerged"
	booth_mi.mesh = merged
	booth_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	booth_mi.visibility_range_end = 78.0
	booth.add_child(booth_mi)

	# Passive exterior sconce bulb (wired to EMAnomalyDirector.EMITTERS, energy = 0.0 in blackout!).
	_sconce_mat = StandardMaterial3D.new()
	_sconce_mat.albedo_color = Color(0.24, 0.21, 0.16)
	_sconce_mat.emission_enabled = true
	_sconce_mat.emission = Color(1.0, 0.66, 0.28)
	_sconce_mat.emission_energy_multiplier = 0.0
	var bulb := MeshInstance3D.new()
	bulb.name = "BoothBulb"
	var sm := SphereMesh.new()
	sm.radius = 0.075
	sm.height = 0.15
	sm.radial_segments = 8
	sm.rings = 4
	bulb.mesh = sm
	bulb.material_override = _sconce_mat
	bulb.position = Vector3(0.0, 2.38, 1.29)
	bulb.add_to_group(EMAnomalyDirector.EMITTERS)
	booth.add_child(bulb)

	# Peeling 1980s Cyrillic paper flyers pasted onto right wall beside window (zero QR!).
	var flyer_mat := StandardMaterial3D.new()
	flyer_mat.albedo_texture = _DEC_POSTER
	flyer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flyer_mat.roughness = 0.94
	flyer_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var flyer := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.56, 0.56)
	flyer.mesh = fq
	flyer.material_override = flyer_mat
	flyer.position = Vector3(1.70, 1.48, 0.72)
	flyer.rotation.y = PI * 0.5
	flyer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	booth.add_child(flyer)

	# Hide any pre-placed Urban_Shrub sitting directly inside the Keeper's Booth door threshold!
	var urban_shrub := get_parent().get_node_or_null("UrbanSetDressing/Urban_Shrub") as MultiMeshInstance3D
	if urban_shrub != null and urban_shrub.multimesh != null:
		var spots: Array = urban_shrub.get_meta(&"spots", []) if urban_shrub.has_meta(&"spots") else []
		for si in urban_shrub.multimesh.instance_count:
			var sxf: Transform3D = urban_shrub.multimesh.get_instance_transform(si)
			if Vector2(sxf.origin.x - at.x, sxf.origin.z - at.z).length() < 5.5:
				sxf.basis = Basis.from_scale(Vector3.ZERO)
				sxf.origin.y = -20.0
				urban_shrub.multimesh.set_instance_transform(si, sxf)
				if si < spots.size():
					spots[si] = sxf

	# Clear any DeadGrass tufts inside the Keeper's Booth & doorway mud footprint (prevents dark grass strokes poking through mud!).
	var dead_grass := get_parent().get_parent().get_node_or_null("Skyline/DeadGrass") as MultiMeshInstance3D
	if dead_grass != null and dead_grass.multimesh != null:
		var inv_booth := booth.global_transform.affine_inverse()
		var mud_keepout := Rect2(-3.3, -2.2, 7.2, 7.3)
		for gi in dead_grass.multimesh.instance_count:
			var gxf: Transform3D = dead_grass.multimesh.get_instance_transform(gi)
			var local_p := inv_booth * (dead_grass.global_transform * gxf.origin)
			if mud_keepout.has_point(Vector2(local_p.x, local_p.z)):
				gxf.basis = Basis.from_scale(Vector3.ZERO)
				gxf.origin.y = -50.0
				dead_grass.multimesh.set_instance_transform(gi, gxf)

	# Trampled wet mud from the doorstep outwards (photo 10!). Single non-overlapping plane: zero z-fighting.
	var mud_at := booth.transform * Vector3(0.0, 0.0, 2.85)
	mud_at.y = ground.height(mud_at) + 0.016
	var mud: Array[Transform3D] = [Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(2.3, 1.0, 2.4)), mud_at)]
	_add_decal_mm("ThresholdMudMM", _DEC_MUD, mud, 0.95)

	if shadows != null:
		var pts: Array[Vector3] = [at, booth.transform * Vector3(2.45, 0.0, 0.85), booth.transform * Vector3(-2.30, 0.0, 0.88)]
		shadows.stamp_all(pts, 1.65)


func _make_box(sz: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = sz
	return bm


func _gather_woodland(
	rng: RandomNumberGenerator,
	arrival: Vector3,
	booth_at: Vector3,
	ground: Variant,
	roads: Array[Rect2],
	walk_pad: float,
	clear: Array[Vector2],
	birches: Array[Transform3D],
	alders: Array[Transform3D],
	roots: Array[Vector3],
	leaves: Array[Transform3D]
) -> void:
	# Also exclude unused _box_part helper (keeps code tidy).
	# Multi-layer dense outskirts: closer mid-ground clusters flanking the street + deep outer birch belt!
	var attempts := 320
	for i in attempts:
		if birches.size() + alders.size() >= 84:
			break
		var radius := rng.randf_range(9.5, 42.0)
		var ang := rng.randf() * TAU
		var cand := arrival + Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
		if absf(cand.x) > 46.0 or absf(cand.z) > 46.0:
			continue
		# Keep spawn corridor strictly open for clean sightline to water tower, road & booth!
		if absf(cand.x - arrival.x) < 6.0 and cand.z < arrival.z + 2.0 and cand.z > arrival.z - 22.0:
			continue
		if _on_road(cand, roads, walk_pad + 0.8):
			continue
		if booth_at.is_finite() and cand.distance_to(booth_at) < 3.6:
			continue
		if get_parent().get_parent().is_room_reserved(cand):
			continue
		var ok := true
		for c in clear:
			if Vector2(cand.x, cand.z).distance_to(c) < 2.6:
				ok = false
				break
		if not ok:
			continue
		for prev in roots:
			if prev.distance_squared_to(cand) < 4.8:
				ok = false
				break
		if not ok:
			continue
		cand.y = ground.height(cand)
		var yaw := rng.randf() * TAU
		var sc_y := rng.randf_range(0.76, 1.24)
		var sc_xz := sc_y * rng.randf_range(0.84, 1.12)
		var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sc_xz, sc_y, sc_xz)), cand)
		# A trunk is solid: it leaves a way past everything else that is.
		if get_parent()._is_solid(cand + Vector3.UP * 1.3, Vector3(TREE_GAP_M * 2.0 + 0.4, 2.0, TREE_GAP_M * 2.0 + 0.4)):
			continue
		if i % 3 == 0:
			alders.append(xf)
		else:
			birches.append(xf)
		roots.append(cand)
		# Fallen wet leaves patch clustered around tree roots!
		if leaves.size() < 90:
			var lf := rng.randf_range(1.6, 2.9)
			leaves.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(lf, 1.0, lf)), Vector3(cand.x, cand.y + 0.015, cand.z)))


func _bark_mat(pbr_set: String, tint: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	_PBR.apply(m, pbr_set)
	m.albedo_color = tint
	if m.roughness_texture == null:
		m.roughness = rough
	m.metallic = 0.0
	m.uv1_triplanar = false
	m.uv1_scale = Vector3(1.0, 1.0, 1.0)
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_bark_mats.append(m)
	return m


func _add_tree_mm(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D], trunk_radius: float) -> void:
	for tile in add_tiles(self, node_name, mesh, mat, xforms, TREE_RANGE_M, 4.0):
		var feet: Array = tile.get_meta(&"spots").map(func(pose: Transform3D) -> Transform3D: return Transform3D(Basis.IDENTITY, pose.origin))
		_Solids.add_solids(tile, AABB(Vector3(-trunk_radius, 0.0, -trunk_radius), Vector3(trunk_radius * 2.0, TRUNK_M, trunk_radius * 2.0)), feet, true)


## One batch per tile of the ground instead of one for the whole district (also the furniture of d11_period_props.gd).
static func add_tiles(host: Node3D, node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D], reach: float, margin := 0.0) -> Array[MultiMeshInstance3D]:
	var tiles := {}
	for pose in xforms:
		var cell := Vector2i((Vector2(pose.origin.x, pose.origin.z) / TILE_M).floor())
		if not tiles.has(cell):
			tiles[cell] = []
		tiles[cell].append(pose)
	var out: Array[MultiMeshInstance3D] = []
	for poses: Array in tiles.values():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = poses.size()
		for i in poses.size():
			mm.set_instance_transform(i, poses[i])
		var tile := MultiMeshInstance3D.new()
		tile.name = "%s_%d" % [node_name, out.size()]
		tile.multimesh = mm
		tile.material_override = mat
		tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tile.visibility_range_end = reach
		tile.visibility_range_end_margin = margin
		tile.set_meta(&"spots", poses)
		host.add_child(tile)
		out.append(tile)
	return out


func _add_decal_mm(node_name: String, tex: Texture2D, xforms: Array[Transform3D], rough: float) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.orientation = PlaneMesh.FACE_Y
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.48, 0.40, 0.34) if node_name.begins_with("ThresholdMud") else Color(0.76, 0.72, 0.68)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = rough
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	add_tiles(self, node_name, q, mat, xforms, LEAF_RANGE_M)


func _build_forest_garland(arrival: Vector3, booth_at: Vector3, ground: Variant) -> void:
	if not is_inside_tree() or not booth_at.is_finite():
		return
	var target := arrival + Vector3(-5.0, 0.0, -16.0)
	for node in get_tree().get_nodes_in_group(&"payphones"):
		var ph := node as WiredPayphone
		if ph != null and ph.home_district == &"suburbs":
			target = ph.global_position
			break
	# Catenary warm-bulb string from booth fascia corner -> timber mid-pole -> forest-edge payphone corner (0 lights!).
	var a := booth_at + Vector3(0.0, 2.85, 0.0)
	var b := Vector3(target.x, ground.height(target) + 2.85, target.z)
	if a.distance_to(b) < 3.0:
		return
	var mid := (a + b) * 0.5 + Vector3(0.0, 0.0, 0.0)
	mid.y = maxf(a.y, b.y) + 0.35
	var wire := SurfaceTool.new()
	wire.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bulb_spots: Array[Vector3] = []
	for span_pts: Array in [[a, mid], [mid, b]]:
		var p0: Vector3 = span_pts[0]
		var p1: Vector3 = span_pts[1]
		var dist := p0.distance_to(p1)
		var count := maxi(6, roundi(dist / 0.95))
		var last := p0
		for i in range(1, count + 1):
			var t := float(i) / float(count)
			var sag := dist * 0.14 * t * (1.0 - t) * 4.0
			var knot := p0.lerp(p1, t) + Vector3.DOWN * sag
			var seg := BoxMesh.new()
			seg.size = Vector3(0.015, 0.015, maxf(0.02, last.distance_to(knot)))
			wire.append_from(seg, 0, Transform3D(Basis.looking_at(knot - last), (last + knot) * 0.5))
			if i < count:
				bulb_spots.append(knot + Vector3.DOWN * 0.075)
			last = knot
	# Timber support pole at midpoint
	var pole := BoxMesh.new()
	pole.size = Vector3(0.11, mid.y - ground.height(mid) + 0.1, 0.11)
	wire.append_from(pole, 0, Transform3D(Basis.IDENTITY, Vector3(mid.x, (mid.y + ground.height(mid)) * 0.5, mid.z)))
	var wire_mat := StandardMaterial3D.new()
	wire_mat.albedo_color = Color(0.04, 0.038, 0.035)
	wire_mat.roughness = 0.92
	wire.set_material(wire_mat)
	var frame := MeshInstance3D.new()
	frame.name = "ForestGarlandCable"
	frame.mesh = wire.commit()
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	frame.visibility_range_end = 74.0
	add_child(frame)

	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.048
	bulb_mesh.height = 0.11
	bulb_mesh.radial_segments = 8
	bulb_mesh.rings = 4
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bulb_mesh
	mm.instance_count = bulb_spots.size()
	for i in bulb_spots.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, bulb_spots[i]))
	_garland_mat = ShaderMaterial.new()
	_garland_mat.shader = _GARLAND_SHADER
	_garland_mat.set_shader_parameter(&"glass", Color(1.0, 0.62, 0.24))
	_garland_mat.set_shader_parameter(&"energy", 1.15 if PowerGrid.get_stage(_district_id) > DistrictData.Stage.DARK else 0.0)
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		_garland_mat.set_shader_parameter(&"sway", 0.0)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ForestGarlandBulbs"
	mmi.multimesh = mm
	mmi.material_override = _garland_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 74.0
	mmi.add_to_group(EMAnomalyDirector.EMITTERS)
	add_child(mmi)


## The boards of the booth creak now and then. The street is built before the sound is unlocked, so the clock always runs
## and asks for a voice only when it strikes.
func _wind_creak_timer() -> void:
	var timer := Timer.new()
	timer.name = "BoothCreakTimer"
	timer.wait_time = 24.0
	timer.autostart = true
	timer.timeout.connect(_creak)
	add_child(timer)


func _creak() -> void:
	var actor := GameManager.player as Node3D
	if not GameManager.is_playing() or not is_instance_valid(actor) or not AudioManager.is_unlocked() or not AudioManager.has_voice_room(4):
		return
	if actor.global_position.distance_to(to_global(_booth_pos)) < 18.0:
		AudioManager.play_sound_3d(_CREAK, to_global(_booth_pos) + Vector3.UP * 1.4, -15.0, &"Environment")


func _build_forest_mist(arrival: Vector3, booth_at: Vector3, ground: Variant) -> void:
	var fog_shader := preload("res://assets/shaders/height_fog_card.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = fog_shader
	var spots: Array[Vector3] = [
		arrival + Vector3(-11.0, 0.0, -14.0),
		arrival + Vector3(13.0, 0.0, -15.0),
	]
	if booth_at.is_finite():
		spots.append(booth_at + Vector3(3.0, 0.0, -5.0))
	var plane := PlaneMesh.new()
	plane.size = Vector2(22.0, 18.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = plane
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(spots[i].x, ground.height(spots[i]) + 0.34, spots[i].z)))
	var card := MultiMeshInstance3D.new()
	card.name = "ForestMistMM"
	card.multimesh = mm
	card.material_override = mat
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.visibility_range_end = 68.0
	add_child(card)
	_mist_mm = card
	_mist_mat = mat
