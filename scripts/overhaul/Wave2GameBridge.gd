class_name Wave2GameBridge
extends Node

## Glue between the supplied Wave 2 modules and the live game.
## Rule: no game rules are reimplemented here. The 3-step state machine lives in
## Wave2DistrictFlow, the two map views live in Wave2ProgressionMap, and live
## locale propagation lives in Wave2LocalizationSync. This node only builds the
## physical world objects and forwards events/state between them.

const _PBR := preload("res://scripts/world/pbr_sets.gd")
const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const POLISH := preload("res://scripts/overhaul/StreamReadyPolishDirector.gd")
const INTERACT_SCRIPT := preload("res://scripts/overhaul/Wave2Interactable.gd")

# Narrative IDs count from D1. Leave the zero-based save tokens (d0_relay_00)
# untouched: this is a spent sound, never a collected part or a reward.
const FIRST_SWEEP := "cue:d1_relay_00"
const FIRST_SWEEP_DOT := cos(deg_to_rad(22.0))
const RELAY_TICK := preload("res://assets/audio/sfx/interact/cable_connect.ogg")

const DISTRICTS: Array[StringName] = [
	&"suburbs", &"residential", &"park", &"school", &"hospital",
	&"gas_station", &"police", &"warehouses", &"industrial", &"substation", &"power_station",
]
## Street-grid coordinates: the player starts at (-8, -8); parts are spread
## across real blocks at walking distance. No marker is ever registered for them.
const RELAY_OFFSETS: Array[Vector3] = [
	# W04: Placed strictly inside surveyed curb laybys/lots off the x,z in {0, +/-16, +/-32} road corridors (0 road overlaps, 88/88 reachable).
	Vector3(-10.5, 0.85, -10.5), Vector3(10.5, 0.85, -10.5),
	Vector3(-6.5, 0.85, 22.0), Vector3(22.0, 0.85, 10.0),
	Vector3(-24.0, 0.85, 6.5), Vector3(6.5, 0.85, -24.0),
	Vector3(-22.5, 0.85, 22.5), Vector3(24.0, 0.85, -22.5),
]
const FUSEBOX_POS: Vector3 = Vector3(12.0, 1.0, 12.0)
const GATE_POS: Vector3 = Vector3(0.0, 0.0, 30.0)
const GATE_CLEAR_WIDTH_M: float = DETAIL.GATE_CLEAR_WIDTH_M
const COL_BRASS := Color(0.7882, 0.6353, 0.2902, 1.0)
const COL_AMBER := Color(0.8314, 0.6627, 0.3059, 1.0)
const COL_LOCKED := Color(0.55, 0.12, 0.09, 1.0)
const TOTAL_DISTRICTS: int = 11

# Street order only. Two approach choices, then the rooms take their original
# token slots; the remaining cases offer detours around those interiors.
# D1 keeps LastMail, D2 splits along the alleys west of the flats, D3 arcs
# across the park to the east doors. D11 has a short inner cross and four
# long spokes to the perimeter rooms. No route depends on dressing RNG.
const STREET_FORKS := {
	&"suburbs": [Vector2(RELAY_OFFSETS[0].x, RELAY_OFFSETS[0].z), Vector2(5, -14.6), Vector2(-20.9, 6), Vector2(5, -29.1), Vector2(-17, 14.6), Vector2(20, 14.6)],
	&"residential": [Vector2(1, -9.85), Vector2(-15, -18.9), Vector2(-24, -9.85), Vector2(1, 9.85), Vector2(10.26, 19), Vector2(12.14, -18)],
	&"park": [Vector2(-8, 0.05), Vector2(-21, -13.45), Vector2(-19.94, 13), Vector2(8, 12.47), Vector2(7, -8.15)],
	&"school": [Vector2(-18, -4.1), Vector2(5.52, -4), Vector2(-3, -30.1), Vector2(26, -5.26), Vector2(-15, 14.76)],
	&"hospital": [Vector2(-2.6, -14.46), Vector2(-20, 4), Vector2(-22, -14), Vector2(8.5, -23), Vector2(22.4, 16.7), Vector2(-20, 18)],
	&"gas_station": [Vector2(0, -6), Vector2(-25, -11.3), Vector2(10, -11.3), Vector2(4, 19.15), Vector2(-24.77, 19)],
	&"police": [Vector2(-17.74, -12), Vector2(4.1, -13), Vector2(-9, 4.1), Vector2(25.94, 8), Vector2(-34, 4.1)],
	&"warehouses": [Vector2(-10, -17.05), Vector2(-6.12, 8.11), Vector2(-25.22, 4), Vector2(13.06, 4), Vector2(3, -32.9)],
	&"industrial": [Vector2(-22, -7.3), Vector2(5, -16.3), Vector2(-11.62, 6), Vector2(22.43, 13)],
	&"substation": [Vector2(-4, -14.22), Vector2(-23.6, -2), Vector2(5, 6.46), Vector2(25.1, -9)],
	&"power_station": [Vector2(-10, 0), Vector2(-3, -21.38), Vector2(-18, 4), Vector2(16, 6)],
}
# (x, yaw, z). Cabinet doors face the adjoining lane, not the facade.
const FUSE_SITES := {
	&"suburbs": Vector3(5, PI, 14.6),
	&"residential": Vector3(-23.14, PI * 0.5, -19),
	&"park": Vector3(20.93, -PI * 0.5, 2),
	&"school": Vector3(13.72, -PI * 0.5, 17),
	&"hospital": Vector3(-30.9, -PI * 0.5, 2),
	&"gas_station": Vector3(-16.57, -PI * 0.5, 5),
	&"police": Vector3(9, 0.0, 15.62),
	&"warehouses": Vector3(-17.02, -PI * 0.5, 8),
	&"industrial": Vector3(10.51, 0.0, 16.7),
	&"substation": Vector3(16.9, PI * 0.5, 3),
	&"power_station": Vector3(-4, 0.0, 21.38),
}

# Follow actual west-ward entrances (x=-17, z=±24), not the district's
# narrative name. The short north-south axis stays outside the safe loop.
const WARD_BYPASS := [Vector2(-11, -32), Vector2(-35, -32), Vector2(-35, 32), Vector2(-11, 32)]
const WARD_CUT := Rect2(-24, -18, 24, 36)
# The yard carries the portable workbench blueprint, not a fixed station.
# The spine between the stacked crates runs past the battery into cover
# and south to the fusebox, with a spur to the eastern hiding spots.
const YARD_LANE := [
	Vector2(-0.62, -23.38), Vector2(0, -13), Vector2(-16, -13),
	Vector2(-16, 12), Vector2(11, 12), Vector2(11, 4),
]

