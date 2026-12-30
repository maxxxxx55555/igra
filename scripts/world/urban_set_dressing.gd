extends Node3D
## Curated street clutter beyond litter and bins: wrecks, pallets, pipes, cabinets, barriers, tyres,
## sacks and dead shrubs. Visual only, seeded, batched by kind, and kept clear of every interaction.

const _Ground := preload("res://scripts/world/physics_props.gd").Ground
const _Parts := preload("res://scripts/art/part_mesh.gd")
const _Casting := preload("res://scripts/art/prop_meshes.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const KEEP_CLEAR_M: float = 1.8
const SILHOUETTES := ["barrier", "shrub"]

# W03/W11: Zero indoor locker cabinets and zero stray pipes/pallets in civic/residential districts.
const KIT := {
	&"suburbs": {"wreck": 0, "pallets": 0, "pipes": 0, "cabinet": 0, "barrier": 2, "tyres": 0, "sacks": 2, "shrub": 12},
	&"residential": {"wreck": 2, "pallets": 0, "pipes": 0, "cabinet": 0, "barrier": 2, "tyres": 0, "sacks": 2, "shrub": 9},
	&"park": {"wreck": 0, "pallets": 0, "pipes": 0, "cabinet": 0, "barrier": 2, "tyres": 0, "sacks": 0, "shrub": 22},
	&"school": {"wreck": 0, "pallets": 0, "pipes": 0, "cabinet": 0, "barrier": 2, "tyres": 0, "sacks": 0, "shrub": 9},
	&"hospital": {"wreck": 1, "pallets": 0, "pipes": 0, "cabinet": 0, "barrier": 3, "tyres": 0, "sacks": 2, "shrub": 6},
	&"gas_station": {"wreck": 2, "pallets": 2, "pipes": 2, "cabinet": 2, "barrier": 3, "tyres": 5, "sacks": 3, "shrub": 3},
	&"police": {"wreck": 2, "pallets": 0, "pipes": 0, "cabinet": 0, "barrier": 5, "tyres": 0, "sacks": 2, "shrub": 6},
	&"warehouses": {"wreck": 3, "pallets": 8, "pipes": 5, "cabinet": 3, "barrier": 4, "tyres": 5, "sacks": 4, "shrub": 0},
	&"industrial": {"wreck": 4, "pallets": 6, "pipes": 8, "cabinet": 4, "barrier": 4, "tyres": 6, "sacks": 4, "shrub": 0},
	&"substation": {"wreck": 1, "pallets": 1, "pipes": 6, "cabinet": 4, "barrier": 4, "tyres": 2, "sacks": 2, "shrub": 0},
	&"power_station": {"wreck": 1, "pallets": 2, "pipes": 6, "cabinet": 4, "barrier": 4, "tyres": 3, "sacks": 2, "shrub": 0},
}

const LOOK := {
	"wreck": [Color(0.14, 0.15, 0.16), "rusted_metal", 1.4],
	"pallets": [Color("#2e2722"), "plywood", 0.9],
	"pipes": [Color(0.20, 0.145, 0.12), "rusted_metal", 1.1],
	"cabinet": [Color("#242c30"), "rusted_metal", 0.75],
	"barrier": [Color("#3a3029"), "plywood", 0.75],
	"tyres": [Color(0.055, 0.055, 0.06), "wet_asphalt", 0.7],
	# Legacy batch key, now weathered hollow masonry.
	"sacks": [Color(0.18, 0.17, 0.15), "cracked_concrete", 0.96],
	"shrub": [Color(0.10, 0.085, 0.07), "dead_grass", 0.8],
}

## The mean sRGB albedo of the PBR sets these props use (cracked_concrete, plywood, rusted_metal: 0.37 to 0.39, measured).
const ALBEDO_SET_MEAN: float = 0.38

# Two one-off tableaux per district. Their bearings follow actual perimeter
# streets, not the nominal 3-by-3 yard lattice or a randomly repeated crate.
const COURTS := {
	&"suburbs": ["picket", "stop"], &"residential": ["court", "shed"],
	&"park": ["arch", "fallen"], &"school": ["goals", "board"],
	&"hospital": ["ambulance", "stretcher"], &"gas_station": ["island", "tyre_shop"],
	&"police": ["roadblock", "radio"], &"warehouses": ["dock", "gantry"],
	&"industrial": ["valves", "drum"], &"substation": ["cage", "isolators"],
	&"power_station": ["turbine", "intake"],
}
const COURT_STATIONS := [
	Vector2(0.27, 0.64), Vector2(0.65, 0.36), Vector2(0.31, 0.59),
	Vector2(0.61, 0.38), Vector2(0.34, 0.71), Vector2(0.73, 0.28),
	Vector2(0.35, 0.68), Vector2(0.76, 0.42), Vector2(0.37, 0.73),
	Vector2(0.57, 0.26), Vector2(0.28, 0.69),
]
const WALK_STOCK := {
	&"park": ["shrub"], &"school": ["shrub"],
	&"suburbs": ["shrub"], &"residential": ["shrub", "sacks"],
	&"hospital": ["shrub"], &"gas_station": ["tyres"],
	&"police": ["shrub", "sacks"], &"warehouses": ["pallets", "tyres"],
	&"industrial": ["pipes", "pallets"], &"substation": ["pipes", "sacks"],
	&"power_station": ["pipes", "tyres"],
}

var _rng := RandomNumberGenerator.new()
var _mesh_cache: Dictionary = {}
var _mat_cache: Dictionary = {}

func build(district_id: StringName, sb: Node, clear: Array[Vector2], grid: float, inner: float) -> void:
	_rng.seed = hash("urban_set_" + String(district_id))
	var kit: Dictionary = KIT.get(district_id, KIT[&"suburbs"])
	var ground := (get_parent().get_parent() as CityStreetProps).ground
	var low: bool = int(SettingsManager.get_setting("graphics_tier", 2)) == 0
	var shadows := get_node_or_null("../../ContactShadows") as MultiMeshInstance3D  # the district's one board, made by StreetProps before this node
	_place_courts(district_id, sb, clear, ground)
	for kind: String in kit:
		var count: int = int(kit[kind])
		if kind in ["pallets", "tyres"] and district_id not in [&"gas_station", &"warehouses", &"industrial"]:
			count = mini(count, 2)
		if count == 0:
			continue
		if low:
			count = maxi(2, roundi(count * 0.78))
		var xforms: Array[Transform3D] = []
		var spots: Array[Vector3] = []
		for i in count:
			var at: Vector3 = _spot(clear, grid, inner)
			if at == Vector3.INF or get_parent().get_parent().is_room_reserved(at):
				continue
			var body := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), at)
			var site := _Ground.Site.YARD if kind in SILHOUETTES else _Ground.Site.DETAIL
			at = ground.furnish(at, body * _mesh(kind).get_aabb(), clear, site)
			if at == Vector3.INF:
				continue
			body.origin = at
			xforms.append(body)
			spots.append(at)
		if xforms.is_empty():
			continue
		_add_batch("Urban_" + kind.capitalize(), kind, xforms)
		if shadows != null:
			shadows.stamp_all(spots, 0.8 if kind in ["wreck", "pipes", "cabinet"] else 0.5)
	_street_clutter(district_id, sb, clear, low, shadows)
	_reface(district_id)
	set_detail(float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2)))

