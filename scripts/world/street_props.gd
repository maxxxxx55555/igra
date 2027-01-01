extends Node3D
class_name CityStreetProps
## Reads StreetBuilder.roads, spawns poles+lamps+benches+trees+cones per theme.

@export var street_builder_path: NodePath
@export var density: float = 1.0
@export var random_seed: int = 0

const _DUST_MOTES := preload("res://scripts/effects/dust_motes.gd")
const _Physics := preload("res://scripts/world/physics_props.gd")
var ground: _Physics.Ground

# Optional Web asset provider: district construction only; no disk checks per frame.
var _models: Script
var _rng := RandomNumberGenerator.new()
static var _compact_pole: ArrayMesh
static var _compact_poles: Dictionary = {}
static var _pole_family := -1
static var _shared_lamp: CylinderMesh
static var _shared_halo_quad: QuadMesh
static var _lamp_model_cache: Dictionary = {}
static var _soaked_cache: Dictionary = {}
static var _bark_mat_cache: StandardMaterial3D
static var _bollard_mat_cache: Dictionary = {}
enum Post { CURVED, GARDEN, CIVIC, MAST }
# Each arm meets the same wire lug and light socket. Only the neck bends.
const GARDEN_ARM: Array[Vector3] = [Vector3(0, 3.95, 0), Vector3(0, 4.3, 0), Vector3(0.22, 4.69, 0), Vector3(0.58, 4.84, 0), Vector3(0.94, 4.77, 0), Vector3(1.16, 4.44, 0)]
const CIVIC_ARM: Array[Vector3] = [Vector3(0, 3.95, 0), Vector3(0, 4.3, 0), Vector3(0.18, 4.38, 0), Vector3(1.08, 4.38, 0), Vector3(1.16, 4.44, 0)]
const YARD_ARM: Array[Vector3] = [Vector3(0, 3.95, 0), Vector3(0, 4.3, 0), Vector3(0, 5.12, 0), Vector3(1.16, 4.93, 0), Vector3(1.16, 4.44, 0)]

class StreetGrade extends _Physics.Ground:
	var crown := 0.21

	func _init(streets: StreetBuilder) -> void:
		super(streets)
		_kerbs = streets.kerb_spans
		crown = streets.kerb_top

	func height(at: Vector3) -> float:
		var sampled := super.height(at)
		return crown if is_equal_approx(sampled, 0.21) else sampled

var _pole: Mesh
var _lamp: CylinderMesh
var _bench: Mesh
var _trunk_height: float = 2.5
var _leaf: Mesh
var _cone: Mesh

## P2 (THEME UNIFICATION wave): same batching for the other static,
## never-reactive props street_props.gd spawns - benches/trees/cones never
## change appearance after spawn (no signal hookups, no _process), so like
## the streetlights they're pure MultiMesh candidates.
var _bench_positions: Array[Vector3] = []
var _tree_positions: Array[Vector3] = []
var _cone_positions: Array[Vector3] = []

## P3: local-space positions of every streetlight_3d.tscn instance spawned
## this build() pass, so their static Pole/Lamp meshes can be batched into
## two MultiMeshInstance3D draw calls afterwards instead of 2 draw calls
## PER lamp (RESCUE WAVE measured 370 draw calls/scene; this was the
## identified but previously-unfixed root cause).
var _lamp_local_positions: Array[Vector3] = []
var _lamp_frames: Array[Basis] = []
var lamp_heads: Array[Vector3] = []

## Emission of the batched lamp heads per power stage (DARK, PARTIAL, STREETS,
## FULL): a district's lamps must read dead in the dark, that is the game's
## namesake beat. Before rc15 the heads glowed at 1.6 in every stage and, from a
## distance, read as a starfield.
const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const _LampHead := preload("res://scripts/world/lamp_head.gd")
const _HARDWARE := preload("res://scripts/world/lamp_hardware.gd")
const _LampGround := preload("res://scripts/world/lamp_ground.gd")
var _lamp_mat: ShaderMaterial
var _lamp_ramp: Tween
var _lamp_stage := -1
var _halo_mat: ShaderMaterial
var _district_id: StringName = &""
const _HALO_ALPHA: Array[float] = [0.0, 0.34, 0.50, 0.66]
## The halo of a lamp, edge to edge, close by. It swells with distance (lamp_halo.gdshader).
const _HALO_M := 2.5
const _HALO := preload("res://assets/shaders/lamp_halo.gdshader")

const _TEX_BRICK       := "res://assets/textures/environment/brick.webp"
const _TEX_RUSTY_METAL := "res://assets/textures/environment/rusty_metal.webp"
const _TEX_STREETLIGHT := "res://assets/textures/surfaces/streetlight_metal_512.webp"
const _TEX_BENCH       := "res://assets/textures/surfaces/bench_wood_512.webp"

## Returns a StandardMaterial3D with albedo_texture loaded from path.
## Falls back to albedo_color if the texture file is missing.
static func _wall_material(tex_path: String, fallback_color: Color) -> StandardMaterial3D:
	return _prop_material(tex_path, fallback_color, 0.9, 0.0)