const LANE_SALVAGE := {
	&"hospital": [&"fabric", &"alcohol"],
	&"warehouses": [&"metal", &"gunpowder"],
}
const SCOUT_RANGE := 10.5
var _lane_glints: Array[MeshInstance3D] = []
var _scout_material: StandardMaterial3D
var _scouting := false

var _stage_pending := false
var _last_focus := Vector3.INF
var _wing_tween: Tween
var _wing_originals := {}
var _index: int = 0
var _district_id: StringName = &""
var _root: Node3D = null
var _content: Node3D = null
var _gate_sign: Label3D = null
var _polish: CanvasLayer
var _indicator: MeshInstance3D
var _beacon_mesh: MeshInstance3D = null
var _relay_glint: StandardMaterial3D
var _cabinet_metal: StandardMaterial3D
var _first_coil: MeshInstance3D
var _gate_player: CharacterBody3D
var _gate_zone: Area3D
var _half: Vector2
var _roads: Array[Rect2]
var _anchors: Array[Vector2] = []
var _map: CanvasLayer = null
var _poll: float = 0.0
var _lamp_poll := 0.07
var _lit: Array[SpotLight3D] = []
var _mapped_lamps := PackedInt64Array()
var _needs_map := false
## HorrorTension integration caches: one baseline per streetlight / environment,
## so per-frame multipliers never accumulate across districts or transitions.
var _lamp_base_energy: Dictionary = {}
var _lamps: Array[Node] = []
var _env_base_fog: float = -1.0
var _tension_poll: float = 0.03
var _enemy_speed := -1.0
var _enemy_hearing := -1.0
var _enemy_refresh: Array[Node] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_physics_process(false)
	_polish = POLISH.new()
	add_child(_polish)
	GameplayDirector.safe_zone_step = _tick_safe_zone
	call_deferred("_wire")

func _exit_tree() -> void:
	_end_wing_signal()
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_wing_comfort):
		EventBus.settings_changed.disconnect(_wing_comfort)
	if is_instance_valid(GameplayDirector) and GameplayDirector.safe_zone_step == _tick_safe_zone:
		GameplayDirector.safe_zone_step = Callable()
	if is_instance_valid(EventBus) and EventBus.enemy_spawned.is_connected(_on_enemy_spawned):
		EventBus.enemy_spawned.disconnect(_on_enemy_spawned)
	if is_instance_valid(EventBus) and EventBus.power_grid_updated.is_connected(_settle_stage_lights):
		EventBus.power_grid_updated.disconnect(_settle_stage_lights)

func _wire() -> void:
	# Small loose cloth is spawned after DistrictLoot, by a scene-level
	# director. Apply the same mobile floor-detail range on insertion,
	# without scanning for new meshes in the frame loop.
	var supplies := get_parent().get_node_or_null("RainLensWipeDirector")
	if supplies != null and not supplies.child_entered_tree.is_connected(_limit_loose_pickup):
		supplies.child_entered_tree.connect(_limit_loose_pickup)
		for pickup in supplies.get_children():
			_limit_loose_pickup(pickup)
	var flow := get_node_or_null("/root/Wave2Flow")
	if flow != null:
		if not flow.state_changed.is_connected(_on_flow_state):
			flow.state_changed.connect(_on_flow_state)
		if not flow.relay_collected.is_connected(_on_relay_collected):
			flow.relay_collected.connect(_on_relay_collected)
		if not flow.relay_parts_changed.is_connected(_on_parts_changed):
			flow.relay_parts_changed.connect(_on_parts_changed)
		if not flow.fusebox_repaired.is_connected(_on_fusebox_repaired):
			flow.fusebox_repaired.connect(_on_fusebox_repaired)
		if not flow.exit_gate_unlocked.is_connected(_on_gate_unlocked):
			flow.exit_gate_unlocked.connect(_on_gate_unlocked)
		if not flow.district_transition_requested.is_connected(_on_transition):
			flow.district_transition_requested.connect(_on_transition)
		if not flow.safe_zone_toggled.is_connected(_on_safe_zone):
			flow.safe_zone_toggled.connect(_on_safe_zone)
	if not EventBus.settings_changed.is_connected(_wing_comfort):
		EventBus.settings_changed.connect(_wing_comfort)
	if not EventBus.enemy_spawned.is_connected(_on_enemy_spawned):
		EventBus.enemy_spawned.connect(_on_enemy_spawned)
	if not EventBus.district_entered.is_connected(_on_district_entered):
		EventBus.district_entered.connect(_on_district_entered)
	if not EventBus.district_stage_changed.is_connected(_on_light_stage):
		EventBus.district_stage_changed.connect(_on_light_stage)
	if not EventBus.power_grid_updated.is_connected(_settle_stage_lights):
		EventBus.power_grid_updated.connect(_settle_stage_lights)
	if not EventBus.streetlight_activated.is_connected(_on_streetlights):
		EventBus.streetlight_activated.connect(_on_streetlights)
	var i18n := get_node_or_null("/root/I18nSync")
	if i18n != null and not i18n.locale_changed.is_connected(_on_locale):
		i18n.locale_changed.connect(_on_locale)
	_map = get_parent().get_node_or_null("Wave2ProgressionMap") as CanvasLayer
	if _map != null and not _map.map_opened.is_connected(_on_map_opened):
		_map.map_opened.connect(_on_map_opened)
		_map.map_closed.connect(_on_map_closed)
		_map.travel_requested.connect(_on_travel)
	_on_district_entered(StringName(DistrictManager.current_district))

func _limit_loose_pickup(pickup: Node) -> void:
	if not pickup is Area3D or int(SettingsManager.get_setting("graphics_tier", 2)) > 2:
		return
	for part in pickup.get_children():
		if part is MeshInstance3D:
			part.visibility_range_end = 12.0
			part.visibility_range_end_margin = 0.5

