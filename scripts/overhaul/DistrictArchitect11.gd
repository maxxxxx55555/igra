class_name DistrictArchitect11
extends RefCounted

## Authoritative 11-District Blueprint for Last Streetlight.
## Guarantees every single district (01..11) has distinct physical dimensions (meters),
## architectural layout archetype, atmospheric palette, fog/rain intensity, enterable buildings,
## and pacing — eliminating identical grid rooms.

const DISTRICTS: Array[Dictionary] = [
	{
		"index": 1, "id": "d01_outskirts_yard",
		"name_ru": "Окраинный двор", "name_en": "Outskirts Yard",
		"width_m": 120.0, "length_m": 120.0, "layout": "courtyard_loop",
		"building_stories_min": 2, "building_stories_max": 4,
		"enterable_count": 2, "enterable_themes": ["guardhouse", "stairwell"],
		"ambient_hex": "#162632", "fog_hex": "#0c171f", "lamp_hex": "#d4a94e",
		"fog_density": 0.014, "rain_intensity": 0.25, "cold_mult": 0.85,
		"enemy_count": 3, "parts_required": 6,
		"landmark_ru": "Старая будка охраны и дворовая арка", "landmark_en": "Old guardhouse and yard archway",
	},
	{
		"index": 2, "id": "d02_wet_alleys",
		"name_ru": "Сырые переулки", "name_en": "Wet Alleys",
		"width_m": 130.0, "length_m": 114.0, "layout": "tight_alleys",
		"building_stories_min": 3, "building_stories_max": 5,
		"enterable_count": 2, "enterable_themes": ["corner_shop", "passage"],
		"ambient_hex": "#13242e", "fog_hex": "#0b161c", "lamp_hex": "#cfa24a",
		"fog_density": 0.017, "rain_intensity": 0.45, "cold_mult": 0.92,
		"enemy_count": 4, "parts_required": 6,
		"landmark_ru": "Узкие проходные дворы и лавка", "landmark_en": "Tight through-alleys and corner shop",
	},
	{
		"index": 3, "id": "d03_flicker_depot",
		"name_ru": "Трамвайное депо", "name_en": "Tram Depot",
		"width_m": 144.0, "length_m": 130.0, "layout": "depot_lanes",
		"building_stories_min": 2, "building_stories_max": 4,
		"enterable_count": 3, "enterable_themes": ["dispatcher", "workshop", "shelter"],
		"ambient_hex": "#15232b", "fog_hex": "#0d161b", "lamp_hex": "#d9a246",
		"fog_density": 0.018, "rain_intensity": 0.35, "cold_mult": 0.96,
		"enemy_count": 4, "parts_required": 6,
		"landmark_ru": "Диспетчерская и ремонтный ангар", "landmark_en": "Dispatcher cabin and repair bay",
	},
	{
		"index": 4, "id": "d04_frost_promenade",
		"name_ru": "Морозный бульвар", "name_en": "Frost Promenade",
		"width_m": 162.0, "length_m": 124.0, "layout": "wide_avenue",
		"building_stories_min": 4, "building_stories_max": 6,
		"enterable_count": 3, "enterable_themes": ["pharmacy", "foyer", "kiosk"],
		"ambient_hex": "#152b3b", "fog_hex": "#0d1d29", "lamp_hex": "#c9ad68",
		"fog_density": 0.019, "rain_intensity": 0.20, "cold_mult": 1.22,
		"enemy_count": 5, "parts_required": 6,
		"landmark_ru": "Широкая аллея с открытой аптекой", "landmark_en": "Wide icy boulevard with open pharmacy",
	},
	{
		"index": 5, "id": "d05_canal_fog",
		"name_ru": "Туманный канал", "name_en": "Foggy Canal",
		"width_m": 154.0, "length_m": 146.0, "layout": "split_canal",
		"building_stories_min": 3, "building_stories_max": 5,
		"enterable_count": 2, "enterable_themes": ["boathouse", "warehouse"],
		"ambient_hex": "#12262d", "fog_hex": "#0c1b20", "lamp_hex": "#c99f4c",
		"fog_density": 0.025, "rain_intensity": 0.55, "cold_mult": 1.06,
		"enemy_count": 5, "parts_required": 6,
		"landmark_ru": "Набережная и складские ворота", "landmark_en": "Embankment and canal warehouse",
	},
	{
		"index": 6, "id": "d06_old_market",
		"name_ru": "Старый рынок", "name_en": "Old Market",
		"width_m": 170.0, "length_m": 154.0, "layout": "market_plaza",
		"building_stories_min": 2, "building_stories_max": 5,
		"enterable_count": 3, "enterable_themes": ["pavilion", "bakery", "storage"],
		"ambient_hex": "#18242a", "fog_hex": "#10171b", "lamp_hex": "#d9a64c",
		"fog_density": 0.020, "rain_intensity": 0.40, "cold_mult": 1.10,
		"enemy_count": 6, "parts_required": 6,
		"landmark_ru": "Крытый павильон и торговые ряды", "landmark_en": "Covered market pavilion and stalls",
	},
	{
		"index": 7, "id": "d07_industrial_substation",
		"name_ru": "Подстанция-7", "name_en": "Substation 7",
		"width_m": 176.0, "length_m": 152.0, "layout": "industrial_grid",
		"building_stories_min": 2, "building_stories_max": 4,
		"enterable_count": 3, "enterable_themes": ["control_room", "turbine_hall", "guardhouse"],
		"ambient_hex": "#142228", "fog_hex": "#0b1418", "lamp_hex": "#d4983e",
		"fog_density": 0.021, "rain_intensity": 0.50, "cold_mult": 1.15,
		"enemy_count": 6, "parts_required": 6,
		"landmark_ru": "Пультовая подстанции и трансформаторы", "landmark_en": "Substation control room and transformers",
	},
	{
		"index": 8, "id": "d08_frozen_clinic",
		"name_ru": "Тихая лечебница", "name_en": "Silent Clinic",
		"width_m": 184.0, "length_m": 162.0, "layout": "hospital_campus",
		"building_stories_min": 4, "building_stories_max": 6,
		"enterable_count": 3, "enterable_themes": ["reception", "archive", "boiler_room"],
		"ambient_hex": "#132938", "fog_hex": "#0c1b26", "lamp_hex": "#c8ae74",
		"fog_density": 0.023, "rain_intensity": 0.65, "cold_mult": 1.34,
		"enemy_count": 7, "parts_required": 6,
		"landmark_ru": "Приёмный покой и внутренний сквер", "landmark_en": "Clinic reception hall and courtyard",
	},
	{
		"index": 9, "id": "d09_tenement_blocks",
		"name_ru": "Панельный массив", "name_en": "Tenement Blocks",
		"width_m": 194.0, "length_m": 172.0, "layout": "staggered_towers",
		"building_stories_min": 5, "building_stories_max": 8,
		"enterable_count": 4, "enterable_themes": ["entrance_hall", "laundry", "grocery", "shelter"],
		"ambient_hex": "#12212b", "fog_hex": "#0a1319", "lamp_hex": "#d4a448",
		"fog_density": 0.024, "rain_intensity": 0.60, "cold_mult": 1.25,
		"enemy_count": 7, "parts_required": 6,
		"landmark_ru": "Высокие подъезды и сквозные арки", "landmark_en": "Tall residential lobbies and archways",
	},
	{
		"index": 10, "id": "d10_blackout_station",
		"name_ru": "Вокзальный узел", "name_en": "Blackout Station",
		"width_m": 202.0, "length_m": 184.0, "layout": "station_concourse",
		"building_stories_min": 3, "building_stories_max": 6,
		"enterable_count": 4, "enterable_themes": ["ticket_hall", "waiting_room", "luggage", "signal_box"],
		"ambient_hex": "#101e28", "fog_hex": "#081016", "lamp_hex": "#cf9c42",
		"fog_density": 0.026, "rain_intensity": 0.75, "cold_mult": 1.32,
		"enemy_count": 8, "parts_required": 6,
		"landmark_ru": "Кассовый зал и пустые перроны", "landmark_en": "Ticket concourse and empty platforms",
	},
	{
		"index": 11, "id": "d11_last_streetlight_plaza",
		"name_ru": "Площадь Последнего Фонаря", "name_en": "Last Streetlight Plaza",
		"width_m": 204.0, "length_m": 190.0, "layout": "radial_finale_plaza",
		"building_stories_min": 5, "building_stories_max": 9,
		"enterable_count": 4, "enterable_themes": ["city_hall_foyer", "clock_base", "archive", "sanctuary_vestibule"],
		"ambient_hex": "#132330", "fog_hex": "#09131b", "lamp_hex": "#e0b052",
		"fog_density": 0.022, "rain_intensity": 0.80, "cold_mult": 1.38,
		"enemy_count": 8, "parts_required": 6,
		"landmark_ru": "Центральный монумент и ратуша", "landmark_en": "Central monument and city hall foyer",
	},
]


