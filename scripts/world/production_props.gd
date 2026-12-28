extends Node3D
## B9 set dressing upgraded with native triplanar PBR materials (0 extra texture MiB).
## Eliminates flat untextured blue/purple box cars, cabinets, fences, handcarts, and debris
## while preserving deterministic seeded placement and 5-draw-call MultiMesh batching.

const CAR := preload("res://assets/mesh/mesh_car.res")
const CABINET := preload("res://assets/mesh/mesh_cabinet.res")
const FENCE := preload("res://assets/mesh/mesh_fence.res")
const CART := preload("res://assets/mesh/mesh_cart.res")
const DEBRIS := preload("res://assets/mesh/mesh_debris.res")

const GROUND_Y: float = 0.06
const CAR_CLEAR_M: float = 3.2
const PROP_CLEAR_M: float = 2.0
const SPAWN_CLEAR_M: float = 8.5

## Gritty desaturated charcoal/rust/umber period finishes (zero bright blue/purple plastic).
const CAR_COLORS: Array[Color] = [
	Color(0.26, 0.27, 0.26), Color(0.32, 0.28, 0.24),
	Color(0.22, 0.24, 0.25), Color(0.29, 0.25, 0.22),
]

const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _Physics := preload("res://scripts/world/physics_props.gd")

var _rng := RandomNumberGenerator.new()
var _clear: Array[Vector2] = []
var _grid: float = 16.0
var _inner: float = 3.5
var _walk: float = 4.25


func build(district_id: StringName, sb: Node, clear: Array[Vector2], grid: float) -> void:
	_rng.seed = hash("b9_props_" + String(district_id))
	_clear = clear
	_grid = grid
	_inner = grid * 0.5 - sb.road_width * 0.5 - sb.sidewalk_width
	_walk = grid * 0.5 - sb.road_width * 0.5 - sb.sidewalk_width * 0.5
	var road_rects: Array[Rect2] = sb.road_footprints() if sb.has_method(&"road_footprints") else []
	var road_pad := float(sb.sidewalk_width) + 0.85
	var cars: Array[Transform3D] = []
	var car_colors: Array[Color] = []
	var cabinets: Array[Transform3D] = []
	var fences: Array[Transform3D] = []
	var carts: Array[Transform3D] = []
	var debris: Array[Transform3D] = []
	# W02/W06/W07/W08: Place vehicles, utility cabinets, fences, and carts strictly outside
	# real surveyed road+sidewalk footprints in context-appropriate districts only.
	var allow_cars := district_id not in [&"park"]
	var allow_cabinets := district_id in [&"substation", &"power_station", &"industrial", &"gas_station"]
	var allow_carts := district_id in [&"warehouses", &"industrial"]
	var allow_fences := district_id in [&"suburbs", &"warehouses", &"industrial", &"substation", &"power_station", &"police"]
	for road: Dictionary in sb.roads:
		var h: bool = String(road.get("dir", "h")) == "h"
		var rlen: float = float(road.get("length", 0.0))
		if rlen < 12.0:
			continue
		var across := Vector3.BACK if h else Vector3.RIGHT
		var step_dist := clampf(rlen * 0.5 + _rng.randf_range(-4.0, 4.0), 6.0, rlen - 6.0)
		var base_pos: Vector3 = sb.road_pos_at(road, step_dist)
		var side: float = -1.0 if _rng.randf() < 0.5 else 1.0
		var curb_out := float(sb.road_width) * 0.5 + float(sb.sidewalk_width) + 2.15
		if allow_cars and cars.size() < 4 and _rng.randf() < 0.75:
			var cat := base_pos + across * side * curb_out
			var yaw := (0.0 if h else PI * 0.5) + (_rng.randf() - 0.5) * 0.06
			var half_ext := Vector2(2.15, 0.96) if h else Vector2(0.96, 2.15)
			# W08: Check car footprint strictly against real road + 1.4 m sidewalk reserve (not double-counting pad).
			var car_pad := float(sb.sidewalk_width) + 0.05
			if _free_zone(cat, half_ext, CAR_CLEAR_M, road_rects, car_pad):
				cars.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(cat.x, GROUND_Y, cat.z)))
				car_colors.append(CAR_COLORS[_rng.randi() % CAR_COLORS.size()])
		if allow_cabinets and cabinets.size() < 2 and _rng.randf() < 0.45:
			var uat := base_pos - across * side * (curb_out + 0.5)
			if _free_zone(uat, Vector2(0.8, 0.8), PROP_CLEAR_M, road_rects, road_pad + 0.2):
				cabinets.append(Transform3D(Basis(Vector3.UP, 0.0 if h else PI * 0.5), Vector3(uat.x, GROUND_Y, uat.z)))
		if allow_fences and fences.size() < 4 and _rng.randf() < 0.45:
			# W07: Align fence bays parallel and flush against lot boundary edges (continuous, never random floating stubs).
			var fat := base_pos + across * side * (curb_out + 1.25)
			var fext := Vector2(1.8, 0.5) if h else Vector2(0.5, 1.8)
			if _free_zone(fat, fext, PROP_CLEAR_M, road_rects, float(sb.sidewalk_width) + 0.25):
				fences.append(Transform3D(Basis(Vector3.UP, 0.0 if h else PI * 0.5), Vector3(fat.x, GROUND_Y, fat.z)))
				# Pair adjacent bay cleanly so fence segments join continuously along the lot edge.
				var along_dir := Vector3.RIGHT if h else Vector3.BACK
				var fat2 := fat + along_dir * 3.55
				if fences.size() < 4 and _free_zone(fat2, fext, PROP_CLEAR_M, road_rects, float(sb.sidewalk_width) + 0.25):
					fences.append(Transform3D(Basis(Vector3.UP, 0.0 if h else PI * 0.5), Vector3(fat2.x, GROUND_Y, fat2.z)))
		if allow_carts and carts.size() < 2 and _rng.randf() < 0.5:
			var hat := base_pos - across * side * (curb_out + 1.8)
			if _free_zone(hat, Vector2(1.2, 0.9), PROP_CLEAR_M, road_rects, road_pad + 0.4):
				carts.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(hat.x, GROUND_Y, hat.z)))
	for cx in [-1, 0, 1]:
		for cz in [-1, 0, 1]:
			var centre := Vector3(cx * grid, 0.0, cz * grid)
			for i in 3:
				var dat := centre + _spread(_inner - 0.7)
				if _free_zone(dat, Vector2(0.4, 0.4), PROP_CLEAR_M, road_rects, 0.3):
					var s: float = _rng.randf_range(0.70, 1.15)
					debris.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)),
							Vector3(dat.x, GROUND_Y, dat.z)))
	# W08: Upgrade B9Cars to real multi-material car_sedan.glb when available (black rubber tires & dark glass!).
	var sedan_mesh: Mesh = null
	var lib_path := "res://scripts/world/glb_asset_library.gd"
	if ResourceLoader.exists(lib_path):
		var lib := load(lib_path) as Script
		if lib != null:
			sedan_mesh = CityStreetProps.fitted_model(lib, &"car_sedan", AABB(Vector3(-2.1, 0.0, -0.95), Vector3(4.2, 1.6, 1.9)))
	if sedan_mesh != null:
		_batch("B9Cars", sedan_mesh, cars, [], null, true)
	else:
		_batch("B9Cars", CAR, cars, car_colors, _pbr_mat("rusted_metal", Color(0.29, 0.31, 0.33), 0.42, 0.46, true), true)
	_batch("B9Cabinets", CABINET, cabinets, [], _pbr_mat("rusted_metal", Color(0.36, 0.38, 0.39), 0.68, 0.48, false), false)
	_batch("B9Fences", FENCE, fences, [], _pbr_mat("rusted_metal", Color(0.30, 0.32, 0.33), 0.72, 0.56, false), false)
	_batch("B9Carts", CART, carts, [], _pbr_mat("plywood", Color(0.42, 0.34, 0.26), 0.86, 0.06, false), false)
	_batch("B9Debris", DEBRIS, debris, [], _pbr_mat("cracked_concrete", Color(0.34, 0.34, 0.32), 0.92, 0.0, false), false)
	set_detail(float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2)))