func _on_district_entered(district_id: StringName) -> void:
	# A transition request precedes WorldRuntime's deferred rebuild. Only bind
	# the new district once its actual root exists (the factory emits again).
	var district := get_parent().get_node_or_null("WorldRuntime/district_" + String(district_id)) as Node3D
	if district == null or district == _root:
		return
	_end_wing_signal()
	_stage_pending = false
	_root = district
	_lane_glints.clear()
	_scouting = LANE_SALVAGE.has(district_id) and ShopService.is_owned(&"upgrade_flashlight_brightness")
	_enemy_speed = -1.0
	_enemy_refresh.clear()
	_district_id = district_id
	_queue_upgrade_notice(district_id)
	_index = maxi(0, DISTRICTS.find(district_id))
	_first_coil = null
	_gate_player = null
	_gate_zone = null
	set_physics_process(false)
	if district_id == &"suburbs":
		var props := district.get_node_or_null("Props")
		if props != null:
			props.child_entered_tree.connect(SeamlessEnterableBuilding.face_relay_room_inward)
	var tension := get_node_or_null("/root/HorrorTension")
	if tension != null:
		tension.call("apply_district_mutator", _index)
	_apply_district_profile(district_id)
	_lamp_base_energy.clear()
	_lamps.clear()
	var flow := get_node_or_null("/root/Wave2Flow")
	if flow != null:
		var completed: Array = flow.call("get_completed_districts")
		flow.call("start_district", _index, completed)
	_build_content.call_deferred(district.get_instance_id())

func _build_content(expected_id: int) -> void:
	if not is_inside_tree() or not is_instance_valid(_root) or not _root.is_inside_tree():
		return
	if _root.get_instance_id() != expected_id or _root.has_node("Wave2Content"):
		return
	# Behind the loading curtain the street comes up over several frames, and its dressing decides where the stands are.
	var props := _root.get_node_or_null("Props") as CityStreetProps
	if props != null and props.chunk_progress < 1.0 and props.has_node(props.street_builder_path):
		get_tree().process_frame.connect(_build_content.bind(expected_id), CONNECT_ONE_SHOT)
		return
	_content = Node3D.new()
	_content.name = "Wave2Content"
	_root.add_child(_content)
	var rooms: Array = _root.get_meta(&"district_rooms", [])
	_half = DistrictArchitect11.half_size(DistrictArchitect11.blueprint(_district_id))
	_roads = DistrictLoot.street_strips(_root)
	_anchors.clear()
	var dressing: Node = props.get_node_or_null("DistrictDressing") if props != null else null
	var stands: Array[Vector3] = []
	if dressing != null:
		stands = dressing.get("relay_stands")
	var street_slot := 0
	for i in RELAY_OFFSETS.size():
		if i >= 2 and i - 2 < rooms.size():
			_make_relay(i, _tabletop(rooms[i - 2]))
			continue
		var at := stands[street_slot] if street_slot < stands.size() else RELAY_OFFSETS[i]
		_anchors.append(Vector2(at.x, at.z))
		_make_relay(i, at)
		street_slot += 1
	_make_lane_cache()
	_make_fusebox()
	_make_gate()
	_disable_small_shadows()
	var flow := get_node_or_null("/root/Wave2Flow")
	if flow != null and bool(flow.call("is_gate_unlocked")):
		_on_gate_unlocked(_index)
	_needs_map = true
	_configure_map()
	# Restore a saved partial relay collection once the lamp nodes exist.
	var progress := Wave2Flow.to_dict()
	_on_parts_changed(int(progress.get("parts", 0)), 6)

## Relays, the fusebox and the gate are small props: their shadows
## never read at night, so keep them out of the flashlight's shadow pass.
func _disable_small_shadows() -> void:
	if _content == null:
		return
	for node in _content.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _signal_material(tint: Color, glow: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.emission_enabled = glow > 0.0
	mat.emission = tint
	mat.emission_energy_multiplier = glow
	return mat

func _holder(kind: StringName, title: String, at: Vector3, part_id := "") -> Node3D:
	var holder: Node3D = INTERACT_SCRIPT.new()
	holder.name = title
	holder.set("kind", kind)
	holder.set("part_id", part_id)
	holder.set("district_index", _index)
	holder.position = at
	# Bind the live physical anchors before tree_entered, not a duplicate marker.
	if kind == &"fusebox":
		holder.add_to_group(&"substation")
	elif kind == &"gate":
		holder.add_to_group(&"darkness_exit")
	_content.add_child(holder)
	holder.add_to_group(&"interactable")
	return holder

## W04: the coils of the streets wait on cases in the lay-bys nearest to their authored forks: off the road, clear of the
## walk, the lamp posts and whatever stands there already. The dressing sets the cases, _build_content the coils on them.
static func street_stands(props: CityStreetProps, district_id: StringName, case_box: AABB, clear: Array[Vector2]) -> Array[Vector3]:
	var rooms: int = (props.get_parent().get_meta(&"district_rooms", []) as Array).size()
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(district_id))
	var route: Array = STREET_FORKS.get(district_id, [])
	var out: Array[Vector3] = []
	for index in RELAY_OFFSETS.size():
		if index >= 2 and index - 2 < rooms:
			continue
		var point := Vector2(RELAY_OFFSETS[index].x, RELAY_OFFSETS[index].z)
		if out.size() < route.size():
			point = route[out.size()]
		if index >= 2:
			point = _outer_site(point, half, 0.86)
		point = _layby(props, point, case_box, out, clear)
		out.append(Vector3(point.x, RELAY_OFFSETS[index].y, point.y))
	return out


static func _layby(props: CityStreetProps, target: Vector2, case_box: AABB, taken: Array[Vector3], clear: Array[Vector2]) -> Vector2:
	var best := target
	var cost := INF
	var spare := target
	var spare_cost := INF
	for lot in props.ground.laybys:
		var distance := lot.distance_squared_to(target)
		if distance >= cost or taken.any(func(other: Vector3) -> bool: return Vector2(other.x, other.z).distance_to(lot) < 3.5):
			continue
		var foot := Rect2(lot.x + case_box.position.x, lot.y + case_box.position.z, case_box.size.x, case_box.size.z)
		if distance < spare_cost and not props.ground.on_road(foot):
			spare = lot
			spare_cost = distance
		if props.ground._fits(foot, lot, clear, CityStreetProps._Physics.Ground.Site.KERB):
			best = lot
			cost = distance
	return best if cost < INF else spare