func set_detail(detail: float) -> void:
	var courts := get_node_or_null("StoryCourts")
	if courts != null:
		for piece in courts.get_children():
			if piece is GeometryInstance3D:
				piece.visibility_range_end = 29.0 if detail < 1.0 else 49.0
				# Only a sub-metre stock prop has the shorter range;
				# keep the surrounding gate, stop or machine at full distance.
				if piece is MeshInstance3D and piece.mesh != null and piece.mesh.get_aabb().size.length() < 1.0:
					piece.visibility_range_end = minf(piece.visibility_range_end, 36.0)
				piece.visibility_range_end_margin = 1.4
	# W01: Only non-physical decorative batches hide on Low/Med; solid props stay visible whenever their colliders exist.
	for micro_name: String in ["Urban_Bollards", "Urban_Shrub"]:
		var m := get_node_or_null(micro_name) as Node3D
		if m != null:
			m.visible = detail >= 2.0

## A second, sparser layer on the walk itself: a service cabinet, a stack of pipes, sandbags or a barrier
## every few metres. These keep the camera's foreground readable without touching a route or an interaction.
func _street_clutter(district_id: StringName, sb: Node, clear: Array[Vector2], low: bool, shadows: MultiMeshInstance3D) -> void:
	var kinds: Array = WALK_STOCK[district_id]  # low edge detail only; the occupied lane stays clear
	var ground := (get_parent().get_parent() as CityStreetProps).ground
	var batches: Dictionary = {}
	var places: Dictionary = {}
	var chance: float = 0.42 if low else 0.58
	var spacing := 10.5
	for road: Variant in sb.roads:
		var length: float = float((road as Dictionary).get("length", 0.0))
		var steps: int = maxi(1, int(length / spacing))
		for step in steps:
			if _rng.randf() >= chance:
				continue
			var pos: Vector3 = sb.road_pos_at(road, minf(length, float(step) * spacing + _rng.randf_range(0.0, 3.0)))
			var side: float = -1.0 if _rng.randf() < 0.5 else 1.0
			# W11: Place verge clutter strictly outside the sidewalk (>= 1.4 m unobstructed pedestrian corridor).
			var off: float = (float(sb.road_width) * 0.5 + float(sb.sidewalk_width) + 0.95) * side
			var at: Vector3
			var placement_basis := Basis(Vector3.UP, _rng.randf_range(-0.16, 0.16))
			if String((road as Dictionary).get("dir", "h")) == "h":
				at = pos + Vector3(0.0, 0.06, off)
			else:
				at = pos + Vector3(off, 0.06, 0.0)
				placement_basis = placement_basis.rotated(Vector3.UP, PI * 0.5)
			if _blocked(Vector2(at.x, at.z), clear) or get_parent().get_parent().is_room_reserved(at):
				continue
			var kind: String = kinds[_rng.randi() % kinds.size()]
			var box := Transform3D(placement_basis, at) * _mesh(kind).get_aabb()
			# The five tall deadwood stakes read as a small barricade.
			var site := _Ground.Site.WALK if kind == "shrub" else _Ground.Site.DETAIL
			at = ground.furnish(at, box, clear, site)
			if at == Vector3.INF:
				continue
			if not batches.has(kind):
				batches[kind] = []
				places[kind] = []
			(batches[kind] as Array).append(Transform3D(placement_basis, at))
			(places[kind] as Array).append(at)
	for kind: String in batches:
		var transforms: Array[Transform3D] = []
		transforms.assign(batches[kind])
		_merge_into("Urban_" + kind.capitalize(), kind, transforms)
		if shadows != null:
			var pts: Array[Vector3] = []
			for point: Variant in places[kind]:
				pts.append(point as Vector3)
			shadows.stamp_all(pts, 0.7 if kind in ["wreck", "pipes", "cabinet"] else 0.45)

## The walk clutter uses the same mesh and the same material as the yard
## clutter of the same kind, so both layers live in ONE MultiMesh per kind.
## They used to be two batches - and two draw calls - for every kind the walk
## touched: five extra calls per district for the same handful of props.
func _merge_into(node_name: String, kind: String, xforms: Array[Transform3D]) -> void:
	var mmi := get_node_or_null(node_name) as MultiMeshInstance3D
	if mmi == null or mmi.multimesh == null:
		_add_batch(node_name, kind, xforms)
		return
	var mm := mmi.multimesh
	var start: int = mm.instance_count
	get_parent().get_parent().ground.seat(xforms, mm.mesh, false, kind in SILHOUETTES)
	var yard: Array = mmi.get_meta(&"spots")
	mm.instance_count = start + xforms.size()
	for i in start:
		mm.set_instance_transform(i, yard[i])
	for i in xforms.size():
		mm.set_instance_transform(start + i, xforms[i])
	yard.append_array(xforms)
	if kind in ["sacks", "tyres"]:
		mmi.visibility_range_end = 38.0 + mm.get_aabb().size.length() * 0.5

func _blocked(at: Vector2, clear: Array[Vector2]) -> bool:
	if at.distance_to(Vector2(-8.0, -8.0)) < 3.2:
		return true
	for other in clear:
		if at.distance_to(other) < KEEP_CLEAR_M:
			return true
	return false

func _spot(clear: Array[Vector2], grid: float, inner: float) -> Vector3:
	for attempt in 12:
		var centre := Vector3(_rng.randi_range(-1, 1) * grid, 0.0, _rng.randi_range(-1, 1) * grid)
		var side := _rng.randi_range(0, 3)
		var reach: float = inner - _rng.randf_range(0.6, 1.4)
		var along: float = _rng.randf_range(-inner + 0.7, inner - 0.7)
		var at := Vector3.ZERO
		match side:
			0:
				at = centre + Vector3(along, 0.0, -reach)
			1:
				at = centre + Vector3(reach, 0.0, along)
			2:
				at = centre + Vector3(along, 0.0, reach)
			_:
				at = centre + Vector3(-reach, 0.0, along)
		if _rng.randf() < 0.45:
			at = centre + Vector3(_rng.randf_range(-reach, reach), 0.0, _rng.randf_range(-reach, reach))
		if not _blocked(Vector2(at.x, at.z), clear):
			return Vector3(at.x, 0.06, at.z)
	return Vector3.INF