## Same idea as _wall_material() but for props: optional texture, always a
## deliberate roughness/metallic so nothing renders at the engine's flat-grey
## default (roughness 1 / metallic 0 / albedo ~0.8,0.8,0.8).
static func _prop_material(tex_path: String, fallback_color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = fallback_color
	if not tex_path.is_empty():
		var tex: Texture2D = load(tex_path)
		if tex:
			mat.albedo_texture = tex
	mat.roughness = roughness
	mat.metallic = metallic
	return mat

func _ready() -> void:
	# Discover the sibling package only when installed.
	var library_path := "res://scripts/world".path_join("glb_asset_library.gd")
	if ResourceLoader.exists(library_path):
		_models = load(library_path) as Script
	_rng.seed = random_seed if random_seed != 0 else hash(str(global_position))
	_init_meshes()
	if is_instance_valid(UIManager) and UIManager.is_boot_curtain_active():
		call_deferred("_start_build")
	else:
		call_deferred("build")

## Segment counts of the batched props: a bulb of 8 x 4 is 64 triangles.
const BULB_SEGMENTS := 8
const BULB_RINGS := 1
const POST_SEGMENTS := 8

func _init_meshes() -> void:
	_pole = _HARDWARE.pole_mesh()
	if _shared_lamp == null:
		_shared_lamp = CylinderMesh.new()
		_shared_lamp.top_radius = 0.08
		_shared_lamp.bottom_radius = 0.072
		_shared_lamp.height = 0.044
		_shared_lamp.radial_segments = BULB_SEGMENTS
		_shared_lamp.rings = BULB_RINGS
	_lamp = _shared_lamp
	_bench = DETAIL.module(&"bench_bin")
	_trunk_height = 2.5
	_cone = DETAIL.module(&"bollard")

## P2 (EMISSIVE FIX + PERF wave): D1 draw calls measured 234 with full
## density on every tier - benches/trees/cones are the only remaining
## lever (poles are the namesake prop, streetlights already batched).
## LOW skips every other candidate slot (s % 2) rather than truncating
## the finished array, so spacing along the street stays even instead
## of leaving one dense half and one empty half. MED/HIGH/ULTRA unchanged.
var _low_tier: bool = false
## Milliseconds the deferred build() took (props, lamps, skyline), for WorldRuntime.get_last_load_stats().
var build_ms: float = 0.0
var chunk_progress: float = 0.0
const _POLE_BUDGET_MS := 14.0
var _build_accum_usec: int = 0
var _build_phase: int = 0
var _build_sb: Node
var _slot_queue: Array[Array] = []
var _slot_idx: int = 0

## A pole pair, and with it a bench, a tree or a cone now and then, every 16 m of a road whatever the tile size of the street is (the walk is built of 2 m tiles, and a step counted in tiles put every pole in the first third).
const POLE_SPACING_M: float = 16.0

static func pole_distances(length: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for s in maxi(1, int(length / POLE_SPACING_M)):
		out.append(float(s) * POLE_SPACING_M)
	return out

var _room_keepouts: Array[Rect2] = []

func _schedule_step() -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		var tree := get_tree()
		if tree != null and not tree.process_frame.is_connected(_step_build):
			tree.process_frame.connect(_step_build, CONNECT_ONE_SHOT)

func _start_build() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var sb: Node = get_node_or_null(street_builder_path)
	if sb == null:
		return
	_build_sb = sb
	_build_accum_usec = 0
	_build_phase = 0
	_slot_queue.clear()
	_slot_idx = 0
	chunk_progress = 0.05
	var t0 := Time.get_ticks_usec()
	_low_tier = int(SettingsManager.get_setting("graphics_tier", 2)) == 0
	var district_id: StringName = sb.get("district_id") if "district_id" in sb else &""
	_district_id = district_id
	ground = StreetGrade.new(sb as StreetBuilder)
	_build_skyline(sb, district_id)
	_build_interiors(DistrictArchitect11.blueprint(district_id), sb)
	ground.reserved.append_array(_room_keepouts)
	ground.reserved.append_array(get_node("Skyline").get_footprints())
	_reserve_frontage()
	for road in sb.roads:
		var distances := pole_distances(float(road.get("length", 0.0)))
		for s in distances.size():
			_slot_queue.append([road, s, distances[s]])
	_build_accum_usec += Time.get_ticks_usec() - t0
	_build_phase = 1
	chunk_progress = 0.25
	_schedule_step()

func _step_build() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(_build_sb):
		_build_sb = null
		_slot_queue.clear()
		return
	var sb := _build_sb
	var t0 := Time.get_ticks_usec()
	if _build_phase == 1:
		var total := maxi(1, _slot_queue.size())
		while _slot_idx < _slot_queue.size():
			var entry: Array = _slot_queue[_slot_idx]
			var road: Dictionary = entry[0]
			var s: int = int(entry[1])
			var dist: float = float(entry[2])
			var pos: Vector3 = sb.road_pos_at(road, dist)
			_spawn_pole_pair(pos, road, _district_id)
			var slot_ok: bool = not _low_tier or s % 2 == 0
			if slot_ok and _rng.randf() < 0.30 * density:
				_spawn_bench(pos, road)
			if slot_ok and _rng.randf() < 0.25 * density:
				_spawn_tree(pos, road)
			if slot_ok and _rng.randf() < 0.15 * density:
				_spawn_cone(pos, road)
			_slot_idx += 1
			if float(Time.get_ticks_usec() - t0) / 1000.0 >= _POLE_BUDGET_MS:
				break
		_build_accum_usec += Time.get_ticks_usec() - t0
		chunk_progress = 0.25 + 0.45 * (float(_slot_idx) / float(total))
		if _slot_idx >= _slot_queue.size():
			_slot_queue.clear()
			_build_phase = 2
		_schedule_step()
		return
	if _build_phase == 2:
		_fill_lamp_gaps(sb, _district_id)
		_build_streetlight_multimesh()
		_reserve_street_slots()
		var motes: Node = _DUST_MOTES.new()
		add_child(motes)
		_tune_motes(motes)
		_build_accum_usec += Time.get_ticks_usec() - t0
		_build_phase = 3
		chunk_progress = 0.80
		_schedule_step()
		return
	if _build_phase == 3:
		_finish_dressing(sb)
		# Built over several frames, the lamps looked for their batches before these existed.
		for lamp in get_children():
			if lamp.has_method(&"_bind_batches"):
				lamp.call(&"_bind_batches")
		_build_accum_usec += Time.get_ticks_usec() - t0
		_build_sb = null
		_build_phase = 4
		chunk_progress = 1.0
		build_ms = maxf(0.001, float(_build_accum_usec) / 1000.0)
		_finish_street.call_deferred()

func _finish_dressing(sb: Node) -> void:
	var dressing: Node3D = preload("res://scripts/world/district_dressing.gd").new()
	dressing.name = "DistrictDressing"
	add_child(dressing)
	dressing.call("build", _district_id, sb)
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 2:
		# The iron of a closed cover is flush with asphalt at grazing
		# angles. Never touch the shaft, warning posts or collision.
		for i in 3:
			var cover := dressing.get_node_or_null("Manhole%d" % i)
			if cover != null and not cover.get("open_well"):
				for child in cover.get_children():
					if child is MeshInstance3D and child.mesh is CylinderMesh:
						child.visibility_range_end = 17.0
						child.visibility_range_end_margin = 0.5

func build() -> void:
	var started: int = Time.get_ticks_usec()
	var sb: Node = get_node_or_null(street_builder_path)
	if sb == null:
		return
	_slot_queue.clear()
	_build_sb = null
	_build_phase = 4
	_low_tier = int(SettingsManager.get_setting("graphics_tier", 2)) == 0
	var district_id: StringName = sb.get("district_id") if "district_id" in sb else &""
	_district_id = district_id
	ground = StreetGrade.new(sb as StreetBuilder)
	_build_skyline(sb, district_id)
	_build_interiors(DistrictArchitect11.blueprint(district_id), sb)
	ground.reserved.append_array(_room_keepouts)
	ground.reserved.append_array(get_node("Skyline").get_footprints())
	_reserve_frontage()
	for road in sb.roads:
		var distances := pole_distances(float(road.get("length", 0.0)))
		for s in distances.size():
			var pos: Vector3 = sb.road_pos_at(road, distances[s])
			_spawn_pole_pair(pos, road, district_id)
			var slot_ok: bool = not _low_tier or s % 2 == 0
			if slot_ok and _rng.randf() < 0.30 * density:
				_spawn_bench(pos, road)
			if slot_ok and _rng.randf() < 0.25 * density:
				_spawn_tree(pos, road)
			if slot_ok and _rng.randf() < 0.15 * density:
				_spawn_cone(pos, road)
	_fill_lamp_gaps(sb, district_id)
	_build_streetlight_multimesh()
	_reserve_street_slots()
	var motes: Node = _DUST_MOTES.new()
	add_child(motes)
	_tune_motes(motes)
	_finish_dressing(sb)
	_finish_street.call_deferred()
	chunk_progress = 1.0
	build_ms = float(Time.get_ticks_usec() - started) / 1000.0

# Two setpieces need an actual pavement rather than a generic patch of
# turf. Claim the footprint before the seeded street furniture is seated.
var frontage := Transform3D.IDENTITY

static var _fitted_cache: Dictionary = {}

# Fit an imported prop to its reserved lot without distorting its proportions,
# changing collisions, touching the library cache or losing per-surface materials.
static func fitted_model(provider: Script, key: StringName, slot: AABB) -> Mesh:
	if provider == null or not provider.has_method(&"get_mesh"):
		return null
	var source := provider.call(&"get_mesh", key, null) as Mesh
	if source == null or source.get_surface_count() == 0:
		return null
	var cache_key := "%s|%d|%s|%s" % [key, source.get_instance_id(), slot.position, slot.size]
	if _fitted_cache.has(cache_key):
		return _fitted_cache[cache_key] as Mesh
	var bounds := source.get_aabb()
	if not bounds.is_finite() or minf(bounds.size.x, minf(bounds.size.y, bounds.size.z)) < 0.001:
		return null
	# W08: Imported vehicles can have their long axis along Z while the slot runs along X.
	# Rotate the longest horizontal axis to match the slot BEFORE uniform scaling.
	var axes := Basis.IDENTITY
	if key in [&"car_sedan", &"car_van"] and (bounds.size.x > bounds.size.z) != (slot.size.x > slot.size.z):
		axes = Basis(Vector3.UP, PI * 0.5)
	var turned_bounds := Transform3D(axes, Vector3.ZERO) * bounds
	var ratio := slot.size / turned_bounds.size
	var factor := minf(ratio.x, minf(ratio.y, ratio.z))
	var source_foot := Vector3(turned_bounds.get_center().x, turned_bounds.position.y, turned_bounds.get_center().z)
	var target_foot := Vector3(slot.get_center().x, slot.position.y, slot.get_center().z)
	var fit := Transform3D(Basis.from_scale(Vector3.ONE * factor) * axes, target_foot - source_foot * factor)
	var mesh := ArrayMesh.new()
	var fallback: Material
	if provider.has_method(&"get_material_override"):
		fallback = provider.call(&"get_material_override", key) as Material
	for i in source.get_surface_count():
		if source is ArrayMesh and (source as ArrayMesh).surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var st := SurfaceTool.new()
		st.append_from(source, i, fit)
		var original := source.surface_get_material(i)
		st.set_material(original if original != null else fallback)
		st.commit(mesh)
	if mesh.get_surface_count() > 0:
		_fitted_cache[cache_key] = mesh
		return mesh
	return null

func _reserve_frontage() -> void:
	if _district_id not in [&"suburbs", &"hospital"]:
		return
	var clear: Array[Vector2] = []
	for node in get_tree().get_nodes_in_group(&"interactable"):
		if node is Node3D and get_parent().is_ancestor_of(node):
			var at := to_local(node.global_position)
			clear.append(Vector2(at.x, at.z))
	var relay := Wave2GameBridge.RELAY_OFFSETS[0]
	if _district_id == &"suburbs":
		# The raised flag, at local +X, is the last beat before the coil.
		for at: Vector3 in [Vector3(-12.88, 0, -4.6), Vector3(-4.5, 0, -14.55), Vector3(-13, 0, -17.5)]:
			var toward := relay - at
			if _claim_walk(at, atan2(-toward.z, toward.x), Vector3(2.48, 1.6, 0.6), clear):
				return
	else:
		# Park the stretcher beside a real ward threshold, parallel to
		# the facade. Leave the steps and the kerb completely clear.
		for room in get_parent().get_meta(&"district_rooms", []):
			var door_frame: Basis = room.root.basis
			for side: float in [-1.0, 1.0]:
				var at: Vector3 = to_local(room.doorway_world) + door_frame.z * 0.73 + door_frame.x * side * 2.58
				if _claim_walk(at, door_frame.get_euler().y, Vector3(2.66, 0.9, 0.82), clear):
					return

func _claim_walk(at: Vector3, yaw: float, extent: Vector3, clear: Array[Vector2]) -> bool:
	at.y = ground.height(at)
	var pose := Transform3D(Basis(Vector3.UP, yaw), at)
	var box := pose * AABB(-extent * 0.5, extent)
	var area := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	if not ground._fits(area, Vector2(at.x, at.z), clear, _Physics.Ground.Site.WALK):
		return false
	for corner in [area.position, area.end, Vector2(area.position.x, area.end.y), Vector2(area.end.x, area.position.y)]:
		if not is_equal_approx(ground.height(Vector3(corner.x, 0, corner.y)), 0.06):
			return false
	frontage = pose
	ground.protect(box)
	ground.reserved.append(area)
	return true

## The bridge also builds deferred. Do not sample an outgoing district on fast swaps.
func _finish_street() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or get_parent().is_queued_for_deletion():
		return
	DistrictLoot.settle(get_parent(), ground)
	# Spawn markers denote floor level. Dormant monsters cannot resolve penetration.
	for actor in get_parent().get_children():
		if actor is CharacterBody3D and actor.is_in_group(&"monsters"):
			var collider := actor.get_node_or_null("CollisionShape3D") as CollisionShape3D
			if collider and collider.shape is CapsuleShape3D:
				var feet: float = collider.position.y - collider.shape.height * 0.5
				actor.position.y = maxf(actor.position.y, ground.height(actor.position) - feet)
	_Physics.populate(self, ground, _district_id)
	_compose_street()
	_build_prop_multimesh()
	var detail := get_node_or_null("DistrictDressing/B10Setpieces")
	if detail != null and detail.has_method(&"build_pockets"):
		detail.call(&"build_pockets", _district_id, self, ground)
	ground = null


## The backdrop ring of buildings and the dark ground (skyline.gd). Its windows
## replace the floating window wall the district scenes still carry.
func _build_skyline(sb: Node, district_id: StringName) -> void:
	var half := 0.0
	for road in sb.roads:
		half = maxf(half, maxf(float(road.end.x), float(road.end.y)) * float(sb.grid_spacing) * 0.5)
	var skyline := CitySkyline.new()
	skyline.name = "Skyline"
	add_child(skyline)
	skyline.build(district_id, half, not _low_tier)
	# Match the earth plane to GroundBody, just below the tile tops.
	skyline.get_node("DarkGround").position.y = CitySkyline.GROUND_TOP
	_compact_facade_bays(skyline)
	_update_facade_range(skyline, int(SettingsManager.get_setting("graphics_tier", 2)))
	if not EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.connect(_on_setting_changed)
	_bound_ring_detail(skyline, DistrictArchitect11.half_size(DistrictArchitect11.blueprint(district_id)))
	var floating_windows := get_node_or_null("../EmissiveWindows")
	if floating_windows != null and skyline.has_node("Windows"):
		floating_windows.visible = false

func _bound_ring_detail(skyline: Node3D, half_size: Vector2) -> void:
	# Each detail MultiMesh wraps the whole perimeter. Its average position
	# is in the road, not at the wall. Use an inner exclusion radius in which
	# the nearest possible wall is still >18 m away. No per-frame script.
	if int(SettingsManager.get_setting("graphics_tier", 2)) > 2:
		return
	var inner := minf(half_size.x, half_size.y) - 18.0
	if inner <= 1.0:
		return
	for path in ["FacadeTrim", "WindowSills", "FacadePipes", "WindowBoards", "WindowUnits",
			"FacadeFrontage/EntryFrames", "FacadeFrontage/Metalwork", "FacadeFrontage/RoofHardware", "FacadeFrontage/Recesses"]:
		var detail := skyline.get_node_or_null(path) as MultiMeshInstance3D
		if detail == null:
			continue
		# Centre the AABB on the ring origin by expanding, never cropping.
		var box := detail.get_aabb()
		detail.custom_aabb = box.merge(AABB(-box.end, box.size))
		detail.visibility_range_begin = inner
		detail.visibility_range_begin_margin = 1.0

func _build_interiors(plan: Dictionary, streets: Node) -> void:
	var half := DistrictArchitect11.half_size(plan)
	var rooms: Array[Dictionary] = []
	var occupied: Array[AABB] = []
	_room_keepouts.clear()
	var skyline: Node = get_node("Skyline")
	var footprint := Vector2(7.2, 5.6)
	for rect: Rect2 in skyline.get_footprints() + streets.road_footprints():
		occupied.append(AABB(Vector3(rect.position.x, -1, rect.position.y), Vector3(rect.size.x, 9, rect.size.y)))
	# Loot is populated before deferred construction. Reserve the oriented
	# shells too, or a sidewalk locker can end up inside a relay room.
	for spot in get_tree().get_nodes_in_group(&"hiding_spot"):
		if spot is HidingSpot and get_parent().is_ancestor_of(spot):
			var size: Vector3 = HidingSpot.TYPE_SIZES[spot.spot_type]
			var local: Transform3D = global_transform.affine_inverse() * spot.global_transform
			var shell := local * AABB(Vector3(-size.x * 0.5, 0.0, -size.z * 0.5), size)
			occupied.append(shell)
			var visual := spot.get_node_or_null("Mesh") as MeshInstance3D
			if visual != null and visual.mesh != null:
				shell = shell.merge(local * visual.transform * visual.mesh.get_aabb())
			ground.protect(shell)
	for item in get_tree().get_nodes_in_group(&"interactable"):
		if not (item is Node3D) or not get_parent().is_ancestor_of(item) or item is HidingSpot:
			continue
		var script_obj := item.get_script() as Script
		if script_obj == null:
			continue
		var script_path := script_obj.resource_path
		if not (script_path.ends_with("craft_station.gd") or script_path.ends_with("bed.gd")):
			continue
		var span: Vector3 = script_obj.get_script_constant_map().get("SIZE", Vector3(1.4, 1.0, 0.8))
		var local: Transform3D = global_transform.affine_inverse() * (item as Node3D).global_transform
		var shell := local * AABB(Vector3(-span.x * 0.5, 0.0, -span.z * 0.5), span)
		occupied.append(shell.grow(0.4))
		ground.protect(shell)
	for i in int(plan.enterable_count):
		var preferred_side := -1.0 if i % 2 == 0 else 1.0
		var preferred_x := half.x * (-0.24 if i < 2 else 0.24)
		var best_distance := INF
		var origin := Vector3.ZERO
		var yaw := 0.0
		for road: Dictionary in streets.roads:
			var lateral: bool = road.dir == "h"
			var start: Vector3 = streets.road_pos_at(road, 0.0)
			var along := Vector3.RIGHT if lateral else Vector3.BACK
			var across := Vector3.BACK if lateral else Vector3.RIGHT
			var lot_size := footprint if lateral else Vector2(footprint.y, footprint.x)
			var offset: float = float(streets.road_width) * 0.5 + float(streets.sidewalk_width) + footprint.y * 0.5 + 0.58
			for facing: float in [-1.0, 1.0]:
				for metre: int in range(ceili(footprint.x * 0.5), floori(float(road.length) - footprint.x * 0.5)):
					var candidate := start + along * metre - across * facing * offset
					candidate.y = 0.0
					if absf(candidate.x) + lot_size.x * 0.5 >= half.x or absf(candidate.z) + lot_size.y * 0.5 >= half.y:
						continue
					var distance: float = absf(candidate.x - preferred_x) + absf(candidate.z - preferred_side * half.y) * 1.35
					if distance >= best_distance or not NativePbrEnterableBuilder.is_lot_clear(candidate, lot_size, occupied):
						continue
					best_distance = distance
					origin = candidate
					yaw = atan2(across.x * facing, across.z * facing)
		if best_distance == INF:
			continue
		var info := NativePbrEnterableBuilder.build(self, str(i + 1), origin, yaw,
			footprint.x, footprint.y, plan.enterable_themes[i], int(plan.index))
		rooms.append(info)
		var bounds: AABB = info.aabb
		occupied.append(bounds)
		_room_keepouts.append(Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z).grow(0.65))
	get_parent().set_meta("district_rooms", rooms)
	var pre_children: int = get_child_count()
	EnterableBuildingBuilder.batch_visuals(self, rooms)
	_compact_enterables(pre_children)
	skyline.dress_courtyards(_room_keepouts)


## Shift along the road so a prop clears the streetlight pole that stands at each step.
func _along(road: Dictionary) -> Vector3:
	return Vector3(3.0, 0.0, 0.0) if String(road.get("dir", "h")) == "h" else Vector3(0.0, 0.0, 3.0)

func _side_offset(road: Dictionary, dist: float) -> Vector3:
	var dir: String = String(road.get("dir", "h"))
	return Vector3(0.0, 0.0, dist) if dir == "h" else Vector3(dist, 0.0, 0.0)

## streetlight_3d.tscn (real pole mesh, SpotLight3D+OmniLight3D, hum audio,
## visibility Area3D, and — the point of switching to it — a live
## EventBus.district_stage_changed hookup) already existed unwired the
## whole time; this file's own poles were flat emissive decals with no
## actual Light3D and never reacted to district power stage at all, which
## quietly broke the game's namesake "darkness -> restored power" beat.
## See docs/KNOWN_ISSUES.md. legacy_streetlights=true restores the old
## decals if the real prop ever needs to be bypassed again.
const _STREETLIGHT_3D := preload("res://scenes/props/streetlight_3d.tscn")

func _spawn_pole_pair(center: Vector3, road: Dictionary, district_id: StringName) -> void:
	var streets := get_node(street_builder_path) as StreetBuilder
	var axis := _along(road).normalized()
	if maxf(absf(center.x), absf(center.z)) > 25.0:
		# Out there one post is enough, on alternate sides. Where its own side is full, the other one takes it.
		var which := -1 if posmod(floori(center.dot(axis) / POLE_SPACING_M), 2) == 0 else 1
		if not _stand_post(streets, center, road, axis, which, district_id):
			_stand_post(streets, center, road, axis, -which, district_id)
		return
	for side: int in [-1, 1]:
		_stand_post(streets, center, road, axis, side, district_id)

func _stand_post(streets: StreetBuilder, center: Vector3, road: Dictionary, axis: Vector3, side: int, district_id: StringName) -> bool:
	var outward := _side_offset(road, float(side))
	for shift: float in [0.0, 2.0, -2.0, 4.0, -4.0, 6.0, -6.0, 8.0, -8.0]:
		var at := streets.curb_site(road, center + axis * shift, outward)
		if _clear_post(at):
			_spawn_streetlight(at, district_id, -outward)
			return true
	return false

func _clear_post(at: Vector3) -> bool:
	if not at.is_finite() or is_room_reserved(at):
		return false
	var point := Vector2(at.x, at.z)
	if point.distance_squared_to(Vector2(ground.arrival.x, ground.arrival.z)) < 4.0:
		return false
	if _district_id == &"park" and point.distance_squared_to(Vector2(-16.2, -15.75)) < 9.0:
		return false
	for other: Vector3 in _lamp_local_positions:
		if point.distance_squared_to(Vector2(other.x, other.z)) < 9.0:
			return false
	return ground.separated(Rect2(point, Vector2.ZERO).grow(StreetBuilder.FOOT_RADIUS), 0.3)

func _spawn_streetlight(at: Vector3, district_id: StringName, inward: Vector3) -> void:
	var frame := Basis(inward, Vector3.UP, inward.cross(Vector3.UP))
	at.y = ground.height(at)
	ground.avoid(at, 0.35)
	if ProjectSettings.get_setting("world/legacy_streetlights", false):
		_spawn_legacy(Transform3D(frame, at))
		return
	var lamp: Node3D = _STREETLIGHT_3D.instantiate()
	lamp.set("district_id", district_id)
	lamp.set("mesh_visible", false)
	lamp.transform = Transform3D(frame, at)
	_lamp_frames.append(frame)
	lamp_heads.append(lamp.transform * _LAMP_HEAD_OFFSET)
	add_child(lamp)
	_lamp_local_positions.append(lamp.position)

## Irregular streets can leave an entire block without a fixture. Fill only those
## gaps at valid kerb sites beside roads, using the same live
## streetlights and visual batches as the regular road pairs.
func _fill_lamp_gaps(streets: Node, district_id: StringName) -> void:
	if ProjectSettings.get_setting("world/legacy_streetlights", false):
		return
	var grid: float = streets.grid_spacing
	var counts: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	for at: Vector3 in _lamp_local_positions:
		counts[_lamp_block(at, grid)] += 1
	if counts.min() >= 2:
		return
	var keepouts: Array[Rect2] = _room_keepouts.duplicate()
	for bounds: Rect2 in get_node("Skyline").get_footprints():
		keepouts.append(bounds.grow(0.5))
	# Match the dressing's 1.8 m clearance, converted into this district's space.
	for group: StringName in [&"interactable", &"hiding_spot"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var spot := node as Node3D
			if spot != null:
				var at := to_local(spot.global_position)
				keepouts.append(Rect2(Vector2(at.x, at.z) - Vector2.ONE * 1.8, Vector2.ONE * 3.6))
	for road: Dictionary in streets.roads:
		for metre: int in range(2, floori(float(road.length)), 2):
			var centre: Vector3 = streets.road_pos_at(road, float(metre))
			for side: float in [-1.0, 1.0]:
				var outward := _side_offset(road, side)
				var at: Vector3 = streets.curb_site(road, centre, outward)
				if at.is_finite() and counts[_lamp_block(at, grid)] < 2 and _clear_post(at):
					_try_gap_lamp(at, grid, counts, keepouts, district_id, -outward)
				if counts.min() >= 2:
					return

func _lamp_block(at: Vector3, grid: float) -> int:
	return clampi(floori((at.x + 1.5 * grid) / grid), 0, 2) * 3 + clampi(floori((at.z + 1.5 * grid) / grid), 0, 2)

func _try_gap_lamp(at: Vector3, grid: float, counts: Array[int], keepouts: Array[Rect2], district_id: StringName, inward: Vector3) -> void:
	var block_id := _lamp_block(at, grid)
	if counts[block_id] >= 2:
		return
	var point := Vector2(at.x, at.z)
	for bounds: Rect2 in keepouts:
		if bounds.has_point(point):
			return
	_spawn_streetlight(at, district_id, inward)
	counts[block_id] += 1

## P3: matches streetlight_3d.tscn's Pole/Lamp mesh+material exactly so the
## batched version is visually identical to the per-instance one it replaces.
const _LAMP_HEAD_OFFSET := Vector3(1.16, 4.2, 0.0)

## The batched version has the same rings, arm and head center as the
## hero pole. Eight smooth-normal sides on thick vertical steel retain
## the profile without doubling the batches or touching the mesh asset.
static func _batched_pole_mesh(family: Post = Post.CURVED) -> ArrayMesh:
	if _compact_poles.has(family):
		_compact_pole = _compact_poles[family] as ArrayMesh
		_pole_family = family
		return _compact_pole
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel: Color = _HARDWARE.STEEL
	var rim: Color = _HARDWARE.STEEL_LIGHT
	var rust: Color = _HARDWARE.RUST
	_HARDWARE._frustum(st, Vector3.ZERO, Vector3.UP * 0.09, 0.235, 0.235, 12, _HARDWARE.CONCRETE, rim, true)
	_HARDWARE._frustum(st, Vector3.UP * 0.09, Vector3.UP * 0.16, 0.235, 0.19, 12, rim, steel, false)
	_HARDWARE._frustum(st, Vector3.UP * 0.16, Vector3.UP * 0.56, 0.19, 0.15, 12, steel, rim, false)
	_HARDWARE._frustum(st, Vector3.UP * 0.56, Vector3.UP * 0.62, 0.17, 0.15, 12, rim, steel, true)
	_HARDWARE._frustum(st, Vector3.UP * 0.62, Vector3.UP * 0.7, 0.12, 0.1, 8, rim, rim, true)
	_HARDWARE._frustum(st, Vector3.UP * 0.7, Vector3.UP * 1.5, 0.072, 0.0647, 8, rust, steel, false)
	_HARDWARE._frustum(st, Vector3.UP * 1.5, Vector3.UP * 4.0, 0.0647, 0.042, 8, steel, steel, false)
	for collar: Vector3 in [Vector3(0.7, 0.09, 0.05), Vector3(2.4, 0.058, 0.04), Vector3(3.92, 0.056, 0.06)]:
		_HARDWARE._frustum(st, Vector3.UP * collar.x, Vector3.UP * (collar.x + collar.z), collar.y, collar.y, 8, rim, rim, true)
	for i in 8:
		var angle := TAU * float(i) / 8.0
		var rod := Vector3(cos(angle), 0.0, sin(angle)) * 0.13
		_HARDWARE._frustum(st, rod + Vector3.UP * 2.55, rod + Vector3.UP * 3.05, 0.006, 0.006, 3, rust, steel, false)
	for band: float in [2.55, 2.8, 3.05]:
		_HARDWARE._frustum(st, Vector3.UP * (band - 0.006), Vector3.UP * (band + 0.006), 0.133, 0.133, 8, rim, rim, false)
	var arm: Array[Vector3] = _HARDWARE.ARM
	match family:
		Post.GARDEN: arm = GARDEN_ARM
		Post.CIVIC: arm = CIVIC_ARM
		Post.MAST: arm = YARD_ARM
	for i in arm.size() - 1:
		var a := lerpf(0.036, 0.026, float(i) / float(arm.size() - 1))
		var b := lerpf(0.036, 0.026, float(i + 1) / float(arm.size() - 1))
		_HARDWARE._frustum(st, arm[i], arm[i + 1], a, b, 8, steel, steel, i == arm.size() - 2)
	var head := _LAMP_HEAD_OFFSET.x
	_HARDWARE._frustum(st, Vector3(head, 4.44, 0.0), Vector3(head, 4.36, 0.0), 0.03, 0.03, 8, steel, steel, true)
	_HARDWARE._frustum(st, Vector3(head, 4.22, 0.0), Vector3(head, 4.38, 0.0), 0.28, 0.09, 8, rim, steel, true)
	_HARDWARE._frustum(st, Vector3(head, 4.18, 0.0), Vector3(head, 4.22, 0.0), 0.27, 0.28, 8, Color("#0c0d0e"), steel, true)
	st.index()
	st.generate_tangents()
	_pole_family = family
	_compact_pole = st.commit()
	_compact_poles[family] = _compact_pole
	return _compact_pole


# A full lamp must meet the existing live lens, halo and power cable. Ground the
# model at its real foot and align its uppermost outer head to the socket; keep
# the native rig if a wide or sideways prop cannot stand in for a mast.
static func _lamp_model(provider: Script, key: StringName) -> Mesh:
	var socket := _LAMP_HEAD_OFFSET
	var model := fitted_model(provider, key, AABB(Vector3(-1.3, 0, -1.3), Vector3(2.6, 4.52, 2.6)))
	if model == null or model.get_aabb().end.y < socket.y:
		return null
	var cache_key := "%s|%d" % [key, model.get_instance_id()]
	if _lamp_model_cache.has(cache_key):
		return _lamp_model_cache[cache_key] as Mesh
	var head := Vector3.ZERO
	var best := INF
	for surface in model.get_surface_count():
		var verts: PackedVector3Array = model.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vert in verts:
			if vert.y < socket.y - 0.26:
				continue
			var distance := vert.distance_squared_to(socket)
			if distance < best:
				best = distance
				head = vert
	if best > 0.94 * 0.94:
		_lamp_model_cache[cache_key] = null
		return null
	# A socket-sized correction at the top is preferable to an unsupported
	# glowing disc. Keep the importer pivot grounded; adjust horizontal only.
	var shift := Vector3(socket.x - head.x, 0, socket.z - head.z)
	var out := ArrayMesh.new()
	for surface in model.get_surface_count():
		var st := SurfaceTool.new()
		st.append_from(model, surface, Transform3D(Basis.IDENTITY, shift))
		st.set_material(model.surface_get_material(surface))
		st.commit(out)
	_lamp_model_cache[cache_key] = out
	return out


func _build_streetlight_multimesh() -> void:
	if _lamp_local_positions.is_empty():
		return
	var pole_mm := MultiMesh.new()
	pole_mm.transform_format = MultiMesh.TRANSFORM_3D
	var family := Post.CURVED
	match _district_id:
		&"park", &"suburbs": family = Post.GARDEN
		&"school", &"hospital", &"police", &"gas_station": family = Post.CIVIC
		&"warehouses", &"industrial", &"substation", &"power_station": family = Post.MAST
	var native_pole := _batched_pole_mesh(family)
	var key := &"lamp_park" if family == Post.GARDEN else &"lamp_industrial"
	var replacement := _lamp_model(_models, key)
	pole_mm.mesh = native_pole if replacement == null else replacement
	pole_mm.instance_count = _lamp_local_positions.size()
	var lamp_mesh := _lamp
	# W4 (docs/VISUAL_PASS.md section 8): the head is mat_lamp_flicker.tres, one copy per district because `lit` is
	# the power stage of that district; the flicker of the mesh follows the one of the lights (streetlight_3d.gd)
	# and Reduce Flash stills it.
	_lamp_stage = -1
	_lamp_mat = _LampHead.make()
	_lamp_mat.set_shader_parameter("lit_color", Color(DistrictArchitect11.blueprint(_district_id).lamp_hex))
	_apply_lamp_stage(PowerGrid.get_stage(_district_id))
	if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)
	var lamp_mm := MultiMesh.new()
	lamp_mm.transform_format = MultiMesh.TRANSFORM_3D
	lamp_mm.mesh = lamp_mesh
	lamp_mm.instance_count = _lamp_local_positions.size()
	for i in _lamp_local_positions.size():
		var pos: Vector3 = _lamp_local_positions[i]
		pole_mm.set_instance_transform(i, Transform3D(_lamp_frames[i], pos))
		lamp_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, lamp_heads[i]))  # the lens: a flat disc under the hood
	var pole_mmi := MultiMeshInstance3D.new()
	pole_mmi.name = "StreetlightPolesBatched"
	pole_mmi.set_meta("spots", _lamp_local_positions)
	pole_mmi.set_meta(&"heads", lamp_heads)
	pole_mmi.multimesh = pole_mm
	pole_mmi.layers |= ShadowAndRestorationRig.STREET_CASTER_LAYER | ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER | ShadowAndRestorationRig.MOON_RECEIVER_LAYER
	pole_mmi.material_override = _HARDWARE.material() if replacement == null else null
	add_child(pole_mmi)
	var wires := MeshInstance3D.new()
	wires.name = "StreetWires"
	var skyline_node := get_node("Skyline") as CitySkyline
	var wire_obs: Array[Rect2] = skyline_node.get_footprints().duplicate()
	# W16: Include all enterable building AABBs (e.g. D4 Enterable_1) so overhead wires never pierce roofs/walls.
	var district_node := get_parent()
	if district_node != null:
		for child in district_node.find_children("Enterable_*", "Node3D", true, false):
			for mesh_node in child.find_children("*", "MeshInstance3D", true, false):
				var mi := mesh_node as MeshInstance3D
				if mi != null and mi.mesh != null and mi.visible:
					var wb: AABB = mi.global_transform * mi.mesh.get_aabb()
					if wb.size.y >= 2.0 and wb.size.x >= 1.5 and wb.size.z >= 1.5:
						var p0 := to_local(wb.position)
						var p1 := to_local(wb.end)
						wire_obs.append(Rect2(Vector2(minf(p0.x, p1.x), minf(p0.z, p1.z)), Vector2(absf(p1.x - p0.x), absf(p1.z - p0.z))).grow(0.35))
	wires.mesh = _HARDWARE.wire_mesh(_lamp_local_positions, skyline_node.get_cable_anchors(), wire_obs)
	wires.material_override = _HARDWARE.wire_material()
	wires.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wires)
	var lamp_mmi := MultiMeshInstance3D.new()
	lamp_mmi.name = "StreetlightLampsBatched"
	lamp_mmi.multimesh = lamp_mm
	lamp_mmi.material_override = _lamp_mat
	lamp_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamp_mmi)
	var halo_mm := MultiMesh.new()
	halo_mm.transform_format = MultiMesh.TRANSFORM_3D
	if _shared_halo_quad == null:
		_shared_halo_quad = QuadMesh.new()
		_shared_halo_quad.size = Vector2(_HALO_M, _HALO_M)
	halo_mm.mesh = _shared_halo_quad
	halo_mm.instance_count = _lamp_local_positions.size()
	for i in _lamp_local_positions.size():
		halo_mm.set_instance_transform(i, Transform3D(Basis(), lamp_heads[i]))
	_halo_mat = ShaderMaterial.new()
	_halo_mat.shader = _HALO
	_halo_mat.render_priority = 6  # over the beam it burns in
	var halo_mmi := MultiMeshInstance3D.new()
	halo_mmi.name = "StreetlightHalosBatched"
	halo_mmi.multimesh = halo_mm
	halo_mmi.material_override = _halo_mat
	halo_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo_mmi)
	_apply_halo_stage(PowerGrid.get_stage(_district_id))
	var lamp_ground: Node3D = _LampGround.new()
	lamp_ground.name = "LampGround"
	add_child(lamp_ground)
	lamp_ground.build(_district_id, self, get_node_or_null(street_builder_path) as StreetBuilder, lamp_heads)

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id == _district_id:
		_apply_lamp_stage(stage)

