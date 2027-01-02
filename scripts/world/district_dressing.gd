extends Node3D
## What a district holds between its streets (docs/DENSITY_PLAN.md): litter, leaves, soft wet patches, bins, hydrants, crates and barrels in every block, a pool of
## light under each streetlamp that reaches into the block beside it, the landmark behind the skyline ring and a lit bench by the power switch. Visual only like
## the trees and benches of street_props.gd: no collision and no navigation, a seeded stream of its own so no other placement moves. Everything of one kind is one
## MultiMesh, so the whole is about thirteen draw calls.

const _Physics := preload("res://scripts/world/physics_props.gd")
const _Ground := _Physics.Ground
const _BIN := preload("res://assets/mesh/mesh_trash_can.res")
const _HYDRANT := preload("res://assets/mesh/mesh_hydrant.res")
const _BENCH := preload("res://assets/mesh/mesh_bench.res")
## B9 (2026-11-13): real plank/hoop meshes instead of the 0.7 m box and the bare cylinder.
const _CRATE := preload("res://assets/mesh/mesh_crate.res")
const _BARREL := preload("res://assets/mesh/mesh_barrel.res")
const _PUDDLE_DECAL := preload("res://assets/shaders/road_puddle_decal.gdshader")
const _PRODUCTION := preload("res://scripts/world/production_props.gd")
const _SETPIECES := preload("res://scripts/world/b10_setpieces.gd")
const _LANDMARK := preload("res://scripts/world/district_landmark.gd")
const _MANHOLE := preload("res://scripts/world/manhole.gd")
const _VEHICLES := preload("res://scripts/art/soviet_vehicles.gd")
const _PBR_SETS := preload("res://scripts/world/pbr_sets.gd")
const _DESTR := preload("res://scripts/world/destructible_prop.gd")
const _PAYPHONE := preload("res://scripts/world/wired_payphone.gd")

## Tops of the ground in the district (street_builder.gd tiles and skyline.gd ground) and of the road markings.
const GROUND_Y: float = 0.06
const MARKING_TOP_Y: float = 0.08
## Solid props keep this far from anything the player can use or hide in.
const KEEP_CLEAR_M: float = 1.8
const HYDRANTS: int = 8
## Iron covers in the roads round the middle block: the footsteps ring on them and a thread of steam rises from each.
const MANHOLES: int = 4
const LAMP_RANGE_M: float = 9.0
const LAMP_ENERGY: float = 2.8
## The pool of light under a streetlamp: its diameter, how far toward the block it is moved from the pole, its opacity per power stage (DARK, PARTIAL, STREETS, FULL).
const POOL_M: float = 9.0
const POOL_TOWARD_BLOCK_M: float = 1.2
const POOL_Y: float = 0.46
const POOL_BY_STAGE: Array[float] = [0.0, 0.085, 0.125, 0.160]
const REST_POOL_ALPHA: float = 0.04
## Ground fog in the four fog districts (the weather of DistrictThemes): three drifting cards over the blocks, High and above (the depth fog of the environment is enough there).
const FOG_DISTRICTS: Array[StringName] = [&"warehouses", &"industrial", &"substation", &"power_station"]
const FOG_SHADER := preload("res://assets/shaders/height_fog_card.gdshader")
const _LAMP_DETAILS := preload("res://scripts/world/lamp_details.gd")
const _STORY := preload("res://scripts/world/story_props.gd")
const _URBAN := preload("res://scripts/world/urban_set_dressing.gd")
const FOG_CARD_M := Vector2(34.0, 27.0)
const MOBILE_CARD_M := Vector2(28.0, 22.0)
const FOG_Y: float = 0.35
const FOG_BY_STAGE: Array[float] = [0.12, 0.25, 0.35, 0.45]
const FOG_AT: Array[Vector3] = [Vector3(-14.0, 0.0, -10.0), Vector3(12.0, 0.0, 2.0), Vector3(-4.0, 0.0, 16.0)]
## Where the bench stands from the power switch (the switch is at the corner of the middle block and the next).
const REST_FROM_SWITCH := Vector3(6.0, 0.0, 5.0)
const BRASS := Color("#e4a740")
## The sodium of the lamp light itself (the brass above stays the colour of the pools and the glow).
const SODIUM := Color("#f0b550")
const LITTER_COLORS: Array[Color] = [Color(0.22, 0.23, 0.26), Color(0.30, 0.29, 0.26), Color(0.20, 0.16, 0.09), Color(0.09, 0.09, 0.10)]
const LEAF_COLORS: Array[Color] = [Color(0.17, 0.15, 0.08), Color(0.12, 0.14, 0.08), Color(0.20, 0.13, 0.07)]
const CRATE_COLOR := Color(0.165, 0.145, 0.122)
## The mean sRGB albedo of the PBR sets the dressing uses (plywood, rusted_metal: ~0.38 measured), the divisor that keeps a tint over a texture at the look's colour.
const ALBEDO_SET_MEAN: float = 0.38
const BARREL_COLORS: Array[Color] = [Color("#2a2f33"), Color("#3f2d25")]
## Street furniture has stood in the rain for weeks: the share of its set's roughness that the film of water leaves.
const WET_FILM: float = 0.80
## Per district and block: litter, leaves, puddles, crates, barrels, bins.
const KIT := {
	&"suburbs": {"litter": 14, "leaves": 15, "puddles": 4, "crates": 0, "barrels": 0, "bins": 2},
	&"residential": {"litter": 14, "leaves": 10, "puddles": 4, "crates": 0, "barrels": 0, "bins": 2},
	&"park": {"litter": 8, "leaves": 22, "puddles": 4, "crates": 0, "barrels": 0, "bins": 2},
	&"school": {"litter": 14, "leaves": 8, "puddles": 4, "crates": 0, "barrels": 0, "bins": 2},
	&"hospital": {"litter": 13, "leaves": 0, "puddles": 4, "crates": 0, "barrels": 0, "bins": 2},
	&"gas_station": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 1, "barrels": 2, "bins": 2},
	&"police": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 0, "barrels": 0, "bins": 2},
	&"warehouses": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 3, "barrels": 2, "bins": 2},
	&"industrial": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 2, "barrels": 3, "bins": 2},
	&"substation": {"litter": 10, "leaves": 0, "puddles": 4, "crates": 0, "barrels": 1, "bins": 1},
	&"power_station": {"litter": 13, "leaves": 0, "puddles": 4, "crates": 1, "barrels": 2, "bins": 2},
}

## The original starter courtyard owns the pickup stands, well seeds and D8
## cover colliders. Dress the remaining blueprint only after those are seated.
const STARTER_HALF_M := 24.0
const EXTRA_SHARE := 0.35
const DETAIL_RANGE := {&"Litter": 42.0, &"Puddles": 46.0, &"Crates": 52.0, &"Barrels": 50.0, &"Bins": 48.0, &"Hydrants": 48.0}
const VIEW_CELL := 12.0

var _rng := RandomNumberGenerator.new()
var _mesh_provider: Script
const LOW_DETAIL_RANGE := {&"Crates": 32.0, &"Barrels": 30.0, &"Bins": 28.0}
var _detail_batches: Array[MultiMeshInstance3D] = []
var _view_cell := Vector2i(2147483647, 2147483647)
var _landmark: Node3D = null
var _district_id: StringName = &""
var _clear: Array[Vector2] = []
## The coils of the streets lie on these: x and z of the case, y of the coil. Wave2GameBridge reads them.
var relay_stands: Array[Vector3] = []
var _pool_mat: ShaderMaterial = null
var _fog_mat: ShaderMaterial = null
var _fog_plane: PlaneMesh
var _applied_tier := -1
var _rest_glow: StandardMaterial3D
var _rest_powered := false
var _shown_stage := -1
var _inner: float = 3.5
var _grid: float = 16.0
var _walk: float = 4.25
var _shaft_water: Material