func _add_batch(node_name: String, kind: String, xforms: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _mesh(kind)
	get_parent().get_parent().ground.seat(xforms, mm.mesh, false, kind in SILHOUETTES)
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.set_meta(&"spots", xforms)
	mmi.multimesh = mm
	mmi.material_override = null if kind == "wreck" else _material(kind)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == "wreck" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if kind in ["sacks", "tyres"]:
		mmi.visibility_range_end = 38.0 + mm.get_aabb().size.length() * 0.5
	add_child(mmi)

# Recut the silhouette, not the placement. Every variant is packed
# inside the donor AABB after seating, so the seeded keepouts, yard
# slots and loose-body population do not drift across rebuilds.
func _reface(district_id: StringName) -> void:
	var keys: Array[String] = []
	match district_id:
		&"suburbs": keys = ["pallets"]
		&"residential": keys = ["cabinet"]
		&"park": keys = ["pallets", "shrub"]
		&"school": keys = ["barrier"]
		&"hospital": keys = ["cabinet"]
		&"gas_station": keys = ["tyres", "cabinet"]
		&"police": keys = ["barrier"]
		&"warehouses": keys = ["pallets"]
		&"industrial": keys = ["pipes"]
		&"substation", &"power_station": keys = ["pipes", "cabinet"]
	for key in keys:
		var batch := get_node_or_null("Urban_" + key.capitalize()) as MultiMeshInstance3D
		if batch == null:
			continue
		var detail := _shape_identity(district_id, key)
		if detail.is_empty():
			continue
		var donor: AABB = batch.multimesh.mesh.get_aabb()
		var props := _Parts.build(detail.parts)
		var raw: AABB = props.get_aabb()
		var size: Vector3 = donor.size * detail.fill
		var fit := Vector3(size.x / raw.size.x, size.y / raw.size.y, size.z / raw.size.z)
		var at := donor.get_center() - raw.get_center() * fit
		at.y = donor.position.y - raw.position.y * fit.y
		var shape := _Parts.build(detail.parts, Transform3D(Basis.from_scale(fit), at))
		batch.multimesh.mesh = shape
		# Capacity and texture signature are unchanged. Only exterior paint
		# inherits this restrained, district-specific tone.
		var material := batch.material_override as StandardMaterial3D
		if material != null:
			material.albedo_color *= detail.get("tint", Color.WHITE)


func _shape_identity(id: StringName, key: String) -> Dictionary:
	var parts: Array = []
	var fill := Vector3.ONE
	var tint := Color.WHITE
	match [id, key]:
		[&"suburbs", "pallets"]:
			parts = [
				_Parts.part(&"box", Vector3(1.0, 0.26, 0.59), Vector3(0, 0.13, 0)),
				_Parts.part(&"box", Vector3(1.12, 0.076, 0.64), Vector3(0, 0.28, 0)),
			]
			for x: float in [-0.39, 0.39]:
				parts.append(_Parts.part(&"box", Vector3(0.065, 0.29, 0.064), Vector3(x, 0.147, 0.305)))
			fill = Vector3(0.94, 0.66, 0.92)
		[&"park", "pallets"]:
			for z: float in [-0.16, 0, 0.16]:
				parts.append(_Parts.part(&"box", Vector3(1.46, 0.080, 0.13), Vector3(0, 0.43, z)))
			for x: float in [-0.61, 0.61]:
				parts.append(_Parts.part(&"box", Vector3(0.11, 0.42, 0.36), Vector3(x, 0.21, 0)))
				parts.append(_Parts.part(&"box", Vector3(0.07, 0.39, 0.065), Vector3(x, 0.62, -0.21), Vector3(-11, 0, 0)))
			for y: float in [0.60, 0.77]:
				parts.append(_Parts.part(&"box", Vector3(1.43, 0.10, 0.064), Vector3(0, y, -0.24), Vector3(-11, 0, 0)))
			tint = Color(1.0, 0.90, 0.79)
		[&"park", "shrub"]:
			for i in 7:
				var a := float(i) * 137.5
				var tip := 0.46 + float(i % 3) * 0.12
				var az := deg_to_rad(a)
				parts.append(_Parts.part(&"cyl", Vector3(0.022, tip, 0.037), Vector3(cos(az) * 0.115, tip * 0.44, sin(az) * 0.115), Vector3(17 + (i % 3) * 9, a, 0)))
			fill = Vector3(0.99, 0.76, 0.99)
			tint = Color(0.82, 0.90, 0.76)
		[&"school", "barrier"]:
			for x: float in [-0.91, 0.91]:
				parts.append(_Parts.part(&"box", Vector3(0.14, 1.21, 0.13), Vector3(x, 0.61, 0)))
			for i in 11:
				var h := 0.82 + 0.02 * (i % 4)
				parts.append(_Parts.part(&"box", Vector3(0.058, h, 0.05), Vector3((i - 5) * 0.161, 0.61, 0)))
			for y: float in [0.31, 0.91]:
				parts.append(_Parts.part(&"box", Vector3(1.89, 0.073, 0.063), Vector3(0, y, 0)))
			fill = Vector3(0.99, 0.74, 0.82)
		[&"police", "barrier"]:
			parts = [
				_Parts.part(&"box", Vector3(1.94, 0.23, 0.52), Vector3(0, 0.115, 0)),
				_Parts.part(&"box", Vector3(1.89, 0.33, 0.33), Vector3(0, 0.39, 0)),
				_Parts.part(&"box", Vector3(1.87, 0.048, 0.36), Vector3(0, 0.58, 0)),
			]
			for x: float in [-0.65, 0.65]:
				parts.append(_Parts.part(&"box", Vector3(0.23, 0.18, 0.065), Vector3(x, 0.09, 0.27)))
			fill = Vector3(1.0, 0.56, 1.0)
			tint = Color(0.72, 0.85, 0.86)
		[&"gas_station", "tyres"]:
			for i in 3:
				parts.append(_Parts.part(&"tyre", Vector3(0.25, 0.43, 0), Vector3(0.028 * (i % 2), 0.10 + 0.163 * i, -0.024 * (i % 2))))
			tint = Color(0.96, 0.89, 0.85)
		[&"warehouses", "pallets"]:
			for y: float in [0.045, 0.53]:
				for z: float in [-0.30, -0.10, 0.10, 0.30]:
					parts.append(_Parts.part(&"box", Vector3(1.23, 0.071, 0.16), Vector3(0, y, z)))
			for x: float in [-0.55, 0.55]:
				for z: float in [-0.31, 0.31]:
					parts.append(_Parts.part(&"box", Vector3(0.09, 0.54, 0.09), Vector3(x, 0.27, z)))
			parts.append(_Parts.part(&"box", Vector3(0.53, 0.28, 0.58), Vector3(-0.24, 0.22, 0)))
			fill = Vector3(0.99, 0.92, 0.97)
		[&"industrial", "pipes"]:
			for y: float in [0.21, 0.55]:
				for z: float in [-0.19, 0.19]:
					parts.append(_Parts.part(&"cyl", Vector3(0.123, 2.35, 0.123), Vector3(0, y, z), Vector3(0, 0, 90)))
					for x: float in [-0.97, 0.97]:
						parts.append(_Parts.part(&"cyl", Vector3(0.17, 0.09, 0.17), Vector3(x, y, z), Vector3(0, 0, 90)))
			for x: float in [-0.73, 0.73]:
				parts.append(_Parts.part(&"box", Vector3(0.15, 0.14, 0.82), Vector3(x, 0.07, 0)))
		[&"substation", "pipes"], [&"power_station", "pipes"]:
			var count := 2 if id == &"substation" else 3
			for i in count:
				var x := -0.66 + i * 0.67
				parts.append(_Parts.part(&"cyl", Vector3(0.25, 0.27, 0.25), Vector3(x, 0.28, 0), Vector3(0, 0, 90)))
				for side: float in [-1, 1]:
					parts.append(_Parts.part(&"cyl", Vector3(0.35, 0.065, 0.35), Vector3(x + side * 0.15, 0.35, 0), Vector3(0, 0, 90)))
			tint = Color(0.87, 0.89, 0.82)
		_:
			# Locker/first-aid cabinet, fuel drum or switchgear door.
			if key == "cabinet":
				fill = Vector3(0.94, 0.90, 0.94)
				if id == &"gas_station":
					for h: float in [0.05, 0.25, 0.73, 0.96]:
						parts.append(_Parts.part(&"cyl", Vector3(0.27, 0.052, 0.27), Vector3(0, h, 0)))
					parts.append(_Parts.part(&"cyl", Vector3(0.25, 0.95, 0.25), Vector3(0, 0.5, 0)))
					fill.y = 0.66
					tint = Color(1.0, 0.81, 0.64)
				else:
					parts.append(_Parts.part(&"box", Vector3(0.93, 1.40, 0.55), Vector3(0, 0.70, 0)))
					for x: float in [-0.23, 0.23]:
						parts.append(_Parts.part(&"box", Vector3(0.42, 1.28, 0.056), Vector3(x, 0.71, 0.29)))
						parts.append(_Parts.part(&"box", Vector3(0.053, 0.162, 0.048), Vector3(x + 0.13, 0.69, 0.34)))
					if id in [&"power_station", &"substation"]:
						for y: float in [0.26, 0.38, 0.50, 1.12]:
							parts.append(_Parts.part(&"box", Vector3(0.75, 0.05, 0.055), Vector3(0, y, 0.34)))
					if id == &"hospital":
						tint = Color(0.95, 1.17, 1.0)
	return {"parts": parts, "fill": fill, "tint": tint} if not parts.is_empty() else {}


func _material(kind: String) -> StandardMaterial3D:
	if _mat_cache.has(kind):
		return _mat_cache[kind]
	var look: Array = LOOK[kind]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = look[0]
	mat.roughness = 0.88
	mat.metallic = 0.08 if String(look[1]) == "rusted_metal" else 0.0
	mat = _PBR.apply(mat, String(look[1]))
	if mat.albedo_texture != null:
		# PbrSets.apply resets the tint to white, and the set's albedo drew the sacks as cream blobs and the pallets bright
		# (the owner's final rules name both): a tint over the texture keeps the look's colour as its mean
		var tint: Color = look[0]
		mat.albedo_color = Color(minf(tint.r / ALBEDO_SET_MEAN, 1.0), minf(tint.g / ALBEDO_SET_MEAN, 1.0), minf(tint.b / ALBEDO_SET_MEAN, 1.0))
		if kind != "shrub":
			mat.roughness = 0.84  # a film of rain over the set's own pores
	_mat_cache[kind] = mat
	return mat

func _mesh(kind: String) -> ArrayMesh:
	if _mesh_cache.has(kind):
		return _mesh_cache[kind]
	var p: Array = []
	match kind:
		"wreck":
			# W08: Replace legacy uniform-rust box-cylinder wreck with stripped weathered SovietVehicles sedan.
			var vlib := preload("res://scripts/art/soviet_vehicles.gd")
			var wmesh: ArrayMesh = vlib.build_mesh(vlib.Variant.SEDAN, absi(hash(String(name))) % vlib.PAINT_PALETTE.size())
			_mesh_cache[kind] = wmesh
			return wmesh
		"pallets":
			for i in 3:
				for slat in 4:
					var lip := 0.09 if i == 2 and slat == 0 else 0.0
					p.append(_Parts.part(&"box", Vector3(1.2 - lip, 0.07, 0.16),
						Vector3(lip, 0.12 + i * 0.16, -0.30 + slat * 0.20)))
				for x in [-0.5, 0.5]:
					p.append(_Parts.part(&"box", Vector3(0.1, 0.09, 0.74), Vector3(x, 0.045 + i * 0.16, 0)))
		"pipes":
			for z in [-0.24, 0.0, 0.24]:
				p.append(_Parts.part(&"cyl", Vector3(0.12, 2.4, 0.12), Vector3(0, 0.24, z), Vector3(0, 0, 90)))
			p.append(_Parts.part(&"cyl", Vector3(0.12, 2.4, 0.12), Vector3(0, 0.445, 0.12), Vector3(0, 0, 90)))
			for x in [-0.78, 0.78]:
				p.append(_Parts.part(&"box", Vector3(0.18, 0.12, 0.86), Vector3(x, 0.06, 0)))
		"cabinet":
			p = [
				_Parts.part(&"box", Vector3(0.9, 1.5, 0.45), Vector3(0, 0.78, 0)),
				_Parts.part(&"box", Vector3(0.78, 1.24, 0.03), Vector3(0, 0.80, 0.24)),
				_Parts.part(&"box", Vector3(0.08, 0.16, 0.05), Vector3(0.32, 0.82, 0.27)),
				_Parts.part(&"cyl", Vector3(0.045, 1.1, 0.045), Vector3(-0.38, 1.28, -0.18)),
			]
			# A rusted drain abuts the cabinet plinth; its slots catch grazing light.
			for slot in 6:
				p.append(_Parts.part(&"box", Vector3(0.035, 0.03, 0.34), Vector3(-0.22 + slot * 0.09, 0.02, 0.49)))
			for i in 5:
				p.append(_Parts.part(&"box", Vector3(0.46, 0.035, 0.03), Vector3(0, 1.22 - i * 0.06, 0.26)))
			for x in [-0.32, 0.32]:
				p.append(_Parts.part(&"box", Vector3(0.12, 0.10, 0.12), Vector3(x, 0.05, 0)))
		"barrier":
			for x in [-0.95, 0.95]:
				p.append(_Parts.part(&"box", Vector3(0.09, 1.48, 0.09), Vector3(x, 0.74, 0)))
				p.append(_Parts.part(&"box", Vector3(0.18, 0.10, 0.42), Vector3(x, 0.05, 0)))
			for y in [0.24, 0.78, 1.34]:
				p.append(_Parts.part(&"box", Vector3(1.94, 0.06, 0.05), Vector3(0, y, 0)))
			for k in range(-4, 5):
				p.append(_Parts.part(&"box", Vector3(0.032, 1.32, 0.032), Vector3(float(k) * 0.21, 0.72, 0)))
		"tyres":
			for i in 3:
				p.append(_Parts.part(&"tyre", Vector3(0.24, 0.42, 0), Vector3(0, 0.09 + i * 0.16, 0)))
		"sacks":
			# Two courses, staggered open cores and a loose chip.
			for block in [Vector3(-0.31, 0.105, 0), Vector3(0.31, 0.105, 0.015), Vector3(0.04, 0.315, 0.03)]:
				for z in [-0.133, 0.133]:
					p.append(_Parts.part(&"box", Vector3(0.60, 0.21, 0.054), block + Vector3(0, 0, z)))
				for x in [-0.265, 0.0, 0.265]:
					p.append(_Parts.part(&"box", Vector3(0.07, 0.21, 0.214), block + Vector3(x, 0, 0)))
			# Chipped kerbstones and loose spalls share the concrete batch.
			p.append(_Parts.part(&"box", Vector3(0.64, 0.14, 0.19), Vector3(-0.36, 0.07, 0.42), Vector3(0, 8, 3)))
			p.append(_Parts.part(&"box", Vector3(0.18, 0.06, 0.12), Vector3(0.16, 0.03, 0.46), Vector3(0, -19, 0)))
		"shrub":
			# Low irregular winter bramble twig cluster grounded tight to earth (zero bowling-pin V-sticks).
			for i in 7:
				var angle: float = float(i) / 7.0 * TAU + sin(float(i) * 2.3) * 0.28
				var tilt: float = 34.0 + float(i % 3) * 14.0
				var reach: float = 0.10 + float(i % 2) * 0.07
				var h_twig: float = 0.38 + float(i % 3) * 0.10
				p.append(_Parts.part(&"cyl", Vector3(0.011, h_twig, 0.020),
					Vector3(cos(angle) * reach, h_twig * 0.36, sin(angle) * reach), Vector3(tilt, rad_to_deg(angle), 0)))
				if i % 2 == 0:
					p.append(_Parts.part(&"cyl", Vector3(0.008, h_twig * 0.62, 0.014),
						Vector3(cos(angle + 0.55) * (reach + 0.10), h_twig * 0.46, sin(angle + 0.55) * (reach + 0.10)),
						Vector3(tilt + 18.0, rad_to_deg(angle + 0.7), 0)))
			p.append(_Parts.part(&"cyl", Vector3(0.016, 0.26, 0.026), Vector3(0, 0.12, 0)))
	var built := _Parts.build(p)
	_mesh_cache[kind] = built
	return built


# One drawing pass for the joined sections in a workyard, not one per plank.
# Only authored load-bearing pieces receive matching collision. A walked-in
# shelter is open at the front; the imported hero retains its original PBRs.
class _CourtKit:
	const METAL := Color("#677673")
	const TIMBER := Color("#7f725f")
	const STONE := Color("#8d8d86")
	const PAINT := Color("#6b7d74")
	const OXIDE := Color("#7f5f4e")
	var parts: Array = []
	var colliders: Array = []
	var hero: StringName = &""
	var slot := AABB()

	func board(at: Vector3, size: Vector3, pigment := METAL, rot := Vector3.ZERO, solid := false) -> void:
		parts.append([&"box", size, at, rot, 0, pigment])
		if solid:
			colliders.append([size, at, rot])

	func pipe(at: Vector3, radius: float, length: float, rot := Vector3.ZERO, pigment := METAL) -> void:
		parts.append([&"cyl", Vector3(radius, length, radius), at, rot, 0, pigment])

	func ring(at: Vector3, inner: float, outer: float, rot := Vector3.ZERO, pigment := METAL) -> void:
		parts.append([&"tor", Vector3(inner, outer, 0), at, rot, 0, pigment])

	func brace(start: Vector3, end: Vector3, width: float, pigment := METAL) -> void:
		var d := end - start
		var r := Basis(Quaternion(Vector3.UP, d.normalized())).get_euler() * (180.0 / PI)
		board((end + start) * 0.5, Vector3(width, d.length(), width * 0.8), pigment, r)

	func stock(key: StringName, xz: Vector2, span: Vector3, bottom := 0.0) -> void:
		hero = key
		slot = AABB(Vector3(xz.x - span.x * 0.5, bottom, xz.y - span.z * 0.5), span)


func _place_courts(id: StringName, streets: Node, clear: Array[Vector2], ground: _Ground) -> void:
	if streets.roads.size() < 4:
		return
	var di := DistrictSceneFactory.DISTRICTS.find(id)
	if di < 0:
		return
	var cluster := Node3D.new()
	cluster.name = "StoryCourts"
	add_child(cluster)
	var brush := StandardMaterial3D.new()
	brush.vertex_color_use_as_albedo = true
	brush.vertex_color_is_srgb = true
	_PBR.apply(brush, "rusted_metal")
	brush.metallic = 0.12
	brush.roughness = 0.80  # the joinery has stood in the rain as long as the road has
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(id))
	for j in 2:
		var kind: String = COURTS[id][j]
		var kit := _court_kit(kind)
		var mesh := _Casting.fabricate(kit.parts)
		var box := mesh.get_aabb()
		if kit.hero != &"":
			box = box.merge(kit.slot)
		var pose := Transform3D.IDENTITY
		var placed := false
		# Search the surveyed verges in a stable order. Reject roads,
		# room plots and interaction keepouts before creating any node.
		for trial in 8:
			var bearing := posmod(di + j * 2 + trial, 4)
			var road: Dictionary = streets.roads[bearing]
			var yaw: float = [PI, -PI * 0.5, 0.0, PI * 0.5][bearing]
			var axes := Basis(Vector3.UP, yaw)
			for step in 25:
				var offset := float(ceili(step * 0.5)) * (1.0 if step % 2 else -1.0) * 4.1
				var metres := clampf(float(road.length) * COURT_STATIONS[di][j] + offset, 8.0, float(road.length) - 8.0)
				var at: Vector3 = streets.road_pos_at(road, metres)
				at -= axes.z * (float(streets.road_width) * 0.5 + float(streets.sidewalk_width) + box.end.z + 0.83 + (4.2 if trial >= 4 else 0.0))
				at.y = ground.height(at)
				pose = Transform3D(axes, at)
				var world_box := pose * box
				var footprint := Rect2(world_box.position.x, world_box.position.z, world_box.size.x, world_box.size.z)
				if not Rect2(-half + Vector2.ONE, half * 2.0 - Vector2.ONE * 2.0).encloses(footprint):
					continue
				if not ground._fits(footprint, Vector2(at.x, at.z), clear, _Ground.Site.YARD):
					continue
				var flush := true
				for edge: Vector2 in [footprint.position, footprint.end, Vector2(footprint.end.x, footprint.position.y), Vector2(footprint.position.x, footprint.end.y)]:
					if absf(ground.height(Vector3(edge.x, 0, edge.y)) - at.y) > 0.001:
						flush = false
						break
				if flush:
					ground.protect(world_box)
					placed = true
					break
			if placed:
				break
		if not placed:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		var model := MultiMeshInstance3D.new()
		model.name = "Urban_Court_" + kind
		model.transform = pose
		model.set_meta(&"spots", [Transform3D.IDENTITY])
		model.multimesh = mm
		model.material_override = brush
		model.layers |= ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER | ShadowAndRestorationRig.MOON_RECEIVER_LAYER
		model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cluster.add_child(model)
		var solids := StaticBody3D.new()
		solids.name = "Supports_" + kind
		solids.transform = pose
		solids.collision_layer = 1
		solids.collision_mask = 0
		for proxy: Array in kit.colliders:
			var shape := CollisionShape3D.new()
			var block := BoxShape3D.new()
			block.size = proxy[0]
			shape.shape = block
			shape.position = proxy[1]
			shape.rotation_degrees = proxy[2]
			solids.add_child(shape)
		if solids.get_child_count() > 0:
			cluster.add_child(solids)
		else:
			solids.free()
		if kit.hero != &"":
			var shared := CityStreetProps.fitted_model(GlbAssetLibrary, kit.hero, kit.slot)
			if shared != null:
				var original := MeshInstance3D.new()
				original.name = "Stock_" + kind
				original.transform = pose
				original.mesh = batch_stock_surfaces(shared)
				if kit.hero == &"trash_bin":
					original.mesh = cast_iron(original.mesh)
				original.layers = model.layers
				original.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				cluster.add_child(original)