func _apply_lamp_stage(stage: int) -> void:
	if stage == _lamp_stage:
		return
	_lamp_stage = stage
	# The window shader gives every halo a black instance colour in DARK.
	var halos := get_node_or_null("Skyline/WindowHalos") as MultiMeshInstance3D
	if halos != null:
		halos.multimesh.visible_instance_count = -1 if stage > 0 else 0
	if _lamp_mat != null:
		_lamp_ramp = _LampHead.apply_stage(_lamp_mat, stage, self, _lamp_ramp)
	_apply_halo_stage(stage)

func _apply_halo_stage(stage: int) -> void:
	var halo_alpha: float = _HALO_ALPHA[clampi(stage, 0, _HALO_ALPHA.size() - 1)]
	if _halo_mat != null:
		_halo_mat.set_shader_parameter(&"strength", halo_alpha)
	var halo_node := get_node_or_null("StreetlightHalosBatched") as Node3D
	if halo_node != null:
		halo_node.visible = halo_alpha > 0.0

func _spawn_legacy(pose: Transform3D) -> void:
	var post := MeshInstance3D.new()
	post.mesh = _pole
	post.material_override = _prop_material(_TEX_STREETLIGHT, Color(0.15, 0.15, 0.18), 0.55, 0.6)
	post.transform = pose
	add_child(post)
	_Physics.add_post(post)
	var lens := MeshInstance3D.new()
	lens.mesh = _lamp
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.18, 0.19, 0.20)
	lens.material_override = lm
	lens.position = pose * _LAMP_HEAD_OFFSET
	add_child(lens)