## `sb` is the district's StreetBuilder: its grid spacing and the widths of its road and sidewalk place everything.
func build(district_id: StringName, sb: Node) -> void:
	_district_id = district_id
	_rng.seed = hash("dressing_" + String(district_id))
	var kit: Dictionary = KIT.get(district_id, KIT[&"suburbs"])
	var optional_models := (get_script() as Script).resource_path.get_base_dir().path_join("glb_asset_library.gd")
	if ResourceLoader.exists(optional_models, "Script"):
		_mesh_provider = ResourceLoader.load(optional_models, "Script") as Script
	_grid = sb.grid_spacing
	_inner = _grid * 0.5 - sb.road_width * 0.5 - sb.sidewalk_width
	_walk = _grid * 0.5 - sb.road_width * 0.5 - sb.sidewalk_width * 0.5
	_clear = _keep_clear()
	# W12: the landmark takes its lot first and everything else is seated round it.
	get_parent().ground.posts = get_parent()._lamp_local_positions
	_spawn_first_route_identity(get_parent().ground, sb.road_footprints())
	# The underlying opaque road has its own standing-water mask. Keep
	# it damp rather than flattening the normals beneath transparent film.
	var road := sb.get_node_or_null("RoadMM") as MultiMeshInstance3D
	if road != null and road.multimesh != null and road.multimesh.mesh != null:
		var asphalt := road.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		if asphalt != null:
			asphalt.set_shader_parameter(&"wetness", 0.54)
			asphalt.set_shader_parameter(&"puddle_roughness", 0.16)
	var litter: Array[Transform3D] = []
	var litter_colors: Array[Color] = []
	var puddles: Array[Transform3D] = []
	var crates: Array[Transform3D] = []
	# Outdoor coils need a support at hand height. Reuse the crate draw;
	# the relay rooms already have work surfaces.
	var coil_base := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd").module(&"relay").get_aabb().position.y
	var case_box := _CRATE.get_aabb()
	relay_stands = Wave2GameBridge.street_stands(get_parent() as CityStreetProps, district_id, case_box, _clear)
	for stand in relay_stands:
		_clear.append(Vector2(stand.x, stand.z))
		var base: float = get_parent().ground.footing(AABB(stand + case_box.position, case_box.size))
		var stretch: float = (stand.y + coil_base - base) / case_box.size.y
		crates.append(Transform3D(Basis.from_scale(Vector3(1.0, stretch, 1.0)), Vector3(stand.x, base - case_box.position.y * stretch, stand.z)))
	var first_case := crates.size()
	var barrels: Array[Transform3D] = []
	var barrel_colors: Array[Color] = []
	var bins: Array[Transform3D] = []
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(district_id))
	var core := Vector2i((half.min(Vector2.ONE * STARTER_HALF_M) / _grid).floor())
	var clear_roads: Array[Rect2] = sb.road_footprints() if sb.has_method(&"road_footprints") else []
	var walk_pad := float(sb.sidewalk_width) + 0.75
	for cx in range(-core.x, core.x + 1):
		for cz in range(-core.y, core.y + 1):
			var centre := Vector3(cx * _grid, 0.0, cz * _grid)
			var pieces: int = int(kit["litter"]) + int(kit["leaves"])
			for i in pieces:
				var at: Vector3 = centre + _spread(_grid * 0.5 - 0.6)
				var turn := Basis(Vector3.UP, _rng.randf() * TAU)
				var sx: float = _rng.randf_range(0.18, 0.38)
				var sz: float = _rng.randf_range(0.18, 0.38)
				var litter_scale: Vector3 = Vector3(sx, remap((sx + sz) * 0.5, 0.18, 0.38, 0.12, 0.28), sz)
				litter.append(Transform3D(turn * Basis.from_scale(litter_scale), Vector3(at.x, GROUND_Y + 0.01, at.z)))
				litter_colors.append(_pick(LEAF_COLORS if i >= int(kit["litter"]) else LITTER_COLORS))
			for i in int(kit["puddles"]):
				var on_road: Vector3 = centre + _road_spot(_rng.randi_range(0, 3), _grid * 0.5, _rng.randf_range(-6.0, 6.0), _rng.randf_range(-2.2, 2.2))
				var size: float = _rng.randf_range(0.85, 1.95)
				var turn := lerpf(-0.55, 0.55, _rng.randf())
				var long_axis := size * _rng.randf_range(1.1, 1.75)
				var camber := PI * 0.5 if absf(on_road.x - centre.x) > absf(on_road.z - centre.z) else 0.0
				var spread := Basis(Vector3.UP, camber + turn).scaled(Vector3(long_axis, 1.0, size * 0.77))
				puddles.append(Transform3D(spread, Vector3(on_road.x, MARKING_TOP_Y + 0.01, on_road.z)))
			for i in int(kit["crates"]):
				var at: Vector3 = _solid_spot(centre + _edge_spot())
				if at == Vector3.INF or _in_corridor(at, clear_roads, walk_pad):
					continue
				var size: float = _rng.randf_range(0.8, 1.08)
				var yaw := _rng.randf() * TAU
				crates.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), Vector3(at.x, GROUND_Y + 0.35 * size, at.z)))
				# W14: Upper crate shares lower yaw and stays centered (>= 85% overlap).
				if _rng.randf() < 0.25:
					crates.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size * 0.8), Vector3(at.x, GROUND_Y + 0.98 * size, at.z)))
			for i in int(kit["barrels"]):
				var at: Vector3 = _solid_spot(centre + _edge_spot())
				if at != Vector3.INF and not _in_corridor(at, clear_roads, walk_pad):
					barrels.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(at.x, GROUND_Y + 0.45, at.z)))
					barrel_colors.append(_pick(BARREL_COLORS))
			for i in int(kit["bins"]):
				var at: Vector3 = _solid_spot(centre + _road_spot(_rng.randi_range(0, 3), _grid * 0.5 - _walk, _rng.randf_range(-6.0, 6.0), 0.0))
				if at != Vector3.INF and not _in_corridor(at, clear_roads, float(sb.sidewalk_width) + 0.45):
					bins.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(at.x, GROUND_Y, at.z)))
	var story: Dictionary = _STORY.place(district_id, _STORY.hiding_spots(get_tree()), _clear, _grid, clear_roads, _Ground.WALK_OPEN_M)
	var story_from: Dictionary = {"Crates": crates.size(), "Barrels": barrels.size(), "Bins": bins.size(), "Litter": litter.size()}
	crates.append_array(story["crates"] as Array[Transform3D])
	if district_id == &"warehouses":
		_stage_loading_lane(crates, first_case, int(story_from.Crates))
	# Story placements were sized for a thin box. Fit them to the rubble mesh.
	for placement: Transform3D in story["litter"]:
		var size: Vector3 = placement.basis.get_scale()
		var litter_scale: Vector3 = Vector3(clampf(size.x * 0.28, 0.18, 0.38), clampf(size.y * 0.16, 0.12, 0.28), clampf(size.z * 0.28, 0.18, 0.38))
		placement.basis = placement.basis.orthonormalized() * Basis.from_scale(litter_scale)
		placement.origin.y = GROUND_Y + 0.01
		litter.append(placement)
	litter_colors.append_array(story["litter_colors"] as Array[Color])
	var none: Array[Color] = []
	var damp := _plain(Color.WHITE, 0.62, 0.0, true)
	damp.cull_mode = BaseMaterial3D.CULL_DISABLED
	_batch("Litter", _scraps(), litter, litter_colors, damp, false)
	_batch("Crates", _CRATE, crates, none, _rained_on(_plain(CRATE_COLOR, 0.9, 0.0, false, "plywood")), false)
	# Resolve whole batches after generation: re-spacing one bin must
	# never shift the seeded wells, relays, story hooks or puddles.
	var hydrants := _hydrant_spots(sb)
	var interactions := _clear.duplicate()
	_add_manholes()
	for i in MANHOLES:
		var well := get_node_or_null("Manhole%d" % i) as Node3D
		if well != null and sb is StreetBuilder:
			(sb as StreetBuilder).clear_damage((sb as StreetBuilder).to_local(well.global_position))
	var kept := 0
	for patch in puddles:
		patch.origin = get_parent().ground.on_asphalt(patch)
		if patch.origin != Vector3.INF:
			puddles[kept] = patch
			kept += 1
	puddles.resize(kept)
	var puddle_mat := ShaderMaterial.new()
	puddle_mat.shader = _PUDDLE_DECAL
	_batch("Puddles", _patch(), puddles, none, puddle_mat, false)
	if not OS.has_feature("android") and DisplayServer.get_name() != "headless":
		var mirror: Node = preload("res://scripts/world/planar_puddle_reflection.gd").new()
		mirror.call(&"bind_puddle_material", puddle_mat)
		add_child(mirror)
	_add_production_props(sb)
	_add_setpieces()
	_add_rest_spot()
	_fit_furniture(hydrants, _HYDRANT, none, _Ground.Site.KERB)
	var story_barrels: Array[Transform3D] = story["barrels"]
	var story_bins: Array[Transform3D] = story["bins"]
	var story_colors: Array[Color] = story["barrel_colors"]
	_fit_furniture(story_barrels, _BARREL, story_colors, _Ground.Site.YARD)
	_fit_furniture(story_bins, _BIN, none, _Ground.Site.YARD)
	_fit_furniture(bins, _BIN, none, _Ground.Site.KERB)
	_fit_furniture(barrels, _BARREL, barrel_colors, _Ground.Site.YARD)
	story_from["Barrels"] = barrels.size()
	story_from["Bins"] = bins.size()
	barrels.append_array(story_barrels)
	barrel_colors.append_array(story_colors)
	bins.append_array(story_bins)
	# Ensure zero dead-empty blocks after W02-W07 road-clutter cleanup: top up sparse blocks to >=2 grounded yard bins (0 extra draw calls).
	var cell_counts := [0, 0, 0, 0, 0, 0, 0, 0, 0]
	for arr: Array in [crates, barrels, bins, hydrants]:
		for xf: Transform3D in arr:
			var o: Vector3 = xf.origin
			var ci := clampi(int(floorf((o.x + 1.5 * _grid) / _grid)), 0, 2)
			var cj := clampi(int(floorf((o.z + 1.5 * _grid) / _grid)), 0, 2)
			cell_counts[ci * 3 + cj] = int(cell_counts[ci * 3 + cj]) + 1
	var cands: Array[Vector2] = [Vector2(4.2, 4.2), Vector2(-4.2, 4.2), Vector2(4.2, -4.2), Vector2(-4.2, -4.2), Vector2(0.0, 4.5), Vector2(4.5, 0.0), Vector2(-4.5, 0.0), Vector2(0.0, -4.5)]
	for ci in 3:
		for cj in 3:
			var need := 2 - int(cell_counts[ci * 3 + cj])
			var placed := 0
			for cand: Vector2 in cands:
				if placed >= need:
					break
				var bx := (float(ci) - 1.0) * _grid + cand.x
				var bz := (float(cj) - 1.0) * _grid + cand.y
				var turn := Basis(Vector3.UP, float(ci + cj + placed) * 0.7)
				var bat := Vector3(bx, GROUND_Y, bz)
				bat = get_parent().ground.furnish(bat, Transform3D(turn, bat) * _BIN.get_aabb(), _clear, _Ground.Site.YARD)
				if bat != Vector3.INF and clampi(int(floorf((bat.x + 1.5 * _grid) / _grid)), 0, 2) == ci and clampi(int(floorf((bat.z + 1.5 * _grid) / _grid)), 0, 2) == cj:
					bins.append(Transform3D(turn, Vector3(bat.x, GROUND_Y, bat.z)))
					placed += 1
	_batch("Barrels", _BARREL, barrels, barrel_colors, _rained_on(_plain(Color.WHITE, 0.75, 0.35, true, "rusted_metal")), false)
	_batch("Bins", _BIN, bins, none, _URBAN.iron_finish(), false)
	_batch("Hydrants", _HYDRANT, hydrants, none, _rained_on(_plain(Color(0.205, 0.128, 0.105), 0.55, 0.4, false, "rusted_metal")), false)
	if not DistrictThemes.uses_pbr_ground_spill(district_id):
		_pool_mat = ShaderMaterial.new()
		_pool_mat.shader = preload("res://assets/shaders/lamp_mist.gdshader")
		_pool_mat.render_priority = 5
		_batch("LampPools", _patch(), _lamp_pools(), none, _pool_mat, false)
	var details: Node3D = _LAMP_DETAILS.new()
	details.name = "LampDetails"
	add_child(details)
	details.call("build", district_id, get_parent())
	for node_name: String in story_from:
		var batch := get_node_or_null(node_name)
		if batch != null:
			batch.set_meta("story_from", story_from[node_name])
	var spots: Array[Vector3] = story["spots"]
	var kinds: Array[String] = story["kinds"]
	set_meta("story_spots", spots)
	for i in spots.size():
		_STORY.hook(self, spots[i], kinds[i])
	var urban: Node3D = _URBAN.new()
	urban.name = "UrbanSetDressing"
	add_child(urban)
	urban.call("build", district_id, sb, interactions, _grid, _inner)
	if district_id == &"industrial":
		_stock_works_frontage(urban, interactions)
	_add_landmark()
	# Production and urban visuals may be consumed by the compactor.
	# Keep their collision on the persistent holder, outside the batch.
	for holder: Node3D in [get_node("ProductionProps"), urban]:
		for batch in holder.get_children():
			if batch is MultiMeshInstance3D and batch.name in [&"B9Cars", &"B9Fences", &"B9Cabinets", &"B9Carts", &"Urban_Wreck", &"Urban_Barrier", &"Urban_Cabinet", &"Urban_Pipes", &"Urban_Pallets", &"Urban_Sacks", &"Urban_Tyres"] and batch.has_meta(&"spots"):
				var shell: AABB = AABB(Vector3(-2.1, 0.0, -0.9), Vector3(4.2, 1.48, 1.80)) if batch.name == &"B9Cars" else batch.multimesh.mesh.get_aabb()
				_Physics.add_solids(holder, shell, batch.get_meta(&"spots"), batch.name in [&"Urban_Tyres"])
				if batch.visibility_range_end <= 0.0:
					batch.visibility_range_end = 48.0
					batch.visibility_range_end_margin = 2.5
	_compact_static_dressing()
	# StreetProps schedules its loot/loose-body pass immediately after build.
	# Keep the surveyed sites and support tops ahead of visual-only scatter.
	_after_build.call_deferred(get_parent().ground, half, sb.road_footprints())
	_apply_stage(PowerGrid.get_stage(_district_id))
	_apply_graphics_tier(int(SettingsManager.get_setting("graphics_tier", 2)))
	if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)
	if not EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.connect(_on_settings_changed)

static func _in_corridor(at: Vector3, road_rects: Array[Rect2], pad: float) -> bool:
	var p := Vector2(at.x, at.z)
	for r: Rect2 in road_rects:
		if r.grow(pad).has_point(p):
			return true
	return false

func _exit_tree() -> void:
	if EventBus != null and EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.disconnect(_on_stage_changed)
	if EventBus != null and EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)

func _on_settings_changed(key: String, value: Variant) -> void:
	if key == "graphics_tier":
		_apply_graphics_tier(int(value))

func _apply_graphics_tier(tier: int) -> void:
	if _applied_tier == tier:
		return
	_applied_tier = tier
	for batch: MultiMeshInstance3D in _detail_batches:
		batch.visibility_range_end = _detail_range(batch.name, tier)
	_view_cell = Vector2i(2147483647, 2147483647)
	if is_instance_valid(get_node_or_null("DetailRange")):
		_frame_yards()
	var high: bool = tier >= 2
	if high and _fog_mat == null and FOG_DISTRICTS.has(_district_id):
		_add_fog()
	# All three cards share a plane. Tighten overlapping footprints on
	# High; lower tiers use depth fog and Ultra keeps its original size.
	if high and _fog_plane != null:
		_fog_plane.size = MOBILE_CARD_M if tier == 2 else FOG_CARD_M
	# W17: Keep curb-edge organic litter visible on Low/Med/High; only FogCard & non-physical DressingMerged_High gate on High.
	for child in get_children():
		if child is Node3D and (String(child.name).begins_with("FogCard")
				or String(child.name).begins_with("DressingMerged_High")):
			(child as Node3D).visible = high
	var lantern := get_node_or_null("RestLantern")
	if lantern != null:
		for sub: String in ["RestBloom", "RestPool"]:
			var sn := lantern.get_node_or_null(sub) as GeometryInstance3D
			if sn != null:
				sn.visible = high and _rest_powered
				sn.visibility_range_end = 24.0 if tier <= 2 else 0.0
				sn.visibility_range_end_margin = 1.0 if tier <= 2 else 0.0
	var urban := get_node_or_null("UrbanSetDressing")
	if urban != null and urban.has_method("set_detail"):
		urban.call("set_detail", float(clampi(tier, 0, 2)))
	var prod := get_node_or_null("ProductionProps")
	if prod != null and prod.has_method("set_detail"):
		prod.call("set_detail", float(clampi(tier, 0, 2)))