static var _stock_mat_props: Array[StringName] = []
const _BATCHED_META := &"_tls_batched_stock_mesh"


## A street bin is cast iron, black with rain. The scan it comes from is a sandy galvanised can that glows beige under any
## lamp: only its ribs, its dents and the shape of its rust are kept, bitten into the iron maps.
const IRON := Color("#1b2024")
const IRON_ROUGHNESS: float = 0.78
const _IRON_MAP_ROUGHNESS: float = 0.52  # the mean of the map: rust stays dry around the smooth, rained-on patches
const _IRON_OVER_MAP := Color(0.63, 0.69, 0.83)  # laid over the olive of the bare map it comes out a shade under IRON
const _IRON_OVER_SCAN := Color(0.98, 1.13, 1.40)  # the same where the scan has darkened the map by a third
const _IRON_META := &"_tls_cast_iron"

static func iron_finish(scan: StandardMaterial3D = null) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = "CastIron"
	mat.albedo_texture = preload("res://assets/textures/menu_canon_pbr/menu_iron_albedo.webp")
	mat.albedo_color = _IRON_OVER_MAP
	mat.normal_enabled = true
	mat.normal_texture = preload("res://assets/textures/menu_canon_pbr/menu_iron_normal.webp")
	mat.roughness_texture = preload("res://assets/textures/menu_canon_pbr/menu_iron_roughness.webp")
	mat.roughness = IRON_ROUGHNESS / _IRON_MAP_ROUGHNESS
	mat.metallic = 0.35
	mat.metallic_specular = 0.20  # a torch held at the eye comes straight back: at the default its sheen greys the iron out
	if scan != null:
		mat.albedo_color = _IRON_OVER_SCAN
		mat.normal_scale = 1.4
		mat.uv1_scale = Vector3(0.5, 0.5, 1.0)  # the fine seams of the map become the broad hoops of a casting
		mat.detail_enabled = true
		mat.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
		mat.detail_mask = mat.roughness_texture
		mat.detail_albedo = scan.albedo_texture
		mat.detail_normal = scan.normal_texture
		mat.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	return mat