## Benches and trees stand on the sidewalk (3.0-4.5 m from the road axis), not in the
## roadway; trees are shifted along the road so they clear the streetlight poles.
func is_room_reserved(at: Vector3) -> bool:
	for bounds in _room_keepouts:
		if bounds.has_point(Vector2(at.x, at.z)):
			return true
	return false

func _spawn_bench(center: Vector3, road: Dictionary) -> void:
	var at := center + _side_offset(road, 3.9) + _along(road)
	if is_room_reserved(at):
		return
	var clear: Array[Vector2] = []
	at = ground.furnish(at, Transform3D(Basis.IDENTITY, at) * _bench.get_aabb(), clear)
	if at != Vector3.INF:
		_bench_positions.append(at)

func _spawn_tree(center: Vector3, road: Dictionary) -> void:
	var at := center - _side_offset(road, 3.9) - _along(road)
	if not is_room_reserved(at):
		_tree_positions.append(at)

func _spawn_cone(center: Vector3, road: Dictionary) -> void:
	var at := center + _side_offset(road, 2.4)
	if not is_room_reserved(at):
		_cone_positions.append(at)
		var mate := at + _along(road) * 1.6
		if not _low_tier and not is_room_reserved(mate):
			_cone_positions.append(mate)

## The canopies sway (assets/shaders/foliage_sway.gdshader); with Motion Comfort or Reduce UI Motion they stand still, also when it is switched while the district is up.
const _LEAVES := preload("res://assets/env/mat_foliage_sway.tres")
const _TreeMeshes := preload("res://scripts/art/tree_meshes.gd")
## The city is dead: the trees are bare, and their limbs are the dark bark of the trunk, not a canopy.
const LEAF_COLOR := Color(0.080, 0.077, 0.072)
const SWAY_M: float = 0.08
const GUST_M: float = 0.05
var _leaf_mat: ShaderMaterial = null
## The same wood from the root to the last twig: one tone and two maps for the trunk and for the crown.
const _BARK_TONE := Color(0.53, 0.61, 0.70)
const _BARK_ROUGHNESS: float = 0.70
const _BARK_GLOSS: float = 0.15
const _BARK_RELIEF: float = 1.8
const _BARK_ALBEDO := preload("res://assets/textures/pbr/organic_wet_albedo.webp")
const _BARK_NORMAL := preload("res://assets/textures/wave2/wet_asphalt_normal.png")
## The crown takes its bend from the shared foliage shader and its skin from here. That shader draws the ridges as sine
## waves over the plan, which ring a level limb with bright bands and part it from its own trunk.
const _BARK_SKIN: String = """
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D furrows : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 bark_tone = vec3(1.0);
uniform float bark_gloss = 0.15;
uniform float bark_relief = 1.0;

void fragment() {
	ALBEDO = leaf_color.rgb * bark_tone * texture(bark, UV).rgb * COLOR.rgb;
	NORMAL_MAP = texture(furrows, UV).rgb;
	NORMAL_MAP_DEPTH = bark_relief;
	ROUGHNESS = roughness;
	SPECULAR = bark_gloss;
}
"""
static var _bark_sway: Shader = null