static func get_district(index_1_based: int) -> Dictionary:
	var idx: int = clampi(index_1_based - 1, 0, DISTRICTS.size() - 1)
	var d: Dictionary = DISTRICTS[idx].duplicate(true)
	d["area_m2"] = int(roundf(float(d["width_m"]) * float(d["length_m"])))
	return d


static func get_all_summaries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(1, DISTRICTS.size() + 1):
		out.append(get_district(i))
	return out

# Authored interior runs in metres, not a Cartesian product: XZ cross coordinate,
# start and end. A feeder can span two blocks, turn at a T, or stop in a yard.
# Outer feeders reach the four perimeter walks (9 m inside the wall).
# Interior T-junctions, yard turns, approach widths and interaction coordinates stay fixed.
const AXES := [
	[ # Suburban cul-de-sacs
		[Vector3(-10.5, -51, 51), Vector3(10.5, -26, 25), Vector3(28, 9, 51), Vector3(-27, -51, -9)],
		[Vector3(-9, -51, 10.5), Vector3(9, -10.5, 51), Vector3(-26, -10.5, 29), Vector3(25, -33, 10.5)],
	],
	[ # Tenement back courts
		[Vector3(-17, -56, 29), Vector3(8, -26, 56), Vector3(23, -56, 9), Vector3(-29, 10, 56)],
		[Vector3(-26, -48, 23), Vector3(-9, -17, 48), Vector3(10, -48, 8), Vector3(29, -17, 28)],
	],
	[ # Keeper's walk, grove and pond
		[Vector3(-21, -63, 14), Vector3(-6, -16, 63), Vector3(14, -63, 31), Vector3(31, 14, 63)],
		[Vector3(-32, -21, 14), Vector3(-16, -56, 4), Vector3(14, -21, 31), Vector3(31, -6, 56)],
	],
	[ # School assembly court
		[Vector3(-20, -72, 34), Vector3(0, -23, 72), Vector3(17, -72, 12), Vector3(30, 12, 72)],
		[Vector3(-37, -20, 53), Vector3(-23, -53, 0), Vector3(12, -25, 30), Vector3(34, -53, 0)],
	],
	[ # Clinic ward and ambulance court
		[Vector3(-26, -68, 36), Vector3(-7, -18, 68), Vector3(22, -68, 16), Vector3(37, -18, 68)],
		[Vector3(-34, -26, 22), Vector3(-18, -64, 37), Vector3(16, -7, 64), Vector3(36, -26, 15)],
	],
	[ # Forecourt, service return and loading spur
		[Vector3(-24, -76, 37), Vector3(6, -35, 76), Vector3(26, -76, 8), Vector3(39, 8, 76)],
		[Vector3(-35, -24, 26), Vector3(-13, -68, 6), Vector3(8, 6, 39), Vector3(37, -68, 22)],
	],
	[ # Station perimeter and impound
		[Vector3(-30, -79, 39), Vector3(-9, -17, 79), Vector3(15, -79, 15), Vector3(34, -17, 39)],
		[Vector3(-41, -30, 15), Vector3(-17, -67, 34), Vector3(15, -9, 67), Vector3(39, -30, 34)],
	],
	[ # Loading bays and rail head
		[Vector3(-30, -83, 19), Vector3(-9, -37, 83), Vector3(16, -83, 42), Vector3(37, -12, 83)],
		[Vector3(-37, -30, 16), Vector3(-12, -72, 37), Vector3(19, -30, -9), Vector3(42, -9, 72)],
	],
	[ # Factory shift yards
		[Vector3(-35, -88, 42), Vector3(-13, -39, 88), Vector3(9, -88, 16), Vector3(31, -15, 88), Vector3(45, -39, -15)],
		[Vector3(-39, -77, 45), Vector3(-15, 9, 45), Vector3(16, -35, 31), Vector3(42, -35, 77)],
	],
	[ # Substation switch courts
		[Vector3(-42, -92, 40), Vector3(-18, -39, 92), Vector3(5, -92, 13), Vector3(26, -13, 92), Vector3(44, -39, 13)],
		[Vector3(-39, -42, 44), Vector3(-13, 5, 83), Vector3(13, -83, 44), Vector3(40, -42, 26)],
	],
	[ # Turbine hall service loop
		[Vector3(-37, -93, 42), Vector3(-13, -43, 93), Vector3(15, -93, 13), Vector3(36, -17, 93), Vector3(49, -43, -17)],
		[Vector3(-43, -37, 49), Vector3(-17, -86, 36), Vector3(13, -13, 86), Vector3(42, -37, 36)],
	],
]