func _free_zone(at: Vector3, half_ext: Vector2, margin: float, road_rects: Array[Rect2], road_pad: float) -> bool:
	if not _free(at, margin):
		return false
	var footprint := Rect2(Vector2(at.x, at.z) - half_ext, half_ext * 2.0)
	for r: Rect2 in road_rects:
		if footprint.intersects(r.grow(road_pad)):
			return false
	return true

func set_detail(detail: float) -> void:
	for micro_name: String in ["B9Debris"]:
		var m := get_node_or_null(micro_name) as Node3D
		if m != null:
			m.visible = detail >= 2.0


func _pbr_mat(material_set: String, color: Color, roughness: float, metallic: float, tinted: bool = false) -> StandardMaterial3D:
	var mat := _PBR.apply(StandardMaterial3D.new(), material_set)
	mat.albedo_color = color
	if mat.roughness_texture == null:
		mat.roughness = roughness
	mat.metallic = metallic
	mat.vertex_color_use_as_albedo = tinted
	mat.uv1_scale = Vector3.ONE * 0.65
	return mat


func _batch(node_name: String, mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color],
		material: Material, shadows: bool) -> void:
	if xforms.is_empty():
		return
	var street := get_parent().get_parent() as CityStreetProps
	_Physics.clear_posts(xforms, mesh.get_aabb(), street._lamp_local_positions)
	street.ground.seat(xforms, mesh)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.set_meta(&"spots", xforms)
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _road_spot(side: int, out: float, along: float, across: float) -> Vector3:
	match side:
		0: return Vector3(along, 0.0, -out + across)
		1: return Vector3(out + across, 0.0, along)
		2: return Vector3(along, 0.0, out + across)
	return Vector3(-out + across, 0.0, along)


func _spread(half: float) -> Vector3:
	return Vector3(_rng.randf_range(-half, half), 0.0, _rng.randf_range(-half, half))


func _free(at: Vector3, margin: float) -> bool:
	var p := Vector2(at.x, at.z)
	if p.length() < SPAWN_CLEAR_M:
		return false
	for relay: Vector3 in Wave2GameBridge.RELAY_OFFSETS:
		if p.distance_to(Vector2(relay.x, relay.z)) < maxf(margin, 3.2):
			return false
	for q in _clear:
		if p.distance_to(q) < margin:
			return false
	return true