static func _outer_site(point: Vector2, half: Vector2, fraction: float) -> Vector2:
	return point / maxf(absf(point.x), absf(point.y)) * half * fraction


# Room construction excludes asphalt. Keep a full approach on that surface
# and slide along the road if two authored bearings converge at a crossing.
func _reserve_anchor(target: Vector2) -> Vector2:
	var point := DistrictLoot.on_road(_roads, target, 1.3)
	for i in 17:
		var offset := Vector2.from_angle(i * PI / 4.0) * ceilf(i / 8.0) * 4.0
		var candidate := DistrictLoot.on_road(_roads, point + offset, 1.3)
		var clear := true
		for other in _anchors:
			if candidate.distance_squared_to(other) < 12.25:
				clear = false
				break
		if clear:
			point = candidate
			break
	_anchors.append(point)
	return point


func _tabletop(room: Dictionary) -> Vector3:
	# The loot point is 6 cm above the desk. Use its clear front edge,
	# between the lamp and the three ceramic fittings, in room space.
	var desk: Vector3 = room.loot_points[0]
	var bottom := DETAIL.module(&"relay").get_aabb().position.y
	var inset := Vector3(-0.24, -0.06 - bottom, 0.12)
	return _root.to_local(desk + room.root.global_basis * inset)


func _make_relay(i: int, at: Vector3) -> void:
	var part_id := "d%d_relay_%02d" % [_index, i]
	var flow := get_node_or_null("/root/Wave2Flow")
	if flow != null and (bool(flow.call("has_relay_part", part_id)) or flow.call("get_state") != Wave2DistrictFlow.STATE_SCAVENGE):
		return
	var holder := _holder(&"relay", "RelayPart_%02d" % (i+1), at, part_id)
	var coil := DETAIL.place(holder, &"relay", "RelayCoil", Vector3.ZERO)
	coil.visibility_range_end = 20.0
	if _district_id == &"suburbs" and i == 0 and not ProgressTracker.is_loot_taken(FIRST_SWEEP):
		_first_coil = coil
		set_physics_process(true)
	var glint := DETAIL.place(holder, &"lens", "GlintMesh", Vector3(0,0.19,0),Vector3(0.27,0.34,0.27))
	if _relay_glint == null:
		_relay_glint = _signal_material(Color(0.62, 0.46, 0.22), 0.0)
		_relay_glint.metallic = 0.72
		_relay_glint.roughness = 0.24
		_relay_glint.metallic_specular = 0.85
	coil.material_override = _relay_glint
	glint.material_override = _relay_glint
	glint.visibility_range_end = 8.0
	# The first two outdoor stands flank the shortcut. Leave room relays alone.
	if _scouting and i < 2:
		_lane_glints.append(glint)


func _make_lane_cache() -> void:
	if not LANE_SALVAGE.has(_district_id) or not ShopService.is_owned(&"upgrade_backpack_slots"):
		return
	var props := _root.get_node_or_null("Props") as CityStreetProps
	if props == null or props.ground == null:
		return
	var bearing := Vector2(-1, 0.35) if _district_id == &"hospital" else Vector2(-1, -0.25)
	var point := _reserve_anchor(_outer_site(bearing, _half, 0.78))
	var center := Vector3(point.x, 0, point.y)
	var items: Array = LANE_SALVAGE[_district_id]
	# Resolve after startup: this bridge can be loaded while the pickup scene is still being parsed.
	var pickup_scene := load("res://scenes/pickups/item_pickup_3d.tscn") as PackedScene
	# Each half is saved only on successful pickup, including a partial haul.
	for i in items.size():
		var key := "%s:pack:%s" % [_district_id, items[i]]
		if ProgressTracker.is_loot_taken(key):
			continue
		var at := center + Vector3(0, 0, i * 0.8 - 0.4)
		at.y = props.ground.height(at)
		props.ground.avoid(at, 1.0)
		var pickup := pickup_scene.instantiate() as ItemPickup3D
		pickup.loot_key = key
		pickup.item_id = items[i]
		pickup.position = at
		_root.add_child(pickup)
		_limit_loose_pickup(pickup)
		if _scouting:
			var lens := DETAIL.place(pickup, &"lens", "CacheGlint", Vector3(0, 0.1, 0), Vector3.ONE * 0.2)
			lens.visible = false
			_lane_glints.append(lens)


func _scout_lane(flash: SpotLight3D) -> void:
	if _lane_glints.is_empty():
		return
	if _scout_material == null:
		_scout_material = _signal_material(Color(1.0, 0.78, 0.38), 1.6)
	for lens in _lane_glints:
		if not is_instance_valid(lens):
			continue
		var lit := false
		if flash != null:
			var offset := lens.global_position - flash.global_position
			lit = offset.length() <= minf(SCOUT_RANGE, flash.spot_range) and \
				offset.normalized().dot(-flash.global_basis.z) >= cos(deg_to_rad(flash.spot_angle))
		lens.visible = lit or lens.name == &"GlintMesh"
		lens.visibility_range_end = SCOUT_RANGE if lit else 8.0
		lens.material_override = _scout_material if lit else _relay_glint

func _dark_metal() -> StandardMaterial3D:
	# The gate and cabinet use identical local triplanar UVs. Share the
	# material but retain separate meshes for outlines and local projection.
	if _cabinet_metal == null:
		_cabinet_metal = _PBR.apply(StandardMaterial3D.new(), "rusted_metal")
		_cabinet_metal.albedo_color = Color(0.56, 0.58, 0.60)
		_cabinet_metal.metallic = 0.28
	return _cabinet_metal

func _make_fusebox() -> void:
	var site: Vector3 = FUSE_SITES.get(_district_id, Vector3(FUSEBOX_POS.x, 0.0, FUSEBOX_POS.z))
	var point := _reserve_anchor(_outer_site(Vector2(site.x, site.z), _half, 0.72))
	var holder := _holder(&"fusebox", "DistrictFusebox", Vector3(point.x, FUSEBOX_POS.y, point.y))
	holder.rotation.y = site.y
	DETAIL.place(holder, &"cabinet", "Cabinet", Vector3.ZERO).material_override = _dark_metal()
	_indicator = MeshInstance3D.new()
	_indicator.name = "Indicator"
	_indicator.mesh = _make_diode_bank_mesh()
	_indicator.position = Vector3(0.0, 0.36, 0.275)
	_indicator.material_override = _signal_material(COL_LOCKED, 0.0)
	holder.add_child(_indicator)