static func blueprint(district_id: StringName) -> Dictionary:
	var ids := [&"suburbs", &"residential", &"park", &"school", &"hospital", &"gas_station", &"police", &"warehouses", &"industrial", &"substation", &"power_station"]
	var index := ids.find(district_id)
	return DISTRICTS[maxi(0, index)]

# Bay-height cadence in metres and the north opening (half span, eaves).
# The opening caps the seeded roll; the remaining bays use their own eave heights. The view
# widens towards the nearer north wall, especially for the two power sites.
const SKYLINE := {
	&"suburbs": [Vector4(4.2, 5.2, 4.2, 4.6), Vector2(10.0, 5.4)],
	&"residential": [Vector4(18.9, 21.6, 16.2, 21.6), Vector2(7.5, 8.1)],
	&"park": [Vector4(4.2, 4.5, 4.2, 4.8), Vector2(21.0, 4.3)],
	&"school": [Vector4(10.8, 8.1, 13.5, 8.1), Vector2(17.0, 7.8)],
	&"hospital": [Vector4(14.6, 10.8, 10.8, 14.6), Vector2(17.0, 8.1)],
	&"gas_station": [Vector4(5.4, 5.4, 5.4, 8.1), Vector2(19.0, 4.5)],
	&"police": [Vector4(10.8, 13.5, 10.8, 13.5), Vector2(13.0, 5.9)],
	&"warehouses": [Vector4(6.8, 6.8, 7.6, 6.8), Vector2(16.0, 5.4)],
	&"industrial": [Vector4(21.6, 16.2, 24.3, 16.2), Vector2(12.0, 10.8)],
	&"substation": [Vector4(8.1, 10.8, 8.1, 5.4), Vector2(21.0, 5.4)],
	&"power_station": [Vector4(21.6, 24.3, 21.6, 27.0), Vector2(29.0, 7.8)],
}

