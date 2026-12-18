extends Node3D
## Curated street clutter beyond litter and bins: wrecks, pallets, pipes, cabinets, barriers, tyres,
## sacks and dead shrubs. Visual only, seeded, batched by kind, and kept clear of every interaction.

const _Ground := preload("res://scripts/world/physics_props.gd").Ground
const _Parts := preload("res://scripts/art/part_mesh.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const KEEP_CLEAR_M: float = 1.8
const SILHOUETTES := ["barrier", "shrub"]

const KIT := {
	&"suburbs": {"wreck": 3, "pallets": 6, "pipes": 3, "cabinet": 3, "barrier": 6, "tyres": 3, "sacks": 3, "shrub": 12},
	&"residential": {"wreck": 6, "pallets": 6, "pipes": 6, "cabinet": 3, "barrier": 6, "tyres": 6, "sacks": 3, "shrub": 9},
	&"park": {"wreck": 0, "pallets": 3, "pipes": 0, "cabinet": 3, "barrier": 9, "tyres": 0, "sacks": 3, "shrub": 22},
	&"school": {"wreck": 3, "pallets": 6, "pipes": 3, "cabinet": 6, "barrier": 6, "tyres": 3, "sacks": 3, "shrub": 9},
	&"hospital": {"wreck": 3, "pallets": 3, "pipes": 3, "cabinet": 6, "barrier": 9, "tyres": 3, "sacks": 3, "shrub": 6},
	&"gas_station": {"wreck": 6, "pallets": 6, "pipes": 6, "cabinet": 6, "barrier": 6, "tyres": 9, "sacks": 6, "shrub": 3},
	&"police": {"wreck": 6, "pallets": 3, "pipes": 3, "cabinet": 6, "barrier": 9, "tyres": 3, "sacks": 3, "shrub": 6},
	&"warehouses": {"wreck": 6, "pallets": 12, "pipes": 9, "cabinet": 6, "barrier": 6, "tyres": 9, "sacks": 6, "shrub": 0},
	&"industrial": {"wreck": 9, "pallets": 9, "pipes": 12, "cabinet": 9, "barrier": 6, "tyres": 12, "sacks": 6, "shrub": 0},
	&"substation": {"wreck": 3, "pallets": 3, "pipes": 12, "cabinet": 9, "barrier": 9, "tyres": 3, "sacks": 3, "shrub": 0},
	&"power_station": {"wreck": 3, "pallets": 6, "pipes": 12, "cabinet": 9, "barrier": 9, "tyres": 6, "sacks": 3, "shrub": 0},
}

const LOOK := {
	"wreck": [Color(0.14, 0.15, 0.16), "rusted_metal", 1.4],
	"pallets": [Color("#3a2c20"), "plywood", 0.9],
	"pipes": [Color(0.27, 0.18, 0.14), "rusted_metal", 1.1],
	"cabinet": [Color("#242c30"), "rusted_metal", 0.75],
	"barrier": [Color("#4a3828"), "plywood", 0.75],
	"tyres": [Color(0.055, 0.055, 0.06), "wet_asphalt", 0.7],
	# Legacy batch key, now weathered hollow masonry.
	"sacks": [Color(0.18, 0.17, 0.15), "cracked_concrete", 0.96],
	"shrub": [Color(0.10, 0.085, 0.07), "dead_grass", 0.8],
}

## The mean sRGB albedo of the PBR sets these props use (cracked_concrete, plywood, rusted_metal: 0.37 to 0.39, measured).
const ALBEDO_SET_MEAN: float = 0.38

var _rng := RandomNumberGenerator.new()
var _mesh_cache: Dictionary = {}
var _mat_cache: Dictionary = {}

func build(district_id: StringName, sb: Node, clear: Array[Vector2], grid: float, inner: float) -> void:
	_rng.seed = hash("urban_set_" + String(district_id))
	var kit: Dictionary = KIT.get(district_id, KIT[&"suburbs"])
	var ground := (get_parent().get_parent() as CityStreetProps).ground
	var low: bool = int(SettingsManager.get_setting("graphics_tier", 2)) == 0
	var shadows := get_node_or_null("../../ContactShadows") as MultiMeshInstance3D  # the district's one board, made by StreetProps before this node
	for kind: String in kit:
		var count: int = int(kit[kind])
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
	_street_clutter(sb, clear, low, shadows)
	_reface(district_id)
	set_detail(float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2)))