func _make_gate() -> void:
	var point := DistrictLoot.on_road(_roads, Vector2(0, _half.y * 0.9), 2.9)
	var holder := _holder(&"gate", "Wave2ExitGate", Vector3(point.x, GATE_POS.y, point.y))
	var pillar_x: float = GATE_CLEAR_WIDTH_M * 0.5 + 0.55
	for side in [-1.0, 1.0]:
		var px: float = side * pillar_x
		var body := StaticBody3D.new()
		body.name = "PillarCollider%s" % ("L" if side < 0.0 else "R")
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = Vector3(px, 2.2, 0.0)
		holder.add_child(body)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.1, 4.4, 1.1)
		shape.shape = box
		body.add_child(shape)
	var gate_mat := _PBR.apply(StandardMaterial3D.new(), "cracked_concrete")
	gate_mat.albedo_color = Color(0.80, 0.78, 0.73)
	gate_mat.roughness = 0.86
	gate_mat.metallic = 0.0
	gate_mat.vertex_color_use_as_albedo = true
	gate_mat.vertex_color_is_srgb = true
	DETAIL.place(holder, &"gate", "GateFrame", Vector3.ZERO).material_override = gate_mat
	_beacon_mesh = DETAIL.place(holder, &"lens", "BeaconGlass", Vector3(0,5.1,0), Vector3(1.5,3,1.5))
	_beacon_mesh.material_override = _signal_material(COL_LOCKED, 0.0)
	_gate_sign = Label3D.new()
	_gate_sign.name = "GateSign"
	_gate_sign.position = Vector3(0.0, 3.96, -0.56)
	_gate_sign.rotation.y = PI
	_gate_sign.pixel_size = 0.0023
	_gate_sign.font_size = 96
	_gate_sign.modulate = COL_BRASS
	_gate_sign.no_depth_test = false
	# Below four pixels of glyph height the painted sign is unreadable.
	# The beacon, gate and collision remain present at all ranges.
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 2:
		_gate_sign.visibility_range_end = 30.0
		_gate_sign.visibility_range_end_margin = 1.5
	holder.add_child(_gate_sign)
	_refresh_gate_sign()
	var area := Area3D.new()
	area.name = "GateZone"
	area.collision_layer = 0
	area.collision_mask = 1
	area.position = Vector3(0.0, 1.3, 0.0)
	holder.add_child(area)
	var area_shape := CollisionShape3D.new()
	var area_box := BoxShape3D.new()
	area_box.size = Vector3(GATE_CLEAR_WIDTH_M, 2.6, 1.4)
	area_shape.shape = area_box
	area.add_child(area_shape)
	_gate_zone = area
	area.body_entered.connect(_on_gate_body)
	area.body_exited.connect(_on_gate_exit)

func _on_gate_body(body: Node3D) -> void:
	if body is CharacterBody3D and body.is_in_group(&"player") and body == GameManager.player:
		_gate_player = body as CharacterBody3D
		set_physics_process(true)

func _on_gate_exit(body: Node3D) -> void:
	if body == _gate_player:
		_gate_player = null
		set_physics_process(is_instance_valid(_first_coil))

func _try_first_sweep() -> void:
	var holder := _first_coil.get_parent() as Wave2Interactable
	if not is_instance_valid(holder) or not holder.can_interact() or ProgressTracker.is_loot_taken(FIRST_SWEEP):
		_first_coil = null
		return
	var player := GameManager.player as CharacterBody3D
	if player == null or not player.has_swept_beam() or not player.flashlight_enabled or not MusicManager._audio_unlocked:
		return
	var beam := player.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight") as SpotLight3D
	if beam == null or not beam.is_visible_in_tree() or beam.light_energy <= 0.01 or not _first_coil.is_visible_in_tree():
		return
	var target := _first_coil.to_global(_first_coil.get_aabb().get_center())
	var offset := target - beam.global_position
	var reach := minf(beam.spot_range, _first_coil.visibility_range_end)
	if offset.length_squared() > reach * reach:
		return
	# The soft spill is not aim. Respect a narrower focus cone as well.
	var required := maxf(FIRST_SWEEP_DOT, cos(deg_to_rad(beam.spot_angle)))
	if -beam.global_basis.z.normalized().dot(offset.normalized()) < required:
		return
	var eye := player.get_viewport().get_camera_3d()
	if eye == null or not eye.is_position_in_frustum(target) or not AudioManager.has_voice_room():
		return
	# A hand can reach past a jamb before the eye can. Require both rays.
	var space := player.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(beam.global_position, target, 0xFFFFFFFF, [player.get_rid()])
	if not space.intersect_ray(ray).is_empty():
		return
	ray.from = eye.global_position
	if not space.intersect_ray(ray).is_empty():
		return
	if AudioManager.play_sound_3d(RELAY_TICK, target, -15.0, &"Environment") != null:
		_first_coil = null
		ProgressTracker.mark_loot_taken(FIRST_SWEEP)
		player._pulse(10)
		SaveSystem.autosave.call_deferred()

func _physics_process(_delta: float) -> void:
	if is_instance_valid(_first_coil) and GameManager.is_playing() and not get_tree().paused and not UIManager.is_hud_blocked():
		_try_first_sweep()
	if not is_instance_valid(_gate_zone) or not is_instance_valid(_gate_player):
		set_physics_process(is_instance_valid(_first_coil))
		return
	# A modal can be dismissed or the grid restored while the same player is
	# already standing in the trigger: body_entered will not be emitted again.
	if get_tree().paused or not GameManager.is_playing() or UIManager.is_hud_blocked():
		return
	if _gate_zone.overlaps_body(_gate_player) and Wave2Flow.try_enter_exit_gate():
		set_physics_process(false)

func _refresh_gate_sign() -> void:
	if not is_instance_valid(_gate_sign):
		return
	var name_key := "DISTRICT_NAME_%02d" % mini(_index + 2, 11)
	_gate_sign.text = LocalizationManager.t(name_key)

func _on_flow_state(state: StringName, idx: int) -> void:
	if state != Wave2DistrictFlow.STATE_SCAVENGE and idx == _index:
		_retire_spare_relays()
	if is_instance_valid(_map):
		_map.call("set_progression_state", _index, _completed_indices(), Wave2Flow.get_step_number(), Wave2Flow.is_gate_unlocked())

