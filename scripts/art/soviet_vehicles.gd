class_name SovietVehicles
extends RefCounted
## Soviet vehicle kit of all districts: a sedan and a van modelled and baked in Blender
## (tools/blender/build_hero_1980s.py). Nose towards +X, tyres on y = 0, no light of its own.

enum Variant { SEDAN, POLICE, AMBULANCE, VAN }

const PAINT_PALETTE := [
	Color(0.105, 0.140, 0.100), # faded olive-moss green
	Color(0.080, 0.115, 0.170), # dusty Soviet navy
	Color(0.175, 0.065, 0.055), # oxidized burgundy
	Color(0.200, 0.165, 0.110), # weathered khaki-ochre
	Color(0.135, 0.150, 0.160), # slate grey
]
const _VAN_PALETTE := [Color(0.110, 0.135, 0.115), Color(0.185, 0.140, 0.100), Color(0.090, 0.125, 0.165)]
const _MILITIA := Color(0.250, 0.200, 0.090)
const _MEDICAL := Color(0.290, 0.285, 0.260)
const _KIT := preload("res://scripts/art/period_glb_kit.gd")

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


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


## Without the beacon, which only the two service cars carry.
static func target_aabb(kind: Variant) -> AABB:
	if kind == Variant.AMBULANCE or kind == Variant.VAN:
		return AABB(Vector3(-2.332, 0.0, -1.025), Vector3(4.657, 1.945, 2.05))
	return AABB(Vector3(-2.156, 0.0, -0.903), Vector3(4.311, 1.48, 1.805))


static func build_mesh(kind: Variant = Variant.SEDAN, paint_index: int = 0) -> ArrayMesh:
	var key := "%d_%d" % [int(kind), paint_index % PAINT_PALETTE.size()]
	if not _cache.has(key):
		var plain: Array[StringName] = [&"militia", &"medical", &"beacon"]
		match kind:
			Variant.POLICE:
				_cache[key] = _KIT.build(&"soviet_sedan_1980s", _MILITIA)
			Variant.AMBULANCE:
				_cache[key] = _KIT.build(&"soviet_van_1980s", _MEDICAL)
			Variant.VAN:
				_cache[key] = _KIT.build(&"soviet_van_1980s", _VAN_PALETTE[paint_index % _VAN_PALETTE.size()], plain)
			_:
				_cache[key] = _KIT.build(&"soviet_sedan_1980s", PAINT_PALETTE[paint_index % PAINT_PALETTE.size()], plain)
	return _cache[key] as ArrayMesh