## The mesh of a scanned bin in that iron: the scan's own UVs double as the second set, on which its relief stays.
static func cast_iron(source: Mesh) -> Mesh:
	var scan := source as ArrayMesh
	if scan == null:
		return source
	if scan.has_meta(_IRON_META):
		return scan.get_meta(_IRON_META) as Mesh
	var iron := ArrayMesh.new()
	for index in scan.get_surface_count():
		var skin := scan.surface_get_material(index) as StandardMaterial3D
		var data := scan.surface_get_arrays(index)
		if skin == null or skin.normal_texture == null or data[Mesh.ARRAY_TEX_UV] == null or scan.surface_get_primitive_type(index) != Mesh.PRIMITIVE_TRIANGLES:
			return source
		data[Mesh.ARRAY_TEX_UV2] = (data[Mesh.ARRAY_TEX_UV] as PackedVector2Array).duplicate()
		iron.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		iron.surface_set_material(index, iron_finish(skin))
	scan.set_meta(_IRON_META, iron)
	return iron


# Fitted static GLBs retain one material clone per scanned part. Rejoin only
# triangle surfaces with identical opaque render state and vertex layout.
# The resulting mesh keeps the same local coordinates, UVs and colliders.
static func batch_stock_surfaces(source: Mesh) -> Mesh:
	if source == null:
		return source
	if source.has_meta(_BATCHED_META):
		var cached: Variant = source.get_meta(_BATCHED_META)
		return cached as Mesh if cached is Mesh else source
	var mesh := source as ArrayMesh
	if mesh == null or mesh.get_surface_count() < 2 or mesh.get_blend_shape_count() > 0:
		source.set_meta(_BATCHED_META, false)
		return source
	var groups: Array[Dictionary] = []
	for index in mesh.get_surface_count():
		var mat := mesh.surface_get_material(index) as StandardMaterial3D
		if mat == null or mesh.surface_get_primitive_type(index) != Mesh.PRIMITIVE_TRIANGLES:
			source.set_meta(_BATCHED_META, false)
			return source
		if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.next_pass != null:
			source.set_meta(_BATCHED_META, false)
			return source
		if _stock_mat_props.is_empty():
			for prop in mat.get_property_list():
				var prop_name: StringName = prop.name
				if (int(prop.usage) & PROPERTY_USAGE_STORAGE) != 0 and not String(prop_name).begins_with("resource_"):
					_stock_mat_props.append(prop_name)
		var props: Dictionary = {}
		for key: StringName in _stock_mat_props:
			props[key] = mat.get(key)
		var layout := mesh.surface_get_format(index)
		var match_group: Dictionary = {}
		for group in groups:
			if group.layout == layout and group.props == props:
				match_group = group
				break
		if match_group.is_empty():
			match_group = {"props": props, "layout": layout, "material": mat, "indices": []}
			groups.append(match_group)
		match_group.indices.append(index)
	if groups.size() == mesh.get_surface_count():
		source.set_meta(_BATCHED_META, false)
		return source
	var packed := ArrayMesh.new()
	for group in groups:
		var st := SurfaceTool.new()
		for index: int in group.indices:
			st.append_from(mesh, index, Transform3D.IDENTITY)
		st.set_material(group.material)
		st.commit(packed)
	source.set_meta(_BATCHED_META, packed)
	return packed