# Any six of the eight parts repair the fuse box. Do not leave the other two
# glinting on the street once nothing accepts them.
func _retire_spare_relays() -> void:
	if not is_instance_valid(_content):
		return
	for part in _content.get_children():
		if part is Wave2Interactable and part.kind == &"relay":
			part.queue_free()


func _on_relay_collected() -> void:
	# The physical lamps, saved grid and district soundtrack must agree.
	# Loading a snapshot also refreshes the lamps but never earns a stage.
	if not is_instance_valid(_root) or Wave2Flow.get_district_index() != _index:
		return
	var stage := mini(Wave2Flow.parts_collected() / 2, DistrictData.Stage.STREETS)
	_advance_grid(stage)
	if _district_id == &"school":
		_signal_school_wing(Wave2Flow.parts_collected())


func _signal_school_wing(count: int) -> void:
	if PowerGrid.get_stage(_district_id) not in [DistrictData.Stage.PARTIAL, DistrictData.Stage.STREETS]:
		return
	if SettingsManager.get_setting("reduce_flash", false) or SettingsManager.get_setting("reduce_ui_motion", false):
		return
	var rooms: Array = _root.get_meta(&"district_rooms", [])
	# A classroom found first has no power yet. Read its spent token on
	# the PARTIAL edge, including after Continue; never animate load itself.
	var start := 1 if count == 2 else count
	var sources: Array[int] = []
	for ordinal in range(start, count + 1):
		var part := Wave2Flow.relay_at(ordinal)
		for source in rooms.size():
			if part != "d%d_relay_%02d" % [_index, source + 2]:
				continue
			sources.append(source)
	if sources.is_empty():
		return
	var target := rooms.size() - 1  # Exit wing faces the fusebox road.
	for hop in range(1, rooms.size()):
		var wing := (sources[-1] + hop) % rooms.size()
		if not Wave2Flow.has_relay_part("d%d_relay_%02d" % [_index, wing + 2]):
			target = wing
			break
	# Warm the existing desk/porches, then answer in the next wing's
	# glass. Never modify the builder's shared material cache.
	_end_wing_signal()
	_wing_tween = _root.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_STOP)
	for source in sources:
		_pulse_room(rooms[source].root, false)
	_pulse_room(rooms[target].root, true)
	_wing_tween.tween_callback(_end_wing_signal)


func _pulse_room(room: Node3D, window: bool) -> void:
	# batch_visuals strips mesh names. The glass is the only flat, upright
	# StandardMaterial3D batch; the other contains the desk and porch bulbs.
	for node in room.get_children():
		if not node is MeshInstance3D or node.is_queued_for_deletion():
			continue
		var material := node.material_override as StandardMaterial3D
		if material == null:
			continue
		var bounds: Vector3 = node.get_aabb().size
		if (bounds.z < 0.1 and bounds.y > 0.8) != window:
			continue
		var pulse := material.duplicate() as StandardMaterial3D
		_wing_originals[node] = [material, node.visibility_range_end]
		node.material_override = pulse
		node.visibility_range_end = 48.0
		pulse.emission_enabled = true
		pulse.emission = COL_AMBER
		pulse.emission_energy_multiplier = 0.0
		_wing_tween.tween_property(pulse, ^"emission_energy_multiplier", 0.54 if window else 0.34, 0.48)
		_wing_tween.tween_interval(1.7 if window else 0.12)
		_wing_tween.tween_property(pulse, ^"emission_energy_multiplier", 0.0, 1.1 if window else 0.42)
		return


func _wing_comfort(key: String, value: Variant) -> void:
	if key in ["reduce_flash", "reduce_ui_motion"] and bool(value):
		_end_wing_signal()


func _end_wing_signal() -> void:
	if _wing_tween != null and _wing_tween.is_valid():
		_wing_tween.kill()
	_wing_tween = null
	for pane: Variant in _wing_originals:
		if is_instance_valid(pane):
			pane.material_override = _wing_originals[pane][0]
			pane.visibility_range_end = _wing_originals[pane][1]
	_wing_originals.clear()

func _advance_grid(target: int) -> void:
	# Old saves can have parts but no matching grid. Catch up only on a
	# real interaction; PowerGrid alone emits the STREETS crossing.
	if not PowerGrid.is_unlocked(_district_id):
		return
	for step in range(PowerGrid.get_stage(_district_id) + 1, target + 1):
		if not PowerGrid.advance_district(_district_id, step):
			break

func _on_parts_changed(_have: int, _need: int) -> void:
	if not is_instance_valid(_root):
		return
	if not _lamps.is_empty() and _last_focus == Wave2Flow.restoration_focus():
		return
	_lamps.clear()
	_lamp_base_energy.clear()
	for lamp in get_tree().get_nodes_in_group("streetlights"):
		if _root.is_ancestor_of(lamp):
			_lamps.append(lamp)
	_apply_lamp_route()
	_settle_stage_lights()
	_on_streetlights(_district_id)


func _apply_lamp_route() -> void:
	_stage_pending = false
	if _lamps.is_empty() or not is_instance_valid(_root):
		return
	var stage := PowerGrid.get_stage(_district_id)
	_last_focus = Wave2Flow.restoration_focus()
	var focus := _last_focus
	var ahead := Vector3.ZERO
	if focus.is_finite():
		ahead = Vector3.FORWARD.rotated(Vector3.UP, focus.y)
		focus.y = 0.0
	else:
		# Older checkpoints have no orientation. Use a fixed approach
		# landmark rather than lighting a new route at every load.
		var anchor: Vector2 = _anchors[1] if _anchors.size() > 1 else STREET_FORKS[_district_id][1]
		focus = _root.to_global(Vector3(anchor.x, 0.0, anchor.y))
	var lane := PackedVector2Array()
	var shade := Rect2()
	if _district_id == &"hospital":
		lane = PackedVector2Array(WARD_BYPASS)
		shade = WARD_CUT
	elif _district_id == &"warehouses":
		lane = PackedVector2Array(YARD_LANE)
	ShadowAndRestorationRig.apply_restoration_stage(stage, _lamps, null, focus, ahead, lane, shade)