static func _crown_shader() -> Shader:
	if _bark_sway == null:
		var code: String = _LEAVES.shader.code
		var skin := code.find("void fragment()")
		if skin < 0:
			return _LEAVES.shader
		_bark_sway = Shader.new()
		_bark_sway.code = code.left(skin) + _BARK_SKIN
	return _bark_sway

func _leaf_material() -> ShaderMaterial:
	_leaf_mat = _LEAVES.duplicate() as ShaderMaterial
	_leaf_mat.shader = _crown_shader()
	_leaf_mat.set_shader_parameter("leaf_color", LEAF_COLOR)
	_leaf_mat.set_shader_parameter("roughness", _BARK_ROUGHNESS)
	_leaf_mat.set_shader_parameter("bark", _BARK_ALBEDO)
	_leaf_mat.set_shader_parameter("furrows", _BARK_NORMAL)
	_leaf_mat.set_shader_parameter("bark_tone", Vector3(_BARK_TONE.r / LEAF_COLOR.r, _BARK_TONE.g / LEAF_COLOR.g, _BARK_TONE.b / LEAF_COLOR.b))
	_leaf_mat.set_shader_parameter("bark_gloss", _BARK_GLOSS)
	_leaf_mat.set_shader_parameter("bark_relief", _BARK_RELIEF)
	if not EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.connect(_on_setting_changed)
	_apply_sway()
	return _leaf_mat