## Last of the placements, and a seeded stream of its own: adding the B9 set
## pieces cannot move a single prop, pickup or hiding spot that came before.
## Two short flanged pipe racks flank the works lane. Use the existing pipe
## mesh/material, not extra draw calls, and reserve only fully supported lots.
func _stock_works_frontage(urban: Node3D, clear: Array[Vector2]) -> void:
	var batch := urban.get_node_or_null(^"Urban_Pipes") as MultiMeshInstance3D
	if batch == null or batch.multimesh == null:
		return
	var ground: _Ground = get_parent().ground
	var slots: Array[Transform3D] = []
	var foot := batch.multimesh.mesh.get_aabb()
	for side: float in [-1.0, 1.0]:
		for station in 32:
			# The cart lane stays empty; vary distance along the shoulder first.
			var x := -6.2 + side * (4.1 + 0.88 * floorf(station / 8.0))
			var z := -35.5 - 1.24 * (station % 8)
			var pose := Transform3D(Basis(Vector3.UP, side * 0.19 + PI * 0.5), Vector3(x, 0, z))
			var box := pose * foot
			var area := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			if get_parent().is_room_reserved(pose.origin) or not ground._fits(area, Vector2(x, z), clear, _Ground.Site.DETAIL):
				continue
			var level := ground.height(pose.origin)
			var flat := true
			for corner: Vector2 in [area.position, area.end, Vector2(area.position.x, area.end.y), Vector2(area.end.x, area.position.y)]:
				if not is_equal_approx(ground.height(Vector3(corner.x, 0.0, corner.y)), level):
					flat = false
					break
			if flat:
				ground.protect(box)
				slots.append(pose)
				break
	if not slots.is_empty():
		urban.call("_merge_into", "Urban_Pipes", "pipes", slots)
		set_meta(&"works_pipe_racks", slots)


func _add_production_props(sb: Node) -> void:
	var production: Node3D = _PRODUCTION.new()
	production.name = "ProductionProps"
	add_child(production)
	production.call("build", _district_id, sb, _clear, _grid)
	var cars := production.get_node_or_null("B9Cars") as MultiMeshInstance3D
	if cars != null and cars.multimesh != null:
		var vk: int = int(_VEHICLES.variant_for_district(_district_id, 1))
		cars.multimesh.mesh = _VEHICLES.build_mesh(vk, (absi(hash(String(_district_id))) + 1) % _VEHICLES.PAINT_PALETTE.size())
		cars.material_override = null

## B10: the content-plan zones (playground, keeper shed, workshop B) as visual-only set pieces, placed against the same keep-clear list.
# Reuse double stacks, never a relay stand or authored story case. Put
# one offset from each hiding place, clear of the mouth and traffic.
# The collision matches both cases, so they really break the sightline.
func _stage_loading_lane(crates: Array[Transform3D], first: int, end: int) -> void:
	var ground: _Ground = get_parent().ground
	var pair := first
	var shell := _CRATE.get_aabb()
	for spot in get_tree().get_nodes_in_group(&"hiding_spot"):
		if not spot is Node3D or not get_parent().get_parent().is_ancestor_of(spot):
			continue
		while pair + 1 < end:
			var separation := crates[pair + 1].origin - crates[pair].origin
			if is_zero_approx(separation.x) and is_zero_approx(separation.z) and separation.y > 0.40:
				break
			pair += 1
		if pair + 1 >= end:
			break
		var anchor := to_local(spot.global_position)
		for offset: Vector3 in [Vector3(-3.2, 0, 0.5), Vector3(3.2, 0, 0.5), Vector3(-4.5, 0, -1), Vector3(4.5, 0, -1)]:
			var at: Vector3 = anchor + spot.basis * offset
			if not ground.available(at, 0.68) or _solid_spot(at) == Vector3.INF:
				continue
			var free := true
			for pose in crates:
				if Vector2(pose.origin.x - at.x, pose.origin.z - at.z).length_squared() < 2.25:
					free = false
					break
			if not free:
				continue
			var tier_height := shell.size.y * 1.12
			var turn := Basis(Vector3.UP, snappedf(spot.rotation.y, PI * 0.5))
			var axes := turn.scaled(Vector3.ONE * 1.12)
			for level in 2:
				var center := Vector3(at.x, GROUND_Y + (level + 0.5) * tier_height, at.z)
				crates[pair + level] = Transform3D(axes, center - axes * shell.get_center())
			pair += 2
			break

func _add_setpieces() -> void:
	var setpieces: Node3D = _SETPIECES.new()
	setpieces.name = "B10Setpieces"
	add_child(setpieces)
	setpieces.call("build", _district_id, _clear, _grid)
	# Park and Industrial keep an avenue landmark on a second lot, outside
	# the parent setpiece's reserve. Seat furniture around the actual mesh.
	if _district_id in [&"park", &"industrial"]:
		for front: MeshInstance3D in setpieces.find_children("PaintedAssembly", "MeshInstance3D", true, false):
			get_parent().ground.protect(_rel_xform_to(front, self) * front.get_aabb())
	for assembly in setpieces.get_children():
		if assembly is Node3D:
			get_parent().ground.avoid(assembly.position, 4.5)
			if assembly.name == "Playground":
				# Seat the steel A-frame on its feet. Keep the sand inside
				# its own retaining walls and slide them clear of the kerb.
				var sandbox := assembly.get_node("Sandbox") as Node3D
				var anchor: Vector3 = assembly.position + sandbox.position
				for shift: float in [0.0, 0.25, -0.25, 0.5, -0.5]:
					var center := anchor + Vector3.BACK * shift
					if get_parent().ground.height(center - Vector3.BACK * 0.85) <= 0.06 and get_parent().ground.height(center + Vector3.BACK * 0.85) <= 0.06:
						sandbox.position.z += shift
						break
				for part in assembly.get_children():
					if part is Node3D and part != sandbox and part.name != "ChalkSun":
						part.position.y += GROUND_Y

## One pool of light for each streetlamp (its pole is a transform of the batched poles of the sibling node), moved toward the block the pole stands beside.
func _lamp_pools() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var poles := get_parent().get_node_or_null("StreetlightPolesBatched") as MultiMeshInstance3D
	if poles == null:
		return out
	var sites: Array = poles.get_meta(&"spots", [])
	for i in poles.multimesh.instance_count:
		var pole: Vector3 = sites[i] if i < sites.size() else poles.multimesh.get_instance_transform(i).origin
		# Aim into the nearest local block, even at the far edge of D11.
		var centre := Vector3(roundf(pole.x / _grid) * _grid, pole.y, roundf(pole.z / _grid) * _grid)
		var at := pole + pole.direction_to(centre) * POOL_TOWARD_BLOCK_M
		out.append(Transform3D(Basis().scaled(Vector3(POOL_M, 1.0, POOL_M)), Vector3(at.x, POOL_Y, at.z)))
	return out

func _fit_furniture(poses: Array[Transform3D], mesh: Mesh, colors: Array[Color], site: _Ground.Site) -> void:
	var ground := (get_parent() as CityStreetProps).ground
	var shape := mesh.get_aabb()
	var kept := 0
	for i in poses.size():
		var pose := poses[i]
		pose.origin = ground.furnish(pose.origin, pose * shape, _clear, site)
		if pose.origin == Vector3.INF:
			continue
		poses[kept] = pose
		if not colors.is_empty():
			colors[kept] = colors[i]
		kept += 1
	poses.resize(kept)
	if not colors.is_empty():
		colors.resize(kept)

## Hydrants stand on the corners of a few crossings.
func _hydrant_spots(sb: Node) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in HYDRANTS:
		var corner := Vector3((_rng.randi_range(0, 3) - 1.5) * _grid, 0.0, (_rng.randi_range(0, 3) - 1.5) * _grid)
		var reach: float = sb.road_width * 0.5 + 0.4
		var around := Vector3(1.0 if _rng.randf() < 0.5 else -1.0, 0.0, 1.0 if _rng.randf() < 0.5 else -1.0) * reach
		var at: Vector3 = _solid_spot(corner + around)
		if at != Vector3.INF:
			out.append(Transform3D(Basis(), Vector3(at.x, GROUND_Y, at.z)))
	return out

## A point of the square of half-size `half` around the origin.
func _spread(half: float) -> Vector3:
	return Vector3(_rng.randf_range(-half, half), 0.0, _rng.randf_range(-half, half))

func _pick(colors: Array[Color]) -> Color:
	return colors[_rng.randi() % colors.size()]

## A point of the road on side 0..3 of a block (north, east, south, west) `out` metres from the block's centre: `along` runs with the road, `across` is the offset from its axis.
func _road_spot(side: int, out: float, along: float, across: float) -> Vector3:
	match side:
		0:
			return Vector3(along, 0.0, -out + across)
		1:
			return Vector3(out + across, 0.0, along)
		2:
			return Vector3(along, 0.0, out + across)
	return Vector3(-out + across, 0.0, along)

## A point of the open ground of a block, 0.7 m inside its edge: where the lamps of the street reach.
func _edge_spot() -> Vector3:
	return _road_spot(_rng.randi_range(0, 3), _inner - 0.7, _rng.randf_range(-_inner + 0.6, _inner - 0.6), 0.0)

## The point, or INF when it is too close to a pickup, a hiding place or a door.
func _solid_spot(at: Vector3) -> Vector3:
	if get_parent().is_room_reserved(at):
		return Vector3.INF
	for other in _clear:
		if other.distance_to(Vector2(at.x, at.z)) < KEEP_CLEAR_M:
			return Vector3.INF
	return at

func _keep_clear() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for stand in relay_stands:
		out.append(Vector2(stand.x, stand.z))
	for group in [&"interactable", &"hiding_spot"]:
		for node in get_tree().get_nodes_in_group(group):
			var spot := node as Node3D
			if spot != null:
				out.append(Vector2(spot.global_position.x, spot.global_position.z))
	return out

func _box() -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.7, 0.7, 0.7)
	return mesh

## A flat one-metre square that lies on the ground and carries a soft round texture.
func _patch() -> PlaneMesh:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE
	return mesh

func _drum() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.28
	mesh.bottom_radius = 0.28
	mesh.height = 0.9
	mesh.radial_segments = 10
	mesh.rings = 1
	return mesh

func _plain(color: Color, roughness: float, metallic: float, tinted: bool = false, tex: String = "") -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.vertex_color_use_as_albedo = tinted
	mat = _PBR_SETS.apply(mat, tex)  # B6: the set `tex` names, if its files exist
	if mat.albedo_texture != null and not tinted:
		# apply() resets the tint to white, which drew the crates and bins as raw bright PBR; keep the look's colour as the set's mean (same correction as urban_set_dressing.gd)
		mat.albedo_color = Color(minf(color.r / ALBEDO_SET_MEAN, 1.0), minf(color.g / ALBEDO_SET_MEAN, 1.0), minf(color.b / ALBEDO_SET_MEAN, 1.0))
	return mat

func _rained_on(mat: StandardMaterial3D) -> StandardMaterial3D:
	mat.roughness = minf(mat.roughness, WET_FILM)
	return mat

## A soft round patch that is not lit by anything: a wet stain (`add` false: darkens what is under it) or a pool of light (`add` true: brightens it).
func _soft(color: Color, add: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.disable_fog = true  # Keep scene fog off the transparent quad.
	if add:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = _LANDMARK.glow_texture()
	mat.albedo_color = color
	return mat

static var _flare: GradientTexture2D = null

## Light round a bulb falls away fast and has no rim. The even slope of the ground pools drew a disc in the air.
static func _flare_texture() -> GradientTexture2D:
	if _flare == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.16, 0.36, 0.62, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.40), Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.025), Color(1, 1, 1, 0.0)])
		_flare = GradientTexture2D.new()
		_flare.gradient = gradient
		_flare.fill = GradientTexture2D.FILL_RADIAL
		_flare.fill_from = Vector2(0.5, 0.5)
		_flare.fill_to = Vector2(1.0, 0.5)
		_flare.width = 128
		_flare.height = 128
	return _flare


static func _detail_range(node_name: StringName, tier: int) -> float:
	if tier == 0 and LOW_DETAIL_RANGE.has(node_name):
		return float(LOW_DETAIL_RANGE[node_name])
	return float(DETAIL_RANGE.get(node_name, 0.0))


static var _scrap_mesh: ArrayMesh = null