func _settle_stage_lights() -> void:
	# All lamp stage listeners have now run. Rank once before district_powered
	# starts the actual strikes, and also on silent PowerGrid.from_dict.
	if _stage_pending:
		_apply_lamp_route()
	# Both a switch and a restored checkpoint can wake every lamp in a
	# single signal dispatch. Settle the pending ranking before the map
	# or a crossing listener samples it; the deferred flush then no-ops.
	if is_instance_valid(_root) and is_inside_tree() and get_viewport().get_camera_3d() != null:
		LightLimiter._flush()

func _on_fusebox_repaired(idx: int) -> void:
	if idx != _index or not is_instance_valid(_root):
		return
	var tension := get_node_or_null("/root/HorrorTension")
	if tension != null:
		tension.call("trigger_grid_surge_climax", idx)
		EventBus.inventory_notice.emit(LocalizationManager.t("HUD_GRID_SURGE"))
	_advance_grid(DistrictData.Stage.FULL)
	if _map != null:
		_map.call("set_progression_state", _index, _completed_indices(), 3, true)

func _on_gate_unlocked(_idx: int) -> void:
	var amber := _signal_material(COL_AMBER,1.0)
	if is_instance_valid(_indicator):
		_indicator.material_override = amber
	if is_instance_valid(_beacon_mesh):
		_beacon_mesh.material_override = amber
	_refresh_gate_sign()
	if _index + 1 < DISTRICTS.size() and DistrictManager.is_point_of_no_return(String(DISTRICTS[_index + 1])):
		EventBus.toast_requested.emit(LocalizationManager.t("NO_RETURN_WARNING"), "danger")


# City Map travel. DistrictManager owns the rules; WorldRuntime rebuilds the
# street and saves on arrival, exactly as it does for a gate.
func _on_travel(index: int) -> void:
	var id := String(DISTRICTS[index])
	if not GameManager.is_playing() or not DistrictManager.travel_refusal(id).is_empty():
		return
	_map.close_full_map()
	if is_instance_valid(_polish):
		_polish.call("transition", index, _refresh_gate_sign)
	DistrictManager.transition_to(id)


func _on_transition(next_index: int) -> void:
	if next_index < 0 or next_index >= DISTRICTS.size():
		return
	# Progression belongs to the world, not to a presentation tween that can
	# be killed/reset. The fade can still update its sign in the new world.
	_enter_next_district.call_deferred(next_index, _root.get_instance_id() if is_instance_valid(_root) else 0)
	if is_instance_valid(_polish):
		_polish.call("transition", next_index, _refresh_gate_sign)

func _enter_next_district(next_index: int, source_id: int) -> void:
	if not is_inside_tree() or Wave2Flow.get_state() != Wave2Flow.STATE_TRANSITION or next_index != _index + 1:
		return
	if not is_instance_valid(_root) or _root.get_instance_id() != source_id or not _root.is_inside_tree() or _root.is_queued_for_deletion():
		return
	if not GameManager.is_playing() or get_tree().paused:
		Wave2Flow.cancel_pending_transition()
		# Manual interaction consumes its adapter on acceptance, before
		# this deferred crossing can be interrupted. Re-arm both paths.
		var gate := _content.get_node_or_null("Wave2ExitGate") as Wave2Interactable if is_instance_valid(_content) else null
		if gate != null:
			gate._spent = false
		set_physics_process(is_instance_valid(_gate_player))
		return
	var next_id: StringName = DISTRICTS[next_index]
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null:
		dm.set("current_district", String(next_id))
	# WorldRuntime saves after the player actually arrives at the new spawn.
	EventBus.district_entered.emit(next_id)

func _queue_upgrade_notice(id: StringName) -> void:
	var hud := get_parent().get_node_or_null("HUD")
	if hud != null and hud.has_method("queue_upgrade_notice"):
		hud.queue_upgrade_notice(id)

func _on_light_stage(id: StringName, stage: int) -> void:
	if id == _district_id:
		_stage_pending = true
		_end_wing_signal()
		_lamp_base_energy.clear()
		if stage == DistrictData.Stage.FULL:
			Wave2Flow.sync_restored_grid()
			if id == &"suburbs":
				_queue_upgrade_notice(id)
		call_deferred("_on_streetlights", id)

func _on_streetlights(_id: StringName) -> void:
	# Deferred from a light-stage signal: the district may already be torn down.
	if not is_inside_tree() or _map == null or not is_instance_valid(_root):
		return
	_lit.clear()
	var changed := false
	for spot in LightLimiter.active_streetlights:
		if not _active_lamp(spot):
			continue
		if _lit.size() >= _mapped_lamps.size() or _mapped_lamps[_lit.size()] != spot.get_instance_id():
			changed = true
		_lit.append(spot)
	if not changed and _mapped_lamps.size() == _lit.size():
		return
	_mapped_lamps.clear()
	_map.call("clear_lit_streetlights")
	for spot in _lit:
		_mapped_lamps.append(spot.get_instance_id())
		var radius := tan(deg_to_rad(spot.spot_angle)) * (spot.global_position.y - _root.global_position.y)
		_map.call("register_lit_streetlight", spot.global_position, maxf(0.0,radius))

func _configure_map() -> void:
	if _map == null or not is_instance_valid(_root) or not is_instance_valid(_gate_zone):
		return
	var rects: Array[Rect2] = []
	var skyline: Node = _root.find_child("Skyline", true, false)
	if skyline == null:
		return
	_needs_map = false
	_mapped_lamps.clear()
	if skyline.has_method("get_footprints"):
		var raw: Variant = skyline.call("get_footprints")
		if raw is Array:
			for r in raw:
				if r is Rect2:
					rects.append(r)
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(_district_id))
	for room: Dictionary in _root.get_meta("district_rooms", []):
		var bounds: AABB = room.aabb
		rects.append(Rect2(Vector2(bounds.position.x, bounds.position.z),
			Vector2(bounds.size.x, bounds.size.z)))
	var gate := _root.to_local(_gate_zone.global_position)
	_map.call("configure_district", _index, -half, half,
		rects, Vector2(gate.x, gate.z), true)
	var flow := get_node_or_null("/root/Wave2Flow")
	if flow != null:
		_map.call("set_progression_state", _index, _completed_indices(), flow.call("get_step_number"), flow.call("is_gate_unlocked"))

	_on_streetlights(_district_id)