func set_detail(detail: float) -> void:
	for micro_name: String in ["Urban_Sacks", "Urban_Tyres", "Urban_Pallets", "Urban_Bollards", "Urban_Shrub"]:
		var m := get_node_or_null(micro_name) as Node3D
		if m != null:
			m.visible = detail >= 2.0

## A second, sparser layer on the walk itself: a service cabinet, a stack of pipes, sandbags or a barrier
## every few metres. These keep the camera's foreground readable without touching a route or an interaction.
func _street_clutter(sb: Node, clear: Array[Vector2], low: bool, shadows: MultiMeshInstance3D) -> void:
	var kinds: Array[String] = ["pallets", "pipes", "sacks", "tyres", "shrub"]  # low things only: a car, a cabinet or a barrier on the walk would be walked through, the layer has no collision
	var ground := (get_parent().get_parent() as CityStreetProps).ground
	var batches: Dictionary = {}
	var places: Dictionary = {}
	var chance: float = 0.42 if low else 0.58
	for road: Variant in sb.roads:
		var length: float = float((road as Dictionary).get("length", 0.0))
		var steps: int = maxi(1, int(length / 4.5))
		for step in steps:
			if _rng.randf() >= chance:
				continue
			var pos: Vector3 = sb.road_pos_at(road, minf(length, float(step) * 4.5 + _rng.randf_range(0.0, 3.0)))
			var side: float = -1.0 if _rng.randf() < 0.5 else 1.0
			var off: float = (float(sb.road_width) * 0.5 + 0.85) * side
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
	mmi.material_override = _material(kind)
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
				parts.append(_Parts.part(&"tor", Vector3(0.25, 0.43, 0), Vector3(0.028 * (i % 2), 0.10 + 0.163 * i, -0.024 * (i % 2))))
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
	_mat_cache[kind] = mat
	return mat

func _mesh(kind: String) -> ArrayMesh:
	if _mesh_cache.has(kind):
		return _mesh_cache[kind]
	var p: Array = []
	match kind:
		"wreck":
			p = [
				_Parts.part(&"box", Vector3(4.2, 0.55, 1.9), Vector3(0, 0.62, 0)),
				_Parts.part(&"box", Vector3(2.3, 0.5, 1.7), Vector3(-0.2, 1.10, 0)),
				_Parts.part(&"box", Vector3(2.0, 0.26, 1.72), Vector3(-0.2, 1.16, 0)),
			]
			for x in [-1.35, 1.35]:
				for z in [-0.88, 0.88]:
					p.append(_Parts.part(&"cyl", Vector3(0.34, 0.24, 0.34), Vector3(x, 0.34, z), Vector3(90, 0, 0), 1))
			p.append(_Parts.part(&"box", Vector3(0.1, 0.22, 1.9), Vector3(-2.02, 0.43, 0)))
			p.append(_Parts.part(&"box", Vector3(0.14, 0.22, 1.94), Vector3(2.04, 0.42, 0)))
			p.append(_Parts.part(&"box", Vector3(1.25, 0.10, 1.72), Vector3(1.22, 0.92, 0), Vector3(0, 0, -6)))
			p.append(_Parts.part(&"box", Vector3(0.08, 0.48, 1.66), Vector3(0.76, 1.12, 0), Vector3(0, 0, 28)))
			p.append(_Parts.part(&"box", Vector3(0.08, 0.44, 1.66), Vector3(-1.26, 1.10, 0), Vector3(0, 0, -24)))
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
				p.append(_Parts.part(&"tor", Vector3(0.24, 0.42, 0), Vector3(0, 0.09 + i * 0.16, 0)))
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
			for i in 5:
				var angle: float = float(i) / 5.0 * TAU
				p.append(_Parts.part(&"cyl", Vector3(0.02, 0.9, 0.035),
					Vector3(cos(angle) * 0.18, 0.45, sin(angle) * 0.18), Vector3(18, rad_to_deg(angle), 0)))
			p.append(_Parts.part(&"cyl", Vector3(0.035, 0.55, 0.05), Vector3(0, 0.28, 0)))
	var built := _Parts.build(p)
	_mesh_cache[kind] = built
	return built