## What the wind leaves on a street: a drift of damp leaves and torn paper, each folded once along its middle, 4 triangles apiece. The rubble
## that stood here was cut down to a quarter of its size, and its flat slabs read as letters painted on the road.
static func _scraps() -> ArrayMesh:
	if _scrap_mesh != null:
		return _scrap_mesh
	var rng := RandomNumberGenerator.new()
	rng.seed = 45
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 9:
		var angle := rng.randf() * TAU
		var out := Vector3(cos(angle), 0.0, sin(angle)) * (0.85 * sqrt(rng.randf()))
		var way := Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		var wing := way.cross(Vector3.UP)
		var long_m := rng.randf_range(0.16, 0.30)
		var wide_m := long_m * rng.randf_range(0.42, 0.75)
		var curl := rng.randf_range(0.03, 0.14)
		var tone := Color.WHITE * rng.randf_range(0.32, 0.78)
		var tip := out + way * long_m + Vector3.UP * curl
		var stem := out - way * long_m
		var spine := out + way * (long_m * 0.1) + Vector3.UP * 0.02
		for hand: float in [-1.0, 1.0]:
			var side := out + wing * (wide_m * hand * rng.randf_range(0.75, 1.0)) + way * (long_m * rng.randf_range(-0.15, 0.3)) + Vector3.UP * (curl * rng.randf_range(0.3, 1.0))
			for tri: Array in [[stem, spine, side], [spine, tip, side]]:
				var face: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				# The engine draws clockwise faces and turns the normal of the others round: all of them look up.
				if face.y > 0.0:
					tri = [tri[0], tri[2], tri[1]]
				else:
					face = -face
				for corner: Vector3 in tri:
					st.set_normal(face)
					st.set_color(Color(tone.r, tone.g, tone.b, 1.0))
					st.add_vertex(corner)
	_scrap_mesh = st.commit()
	return _scrap_mesh


func _batch(node_name: String, mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color], material: Material, shadows: bool) -> void:
	if xforms.is_empty():
		return
	if node_name not in ["Puddles", "LampPools"]:
		if node_name != "Litter":
			_Physics.clear_posts(xforms, mesh.get_aabb(), (get_parent() as CityStreetProps)._lamp_local_positions)
		get_parent().ground.seat(xforms, mesh, node_name == "Crates", node_name != "Litter")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	var kinds := {"Crates": &"crate_wood", "Barrels": &"barrel_metal", "Bins": &"trash_bin", "Hydrants": &"hydrant"}
	if node_name == "Bins":
		mm.mesh = _bin_mesh(mesh)
		if mm.mesh != mesh:
			material = null
	else:
		mm.mesh = _imported_mesh(kinds[node_name], mesh) if kinds.has(node_name) else mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.set_meta("spots", xforms)
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if DETAIL_RANGE.has(StringName(node_name)):
		mmi.visibility_range_end = _detail_range(StringName(node_name), int(SettingsManager.get_setting("graphics_tier", 2)))
		mmi.set_meta(&"tints", colors)
		_detail_batches.append(mmi)
	add_child(mmi)

## The installed scan presents two complete exemplars side by side. Use one
## can per reserved footprint, including its lid and both handles, in one draw.
## Other model packs keep their own surface boundaries.
func _bin_mesh(fallback: Mesh) -> Mesh:
	if _mesh_provider == null or not _mesh_provider.has_method(&"get_mesh"):
		return fallback
	var source := _mesh_provider.call(&"get_mesh", &"trash_bin", null) as ArrayMesh
	if source == null:
		return fallback
	var slot := fallback.get_aabb()
	var cache_key := "oxidized_bin|%d|%s" % [source.get_instance_id(), slot]
	if _fitted_cache.has(cache_key):
		return _fitted_cache[cache_key] as Mesh
	var parts: Array[int] = []
	var finish: StandardMaterial3D = null
	var low := Vector3.INF
	var high := -Vector3.INF
	for i in source.get_surface_count():
		var skin := source.surface_get_material(i) as StandardMaterial3D
		if skin == null or skin.albedo_texture == null:
			continue
		if skin.albedo_texture.resource_path.get_file() != "trash_bin_metal_trash_can_rust_diff.jpg":
			continue
		if source.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		if finish != null and (finish.normal_texture != skin.normal_texture or finish.roughness_texture != skin.roughness_texture or finish.metallic_texture != skin.metallic_texture):
			continue
		finish = skin
		parts.append(i)
		var points: PackedVector3Array = source.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		for v in points:
			low = low.min(v)
			high = high.max(v)
	if source.get_surface_count() != 8 or parts.size() != 4 or not low.is_finite():
		var generic := CityStreetProps.fitted_model(_mesh_provider, &"trash_bin", slot)
		return _URBAN.cast_iron(generic) if generic != null else fallback
	var size := high - low
	if size[size.min_axis_index()] < 0.001:
		return fallback
	var ratios := slot.size / size
	var scale3 := Vector3.ONE * ratios[ratios.min_axis_index()]
	var foot := low + size * Vector3(0.5, 0.0, 0.5)
	var target := slot.position + slot.size * Vector3(0.5, 0.0, 0.5)
	var fit := Transform3D(Basis.from_scale(scale3), target - foot * scale3)
	var st := SurfaceTool.new()
	for part in parts:
		st.append_from(source, part, fit)
	st.set_material(finish)
	var fitted := _URBAN.cast_iron(st.commit())
	if fitted == null:
		return fallback
	_fitted_cache[cache_key] = fitted
	return fitted


## Keep street litter out of exposed well cutouts without changing the seeded draw order.
func _clear_well_litter(at: Vector3) -> void:
	# All four covers can expose a square cut in both the road and earth.
	var litter := get_node_or_null("Litter") as MultiMeshInstance3D
	if litter == null:
		return
	var poses: Array = litter.get_meta(&"spots")
	var margin: float = preload("res://scripts/world/well_ground_cutout.gd").HALF + 0.30
	for index in poses.size():
		var t: Transform3D = poses[index]
		var diff := t.origin - at
		if absf(diff.x) >= margin or absf(diff.z) >= margin:
			continue
		if absf(diff.x) >= absf(diff.z):
			t.origin.x = at.x + (margin if diff.x >= 0.0 else -margin)
		else:
			t.origin.z = at.z + (margin if diff.z >= 0.0 else -margin)
		t.origin.y = 0.0
		t.origin.y = get_parent().ground.height(t.origin) - (t * _scraps().get_aabb()).position.y
		poses[index] = t
		litter.multimesh.set_instance_transform(index, t)


func _add_manholes() -> void:
	var materials: Dictionary = _MANHOLE.make_well_materials()
	_shaft_water = materials[&"water"]
	var wells: Array[Dictionary] = []
	var loot: Array[Vector2] = []
	for item in get_tree().get_nodes_in_group(&"pickup"):
		if item is Node3D and get_parent().get_parent().is_ancestor_of(item):
			var local := to_local(item.global_position)
			loot.append(Vector2(local.x, local.z))
	for post: Vector3 in (get_parent() as CityStreetProps)._lamp_local_positions:
		loot.append(Vector2(post.x, post.z))
	for i in MANHOLES:
		var at := Vector3.INF
		# The denser pickup keepouts can exhaust the old eight samples. Keep
		# the first valid result, with a bounded search for crowded blocks.
		for attempt in 96:
			at = _solid_spot(_road_spot(_rng.randi_range(0, 3), _grid * 0.5, _rng.randf_range(-5.0, 5.0), _rng.randf_range(-1.2, 1.2)))
			var clear_ring := at != Vector3.INF
			for point in loot:
				if point.distance_squared_to(Vector2(at.x, at.z)) < 4.0:
					clear_ring = false
					break
			if clear_ring and (i == 1 or i == 3):
				for other: Vector2 in _clear:
					clear_ring = clear_ring and other.distance_to(Vector2(at.x, at.z)) >= 4.5
			if clear_ring and Vector2(at.x + 8.0, at.z + 8.0).length() > 6.0:
				break
			at = Vector3.INF
		if at == Vector3.INF:
			continue
		var cover: Node3D = _MANHOLE.new()
		cover.name = "Manhole%d" % i
		# Manhole0 stays closed (VFX4/MANH1), Manhole3 starts open (climbable well),
		# Manhole1 & Manhole2 start closed for ManholeAmbushDirector -> open_well_permanently().
		cover.open_well = i == 3
		cover.well_materials = materials
		cover.position = at
		add_child(cover)
		if cover.is_in_group(&"roadside_ambush_wells"):
			get_tree().call_group(&"manhole_ambush_directors", &"register_manhole", cover)
		# The ambush director can move a lid to its final roadside pocket in _ready.
		get_parent().ground.avoid(cover.position, 1.5)
		_clear_well_litter(cover.position)
		var steam := cover.get_node_or_null("Steam") as GPUParticles3D
		if steam != null:
			steam.visibility_range_end = 18.0
			steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not cover.open_well:
			for sub in cover.get_children():
				if sub is MeshInstance3D:
					(sub as MeshInstance3D).visibility_range_end = 26.0
		_clear.append(Vector2(at.x, at.z))
		if cover.open_well:
			wells.append({"root": cover})
	if not wells.is_empty():
		EnterableBuildingBuilder.batch_visuals(self, wells)

func _add_fog() -> void:
	_fog_mat = ShaderMaterial.new()
	_fog_mat.shader = FOG_SHADER
	var air: Color = DistrictThemes.get_theme(_district_id)["fog"]
	_fog_mat.set_shader_parameter(&"fog_color", air.darkened(0.80))
	var stage := clampi(int(PowerGrid.get_stage(_district_id)), 0, FOG_BY_STAGE.size() - 1)
	_fog_mat.set_shader_parameter(&"alpha", FOG_BY_STAGE[stage])
	_fog_plane = PlaneMesh.new()
	for i in FOG_AT.size():
		var fog := MeshInstance3D.new()
		fog.name = "FogCard%d" % i
		fog.mesh = _fog_plane
		fog.material_override = _fog_mat
		fog.position = FOG_AT[i] + Vector3(0.0, FOG_Y, 0.0)
		fog.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fog)

func _add_landmark() -> void:
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(_district_id))
	_landmark = _LANDMARK.build(_district_id, Vector3(0.0, 0.0, -maxf(_LANDMARK.NORTH_M, half.y + 17.0)))
	add_child(_landmark)

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id == _district_id:
		_apply_stage(stage)

## The landmark, the pools of the lamps and the ground fog follow the power of the district.
func _apply_stage(stage: int) -> void:
	if stage == _shown_stage:
		return
	_shown_stage = stage
	_rest_powered = stage > 0
	if _rest_glow != null:
		_rest_glow.emission_energy_multiplier = 2.5 if _rest_powered else 0.0
		var lantern := get_node("RestLantern")
		(lantern.get_node("RestLight") as OmniLight3D).light_energy = LAMP_ENERGY if _rest_powered else 0.0
		for sub: String in ["RestBloom", "RestPool"]:
			var element := lantern.get_node_or_null(sub) as Node3D
			if element != null:
				element.visible = _rest_powered and _applied_tier >= 2
	if is_instance_valid(_landmark):
		_LANDMARK.apply_stage(_landmark, stage)
	if _fog_mat != null:
		_fog_mat.set_shader_parameter("alpha", FOG_BY_STAGE[clampi(stage, 0, FOG_BY_STAGE.size() - 1)])
	if _pool_mat != null:
		var pool: float = POOL_BY_STAGE[clampi(stage, 0, POOL_BY_STAGE.size() - 1)]
		_pool_mat.set_shader_parameter("strength", pool)
		var pools := get_node_or_null("LampPools") as Node3D
		if pools != null:
			pools.visible = pool > 0.0  # a blended quad of opacity 0 still costs its fill

## A bench under a lantern near the power switch, lit after the first repair: the place where the Keeper stops to restore a district.
const _Parts := preload("res://scripts/art/part_mesh.gd")