func _completed_indices() -> Array:
	var flow := get_node_or_null("/root/Wave2Flow")
	if flow == null:
		return []
	return flow.call("get_completed_districts")

func _on_locale(_lang: String) -> void:
	_refresh_gate_sign()

func _on_safe_zone(is_inside: bool) -> void:
	var music := get_node_or_null("/root/MusicManager")
	if music == null or is_inside == false:
		return
	if music.has_method("is_in_combat") and bool(music.call("is_in_combat")):
		return
	if music.has_method("set_mood"):
		music.call("set_mood", MusicDirector.Mood.AMBIENT)

func _on_map_opened() -> void:
	var ui := get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method("close"):
		ui.call("close", &"city_map")
	_set_map_toast_visibility(true)

func _on_map_closed() -> void:
	_set_map_toast_visibility(false)

func _set_map_toast_visibility(map_open: bool) -> void:
	var toasts := get_parent().get_node_or_null("ToastManager")
	if toasts != null:
		toasts.set_progression_map_open(map_open)

func _process(delta: float) -> void:
	if not GameManager.is_playing() or get_tree().paused:
		return
	var player := GameManager.player as Node3D
	if player == null:
		return
	_tension_poll -= delta
	var tension_due := _tension_poll <= 0.0
	if tension_due:
		_tension_poll = 0.15
		_apply_tension_to_world()
	for i in mini(4, _enemy_refresh.size()):
		var enemy: Variant = _enemy_refresh.pop_back()
		if is_instance_valid(enemy) and enemy is BaseMonster:
			_on_enemy_spawned(enemy)
	_lamp_poll -= delta
	if _lamp_poll <= 0.0 and not tension_due:
		_lamp_poll = 0.5
		_on_streetlights(_district_id)
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 0.12
	var flash: SpotLight3D = player.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight") as SpotLight3D
	var on: bool = bool(player.get("flashlight_enabled")) and flash != null and flash.visible
	_scout_lane(flash if on else null)
	if _map == null:
		return
	if _needs_map:
		_configure_map()
	if on:
		_map.call("update_player_illumination", player.global_position, flash.global_rotation.y,
			true, flash.spot_range, flash.spot_angle, flash.global_position)
	else:
		_map.call("update_player_illumination", player.global_position, player.global_rotation.y, false)

## Reads the DistrictData resource once per district so the 11 authored
## fog/cold/mob profiles are real gameplay values, not just simulator input.
func _apply_district_profile(district_id: StringName) -> void:
	var district_fog: float = 0.02
	var district_cold: float = 1.0
	var pg := get_node_or_null("/root/PowerGrid")
	if pg != null and pg.has_method("get_district"):
		var data: Variant = pg.call("get_district", district_id)
		if data is DistrictData:
			var district: DistrictData = data as DistrictData
			district_fog = maxf(0.001, district.fog_density)
			district_cold = maxf(0.1, district.cold_mult)
	var tension := get_node_or_null("/root/HorrorTension")
	var active: Dictionary = {} if tension == null else tension.call("get_active_mutator")
	var we := get_tree().root.get_node_or_null("Main3D/WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		if _env_base_fog < 0.0:
			_env_base_fog = 0.017
		var fog_mult: float = float(active.get("fog_mult", 1.0))
		we.environment.fog_density = clampf(_env_base_fog * lerpf(1.0, (district_fog / 0.02) * fog_mult, 0.22), 0.016, 0.020)
	var gd := get_node_or_null("/root/GameplayDirector")
	if gd != null:
		var cold_mult: float = float(active.get("cold_mult", 1.0))
		gd.set("tension_cold_mult", clampf(cold_mult * district_cold, 0.5, 2.0))


## Connects all three mechanics to live nodes without extra HUD buttons:
## streetlamp flicker, stalker speed/hearing and the flashlight beam multiplier.
func _apply_tension_to_world() -> void:
	var tension := get_node_or_null("/root/HorrorTension")
	if tension == null:
		return
	var flicker: float = float(tension.call("get_streetlamp_flicker_multiplier"))
	for spot in LightLimiter.active_streetlights:
		if not _active_lamp(spot):
			continue
		var key: int = spot.get_instance_id()
		if not _lamp_base_energy.has(key):
			_lamp_base_energy[key] = spot.light_energy
		var energy := float(_lamp_base_energy[key]) * flicker
		if not is_equal_approx(spot.light_energy, energy):
			spot.light_energy = energy
	var spd: float = float(tension.call("get_enemy_speed_multiplier"))
	var hearing: float = float(tension.call("get_enemy_hearing_multiplier"))
	if spd == _enemy_speed and hearing == _enemy_hearing:
		return
	# Only a mutator/surge change needs a refresh. New pool activations
	# receive the same values on spawn, even if the total count is stable.
	_enemy_speed = spd
	_enemy_hearing = hearing
	_enemy_refresh = get_tree().get_nodes_in_group(&"enemies")

func _on_enemy_spawned(enemy: Node3D) -> void:
	if _enemy_speed >= 0.0 and enemy is BaseMonster and not enemy.is_queued_for_deletion():
		enemy.tension_speed_mult = _enemy_speed
		enemy.tension_hearing_mult = _enemy_hearing

func _active_lamp(spot: SpotLight3D) -> bool:
	return (is_instance_valid(_root) and is_instance_valid(spot) and spot.is_visible_in_tree()
		and spot.light_energy > 0.0 and _root.is_ancestor_of(spot)
		and spot.get_parent().has_method(&"is_powered") and spot.get_parent().is_powered())

func _tick_safe_zone(delta: float, player: Node3D, charge: float, heat: float) -> Vector2:
	# Called inside the survival physics step before either meter is written.
	if not LightGrid.is_lit(player.global_position, 0.3):
		Wave2Flow.tick_safe_zone_meters(delta, false, 0.0, 0.0)
		return Vector2.INF  # Keep the original double precision outside pools.
	return Wave2Flow.tick_safe_zone_meters(delta, true, charge, heat)

func _make_diode_bank_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.062, 0.036, 0.024)
	for row in 2:
		for col in 3:
			var pos := Vector3((float(col) - 1.0) * 0.145, (0.5 - float(row)) * 0.095, 0.0)
			st.append_from(bm, 0, Transform3D(Basis.IDENTITY, pos))
	return st.commit()
