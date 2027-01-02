class_name DistrictHeroAccentsCatalog
extends RefCounted
## The hero architecture of D4-D11: which baked model belongs to which district, how big it is and what a body bumps into.
## Every model looks towards +Z and stands on y = 0. `place(&"school")` gives it finished, with its solids on layer 1.
## A hero with `wall` set is open or blank behind: put its origin `back` metres out from the facade, along the facade's normal.
## `walk` is the space a passer-by needs; keep other props out of it. Everything is in metres in the model's own space.

const HEROES := {
	&"school": {
		"prop": PeriodGlbKit.SCHOOL_PORTICO, "wall": true, "back": 0.95,
		"aabb": AABB(Vector3(-1.755, 0.0, -0.970), Vector3(3.510, 3.660, 2.000)),
		"walk": AABB(Vector3(-1.445, 0.0, 0.99), Vector3(2.89, 2.2, 1.4)),
		"solids": [
			AABB(Vector3(-1.49, 0.0, -0.95), Vector3(2.98, 0.45, 1.30)), AABB(Vector3(-1.49, 0.0, 0.35), Vector3(2.98, 0.30, 0.32)), AABB(Vector3(-1.49, 0.0, 0.67), Vector3(2.98, 0.15, 0.32)),
			AABB(Vector3(-1.755, 0.0, -0.97), Vector3(0.31, 0.667, 2.0)), AABB(Vector3(1.445, 0.0, -0.97), Vector3(0.31, 0.667, 2.0)),
			AABB(Vector3(-1.49, 0.45, -0.15), Vector3(0.50, 2.48, 0.50)), AABB(Vector3(0.99, 0.45, -0.15), Vector3(0.50, 2.48, 0.50)),
			AABB(Vector3(-1.54, 0.45, -0.95), Vector3(3.08, 2.48, 0.33)), AABB(Vector3(-1.73, 2.93, -0.95), Vector3(3.46, 0.73, 1.57)),
		],
	},
	&"hospital": {
		"prop": PeriodGlbKit.HOSPITAL_CANOPY, "wall": true, "back": 1.265,
		"aabb": AABB(Vector3(-1.870, 0.0, -1.265), Vector3(3.740, 3.120, 2.640)),
		"walk": AABB(Vector3(-1.31, 0.0, -1.26), Vector3(2.62, 2.4, 2.62)),
		"solids": [
			AABB(Vector3(-1.73, 0.0, 0.77), Vector3(0.42, 0.16, 0.42)), AABB(Vector3(1.31, 0.0, 0.77), Vector3(0.42, 0.16, 0.42)),
			AABB(Vector3(-1.62, 0.16, 0.88), Vector3(0.20, 2.64, 0.20)), AABB(Vector3(1.42, 0.16, 0.88), Vector3(0.20, 2.64, 0.20)),
			AABB(Vector3(-1.75, 0.0, -1.09), Vector3(0.14, 2.84, 0.20)), AABB(Vector3(-1.825, 2.405, -1.265), Vector3(3.65, 0.55, 0.24)), AABB(Vector3(-1.83, 2.66, -1.03), Vector3(3.66, 0.42, 2.40)),
		],
	},
	&"police": {
		"prop": PeriodGlbKit.MILITIA_CHECKPOINT, "wall": false, "back": 0.78,
		"aabb": AABB(Vector3(-2.280, 0.0, -0.780), Vector3(4.830, 3.010, 1.950)),
		"walk": AABB(Vector3(-0.70, 0.0, -0.78), Vector3(2.9, 2.2, 1.4)),
		"solids": [
			AABB(Vector3(-2.26, 0.0, -0.76), Vector3(1.52, 0.12, 1.52)), AABB(Vector3(-2.15, 0.12, -0.65), Vector3(1.30, 2.55, 1.30)),
			AABB(Vector3(-0.69, 0.0, 0.75), Vector3(0.42, 0.10, 0.42)), AABB(Vector3(-0.575, 0.10, 0.86), Vector3(0.19, 1.06, 0.20)),
			AABB(Vector3(2.13, 0.0, 0.75), Vector3(0.42, 0.10, 0.42)), AABB(Vector3(2.28, 0.10, 0.89), Vector3(0.12, 0.98, 0.14)), AABB(Vector3(-1.10, 0.87, 0.855), Vector3(3.54, 0.29, 0.21)),
		],
	},
	&"warehouses": {
		"prop": PeriodGlbKit.WAREHOUSE_SHUTTER, "wall": true, "back": 0.33,
		"aabb": AABB(Vector3(-1.765, 0.0, -0.330), Vector3(3.530, 3.470, 1.122)),
		"walk": AABB(Vector3(-1.765, 0.0, 0.80), Vector3(3.53, 2.2, 1.4)),
		"solids": [
			AABB(Vector3(-1.765, 0.0, -0.32), Vector3(3.53, 0.547, 0.993)), AABB(Vector3(-1.405, 0.01, 0.65), Vector3(2.81, 0.57, 0.14)),
			AABB(Vector3(-1.75, 0.54, -0.33), Vector3(3.50, 2.93, 0.41)), AABB(Vector3(-1.46, 2.94, 0.0), Vector3(2.92, 0.38, 0.295)),
		],
	},
	&"industrial": {
		"prop": PeriodGlbKit.PIPE_BRIDGE, "wall": false, "back": 0.63,
		"aabb": AABB(Vector3(-2.620, 0.0, -0.630), Vector3(5.240, 3.790, 1.260)),
		"walk": AABB(Vector3(-1.90, 0.0, -0.63), Vector3(3.88, 3.0, 1.26)),
		"solids": [
			AABB(Vector3(-2.33, 0.0, -0.63), Vector3(0.34, 0.18, 0.34)), AABB(Vector3(-2.33, 0.0, 0.29), Vector3(0.34, 0.18, 0.34)),
			AABB(Vector3(1.99, 0.0, -0.63), Vector3(0.34, 0.18, 0.34)), AABB(Vector3(1.99, 0.0, 0.29), Vector3(0.34, 0.18, 0.34)),
			AABB(Vector3(-2.22, 0.18, -0.52), Vector3(0.12, 3.59, 0.12)), AABB(Vector3(-2.22, 0.18, 0.40), Vector3(0.12, 3.59, 0.12)),
			AABB(Vector3(2.10, 0.18, -0.52), Vector3(0.12, 3.59, 0.12)), AABB(Vector3(2.10, 0.18, 0.40), Vector3(0.12, 3.59, 0.12)),
			AABB(Vector3(-2.41, 1.41, 0.52), Vector3(0.50, 0.30, 0.10)), AABB(Vector3(-2.62, 3.05, -0.63), Vector3(5.24, 0.72, 1.26)),
		],
	},
	&"substation": {
		"prop": PeriodGlbKit.TRANSFORMER, "wall": false, "back": 0.83,
		"aabb": AABB(Vector3(-1.250, 0.0, -0.830), Vector3(2.500, 2.210, 1.660)),
		"walk": AABB(Vector3(-1.25, 0.0, 0.83), Vector3(2.5, 2.2, 1.4)),
		"solids": [
			AABB(Vector3(-1.25, 0.0, -0.83), Vector3(2.50, 0.20, 1.66)), AABB(Vector3(-1.03, 0.20, -0.45), Vector3(2.06, 1.41, 0.92)), AABB(Vector3(-0.70, 1.60, -0.43), Vector3(1.40, 0.61, 0.72)),
		],
	},
	&"power_station": {
		"prop": PeriodGlbKit.TURBINE_DUCT, "wall": false, "back": 0.77,
		"aabb": AABB(Vector3(-2.215, 0.0, -0.753), Vector3(4.890, 3.055, 1.558)),
		"walk": AABB(Vector3(-2.215, 0.0, 0.81), Vector3(4.89, 2.2, 1.4)),
		"solids": [
			AABB(Vector3(-1.71, 0.0, -0.74), Vector3(0.58, 0.74, 1.48)), AABB(Vector3(0.43, 0.0, -0.74), Vector3(0.58, 0.74, 1.49)),
			AABB(Vector3(-2.215, 0.49, -0.70), Vector3(3.265, 1.42, 1.40)), AABB(Vector3(-1.85, 0.86, 0.50), Vector3(0.86, 0.72, 0.305)),
			AABB(Vector3(1.05, 0.54, -0.66), Vector3(0.95, 1.45, 1.32)), AABB(Vector3(1.20, 1.60, -0.71), Vector3(1.42, 1.455, 1.42)),
		],
	},
}


static func has_hero(district: StringName) -> bool:
	return HEROES.has(district)


## The hero of a district, mesh and solids, or null where there is none. Nothing in it gives light.
static func place(district: StringName) -> Node3D:
	if not HEROES.has(district):
		return null
	var hero: Dictionary = HEROES[district]
	var node := MeshInstance3D.new()
	node.name = "DistrictHero"
	node.mesh = PeriodGlbKit.mesh(hero["prop"])
	var body := StaticBody3D.new()
	body.name = "Solids"
	body.collision_layer = 1
	body.collision_mask = 0
	for solid: AABB in hero["solids"]:
		var box := BoxShape3D.new()
		box.size = solid.size
		var shape := CollisionShape3D.new()
		shape.shape = box
		shape.position = solid.get_center()
		body.add_child(shape)
	node.add_child(body)
	return node