func _add_rest_spot() -> void:
	var switch_node := get_node_or_null("../../PowerSwitch") as Node3D
	var at: Vector3 = (switch_node.position if switch_node != null else Vector3(8.0, 0.0, 8.0)) + REST_FROM_SWITCH
	var pivot := at - REST_FROM_SWITCH
	var half := _BENCH.get_aabb().size * 0.5
	var radius := Vector2(half.x, half.z).length()
	var bounds := AABB(at, Vector3.ZERO).grow(radius)
	bounds = bounds.merge(AABB(at + Vector3(-1.50, 0.0, 0.0), Vector3(0.40, 0.2, 0.40)))
	at = get_parent().ground.furnish(at, bounds, _clear, _Ground.Site.YARD)
	if at == Vector3.INF:
		return
	var bench := MeshInstance3D.new()
	bench.name = "RestBench"
	bench.mesh = _BENCH
	bench.material_override = _plain(Color(0.30, 0.26, 0.22), 0.85, 0.0, false, "plywood")
	bench.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bench)
	bench.position = Vector3(at.x, get_parent().ground.height(at) - _BENCH.get_aabb().position.y, at.z)
	get_parent().ground.avoid(at, 1.6)
	bench.rotation.y = atan2(pivot.x - at.x, pivot.z - at.z)
	_Physics.add_solids(self, bench.mesh.get_aabb(), [bench.transform])
	var lantern := Node3D.new()
	lantern.name = "RestLantern"
	lantern.position = Vector3(at.x - 1.3, 0.0, at.z + 0.2)
	lantern.position.y = get_parent().ground.height(lantern.position)
	add_child(lantern)
	var pole := MeshInstance3D.new()
	pole.name = "IronHousing"
	var iron := [
		_Parts.part(&"cyl", Vector3(0.14, 0.08, 0.18), Vector3(0, 0.04, 0)),
		_Parts.part(&"cyl", Vector3(0.08, 0.20, 0.13), Vector3(0, 0.18, 0)),
		_Parts.part(&"cyl", Vector3(0.05, 1.9, 0.075), Vector3(0, 1.23, 0)),
		_Parts.part(&"cyl", Vector3(0.18, 0.08, 0.08), Vector3(0, 2.16, 0)),
		_Parts.part(&"cyl", Vector3(0.065, 0.06, 0.085), Vector3(0, 2.65, 0)),
	]
	for i in 8:
		var rib := Vector3(0.145, 2.35, 0).rotated(Vector3.UP, i * TAU / 8.0)
		iron.append(_Parts.part(&"box", Vector3(0.018, 0.31, 0.018), rib))
	pole.mesh = _Parts.build(iron)
	pole.material_override = _plain(Color(0.165, 0.200, 0.251), 0.55, 0.6, false, "rusted_metal")
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lantern.add_child(pole)
	_Physics.add_solids(lantern, pole.mesh.get_aabb(), [pole.transform], true)
	var hood := MeshInstance3D.new()
	hood.name = "IronHood"
	var cap := CylinderMesh.new()
	cap.top_radius = 0.09
	cap.bottom_radius = 0.255
	cap.height = 0.12
	cap.radial_segments = 8
	hood.mesh = cap
	hood.position.y = 2.56
	hood.material_override = pole.material_override
	hood.cast_shadow = pole.cast_shadow
	lantern.add_child(hood)
	var bulb := MeshInstance3D.new()
	var lens := CylinderMesh.new()
	lens.top_radius = 0.13
	lens.bottom_radius = 0.11
	lens.height = 0.30
	lens.radial_segments = 8
	lens.rings = 1
	bulb.mesh = lens
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.18, 0.16, 0.13)
	glow.emission_enabled = true
	glow.emission = BRASS
	glow.emission_energy_multiplier = 0.0
	_rest_glow = glow
	bulb.material_override = glow
	bulb.position = Vector3(0.0, 2.35, 0.0)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lantern.add_child(bulb)
	var bloom := MeshInstance3D.new()
	bloom.name = "RestBloom"
	var flare := QuadMesh.new()
	flare.size = Vector2(2.6, 2.6)
	bloom.mesh = flare
	var flare_mat := _soft(Color(BRASS, 0.7), true)
	flare_mat.albedo_texture = _flare_texture()
	flare_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bloom.material_override = flare_mat
	bloom.position = bulb.position
	bloom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bloom.visibility_range_end = 42.0
	lantern.add_child(bloom)
	if not DistrictThemes.uses_pbr_ground_spill(_district_id):
		var rest_pool := MeshInstance3D.new()
		rest_pool.name = "RestPool"
		rest_pool.mesh = _patch()
		rest_pool.material_override = _soft(Color(BRASS, REST_POOL_ALPHA), true)
		rest_pool.scale = Vector3(POOL_M, 1.0, POOL_M)
		rest_pool.position = Vector3(0.0, POOL_Y - lantern.position.y, 0.0)
		rest_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rest_pool.visibility_range_end = 42.0
		lantern.add_child(rest_pool)
	var lamp := OmniLight3D.new()
	lamp.name = "RestLight"
	lamp.light_color = SODIUM
	lamp.light_energy = 0.0
	lamp.omni_range = LAMP_RANGE_M
	lamp.shadow_enabled = false
	lamp.position = bulb.position
	lantern.add_child(lamp)


func _compact_static_dressing() -> void:
	# W01: Keep all collider-bearing props (Urban_Tyres, Urban_Sacks, Urban_Pallets, B9Carts) in Base so Low/Med never hide solid obstacles.
	var high_names := ["B9Debris"]
	var base_nodes: Array[Node] = []
	var high_nodes: Array[Node] = []
	var urban := get_node_or_null("UrbanSetDressing")
	if urban != null:
		for ch in urban.get_children():
			if ch is MultiMeshInstance3D:
				# Keep D1 Urban_Shrub addressable until D1ForestOutskirts hides any bush at the Keeper's Booth door.
				if _district_id == &"suburbs" and String(ch.name) == "Urban_Shrub":
					continue
				if String(ch.name) in high_names:
					high_nodes.append(ch)
				else:
					base_nodes.append(ch)
	var prod := get_node_or_null("ProductionProps")
	if prod != null:
		for ch in prod.get_children():
			if ch is MultiMeshInstance3D:
				if String(ch.name) in high_names:
					high_nodes.append(ch)
				else:
					base_nodes.append(ch)
	var b10 := get_node_or_null("B10Setpieces")
	if b10 != null:
		for ch in b10.find_children("*", "MeshInstance3D", true, false):
			base_nodes.append(ch)
	for ch in get_children():
		if ch is MeshInstance3D:
			var cname: String = String(ch.name)
			if cname == "RestBench":
				base_nodes.append(ch)
			elif cname.begins_with("@MeshInstance3D@"):
				# The water four metres down cannot be seen across the street.
				# Preserve the original range of the rim, masonry and ladder.
				var shaft := ch as MeshInstance3D
				var low := int(SettingsManager.get_setting("graphics_tier", 2)) == 0
				shaft.visibility_range_end = 10.0 if low and shaft.material_override == _shaft_water else 26.0
	var lantern := get_node_or_null("RestLantern")
	if lantern != null:
		base_nodes.append(lantern.get_node("IronHousing"))
		base_nodes.append(lantern.get_node("IronHood"))
	var base_parent: Node = urban if urban != null else self
	_merge_dressing_bucket(base_nodes, base_parent, "DressingMerged_Base")
	_merge_dressing_bucket(high_nodes, self, "DressingMerged_High")