func _exit_tree() -> void:
	if is_inside_tree():
		var tree := get_tree()
		if tree != null and tree.process_frame.is_connected(_step_build):
			tree.process_frame.disconnect(_step_build)
	_build_sb = null
	_slot_queue.clear()
	_LampHead.stop_ramp(_lamp_ramp)
	_lamp_ramp = null
	if EventBus != null:
		if EventBus.district_stage_changed.is_connected(_on_stage_changed):
			EventBus.district_stage_changed.disconnect(_on_stage_changed)
		if EventBus.settings_changed.is_connected(_on_setting_changed):
			EventBus.settings_changed.disconnect(_on_setting_changed)

func _apply_sway() -> void:
	var calm: bool = bool(SettingsManager.get_setting("reduce_camera_motion", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false))
	_leaf_mat.set_shader_parameter("sway_strength", 0.0 if calm else SWAY_M)
	_leaf_mat.set_shader_parameter("gust_strength", 0.0 if calm else GUST_M)

func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "graphics_tier":
		_update_facade_range(get_node_or_null("Skyline"), int(value))
	elif _leaf_mat != null and (key == "reduce_camera_motion" or key == "reduce_ui_motion"):
		_apply_sway()


func _update_facade_range(skyline: Node, tier: int) -> void:
	if skyline == null:
		return
	var distance := _FacadeAssets.facade_range(tier)
	for child in skyline.get_children():
		if not child is GeometryInstance3D:
			continue
		var name_text := String(child.name)
		var fade := minf(4.0, distance * 0.1) if child.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF else 0.0
		if name_text.begins_with("FacadeBaysLOD"):
			child.visibility_range_begin = distance
			child.visibility_range_begin_margin = fade
		elif name_text.begins_with("FacadeBays"):
			child.visibility_range_end = distance
			child.visibility_range_end_margin = fade

# Gameplay places setpieces, manholes and sleeping bodies against these original
# seeded slots. Keep the survey stable; only choose the visual kit afterwards.
func _reserve_street_slots() -> void:
	for at in _bench_positions:
		ground.avoid(at, 1.05)
	for at in _tree_positions:
		ground.avoid(at, 0.36)
	for at in _cone_positions:
		ground.avoid(at, 0.36)
	# Urban dressing stamps the same shadow board before the final batches.
	_stamp_shadows([], "")

static func _spaced(slots: Array[Vector3], every: int) -> Array[Vector3]:
	var kept: Array[Vector3] = []
	for i in range(0, slots.size(), every):
		kept.append(slots[i])
	return kept

func _compose_street() -> void:
	var clear: Array[Vector2] = []
	for group: StringName in [&"pickup", &"interactable", &"hiding_spot"]:
		for item in get_tree().get_nodes_in_group(group):
			if item is Node3D and get_parent().is_ancestor_of(item):
				var here := to_local(item.global_position)
				clear.append(Vector2(here.x, here.z))
	var streets_ref := get_node(street_builder_path) as StreetBuilder
	var road_rects: Array[Rect2] = streets_ref.road_footprints() if streets_ref != null else []
	var tree_pad := (float(streets_ref.sidewalk_width) + 0.35) if streets_ref != null else 1.85
	_bench_positions = _filter_outside_roads(_clear_slots(_bench_positions, clear, 2.15), road_rects, float(streets_ref.sidewalk_width) + 0.35 if streets_ref != null else 1.85)
	_tree_positions = _filter_outside_roads(_clear_slots(_tree_positions, clear, 1.9), road_rects, tree_pad)
	_cone_positions = _filter_outside_roads(_clear_slots(_cone_positions, clear, 1.9), road_rects, 0.65)
	match _district_id:
		&"park":
			_cone_positions.clear()
			_plant_avenue(clear)
			_tree_positions = _filter_outside_roads(_tree_positions, road_rects, 1.65)
		&"suburbs", &"residential", &"school":
			_cone_positions.clear()
			_tree_positions = _spaced(_tree_positions, 3 if _district_id == &"school" else 2)
			if _district_id == &"residential":
				_bench_positions = _spaced(_bench_positions, 2)
		&"hospital", &"police":
			_bench_positions = _spaced(_bench_positions, 2)
			_tree_positions = _spaced(_tree_positions, 2 if _district_id == &"hospital" else 3)
			_cone_positions = _filter_outside_roads(_spaced(_cone_positions, 3), road_rects, 0.65)
		&"gas_station", &"warehouses", &"industrial", &"substation", &"power_station":
			# W09: Never convert road-side tree/bench slots blindly into mid-road rigid bollards.
			_tree_positions.clear()
			if _district_id in [&"substation", &"power_station"]:
				_bench_positions.clear()
			else:
				_bench_positions = _spaced(_bench_positions, 2 if _district_id in [&"gas_station", &"warehouses"] else 3)
			_cone_positions = _filter_outside_roads(_cone_positions, road_rects, 0.85)

func _filter_outside_roads(slots: Array[Vector3], road_rects: Array[Rect2], pad: float) -> Array[Vector3]:
	if road_rects.is_empty():
		return slots
	var out: Array[Vector3] = []
	for at in slots:
		var xz := Vector2(at.x, at.z)
		var blocked := false
		for r: Rect2 in road_rects:
			if r.grow(pad).has_point(xz):
				blocked = true
				break
		if not blocked:
			out.append(at)
	return out