func _court_kit(kind: String) -> _CourtKit:
	var k := _CourtKit.new()
	var iron := _CourtKit.METAL
	var wood := _CourtKit.TIMBER
	var concrete := _CourtKit.STONE
	var paint := _CourtKit.PAINT
	var rust := _CourtKit.OXIDE
	match kind:
		"picket", "court":
			# Gate leaves are offset so the gap is visible from the street.
			for span: float in [-1.20, 1.53]:
				for h: float in [0.27, 0.73]:
					k.board(Vector3(span, h, -0.60), Vector3(1.89, 0.10, 0.064), wood)
				for j in 8:
					var x := span + (j - 3.5) * 0.243
					var height := 0.99 + (j % 3) * 0.045
					k.board(Vector3(x, height * 0.5, -0.54), Vector3(0.126, height, 0.045), paint, Vector3.ZERO, true)
					k.board(Vector3(x, height, -0.54), Vector3(0.094, 0.094, 0.046), paint, Vector3(0, 0, 45))
				k.brace(Vector3(span - 0.85, 0.21, -0.66), Vector3(span + 0.85, 0.83, -0.66), 0.074, wood)
			if kind == "court":
				k.stock(&"bench_wood", Vector2(-0.8, 0.66), Vector3(1.8, 0.91, 0.83))
			else:
				k.stock(&"trash_bin", Vector2(1.63, 0.43), Vector3(0.62, 0.89, 0.62))
		"stop", "ambulance", "shed":
			var breadth := 2.22 if kind == "ambulance" else 1.72
			for x: float in [-breadth, breadth]:
				for z: float in [-0.91, 0.68]:
					k.board(Vector3(x, 1.19, z), Vector3(0.11, 2.38, 0.13), iron, Vector3.ZERO, true)
					k.board(Vector3(x, 0.07, z), Vector3(0.27, 0.14, 0.26), concrete)
				k.brace(Vector3(x, 1.75, -0.89), Vector3(x, 2.32, -0.26), 0.076)
			k.board(Vector3(0, 2.43, -0.08), Vector3(2 * breadth + 0.52, 0.11, 2.40), paint, Vector3(-4, 0, 0), true)
			k.board(Vector3(0, 2.47, 1.08), Vector3(2 * breadth + 0.54, 0.13, 0.075), rust)
			if kind == "shed":
				for slat in 11:
					k.board(Vector3(-1.51 + slat * 0.30, 1.13, -0.92), Vector3(0.28, 2.25, 0.07), wood, Vector3.ZERO, true)
				k.brace(Vector3(-1.44, 0.27, -0.85), Vector3(1.44, 1.95, -0.85), 0.11, rust)
				k.stock(&"barrel_metal", Vector2(1.17, 0.14), Vector3(0.65, 0.91, 0.65))
			elif kind == "stop":
				for h: float in [0.64, 1.12, 1.61]:
					k.board(Vector3(0, h, -0.89), Vector3(2 * breadth, 0.21, 0.071), paint, Vector3.ZERO, true)
				k.stock(&"bench_wood", Vector2(-0.08, -0.26), Vector3(1.86, 0.97, 0.76))
			else:
				k.board(Vector3(-1.76, 1.46, -0.92), Vector3(0.67, 0.79, 0.12), concrete)
				k.board(Vector3(-1.76, 1.46, -0.83), Vector3(0.37, 0.095, 0.05), rust)
				k.board(Vector3(-1.76, 1.46, -0.80), Vector3(0.095, 0.37, 0.046), rust)
		"arch", "goals", "board":
			var reach := 1.62
			for x: float in [-reach, reach]:
				k.board(Vector3(x, 1.10, 0), Vector3(0.13, 2.2, 0.13), iron, Vector3.ZERO, true)
				k.board(Vector3(x, 0.07, 0), Vector3(0.34, 0.14, 0.37), concrete)
			if kind == "arch":
				for j in 10:
					var a := j * PI / 10.0
					var b := (j + 1) * PI / 10.0
					k.brace(Vector3(reach * cos(a), 2.2 + 0.71 * sin(a), 0), Vector3(reach * cos(b), 2.2 + 0.71 * sin(b), 0), 0.11, paint)
					if j % 2 == 1:
						k.ring(Vector3(reach * 0.90 * cos(a), 2.2 + 0.53 * sin(a), 0), 0.075, 0.13, Vector3(90, 0, 0), rust)
			elif kind == "goals":
				k.board(Vector3(0, 2.20, 0), Vector3(3.36, 0.11, 0.11), paint, Vector3.ZERO, true)
				for x: float in [-reach, reach]:
					k.brace(Vector3(x, 2.17, -0.01), Vector3(x, 0.07, -1.13), 0.077)
				k.board(Vector3(0, 0.044, -1.13), Vector3(3.32, 0.087, 0.085), iron)
				for j in 5:
					k.brace(Vector3((j - 2) * 0.51, 2.16, -0.06), Vector3((j - 2) * 0.50 - 0.03, 0.17 + (j % 3) * 0.19, -0.89), 0.027, concrete)
			else:
				k.board(Vector3(0, 1.51, 0), Vector3(3.26, 1.20, 0.13), wood, Vector3.ZERO, true)
				k.board(Vector3(0, 2.16, 0.025), Vector3(3.52, 0.099, 0.35), rust, Vector3(-5, 0, 0))
				for i in 4:
					k.board(Vector3(-1.02 + i * 0.59, 1.54 + 0.072 * (i % 2), 0.076), Vector3(0.38, 0.53, 0.016), concrete.lerp(wood, i * 0.12), Vector3(0, 0, (i % 3 - 1) * 4))
		"fallen":
			for x: float in [-0.85, 0.80]:
				k.board(Vector3(x, 0.24, -0.07), Vector3(0.105, 0.48, 0.58), iron, Vector3.ZERO, true)
			for j in 3:
				k.board(Vector3(-0.17 + (0.14 if j == 0 else 0.0), 0.50, -0.24 + j * 0.18), Vector3(1.91 - j * 0.09, 0.076, 0.15), wood, Vector3(0, j - 1, 0), true)
			k.board(Vector3(0.39, 0.038, 0.75), Vector3(1.84, 0.076, 0.16), wood, Vector3(0, -17, 0))
			k.brace(Vector3(-0.85, 0.42, -0.27), Vector3(-0.85, 0.91, -0.39), 0.070)
			k.stock(&"trash_bin", Vector2(-1.45, -0.24), Vector3(0.54, 0.92, 0.54))
		"stretcher":
			for x: float in [-0.36, 0.36]:
				for z: float in [-0.70, 0.70]:
					k.ring(Vector3(x, 0.105, z), 0.045, 0.105, Vector3(0, 0, 90), iron)
					k.brace(Vector3(x, 0.13, z), Vector3(x, 0.74, z * 0.72), 0.05)
				k.brace(Vector3(x, 0.25, -0.67), Vector3(x, 0.68, 0.67), 0.043)
			k.board(Vector3(0, 0.75, 0), Vector3(0.80, 0.086, 1.85), paint, Vector3.ZERO, true)
			k.board(Vector3(0, 0.846, -0.63), Vector3(0.72, 0.083, 0.48), concrete, Vector3(9, 0, 0))
			for z: float in [-0.95, 0.95]:
				k.pipe(Vector3(0, 0.79, z), 0.024, 0.80, Vector3(0, 0, 90))
		"island", "roadblock":
			for i in 3:
				var x := (i - 1) * 1.37
				if kind == "island":
					k.board(Vector3(x, 0.069, 0), Vector3(0.38, 0.138, 0.44), concrete, Vector3.ZERO, true)
					k.pipe(Vector3(x, 0.48, 0), 0.083, 0.84, Vector3.ZERO, paint)
					k.pipe(Vector3(x, 0.70, 0), 0.087, 0.09, Vector3.ZERO, wood)
				else:
					k.board(Vector3(x, 0.13, 0), Vector3(1.09, 0.26, 0.67), concrete, Vector3.ZERO, true)
					k.board(Vector3(x, 0.41, 0), Vector3(1.03, 0.32, 0.37), concrete, Vector3.ZERO, true)
					k.board(Vector3(x + 0.11, 0.43, 0.19), Vector3(0.26, 0.17, 0.022), paint, Vector3(0, 0, 22))
			if kind == "island":
				k.stock(&"barrel_metal", Vector2(1.21, -0.71), Vector3(0.60, 0.90, 0.60))
		"tyre_shop", "drum":
			for x: float in [-0.60, 0.60]:
				k.board(Vector3(x, 0.09, 0), Vector3(0.24, 0.18, 1.22), wood)
				k.brace(Vector3(x, 0.14, -0.48), Vector3(x, 0.67, 0), 0.12, iron)
				k.brace(Vector3(x, 0.14, 0.48), Vector3(x, 0.67, 0), 0.12, iron)
			if kind == "tyre_shop":
				for j in 4:
					k.ring(Vector3((j - 1.5) * 0.31, 0.56, 0), 0.25, 0.44, Vector3(0, 0, 90), iron)
			else:
				k.pipe(Vector3(0, 0.66, 0), 0.33, 1.04, Vector3(0, 0, 90), rust)
				for x: float in [-0.50, 0.50]:
					k.pipe(Vector3(x, 0.66, 0), 0.59, 0.084, Vector3(0, 0, 90), wood)
				for j in 9:
					k.ring(Vector3((j - 4) * 0.095, 0.66, 0), 0.32, 0.38, Vector3(0, 0, 90), iron)
		"radio":
			k.board(Vector3(0, 0.13, 0), Vector3(0.86, 0.26, 0.78), concrete, Vector3.ZERO, true)
			k.pipe(Vector3(0, 1.92, 0), 0.075, 3.50)
			for y: float in [2.65, 3.22, 3.54]:
				k.pipe(Vector3(0, y, 0), 0.034, 1.19 - (y - 2.6) * 0.54, Vector3(0, 0, 90))
			for x: float in [-0.47, 0.47]:
				k.brace(Vector3(x, 0.18, 0), Vector3(0, 1.59, 0), 0.057, rust)
			k.board(Vector3(0.53, 0.53, 0), Vector3(0.49, 1.06, 0.36), paint, Vector3.ZERO, true)
		"dock", "gantry":
			for x: float in [-1.55, 1.55]:
				for z: float in [-0.63, 0.63]:
					k.board(Vector3(x, 0.24, z), Vector3(0.24, 0.48, 0.25), concrete, Vector3.ZERO, true)
			for j in 8:
				k.board(Vector3(0, 0.54, (j - 3.5) * 0.218), Vector3(3.51 - (0.18 if j == 0 else 0.0), 0.12, 0.20), wood, Vector3.ZERO, true)
			if kind == "gantry":
				for x: float in [-1.48, 1.48]:
					k.board(Vector3(x, 1.54, -0.58), Vector3(0.20, 3.08, 0.26), iron, Vector3.ZERO, true)
					k.brace(Vector3(x, 2.30, -0.57), Vector3(x * 0.52, 3.07, -0.57), 0.12)
				k.board(Vector3(0, 3.11, -0.58), Vector3(3.64, 0.19, 0.34), iron)
				k.ring(Vector3(0.42, 2.87, -0.58), 0.12, 0.19, Vector3(90, 0, 0), rust)
			k.stock(&"crate_wood", Vector2(-0.86, -0.23), Vector3(0.95, 0.88, 0.84), 0.60)
		"valves":
			for x: float in [-1.28, 1.28]:
				k.board(Vector3(x, 0.13, 0), Vector3(0.35, 0.26, 1.16), concrete, Vector3.ZERO, true)
			for z: float in [-0.32, 0.32]:
				k.pipe(Vector3(0, 0.49, z), 0.23, 3.18, Vector3(0, 0, 90), rust)
				for x: float in [-1.29, 0.68, 1.29]:
					k.pipe(Vector3(x, 0.49, z), 0.28, 0.092, Vector3(0, 0, 90), iron)
			for x: float in [-0.67, 0.66]:
				k.pipe(Vector3(x, 0.87, 0.32), 0.057, 0.38)
				k.ring(Vector3(x, 1.07, 0.32), 0.18, 0.24, Vector3.ZERO, paint)
				for angle in [0, 60, 120]:
					k.board(Vector3(x, 1.06, 0.32), Vector3(0.38, 0.034, 0.031), iron, Vector3(0, angle, 0))
		"cage":
			var width := 1.50
			for x: float in [-width, width]:
				for z: float in [-0.92, 0.92]:
					k.board(Vector3(x, 1.15, z), Vector3(0.12, 2.30, 0.12), iron, Vector3.ZERO, true)
				for h: float in [0.29, 1.20, 2.16]:
					k.board(Vector3(x, h, 0), Vector3(0.075, 0.062, 1.85), paint, Vector3.ZERO, true)
				k.brace(Vector3(x, 0.30, -0.89), Vector3(x, 2.15, 0.89), 0.052)
			for h: float in [0.27, 2.18]:
				k.board(Vector3(0, h, -0.92), Vector3(width * 2.0, 0.09, 0.094), iron)
			k.stock(&"transformer", Vector2(0.12, -0.06), Vector3(1.39, 1.75, 1.21))
		"isolators":
			k.board(Vector3(0, 0.11, 0), Vector3(3.03, 0.22, 0.74), concrete, Vector3.ZERO, true)
			var porcelain := Color("#969c91")
			for i in 3:
				var x := (i - 1) * 0.89
				var tilt := float(i - 1) * 7.0
				k.board(Vector3(x, 0.43, 0), Vector3(0.37, 0.46, 0.40), iron, Vector3.ZERO, true)
				var stem := Transform3D(Basis(Vector3.BACK, deg_to_rad(tilt)), Vector3(x, 0.64, 0))
				k.pipe(stem * Vector3(0, 0.81, 0), 0.10, 1.63, Vector3(0, 0, tilt), rust)
				for j in 6:
					k.pipe(stem * Vector3(0, 0.25 + j * 0.22, 0), 0.22 - j * 0.013, 0.06, Vector3(0, 0, tilt), porcelain)
		"turbine":
			k.board(Vector3(0, 0.15, 0), Vector3(3.48, 0.30, 1.53), concrete, Vector3.ZERO, true)
			for x: float in [-1.07, 1.07]:
				k.board(Vector3(x, 0.55, 0), Vector3(0.28, 0.52, 0.94), iron, Vector3.ZERO, true)
			k.pipe(Vector3(0, 1.00, 0), 0.53, 2.91, Vector3(0, 0, 90), rust)
			for x: float in [-1.40, -0.86, 0.86, 1.40]:
				k.pipe(Vector3(x, 1.00, 0), 0.61, 0.11, Vector3(0, 0, 90), iron)
			k.pipe(Vector3(0.72, 1.91, 0), 0.17, 0.82, Vector3(0, 0, -8), rust)
			k.pipe(Vector3(0.77, 2.30, 0), 0.23, 0.09, Vector3(0, 0, -8), paint)
		"intake":
			# Raked river intake grate. Its bars land on two continuous beams.
			for x: float in [-1.09, 1.09]:
				k.board(Vector3(x, 0.13, 0), Vector3(0.32, 0.26, 1.74), concrete, Vector3.ZERO, true)
				k.brace(Vector3(x, 0.24, -0.74), Vector3(x, 1.96, 0.44), 0.14, iron)
			k.board(Vector3(0, 0.22, -0.72), Vector3(2.46, 0.22, 0.21), iron, Vector3.ZERO, true)
			k.board(Vector3(0, 1.96, 0.44), Vector3(2.46, 0.18, 0.23), iron, Vector3.ZERO, true)
			for i in 13:
				var x := (i - 6) * 0.174
				k.brace(Vector3(x, 0.27, -0.72), Vector3(x, 1.98, 0.44), 0.056, rust)
	return k