func _merge_dressing_bucket(nodes: Array[Node], target_parent: Node, name_prefix: String) -> void:
	if nodes.is_empty():
		return
	# Normalize the mobile layer-1 shadow bit before baking opaque PBR
	# batches. No shadow pass samples it; a second mesh append is redundant.
	var merge_base := name_prefix == "DressingMerged_Base" and int(SettingsManager.get_setting("graphics_tier", 2)) <= 2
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
			if mm.mesh is ArrayMesh:
				var inst_verts := 0
				for s_chk in mm.mesh.get_surface_count():
					inst_verts += (mm.mesh as ArrayMesh).surface_get_array_len(s_chk)
				if inst_verts > 600:
					continue
			var p_xform: Transform3D = _rel_xform_to(mmi, self)
			for s in mm.mesh.get_surface_count():
				if mm.mesh is ArrayMesh and (mm.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var mat: Material = mmi.material_override if mmi.material_override != null else mm.mesh.surface_get_material(s)
				_accumulate_into_group(groups, node, mat, mmi.cast_shadow, mmi.layers, mm.mesh, s, p_xform, mm, count, merge_base)
		elif node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			if mi.mesh is ArrayMesh:
				var mi_verts := 0
				for s_chk in mi.mesh.get_surface_count():
					mi_verts += (mi.mesh as ArrayMesh).surface_get_array_len(s_chk)
				if mi_verts > 600:
					continue
			var p_xform: Transform3D = _rel_xform_to(mi, self)
			for s in mi.mesh.get_surface_count():
				if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var mat: Material = mi.get_active_material(s)
				_accumulate_into_group(groups, node, mat, mi.cast_shadow, mi.layers, mi.mesh, s, p_xform, null, 1, merge_base)

	var idx: int = 0
	var consumed: Dictionary = {}
	for key: String in groups.keys():
		var g: Dictionary = groups[key]
		var st: SurfaceTool = g["st"]
		var mesh: ArrayMesh = st.commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var out_mi := MeshInstance3D.new()
		out_mi.name = "%s_%d" % [name_prefix, idx]
		out_mi.mesh = mesh
		var rep_mat: Material = g["mat"] as Material
		if bool(g["bake_vcol"]) and rep_mat is StandardMaterial3D:
			var cloned := (rep_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			cloned.albedo_color = Color.WHITE
			cloned.vertex_color_use_as_albedo = true
			rep_mat = cloned
		out_mi.material_override = rep_mat
		out_mi.cast_shadow = int(g["cast"]) as GeometryInstance3D.ShadowCastingSetting
		out_mi.layers = int(g["layers"])
		if target_parent != self and target_parent is Node3D:
			out_mi.transform = (target_parent as Node3D).transform.affine_inverse()
		var bounds := mesh.get_aabb()
		out_mi.visibility_range_end = (28.0 if name_prefix == "DressingMerged_High" else 42.0) + 0.5 * Vector2(bounds.size.x, bounds.size.z).length()
		out_mi.visibility_range_end_margin = 2.0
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


func _accumulate_into_group(groups: Dictionary, node: Node, mat: Material, cast_shadow: int, layers: int, mesh: Mesh, s: int, p_xform: Transform3D, mm: MultiMesh, count: int, merge_base: bool) -> void:
	var info: Dictionary = _dressing_mat_sig(mat, cast_shadow, layers)
	if merge_base and layers == 1 and cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and info["bake_vcol"]:
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		info = _dressing_mat_sig(mat, cast_shadow, layers)
	var key: String = String(info["key"])
	var bake_vcol: bool = bool(info["bake_vcol"])
	if not groups.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		groups[key] = {
			"mat": mat,
			"bake_vcol": bake_vcol,
			"cast": cast_shadow,
			"layers": layers,
			"sources": [],
			"st": st,
		}
	var st_target: SurfaceTool = groups[key]["st"]
	var base_tint: Color = (mat as StandardMaterial3D).albedo_color if (bake_vcol and mat is StandardMaterial3D) else Color.WHITE
	if mm != null:
		var placements: Array = node.get_meta(&"spots", [])
		for i in count:
			var inst_col: Color = mm.get_instance_color(i) if mm.use_colors else Color.WHITE
			var pose: Transform3D = placements[i] if i < placements.size() else mm.get_instance_transform(i)
			_PropMeshes.append_surface_to_tool(st_target, mesh, s, p_xform * pose, base_tint * inst_col, bake_vcol or mm.use_colors)
	else:
		_PropMeshes.append_surface_to_tool(st_target, mesh, s, p_xform, base_tint, bake_vcol)
	(groups[key]["sources"] as Array).append(node)


static func _rel_xform_to(n: Node3D, root_n: Node3D) -> Transform3D:
	var xf: Transform3D = Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root_n and cur is Node3D:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


const _PropMeshes := preload("res://scripts/art/prop_meshes.gd")

static func _dressing_mat_sig(mat: Material, cast_shadow: int, layers: int) -> Dictionary:
	return _PropMeshes.std_material_signature(mat, cast_shadow, layers, false)

static var _fitted_cache: Dictionary = {}

## GlbAssetLibrary.get_mesh returns an imported model or the supplied fallback.
## Fit the imported model once, not its instances: placed crates support relays,
## and cars, bins and hydrants must fit their existing clearance boxes.
func _imported_mesh(kind: StringName, fallback: Mesh) -> Mesh:
	if _mesh_provider == null or not _mesh_provider.has_method(&"get_mesh"):
		return fallback
	var source := _mesh_provider.call(&"get_mesh", kind, fallback) as Mesh
	if source == null or source == fallback or source.get_surface_count() == 0:
		return fallback
	var target := fallback.get_aabb()
	var cache_key := "%s|%d|%s|%s" % [kind, source.get_instance_id(), target.position, target.size]
	if _fitted_cache.has(cache_key):
		return _fitted_cache[cache_key] as Mesh
	var box := source.get_aabb()
	if not box.is_finite() or box.size[box.size.min_axis_index()] <= 0.001:
		return fallback
	var axes := Basis.IDENTITY
	# Imported vehicles can face down X or Z. Keep their proportions and seat
	# the base on the original ground plane; only relay stands require exact height.
	if kind in [&"car_sedan", &"car_van"] and (box.size.x > box.size.z) != (target.size.x > target.size.z):
		axes = Basis(Vector3.UP, PI * 0.5)
	var turned := Transform3D(axes, Vector3.ZERO) * box
	var ratios := target.size / turned.size
	var scale3 := Vector3.ONE * ratios[ratios.min_axis_index()]
	if kind == &"crate_wood":
		scale3.y = ratios.y
	var resize := Basis.from_scale(scale3) * axes
	var fitted := Transform3D(resize, Vector3.ZERO) * box
	var shift := target.get_center() - fitted.get_center()
	shift.y = target.position.y - fitted.position.y
	var fit := Transform3D(resize, shift)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in source.get_surface_count():
		if source is ArrayMesh and (source as ArrayMesh).surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			return fallback
		if not _append_model_surface(surface, source.surface_get_arrays(i), fit):
			return fallback
	surface.index()
	var mesh := surface.commit()
	if mesh != null:
		_fitted_cache[cache_key] = mesh
		return mesh
	return fallback

## A colour-only GLB can lack UVs or tangents entirely. Write a consistent
## vertex layout before it ever enters the shared street/furniture batch.
static func _append_model_surface(dest: SurfaceTool, data: Array, fit: Transform3D) -> bool:
	if data.size() != Mesh.ARRAY_MAX or data[Mesh.ARRAY_VERTEX] == null:
		return false
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = data[Mesh.ARRAY_INDEX] if data[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var count := vertices.size() if order.is_empty() else order.size()
	if count < 3 or count % 3 != 0:
		return false
	var normal_axes := fit.basis.inverse().transposed()
	for tri in range(0, count, 3):
		var a := vertices[tri if order.is_empty() else order[tri]]
		var b := vertices[tri + 1 if order.is_empty() else order[tri + 1]]
		var c := vertices[tri + 2 if order.is_empty() else order[tri + 2]]
		var face := (c - a).cross(b - a).normalized()
		for step in 3:
			var i := tri + step if order.is_empty() else order[tri + step]
			var point := fit * vertices[i]
			var direction: Vector3 = data[Mesh.ARRAY_NORMAL][i] if data[Mesh.ARRAY_NORMAL] != null else face
			var normal := (normal_axes * direction).normalized()
			var uv: Vector2
			if data[Mesh.ARRAY_TEX_UV] != null:
				uv = data[Mesh.ARRAY_TEX_UV][i]
			elif absf(normal.y) > 0.65:
				uv = Vector2(point.x, point.z)
			else:
				uv = Vector2(point.z if absf(normal.x) > absf(normal.z) else point.x, -point.y)
			var tangent := normal.cross(Vector3.UP if absf(normal.y) < 0.95 else Vector3.BACK).normalized()
			var sign_w := 1.0
			if data[Mesh.ARRAY_TANGENT] != null:
				var tans: PackedFloat32Array = data[Mesh.ARRAY_TANGENT]
				tangent = (fit.basis * Vector3(tans[i * 4], tans[i * 4 + 1], tans[i * 4 + 2])).normalized()
				sign_w = tans[i * 4 + 3]
			dest.set_uv(uv)
			dest.set_normal(normal)
			dest.set_tangent(Plane(tangent, sign_w))
			dest.set_color(data[Mesh.ARRAY_COLOR][i] if data[Mesh.ARRAY_COLOR] != null else Color.WHITE)
			dest.add_vertex(point)
	return true

func _after_build(ground: _Ground, half: Vector2, roads: Array[Rect2]) -> void:
	_extend_yards.call_deferred(ground, half, roads)

# The parked cars are added in StreetProps' deferred pocket pass. Keep their
# silhouettes, physics, range settings and transforms: only combine submeshes.
func _pack_vehicle_surfaces() -> void:
	var packed: Dictionary = {}
	var cars := get_node_or_null(^"ProductionProps/B9Cars") as MultiMeshInstance3D
	if cars != null and cars.multimesh != null and cars.material_override == null:
		var source := cars.multimesh.mesh
		packed[source] = _URBAN.batch_stock_surfaces(source)
		cars.multimesh.mesh = packed[source]
	var lots := get_node_or_null(^"B10Setpieces")
	if lots != null:
		for parked: MeshInstance3D in lots.find_children("ParkedVehicle", "MeshInstance3D", true, false):
			if parked.material_override != null or parked.mesh == null:
				continue
			var source := parked.mesh
			if not packed.has(source):
				packed[source] = _URBAN.batch_stock_surfaces(source)
			parked.mesh = packed[source]


## A fixed amount of detail per district, spread across its actual dimensions.
## The board gives service groups a shared patch of yard, with litter collecting
## in small drifts rather than a field of equally spaced points.
func _extend_yards(ground: _Ground, half: Vector2, roads: Array[Rect2]) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or get_parent().is_queued_for_deletion() or get_parent().get_parent().is_queued_for_deletion():
		return
	if roads.is_empty():
		return
	_pack_vehicle_surfaces()
	_rng.seed = hash("district_yards/" + String(_district_id))
	var inner := half - Vector2.ONE * 2.0
	var tile := Vector2i((inner * 2.0 / _grid).ceil())
	var blocks := PackedVector2Array()
	for x in tile.x:
		for z in tile.y:
			blocks.append((Vector2(x + 0.5, z + 0.5) / Vector2(tile) * 2.0 - Vector2.ONE) * inner)
	# A fixed stride misses rows when it shares a factor with the tile count.
	# Shuffle with this district's private stream; even a short kit visits
	# different parts of wide and square plans instead of filling one edge.
	for i in range(blocks.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var swap := blocks[i]
		blocks[i] = blocks[j]
		blocks[j] = swap
	var clear := _keep_clear()
	for child in get_children():
		if child is Node3D and String(child.name).begins_with("Manhole"):
			clear.append(Vector2(child.position.x, child.position.z))
	var yards: Array[Vector2] = []
	var stories: Array = get_meta(&"story_spots", [])
	var group_count := maxi(2, stories.size())
	# Seat the cases first. A barrel by a case, a bin by the kerb and a
	# small debris trail make a service yard, without an extra story trigger.
	var kind_order: Array[StringName] = [&"Crates", &"Hydrants", &"Bins", &"Barrels", &"Litter", &"Puddles"]
	var surveyed_kit: Dictionary = KIT.get(_district_id, KIT[&"suburbs"])
	for kind: StringName in kind_order:
		var batch := get_node_or_null(NodePath(String(kind))) as MultiMeshInstance3D
		if batch == null:
			continue
		var mm := batch.multimesh
		var original: Array = batch.get_meta(&"spots")
		var colors: Array = batch.get_meta(&"tints")
		var before := original.size()
		# W05: Do not derive generic civic extra barrels from story-owned props when KIT.barrels == 0.
		# Keep running through add_solids below so existing story barrels still receive layer-1 colliders.
		var want := 0 if (kind == &"Barrels" and int(surveyed_kit.get("barrels", 0)) <= 0) else roundi(before * EXTRA_SHARE)
		var extra: Array[Transform3D] = []
		var dyes: Array[Color] = []
		var shape := mm.mesh.get_aabb()
		var start := _rng.randi_range(0, blocks.size() - 1)
		for attempt in range(want * 32):
			if extra.size() == want:
				break
			var centre := blocks[(start + attempt) % blocks.size()]
			var reach := inner / Vector2(tile)
			var spot := centre + Vector2(_rng.randf_range(-0.91, 0.91), _rng.randf_range(-0.91, 0.91)) * reach
			var rot := _rng.randf() * TAU
			var scale3 := Vector3.ONE
			var dye := Color.WHITE
			var group_prop := not yards.is_empty() and extra.size() < yards.size() * 2 and attempt % 3 == 0
			if group_prop and kind in [&"Barrels", &"Bins", &"Litter"]:
				spot = yards[extra.size() % yards.size()] + Vector2.from_angle(rot) * _rng.randf_range(2.15, 4.3)
			elif kind in [&"Hydrants", &"Bins", &"Puddles"]:
				var road := roads[_rng.randi() % roads.size()]
				var direction := Vector2.RIGHT if road.size.x > road.size.y else Vector2.DOWN
				var side := direction.orthogonal()
				var along := maxf(road.size.x, road.size.y) * _rng.randf_range(-0.46, 0.46)
				var across := minf(road.size.x, road.size.y) * 0.5
				across = _rng.randf_range(-0.68, 0.68) * across if kind == &"Puddles" else (across + 0.8) * (-1.0 if attempt % 2 else 1.0)
				spot = road.get_center() + direction * along + side * across
			if kind == &"Litter":
				var size := _rng.randf_range(0.18, 0.34)
				scale3 = Vector3(size, size * 0.68, size * _rng.randf_range(0.8, 1.18))
				var leaf_share := float(surveyed_kit.leaves) / float(surveyed_kit.leaves + surveyed_kit.litter)
				dye = _pick(LEAF_COLORS if _rng.randf() < leaf_share else LITTER_COLORS)
			elif kind == &"Puddles":
				var size := _rng.randf_range(0.85, 1.55)
				scale3 = Vector3(size * _rng.randf_range(1.1, 1.55), 1, size)
			elif kind == &"Crates":
				scale3 = Vector3.ONE * _rng.randf_range(0.76, 1.08)
			elif kind == &"Barrels":
				dye = _pick(BARREL_COLORS)
			# Reassign, do not add, two ordinary yard instances per stock batch.
			if _district_id == &"industrial" and kind in [&"Crates", &"Barrels"] and extra.size() < 2 and attempt < 24:
				var side := -1.0 if extra.size() == 0 else 1.0
				spot = Vector2(-6.2 + side * (4.7 + 0.9 * floorf(attempt / 6.0)), -37.1 - 1.32 * (attempt % 6))
				rot = side * 0.16 if kind == &"Crates" else rot
			var pose := Transform3D(Basis(Vector3.UP, rot).scaled_local(scale3), Vector3(spot.x, 0.0, spot.y))
			if absf(spot.x) > inner.x or absf(spot.y) > inner.y or get_parent().is_room_reserved(pose.origin):
				continue
			var box := pose * shape
			if kind == &"Puddles":
				pose.origin.y = MARKING_TOP_Y + 0.01
				pose.origin = ground.on_asphalt(pose)
				if not pose.origin.is_finite():
					continue
			else:
				var footprint := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
				if kind == &"Litter":
					var clear_patch := true
					for p in clear:
						if p.distance_squared_to(spot) < 1.4 * 1.4:
							clear_patch = false
							break
					if not clear_patch:
						continue
				else:
					var spawn := Vector2(ground.arrival.x, ground.arrival.z)
					# Small grouped details can stand side by side, but never at the spawn, road, sidewalk, or interaction lane.
					if spot.distance_squared_to(spawn) < 16.0 or _in_corridor(pose.origin, roads, 1.65) or not ground._fits(footprint, spot, clear, _Ground.Site.DETAIL):
						continue
					ground.protect(box)
					if kind == &"Crates" and yards.size() < group_count:
						yards.append(spot)
				pose.origin.y = ground.height(pose.origin) - box.position.y
			extra.append(pose)
			if mm.use_colors:
				dyes.append(dye)
		# Preserve the story tail and the ordering of all relay supports.
		var story_start := int(batch.get_meta(&"story_from", before))
		var poses: Array = original.slice(0, story_start) + extra + original.slice(story_start)
		if kind in [&"Crates", &"Hydrants", &"Bins", &"Barrels"]:
			_Physics.add_solids(batch, shape, poses, kind in [&"Hydrants", &"Barrels"])
		var tints: Array = colors.slice(0, story_start) + dyes + colors.slice(story_start) if mm.use_colors else []
		if batch.has_meta(&"story_from"):
			batch.set_meta(&"story_from", story_start + extra.size())
		batch.set_meta(&"spots", poses)
		batch.set_meta(&"tints", tints)
		mm.instance_count = poses.size()
		for i in poses.size():
			mm.set_instance_transform(i, poses[i])
			if mm.use_colors:
				mm.set_instance_color(i, tints[i])
	set_meta(&"yard_groups", yards)
	# Cycle 53 Technique #16: Spawn bounded interactive destructibles (crates, bottles, barricade boards, signs)
	# strictly inside clear courtyard pockets (never on roads, sidewalks, or spawn).
	_spawn_destructibles(ground, blocks, roads, clear)
	_spawn_payphone(ground, inner, clear)
	# Cycle 55: Block 2 D1 forest outskirts (birch/alder grove, hero keeper booth, EM garland, rift, mud decal)
	# and Block 3 3-layer 1980s period street furniture & micro-clutter across ALL 11 districts.
	var sb_node := get_node_or_null("../../StreetBuilder")
	if sb_node != null:
		var cshadows := get_node_or_null("../ContactShadows") as MultiMeshInstance3D
		if _district_id == &"suburbs":
			var d1_forest: Node3D = preload("res://scripts/world/d1_forest_outskirts.gd").new()
			add_child(d1_forest)
			d1_forest.call("build", _district_id, ground, sb_node, clear, cshadows)
		var d11_props: Node3D = preload("res://scripts/world/d11_period_props.gd").new()
		add_child(d11_props)
		d11_props.call("build", _district_id, ground, sb_node, clear, cshadows)
	# One batch per kit material. Native range is centre-based, so a single
	# district-wide box would incorrectly drop nearby props at the far end.
	# Refresh only on crossing a 12 m camera cell, never per prop per frame.
	var timer := Timer.new()
	timer.name = "DetailRange"
	timer.wait_time = 0.25
	timer.timeout.connect(_frame_yards)
	add_child(timer)
	timer.start()
	_frame_yards()

## One dead line per district, in the yard edge 18..34 m from the arrival and off the pavement. It
## comes last and draws nothing from the district's random stream, so no other prop moves.
func _spawn_payphone(ground: _Ground, inner: Vector2, clear: Array[Vector2]) -> void:
	var spots: Array[Vector2] = clear.duplicate()
	for node in get_tree().get_nodes_in_group(&"destructibles"):
		spots.append(Vector2((node as Node3D).global_position.x, (node as Node3D).global_position.z))
	var landmark := get_node_or_null("FirstRouteIdentity") as Node3D
	for reach: float in [24.0, 20.0, 28.0, 34.0, 40.0, 48.0]:
		for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.4, -2.4, PI]:
			var want := ground.arrival + Vector3.FORWARD.rotated(Vector3.UP, turn) * reach
			var box := AABB(Vector3(want.x - 0.5, 0.0, want.z - 0.5), Vector3(1.0, 2.3, 1.0))
			if absf(want.x) > inner.x or absf(want.z) > inner.y:
				continue
			var at := ground.furnish(Vector3(want.x, 0.0, want.z), box, spots, _Ground.Site.YARD)
			if not at.is_finite() or absf(at.x) > inner.x or absf(at.z) > inner.y or get_parent().is_room_reserved(at) or ground.on_paving(Vector2(at.x, at.z), 0.55) \
					or at.distance_to(ground.arrival) < 16.0 or (landmark != null and at.distance_to(landmark.position) < 9.0):
				continue
			at.y = ground.height(at)
			# The set pieces of a district are not in the survey: ask the colliders for the kiosk and the step in front of it.
			var facing := Vector3(ground.arrival.x - at.x, 0.0, ground.arrival.z - at.z).normalized()
			if _is_solid(at + Vector3.UP * 1.3, Vector3(1.4, 2.0, 1.4)) or _is_solid(at + facing * 1.5 + Vector3.UP * 1.3, Vector3(1.0, 1.8, 1.0)):
				continue
			_PAYPHONE.spawn(self, at, atan2(ground.arrival.x - at.x, ground.arrival.z - at.z), _district_id)
			return

func _is_solid(at: Vector3, size: Vector3, turn := Basis.IDENTITY) -> bool:
	var box := BoxShape3D.new()
	box.size = size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = global_transform * Transform3D(turn, at)
	query.collision_mask = 1
	return not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func _spawn_destructibles(ground: _Ground, blocks: PackedVector2Array, roads: Array[Rect2], clear: Array[Vector2]) -> void:
	var holder := get_node_or_null("Destructibles") as Node3D
	if holder != null or blocks.is_empty():
		return
	holder = Node3D.new()
	holder.name = "Destructibles"
	add_child(holder)
	var kinds: Array[int] = [
		_DESTR.Kind.WOOD_CRATE,
		_DESTR.Kind.GLASS_BOTTLE,
		_DESTR.Kind.BARRICADE_BOARD,
		_DESTR.Kind.METAL_SIGN,
		_DESTR.Kind.WOOD_CRATE,
		_DESTR.Kind.GLASS_BOTTLE,
	]
	var spawn := Vector2(ground.arrival.x, ground.arrival.z)
	var placed := 0
	for i in blocks.size():
		if placed >= kinds.size():
			break
		var cand: Vector2 = blocks[i] + Vector2(_rng.randf_range(-2.6, 2.6), _rng.randf_range(-2.6, 2.6))
		if cand.distance_squared_to(spawn) < 16.0:
			continue
		var pos := Vector3(cand.x, 0.0, cand.y)
		if _in_corridor(pos, roads, 2.0) or get_parent().is_room_reserved(pos):
			continue
		# A05: Transform footprint Rect2 to actual world candidate coordinates (was constant origin).
		var foot := Rect2(cand - Vector2(0.5, 0.5), Vector2(1.0, 1.0))
		if not ground._fits(foot, cand, clear, _Ground.Site.DETAIL):
			continue
		pos.y = ground.height(pos)
		_DESTR.spawn(holder, kinds[placed], pos, _rng.randf() * TAU)
		placed += 1
	# Deterministic fallback so every district (including compact/dense layouts) spawns >= 4 destructibles.
	if placed < 4:
		var offsets: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(2.2, 0.0), Vector2(-2.2, 0.0), Vector2(0.0, 2.2), Vector2(0.0, -2.2), Vector2(3.4, 3.4), Vector2(-3.4, -3.4)]
		for i in blocks.size():
			if placed >= 4:
				break
			for off in offsets:
				if placed >= 4:
					break
				var cand: Vector2 = blocks[i] + off
				if cand.distance_squared_to(spawn) < 9.0:
					continue
				var pos := Vector3(cand.x, 0.0, cand.y)
				if _in_corridor(pos, roads, 1.8) or get_parent().is_room_reserved(pos):
					continue
				var foot := Rect2(cand - Vector2(0.45, 0.45), Vector2(0.9, 0.9))
				if not ground._fits(foot, cand, clear, _Ground.Site.DETAIL):
					continue
				pos.y = ground.height(pos)
				_DESTR.spawn(holder, kinds[placed], pos, _rng.randf() * TAU)
				placed += 1

func _spawn_first_route_identity(ground: _Ground, roads: Array[Rect2]) -> void:
	if _district_id not in [&"school", &"hospital", &"police", &"warehouses", &"industrial", &"substation", &"power_station", &"gas_station"]:
		return
	if get_node_or_null("FirstRouteIdentity") != null:
		return
	var holder := Node3D.new()
	holder.name = "FirstRouteIdentity"
	var pbr := _PBR_SETS
	var vlib := _VEHICLES
	var mk_mat := func(pbr_set: String, tint: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		if not pbr_set.is_empty():
			pbr.apply(m, pbr_set)
		m.albedo_color = tint
		m.roughness = rough
		m.metallic = metal
		return m
	var add_box := func(parent: Node3D, n: String, sz: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.name = n
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		mi.material_override = mat
		mi.position = pos
		mi.rotation_degrees = rot
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		return mi
	var concrete := mk_mat.call("concrete_slabs", Color(0.50, 0.50, 0.48), 0.90) as StandardMaterial3D
	var iron := mk_mat.call("rusted_metal", Color(0.24, 0.25, 0.26), 0.68, 0.55) as StandardMaterial3D
	var enamel := mk_mat.call("photo_red_enamel_metal", Color(0.46, 0.40, 0.30), 0.78, 0.25) as StandardMaterial3D
	var dark_glass := StandardMaterial3D.new()
	dark_glass.albedo_color = Color(0.05, 0.07, 0.09)
	dark_glass.roughness = 0.16
	dark_glass.metallic = 0.15
	match _district_id:
		&"school":
			var brick := mk_mat.call("red_brick_school", Color(0.32, 0.22, 0.19), 0.90) as StandardMaterial3D
			var cream_s := mk_mat.call("photo_cream_plaster", Color(0.68, 0.65, 0.59), 0.88) as StandardMaterial3D
			add_box.call(holder, "SchoolWing", Vector3(7.4, 3.8, 3.2), Vector3(0.0, 1.9, -1.6), brick)
			add_box.call(holder, "SchoolCornice", Vector3(7.65, 0.22, 3.42), Vector3(0.0, 3.82, -1.6), cream_s)
			add_box.call(holder, "SchoolPlinth", Vector3(7.52, 0.48, 3.30), Vector3(0.0, 0.24, -1.6), concrete)
			add_box.call(holder, "SchoolVestibule", Vector3(3.2, 2.5, 1.4), Vector3(0.0, 1.25, 0.4), concrete)
			add_box.call(holder, "SchoolGlazing", Vector3(2.4, 1.9, 0.08), Vector3(0.0, 1.25, 1.12), dark_glass)
			for wx: float in [-2.6, 2.6]:
				add_box.call(holder, "SchoolWinFrame", Vector3(1.18, 1.48, 0.09), Vector3(wx, 2.15, 0.01), cream_s)
				add_box.call(holder, "SchoolWinGlass", Vector3(1.00, 1.30, 0.06), Vector3(wx, 2.15, 0.045), dark_glass)
				add_box.call(holder, "SchoolWinMull", Vector3(0.06, 1.32, 0.07), Vector3(wx, 2.15, 0.05), cream_s)
			add_box.call(holder, "SchoolSteps", Vector3(3.6, 0.24, 1.1), Vector3(0.0, 0.12, 1.5), concrete)
			add_box.call(holder, "SchoolGable", Vector3(2.6, 1.3, 0.4), Vector3(0.0, 4.45, -0.2), brick)
			add_box.call(holder, "SchoolClock", Vector3(0.76, 0.76, 0.12), Vector3(0.0, 4.45, 0.05), cream_s)
			for fx: float in [-3.4, -1.7, 1.7, 3.4]:
				add_box.call(holder, "CourtPost", Vector3(0.08, 1.65, 0.08), Vector3(fx, 0.825, 2.3), iron)
			add_box.call(holder, "CourtRail", Vector3(6.9, 0.06, 0.06), Vector3(0.0, 1.55, 2.3), iron)
		&"hospital":
			var mint := mk_mat.call("mint_hospital_tile", Color(0.42, 0.48, 0.46), 0.80) as StandardMaterial3D
			var cross_red := mk_mat.call("photo_red_enamel_metal", Color(0.68, 0.48, 0.46), 0.62) as StandardMaterial3D
			var h_cream := mk_mat.call("photo_cream_plaster", Color(0.66, 0.64, 0.60), 0.86) as StandardMaterial3D
			add_box.call(holder, "WardFront", Vector3(7.6, 4.0, 2.8), Vector3(0.0, 2.0, -1.8), mint)
			add_box.call(holder, "WardCornice", Vector3(7.85, 0.24, 3.05), Vector3(0.0, 4.02, -1.8), h_cream)
			for wx: float in [-2.8, 2.8]:
				add_box.call(holder, "WardWinFrame", Vector3(1.12, 1.44, 0.08), Vector3(wx, 2.25, -0.38), h_cream)
				add_box.call(holder, "WardWinGlass", Vector3(0.94, 1.26, 0.05), Vector3(wx, 2.25, -0.35), dark_glass)
			add_box.call(holder, "AmbulanceCanopy", Vector3(4.8, 0.26, 3.4), Vector3(0.0, 2.95, 0.9), concrete)
			for cx: float in [-2.1, 2.1]:
				add_box.call(holder, "CanopyCol", Vector3(0.24, 2.9, 0.24), Vector3(cx, 1.45, 2.35), concrete)
			add_box.call(holder, "HospitalRamp", Vector3(3.2, 0.18, 1.8), Vector3(0.0, 0.09, 0.6), concrete, Vector3(4.0, 0.0, 0.0))
			add_box.call(holder, "CrossV", Vector3(0.28, 1.10, 0.10), Vector3(0.0, 3.65, -0.36), cross_red)
			add_box.call(holder, "CrossH", Vector3(1.10, 0.28, 0.10), Vector3(0.0, 3.65, -0.36), cross_red)
			var amb := MeshInstance3D.new()
			amb.name = "HeroAmbulance"
			amb.mesh = vlib.build_mesh(vlib.Variant.AMBULANCE, 0)
			amb.position = Vector3(0.0, 0.0, 1.85)
			amb.rotation.y = PI * 0.5
			amb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(amb)
		&"police":
			var slate := mk_mat.call("slate_stone", Color(0.32, 0.35, 0.39), 0.86) as StandardMaterial3D
			add_box.call(holder, "PrecinctFront", Vector3(7.0, 3.6, 2.6), Vector3(0.0, 1.8, -1.7), slate)
			for gx: float in [-2.4, 2.4]:
				add_box.call(holder, "GatePier", Vector3(0.65, 2.6, 0.65), Vector3(gx, 1.3, 1.4), slate)
			add_box.call(holder, "GateBeam", Vector3(5.2, 0.28, 0.34), Vector3(0.0, 2.55, 1.4), iron)
			add_box.call(holder, "PrecinctBarrierL", Vector3(1.7, 0.72, 0.24), Vector3(-1.5, 0.36, 2.4), iron)
			add_box.call(holder, "PrecinctBarrierR", Vector3(1.7, 0.72, 0.24), Vector3(1.5, 0.36, 2.4), iron)
			var cruiser := MeshInstance3D.new()
			cruiser.name = "HeroPoliceSedan"
			cruiser.mesh = vlib.build_mesh(vlib.Variant.POLICE, 0)
			cruiser.position = Vector3(0.0, 0.0, 0.35)
			cruiser.rotation.y = 0.25
			cruiser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(cruiser)
		&"warehouses":
			var steel := mk_mat.call("corrugated_steel", Color(0.34, 0.37, 0.40), 0.72, 0.42) as StandardMaterial3D
			add_box.call(holder, "LoadingDockDeck", Vector3(8.2, 1.05, 3.4), Vector3(0.0, 0.525, -1.2), concrete)
			add_box.call(holder, "DockWarehouseWall", Vector3(8.2, 4.4, 1.6), Vector3(0.0, 3.2, -2.5), steel)
			for dx: float in [-2.2, 1.8]:
				add_box.call(holder, "RollShutter", Vector3(2.5, 2.6, 0.14), Vector3(dx, 2.35, -1.66), iron)
			add_box.call(holder, "TruckRamp", Vector3(2.4, 0.95, 2.8), Vector3(-2.6, 0.40, 1.4), concrete, Vector3(16.0, 0.0, 0.0))
			for bx: float in [-3.6, 0.0, 3.6]:
				add_box.call(holder, "DockBumper", Vector3(0.28, 0.65, 0.20), Vector3(bx, 0.78, 0.55), mk_mat.call("", Color(0.62, 0.46, 0.12), 0.65))
		&"industrial":
			var soot := mk_mat.call("factory_soot_brick", Color(0.28, 0.25, 0.23), 0.92) as StandardMaterial3D
			add_box.call(holder, "FactoryHall", Vector3(8.6, 4.8, 3.2), Vector3(0.0, 2.4, -1.8), soot)
			add_box.call(holder, "Clerestory", Vector3(7.4, 1.15, 1.8), Vector3(0.0, 5.2, -1.8), soot)
			add_box.call(holder, "ClerestoryGlass", Vector3(7.0, 0.72, 0.10), Vector3(0.0, 5.2, -0.86), dark_glass)
			for px: float in [-3.2, 3.2]:
				add_box.call(holder, "PipeLeg", Vector3(0.26, 3.6, 0.26), Vector3(px, 1.8, 1.4), iron)
			add_box.call(holder, "PipeBridgeA", Vector3(7.2, 0.34, 0.34), Vector3(0.0, 3.55, 1.4), iron)
			add_box.call(holder, "PipeBridgeB", Vector3(7.2, 0.24, 0.24), Vector3(0.0, 3.10, 1.4), iron)
		&"substation":
			var ballast := mk_mat.call("ballast_gravel", Color(0.40, 0.42, 0.44), 0.95) as StandardMaterial3D
			var ceramic := mk_mat.call("ceramic_tile", Color(0.56, 0.58, 0.60), 0.42) as StandardMaterial3D
			add_box.call(holder, "BallastPad", Vector3(7.8, 0.14, 5.2), Vector3(0.0, 0.07, 0.0), ballast)
			for gx: float in [-2.8, 2.8]:
				add_box.call(holder, "SwitchPortalLeg", Vector3(0.22, 4.2, 0.22), Vector3(gx, 2.1, -0.8), iron)
			add_box.call(holder, "SwitchPortalBeam", Vector3(6.2, 0.26, 0.26), Vector3(0.0, 4.1, -0.8), iron)
			for ix: float in [-1.8, 0.0, 1.8]:
				var ins := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.14
				cm.bottom_radius = 0.19
				cm.height = 1.65
				cm.radial_segments = 8
				ins.mesh = cm
				ins.material_override = ceramic
				ins.position = Vector3(ix, 1.15, 0.2)
				ins.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				holder.add_child(ins)
			add_box.call(holder, "Busbar", Vector3(5.8, 0.10, 0.10), Vector3(0.0, 2.08, 0.2), iron)
			add_box.call(holder, "YardFenceF", Vector3(7.6, 1.75, 0.08), Vector3(0.0, 0.95, 2.5), iron)
		&"power_station":
			var ribbed := mk_mat.call("ribbed_concrete", Color(0.38, 0.40, 0.42), 0.88) as StandardMaterial3D
			add_box.call(holder, "TurbineHall", Vector3(9.4, 6.2, 3.6), Vector3(0.0, 3.1, -2.0), ribbed)
			for wx: float in [-3.0, 0.0, 3.0]:
				add_box.call(holder, "TurbineWin", Vector3(1.8, 3.8, 0.10), Vector3(wx, 3.3, -0.16), dark_glass)
			var duct := MeshInstance3D.new()
			var dm := CylinderMesh.new()
			dm.top_radius = 0.58
			dm.bottom_radius = 0.58
			dm.height = 6.8
			dm.radial_segments = 12
			duct.mesh = dm
			duct.material_override = iron
			duct.position = Vector3(0.0, 0.72, 1.35)
			duct.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			duct.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(duct)
		&"gas_station":
			# Weathered Soviet concrete/enamel fuel island and glazed service kiosk; no digital signage.
			add_box.call(holder, "GasStationCanopy", Vector3(9.4, 0.24, 5.6), Vector3(0.0, 3.1, 1.8), concrete)
			add_box.call(holder, "GasStationPlinth", Vector3(7.2, 0.18, 1.0), Vector3(0.0, 0.09, 1.3), concrete)
			add_box.call(holder, "GasStationKiosk", Vector3(3.4, 2.6, 1.8), Vector3(0.0, 1.3, -1.0), enamel)
			add_box.call(holder, "GasStationGlazing", Vector3(2.8, 1.5, 0.08), Vector3(0.0, 1.6, -0.06), dark_glass)
			for cx: float in [-4.0, 4.0]:
				add_box.call(holder, "GasStationColumn", Vector3(0.24, 3.0, 0.24), Vector3(cx, 1.5, 3.7), concrete)
	if not _seat_first_route(holder, ground, roads):
		push_warning("No lot ahead of the arrival in " + String(_district_id))
		holder.free()
		return
	add_child(holder)
	_add_landmark_solids(holder)


## W12: the landmark stands 12-25 m ahead of the arrival, as near to the middle of the view as a free lot allows, and faces it.
func _seat_first_route(holder: Node3D, ground: _Ground, roads: Array[Rect2]) -> bool:
	var foot := AABB()
	for part: MeshInstance3D in holder.get_children():
		var box := part.transform * part.mesh.get_aabb()
		foot = foot.merge(box) if foot.has_volume() else box
	# The distance counts to the building, the first part of the kit, not to its front yard.
	var heart: Vector3 = (holder.get_child(0) as Node3D).position * Vector3(1.0, 0.0, 1.0)
	var lots: Array[Array] = []
	for turn in range(-36, 37, 2):
		for half_metres in range(24, 51):
			var reach := half_metres * 0.5
			var at := ground.arrival + Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(turn)) * reach
			var facing := atan2(ground.arrival.x - at.x, ground.arrival.z - at.z)
			# Where a lot is too shallow to turn to the arrival, the front keeps the line of the street.
			for yaw: float in [facing, snappedf(facing, PI * 0.5)]:
				lots.append([absf(turn) * 0.35 + absf(reach - 17.0) + absf(angle_difference(yaw, facing)) * 4.0, at, yaw])
	lots.sort_custom(func(one: Array, two: Array) -> bool: return one[0] < two[0])
	var best := Transform3D.IDENTITY
	for lot: Array in lots:
		var pose := Transform3D(Basis(Vector3.UP, lot[2]), lot[1])
		pose.origin -= pose.basis * heart
		pose.origin.y = ground.height(pose.origin)
		if _lot_is_free(pose, foot, ground, roads):
			best = pose
			break
	if best == Transform3D.IDENTITY:
		return false
	holder.transform = best
	ground.protect(best * foot)
	for ix in 5:
		for iz in 4:
			var taken := best * (foot.position + foot.size * Vector3(ix / 4.0, 0.0, iz / 3.0))
			_clear.append(Vector2(taken.x, taken.z))
	return true


## The turned footprint itself, not the box round it: off the walks and rooms, and clear of every body that stands already.
func _lot_is_free(pose: Transform3D, foot: AABB, ground: _Ground, roads: Array[Rect2]) -> bool:
	for ix in 7:
		for iz in 5:
			var at := pose * (foot.position + foot.size * Vector3(ix / 6.0, 0.0, iz / 4.0))
			if _in_corridor(at, roads, _Ground.WALK_OPEN_M) or get_parent().is_room_reserved(at):
				return false
			for other in ground._furniture:
				if other.has_point(Vector2(at.x, at.z)):
					return false
	var room := pose * Transform3D(Basis.IDENTITY, foot.get_center() + Vector3.UP * 0.4)
	if _is_solid(room.origin, foot.size + Vector3(0.2, -0.4, 0.2), room.basis):
		return false
	var eye := to_global(ground.arrival + Vector3.UP * 1.7)
	var top := to_global(pose * Vector3(0.0, minf(2.6, foot.end.y), 0.0))
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, top, 1)).is_empty()


## One body with a shape for every part a walking player can meet. Glass, frames and signs lie in the walls that carry them.
func _add_landmark_solids(holder: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Solids_FirstRouteIdentity"
	body.collision_layer = 1
	body.collision_mask = 0
	for part: MeshInstance3D in holder.get_children():
		var shell := part.mesh.get_aabb()
		var box := part.transform * shell
		if (box.position.y > 2.0 and String(part.name) != "GasStationCanopy") or shell.size[shell.size.min_axis_index()] < 0.07 or String(part.name).contains("Win") or String(part.name).contains("Glaz"):
			continue
		var collider := CollisionShape3D.new()
		if part.mesh is CylinderMesh:
			var round_shape := CylinderShape3D.new()
			round_shape.radius = (part.mesh as CylinderMesh).bottom_radius
			round_shape.height = (part.mesh as CylinderMesh).height
			collider.shape = round_shape
		else:
			var block := BoxShape3D.new()
			block.size = shell.size
			collider.shape = block
		collider.transform = part.transform * Transform3D(Basis.IDENTITY, shell.get_center())
		body.add_child(collider)
	holder.add_child(body)

func _frame_yards() -> void:
	var camera := get_viewport().get_camera_3d()
	if not is_instance_valid(camera):
		return
	var here := to_local(camera.global_position)
	var cell := Vector2i((Vector2(here.x, here.z) / VIEW_CELL).floor())
	if cell == _view_cell:
		return
	_view_cell = cell
	var centre := (Vector2(cell) + Vector2(0.5, 0.5)) * VIEW_CELL
	for batch: MultiMeshInstance3D in _detail_batches:
		var poses: Array = batch.get_meta(&"spots")
		var colors: Array = batch.get_meta(&"tints")
		var mm := batch.multimesh
		var radius := batch.visibility_range_end + VIEW_CELL * 0.71
		var displayed := 0
		for i in poses.size():
			var pose: Transform3D = poses[i]
			if centre.distance_squared_to(Vector2(pose.origin.x, pose.origin.z)) > radius * radius:
				continue
			mm.set_instance_transform(displayed, pose)
			if mm.use_colors:
				mm.set_instance_color(displayed, colors[i])
			displayed += 1
		mm.visible_instance_count = displayed
		var bound := radius + 4.0
		batch.custom_aabb = AABB(Vector3(centre.x - bound, -1, centre.y - bound), Vector3(2.0 * bound, 5.0, 2.0 * bound))