static func in_north_opening(id: StringName, side: int, centre: float, width: float) -> bool:
	var profile: Array = SKYLINE.get(id, SKYLINE[&"suburbs"])
	return side == 0 and absf(centre) - width * 0.5 <= Vector2(profile[1]).x

static func skyline_height(id: StringName, side: int, bay: int, centre: float, width: float, rolled: float) -> float:
	var profile: Array = SKYLINE.get(id, SKYLINE[&"suburbs"])
	var beats: Vector4 = profile[0]
	var opening: Vector2 = profile[1]
	if in_north_opening(id, side, centre, width):
		return minf(rolled, opening.y)
	var beat := beats[(bay + side) % 4]
	# D2's aerial stands west of the optical axis. Keep the north-west
	# sightline as well as the authored central opening.
	if id == &"residential" and side == 0 and centre < 0.0:
		return minf(rolled, 10.8 if (bay + side) % 4 == 2 else 13.5)
	return beat

static func half_size(plan: Dictionary) -> Vector2:
	return Vector2(plan.width_m, plan.length_m) * 0.5

static func interior_at(node: Node, point: Vector3) -> bool:
	for area: Area3D in node.get_tree().get_nodes_in_group("district_interiors"):
		var collider := area.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if collider == null or collider.shape == null:
			continue
		var box := collider.shape as BoxShape3D
		var p := collider.to_local(point).abs()
		var half := box.size * 0.5
		if p.x < half.x and p.y < half.y and p.z < half.z:
			return true
	return false