func _clear_slots(slots: Array[Vector3], clear: Array[Vector2], radius: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for at in slots:
		var xz := Vector2(at.x, at.z)
		var free := not is_room_reserved(at)
		for point in clear:
			if xz.distance_squared_to(point) < radius * radius:
				free = false
				break
		if free:
			result.append(at)
	return result

func _plant_avenue(clear: Array[Vector2]) -> void:
	var streets := get_node(street_builder_path) as StreetBuilder
	# Search actual sidewalks only after every interactive and physics footprint is claimed.
	var stride := 2 if _low_tier else 1
	for i in range(0, streets.roads.size(), stride):
		var road: Dictionary = streets.roads[i]
		var across := _side_offset(road, streets.road_width * 0.5 + streets.sidewalk_width * 0.52)
		for station: float in [0.19, 0.46, 0.76]:
			var centre := streets.road_pos_at(road, float(road.length) * station)
			for side: float in [-1.0, 1.0]:
				var at := centre + across * side
				var trunk := AABB(at + Vector3(-0.32, 0, -0.32), Vector3(0.64, 3.8, 0.64))
				var tree_at := ground.furnish(at, trunk, clear)
				if tree_at != Vector3.INF:
					_tree_positions.append(tree_at)
				# A thicket has offsets, age classes and a clearing, not a row of forks.
				if tree_at != Vector3.INF and i % 3 != 0 and not _low_tier:
					var grove_at := tree_at + across.normalized() * side * (3.3 + station) + _along(road) * (0.8 - station)
					var grove := AABB(grove_at + Vector3(-0.3, 0, -0.3), Vector3(0.6, 3.0, 0.6))
					var sapling := ground.furnish(grove_at, grove, clear, _Physics.Ground.Site.YARD)
					if sapling != Vector3.INF:
						_tree_positions.append(sapling)
				if station != 0.46 or side != (-1.0 if i % 2 else 1.0):
					continue
				var seat := at + _along(road)
				seat = ground.furnish(seat, Transform3D(Basis.IDENTITY, seat) * _bench.get_aabb(), clear)
				if seat != Vector3.INF:
					_bench_positions.append(seat)

func _build_prop_multimesh() -> void:
	var bench_key := &"bench_park" if _district_id == &"park" else &"bench_wood"
	var bench := fitted_model(_models, bench_key, _bench.get_aabb())
	var bench_mat: Material = _soaked(bench)
	if bench == null:
		bench_mat = DETAIL.weathered(Color("#3b3328"))
	_build_one_multimesh(_bench_positions, _bench if bench == null else bench, bench_mat, "BenchesBatched")
	if _district_id == &"park":
		_build_groves()
		return
	if not _tree_positions.is_empty():
		var dead := fitted_model(_models, &"tree_dead", AABB(Vector3(-1.8, 0, -1.8), Vector3(3.6, 5.8, 3.6)))
		if dead != null:
			_build_one_multimesh(_tree_positions, dead, null, "TreeTrunksBatched")
		else:
			_build_dead_trees()
	if not _cone_positions.is_empty():
		var btint := _bollard_tint()
		if not _bollard_mat_cache.has(btint):
			_bollard_mat_cache[btint] = DETAIL.weathered(btint)
		_build_one_multimesh(_cone_positions, _cone, _bollard_mat_cache[btint] as Material, "ConesBatched")

## A scanned bench keeps its own grain but not the sheen of dry varnish, which turns it bone white in the torch.
static func _soaked(bench: Mesh) -> StandardMaterial3D:
	if bench == null or bench.get_surface_count() != 1:
		return null
	var own := bench.surface_get_material(0) as StandardMaterial3D
	if own == null:
		return null
	var key := own.get_instance_id()
	if _soaked_cache.has(key):
		return _soaked_cache[key] as StandardMaterial3D
	var wet := own.duplicate() as StandardMaterial3D
	wet.albedo_color = own.albedo_color * Color(0.80, 0.82, 0.86)
	wet.metallic_specular = 0.22
	_soaked_cache[key] = wet
	return wet

func _build_dead_trees() -> void:
	if _district_id == &"suburbs":
		_trunk_height = 2.28
	_leaf = _TreeMeshes.build()
	_build_one_multimesh(_tree_positions, _TreeMeshes.trunk(_trunk_height), _bark_material(), "TreeTrunksBatched")
	_build_one_multimesh(_tree_positions, _leaf, _leaf_material(), "TreeLeavesBatched")

# Two shared one-surface meshes for the whole avenue. Variation comes from
# silhouette, age, yaw and height, not an extra batch per crown or twig.
func _build_groves() -> void:
	var windward: Array[Vector3] = []
	var leeward: Array[Vector3] = []
	for i in _tree_positions.size():
		var at := _tree_positions[i]
		if posmod(i + floori(at.x * 0.15), 2) == 0:
			windward.append(at)
		else:
			leeward.append(at)
	# Cycle 55: Real owner-photo birch & bare alder bark materials for park woodland!
	var pbr_sets := preload("res://scripts/world/pbr_sets.gd")
	var birch_mat := StandardMaterial3D.new()
	pbr_sets.apply(birch_mat, "photo_birch_bark")
	birch_mat.albedo_color = Color(0.90, 0.88, 0.85)
	birch_mat.uv1_triplanar = false
	birch_mat.uv1_scale = Vector3.ONE
	birch_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var alder_mat := StandardMaterial3D.new()
	pbr_sets.apply(alder_mat, "photo_alder_bark")
	alder_mat.albedo_color = Color(0.84, 0.82, 0.80)
	alder_mat.uv1_triplanar = false
	alder_mat.uv1_scale = Vector3.ONE
	alder_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_build_one_multimesh(windward, _TreeMeshes.birch(1), pbr_sets.detailed(birch_mat, "photo_birch_bark"), "TreeTrunksBatched")
	_build_one_multimesh(leeward, _TreeMeshes.alder(1), pbr_sets.detailed(alder_mat, "photo_alder_bark"), "ParkOak")


func _bollard_tint() -> Color:
	match _district_id:
		&"gas_station", &"substation":
			return Color("#ad8c47")
		&"industrial", &"power_station", &"warehouses":
			return Color("#9a7745")
		_:
			return Color("#5d6264")

## Charcoal bark, soaked. The UVs stretch along every limb (tree_meshes.gd GRAIN), which draws the grit of the
## street's own relief map out into the plaited ridges of old bark: no map is loaded for the trees alone.
func _bark_material() -> StandardMaterial3D:
	if _bark_mat_cache == null:
		_bark_mat_cache = StandardMaterial3D.new()
		_bark_mat_cache.vertex_color_use_as_albedo = true
		_bark_mat_cache.vertex_color_is_srgb = true
		_bark_mat_cache.albedo_texture = _BARK_ALBEDO
		_bark_mat_cache.albedo_color = _BARK_TONE
		_bark_mat_cache.normal_enabled = true
		_bark_mat_cache.normal_texture = _BARK_NORMAL
		_bark_mat_cache.normal_scale = _BARK_RELIEF
		_bark_mat_cache.roughness = _BARK_ROUGHNESS
		_bark_mat_cache.metallic_specular = _BARK_GLOSS
	return _bark_mat_cache

# Change the fixture's proportions, not its material batch.
func _street_scale(node_name: String, index: int) -> Vector3:
	if _district_id == &"park" and node_name in ["TreeTrunksBatched", "ParkOak", "ParkBirch"]:
		var height := 0.64 + 0.11 * posmod(index * 17 + 1, 8)
		var width := 0.74 + 0.087 * posmod(index * 13, 8)
		return Vector3(width, height, width * (0.82 + 0.06 * (index % 4)))
	if node_name == "TreeLeavesBatched" and _district_id == &"suburbs":
		return Vector3(1.20, 0.95, 1.12)
	if node_name == "ConesBatched":
		match _district_id:
			&"gas_station": return Vector3(1.32, 0.90, 1.32)
			&"police": return Vector3(0.86, 1.24, 0.86)
			&"warehouses": return Vector3(1.55, 0.85, 1.55)
			&"industrial": return Vector3(1.25, 1.34, 1.25)
			&"substation": return Vector3(0.89, 1.44, 0.89)
			&"power_station": return Vector3(1.48, 1.22, 1.48)
	return Vector3.ONE

func _build_one_multimesh(positions: Array[Vector3], mesh: Mesh, material: Material, node_name: String) -> void:
	_stamp_shadows(positions, node_name)
	if positions.is_empty():
		return
	var cells: Dictionary = {}
	for i in positions.size():
		var p := positions[i]
		var cell := Vector2i(floori((p.x + 23.0) / 46.0), floori((p.z + 23.0) / 46.0))
		if _district_id == &"park" and node_name in ["TreeTrunksBatched", "ParkOak"]:
			cell = Vector2i.ZERO
		if not cells.has(cell):
			var new_spots: Array[Transform3D] = []
			cells[cell] = new_spots
		var scale3 := _street_scale(node_name, i)
		var at := positions[i]
		at.y = ground.height(at) - mesh.get_aabb().position.y * scale3.y
		var turn := 0.0
		if _district_id == &"park" and node_name in ["TreeTrunksBatched", "ParkOak", "ParkBirch"]:
			turn = 2.39996 * i + at.z * 0.076
		if node_name == "TreeLeavesBatched":
			# Join the scaled fork root to the real top of its trunk.
			at.y = ground.height(at) + _trunk_height - _TreeMeshes.TRUNK_TOP_Y * scale3.y
			turn = i * 2.39996
		var pose := Transform3D(Basis(Vector3.UP, turn) * Basis.from_scale(scale3), at)
		cells[cell].append(pose)
	var chunk := 0
	for cell: Vector2i in cells:
		var poses: Array[Transform3D] = cells[cell]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = poses.size()
		var box := poses[0] * mesh.get_aabb()
		for i in poses.size():
			mm.set_instance_transform(i, poses[i])
			box = box.merge(poses[i] * mesh.get_aabb())
		var mmi := MultiMeshInstance3D.new()
		mmi.name = node_name if chunk == 0 else node_name + "_%d" % chunk
		if node_name == "BenchesBatched":
			_Physics.add_solids(mmi, mesh.get_aabb(), poses)
		elif node_name in ["TreeTrunksBatched", "ParkOak", "ParkBirch", "ConesBatched"]:
			var trunk := AABB(Vector3(-0.14, mesh.get_aabb().position.y, -0.14), Vector3(0.28, 2.0, 0.28))
			_Physics.add_solids(mmi, mesh.get_aabb() if node_name == "ConesBatched" else trunk, poses, true)
		mmi.set_meta("spots", poses)
		mmi.multimesh = mm
		mmi.material_override = material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if node_name in ["BenchesBatched", "ConesBatched", "TreeLeavesBatched"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var far_limit := 43.0 if node_name in ["TreeTrunksBatched", "TreeLeavesBatched", "ParkOak", "ParkBirch"] else 27.0
		mmi.custom_aabb = box
		mmi.visibility_range_end = far_limit + 0.5 * maxf(box.size.x, box.size.z)
		mmi.visibility_range_end_margin = 2.0
		add_child(mmi)
		chunk += 1

## Convenience: build a wall MeshInstance3D with brick or rusty_metal texture.
## Call from a building-spawner script: CityStreetProps.make_wall_mesh(...)
static func make_wall_mesh(use_brick: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	mi.material_override = _wall_material(
		_TEX_BRICK if use_brick else _TEX_RUSTY_METAL,
		Color(0.45, 0.32, 0.25) if use_brick else Color(0.35, 0.22, 0.18)
	)
	return mi

const _Contact := preload("res://scripts/world/contact_shadows.gd")
## The radius of the blob under each batch of props (W6, contact_shadows.gd).
const _SHADOW_RADIUS: Dictionary = {"BenchesBatched": 0.9, "TreeTrunksBatched": 0.6, "ConesBatched": 0.4}

## The blobs under the props, one MultiMesh for the district: made with the first batch, which also stamps the poles.
func _stamp_shadows(positions: Array[Vector3], node_name: String) -> void:
	if not _Contact.enabled():
		return
	var shadows := get_node_or_null("ContactShadows") as MultiMeshInstance3D
	if shadows == null:
		shadows = _Contact.new()
		add_child(shadows)
		shadows.stamp_all(_lamp_local_positions, 0.45)
	if _SHADOW_RADIUS.has(node_name):
		shadows.stamp_all(positions, float(_SHADOW_RADIUS[node_name]))


func _tune_motes(motes: Node) -> void:
	if motes == null:
		return
	var tier: int = int(SettingsManager.get_setting("graphics_tier", 2))
	var vr_end: float = 16.0 if tier <= 1 else 20.0
	for child in motes.get_children():
		if child is GPUParticles3D:
			var gp := child as GPUParticles3D
			gp.visibility_range_end = vr_end
			gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _compact_facade_bays(skyline: Node) -> void:
	if skyline == null:
		return
	var bay_nodes: Array[Node] = []
	var lod_nodes: Array[Node] = []
	for child in skyline.get_children():
		if not (child is MultiMeshInstance3D):
			continue
		var cname: String = String(child.name)
		if cname.begins_with("FacadeBaysLOD_"):
			lod_nodes.append(child)
		elif cname.begins_with("FacadeBays_"):
			bay_nodes.append(child)
	_merge_exact_nodes(bay_nodes, skyline, "FacadeBays")
	_merge_exact_nodes(lod_nodes, skyline, "FacadeBaysLOD")


func _compact_enterables(pre_child_count: int) -> void:
	var mobile_budget := int(SettingsManager.get_setting("graphics_tier", 2)) <= 2
	var skirt_nodes: Array[Node] = []
	for idx in range(pre_child_count, get_child_count()):
		var ch := get_child(idx)
		if ch is MeshInstance3D and String(ch.name) != "InteriorShadowCasters":
			skirt_nodes.append(ch)
	_merge_exact_nodes(skirt_nodes, self, "EnterableGroundShadows")

	for child in get_children():
		if not (child is Node3D) or not String(child.name).begins_with("Enterable_"):
			continue
		for sub in child.get_children():
			if not (sub is MeshInstance3D):
				continue
			var mi := sub as MeshInstance3D
			if mi.visibility_range_end > 0.0 and mi.visibility_range_end <= 22.0:
				mi.visibility_range_end = 14.0
			elif mobile_budget and (is_equal_approx(mi.visibility_range_end, NativePbrEnterableBuilder.CULL_DIST) or is_equal_approx(mi.visibility_range_end, 28.0)):
				# Interior lining and metal trim only. The exterior walls and roof stay intact.
				mi.visibility_range_end = 23.0
				mi.visibility_range_end_margin = 1.0
			elif mobile_budget and mi.material_override is ShaderMaterial:
				var material := mi.material_override as ShaderMaterial
				if material.shader != null and material.shader.resource_path == NativePbrEnterableBuilder.SHADER_SHADOW:
					# Only the faint contact skirt. Retain the building and all casters.
					mi.visibility_range_end = 23.0
					mi.visibility_range_end_margin = 1.0


func _merge_exact_nodes(nodes: Array[Node], target_parent: Node, name_prefix: String) -> void:
	if nodes.size() <= 1:
		return
	var input_draws: int = 0
	var groups: Dictionary = {}
	for node in nodes:
		if node is MultiMeshInstance3D:
			var mmi := node as MultiMeshInstance3D
			var mm: MultiMesh = mmi.multimesh
			if mm == null or mm.mesh == null:
				continue
			var count: int = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			if count <= 0:
				continue
			var base_xform: Transform3D = mmi.transform if mmi.get_parent() == target_parent else Transform3D.IDENTITY
			for s in mm.mesh.get_surface_count():
				if mm.mesh is ArrayMesh and (mm.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				input_draws += 1
				var mat: Material = mmi.material_override if mmi.material_override != null else mm.mesh.surface_get_material(s)
				var key := _exact_group_key(mat, mmi.cast_shadow, mmi.layers, mmi.visibility_range_begin, mmi.visibility_range_end)
				if not groups.has(key):
					groups[key] = {
						"mat": mat,
						"cast": mmi.cast_shadow,
						"layers": mmi.layers,
						"vb": mmi.visibility_range_begin,
						"ve": mmi.visibility_range_end,
						"sources": [],
						"st": SurfaceTool.new(),
					}
					(groups[key]["st"] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
				var st: SurfaceTool = groups[key]["st"]
				for i in count:
					var col: Color = mm.get_instance_color(i) if mm.use_colors else Color.WHITE
					_PropMeshes.append_surface_to_tool(st, mm.mesh, s, base_xform * mm.get_instance_transform(i), col, mm.use_colors)
				(groups[key]["sources"] as Array).append(node)
		elif node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			var rel_xform: Transform3D = mi.transform
			if mi.get_parent() != target_parent:
				rel_xform = (mi.get_parent() as Node3D).transform * mi.transform
			for s in mi.mesh.get_surface_count():
				if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				input_draws += 1
				var mat: Material = mi.get_active_material(s)
				var key := _exact_group_key(mat, mi.cast_shadow, mi.layers, mi.visibility_range_begin, mi.visibility_range_end)
				if not groups.has(key):
					groups[key] = {
						"mat": mat,
						"cast": mi.cast_shadow,
						"layers": mi.layers,
						"vb": mi.visibility_range_begin,
						"ve": mi.visibility_range_end,
						"sources": [],
						"st": SurfaceTool.new(),
					}
					(groups[key]["st"] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
				var st: SurfaceTool = groups[key]["st"]
				_PropMeshes.append_surface_to_tool(st, mi.mesh, s, rel_xform, Color.WHITE, false)
				(groups[key]["sources"] as Array).append(node)

	if groups.size() >= input_draws:
		return

	var idx: int = 0
	var consumed: Dictionary = {}
	for key: String in groups.keys():
		var g: Dictionary = groups[key]
		var mesh: ArrayMesh = (g["st"] as SurfaceTool).commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var out_mi := MeshInstance3D.new()
		out_mi.name = "%s_%d" % [name_prefix, idx] if idx > 0 else name_prefix
		out_mi.mesh = mesh
		out_mi.material_override = g["mat"] as Material
		out_mi.cast_shadow = int(g["cast"]) as GeometryInstance3D.ShadowCastingSetting
		out_mi.layers = int(g["layers"])
		out_mi.visibility_range_begin = float(g["vb"])
		out_mi.visibility_range_end = float(g["ve"])
		target_parent.add_child(out_mi)
		idx += 1
		for src: Node in g["sources"]:
			consumed[src] = true
	for src: Variant in consumed.keys():
		var n := src as Node
		if is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()


const _PropMeshes := preload("res://scripts/art/prop_meshes.gd")
const _FacadeAssets := preload("res://scripts/art/b10_assets.gd")

static func _exact_group_key(mat: Material, cast_shadow: int, layers: int, vb: float, ve: float) -> String:
	var info: Dictionary = _PropMeshes.std_material_signature(mat, cast_shadow, layers, true)
	return "%s|%.1f|%.1f" % [String(info["key"]), vb, ve]
