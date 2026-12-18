extends Node3D
## What a district holds between its streets (docs/DENSITY_PLAN.md): litter, leaves, soft wet patches, bins, hydrants, crates and barrels in every block, a pool of
## light under each streetlamp that reaches into the block beside it, the landmark behind the skyline ring and a lit bench by the power switch. Visual only like
## the trees and benches of street_props.gd: no collision and no navigation, a seeded stream of its own so no other placement moves. Everything of one kind is one
## MultiMesh, so the whole is about thirteen draw calls.

const _Ground := preload("res://scripts/world/physics_props.gd").Ground
const _BIN := preload("res://assets/mesh/mesh_trash_can.res")
const _HYDRANT := preload("res://assets/mesh/mesh_hydrant.res")
const _BENCH := preload("res://assets/mesh/mesh_bench.res")
## B9 (2026-11-13): real plank/hoop meshes instead of the 0.7 m box and the bare cylinder.
const _CRATE := preload("res://assets/mesh/mesh_crate.res")
const _BARREL := preload("res://assets/mesh/mesh_barrel.res")
const _DEBRIS := preload("res://assets/mesh/mesh_debris.res")
const _PUDDLE_DECAL := preload("res://assets/shaders/road_puddle_decal.gdshader")
const _PRODUCTION := preload("res://scripts/world/production_props.gd")
const _SETPIECES := preload("res://scripts/world/b10_setpieces.gd")
const _LANDMARK := preload("res://scripts/world/district_landmark.gd")
const _MANHOLE := preload("res://scripts/world/manhole.gd")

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
const POOL_M: float = 8.0
const POOL_TOWARD_BLOCK_M: float = 1.6
const POOL_Y: float = 0.095
const POOL_BY_STAGE: Array[float] = [0.0, 0.24, 0.42, 0.60]
const REST_POOL_ALPHA: float = 0.34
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
const CRATE_COLOR := Color(0.22, 0.17, 0.11)
## The mean sRGB albedo of the PBR sets the dressing uses (plywood, rusted_metal: ~0.38 measured), the divisor that keeps a tint over a texture at the look's colour.
const ALBEDO_SET_MEAN: float = 0.38
const BARREL_COLORS: Array[Color] = [Color("#2b2f32"), Color("#4a3326")]
## Per district and block: litter, leaves, puddles, crates, barrels, bins.
const KIT := {
	&"suburbs": {"litter": 14, "leaves": 15, "puddles": 4, "crates": 3, "barrels": 1, "bins": 4},
	&"residential": {"litter": 14, "leaves": 10, "puddles": 4, "crates": 3, "barrels": 1, "bins": 4},
	&"park": {"litter": 8, "leaves": 22, "puddles": 4, "crates": 2, "barrels": 1, "bins": 3},
	&"school": {"litter": 14, "leaves": 8, "puddles": 4, "crates": 5, "barrels": 1, "bins": 4},
	&"hospital": {"litter": 13, "leaves": 0, "puddles": 4, "crates": 3, "barrels": 1, "bins": 4},
	&"gas_station": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 5, "barrels": 5, "bins": 4},
	&"police": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 5, "barrels": 3, "bins": 4},
	&"warehouses": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 6, "barrels": 5, "bins": 3},
	&"industrial": {"litter": 14, "leaves": 0, "puddles": 4, "crates": 5, "barrels": 6, "bins": 3},
	&"substation": {"litter": 10, "leaves": 0, "puddles": 4, "crates": 3, "barrels": 5, "bins": 2},
	&"power_station": {"litter": 13, "leaves": 0, "puddles": 4, "crates": 5, "barrels": 5, "bins": 3},
}

var _rng := RandomNumberGenerator.new()
var _landmark: Node3D = null
var _district_id: StringName = &""
var _clear: Array[Vector2] = []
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
	_grid = sb.grid_spacing
	_inner = _grid * 0.5 - sb.road_width * 0.5 - sb.sidewalk_width
	_walk = _grid * 0.5 - sb.road_width * 0.5 - sb.sidewalk_width * 0.5
	_clear = _keep_clear()
	# The underlying opaque road has its own standing-water mask. Keep
	# it damp rather than flattening the normals beneath transparent film.
	var road := sb.get_node_or_null("RoadMM") as MultiMeshInstance3D
	if road != null and road.multimesh != null and road.multimesh.mesh != null:
		var asphalt := road.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		if asphalt != null:
			asphalt.set_shader_parameter(&"wetness", 0.08)
			asphalt.set_shader_parameter(&"puddle_roughness", 0.30)
	var litter: Array[Transform3D] = []
	var litter_colors: Array[Color] = []
	var puddles: Array[Transform3D] = []
	var crates: Array[Transform3D] = []
	# Outdoor coils need a support at hand height. Reuse the crate draw;
	# the relay rooms already have work surfaces.
	var rooms: Array = get_parent().get_parent().get_meta(&"district_rooms", [])
	var coil_base := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd").module(&"relay").get_aabb().position.y
	for index in Wave2GameBridge.RELAY_OFFSETS.size():
		if index >= 2 and index < rooms.size() + 2:
			continue
		var anchor := Wave2GameBridge.RELAY_OFFSETS[index]
		var h: float = anchor.y + coil_base - get_parent().ground.height(anchor)
		anchor.y = h * 0.5
		crates.append(Transform3D(Basis.from_scale(Vector3(1, h / _CRATE.get_aabb().size.y, 1)), anchor))
	var first_case := crates.size()
	var barrels: Array[Transform3D] = []
	var barrel_colors: Array[Color] = []
	var bins: Array[Transform3D] = []
	for cx in [-1, 0, 1]:
		for cz in [-1, 0, 1]:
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
				var size: float = _rng.randf_range(1.0, 2.2)
				var spread := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(size * _rng.randf_range(1.0, 1.6), 1.0, size))
				puddles.append(Transform3D(spread, Vector3(on_road.x, MARKING_TOP_Y + 0.01, on_road.z)))
			for i in int(kit["crates"]):
				var at: Vector3 = _solid_spot(centre + _edge_spot())
				if at == Vector3.INF:
					continue
				var size: float = _rng.randf_range(0.8, 1.15)
				crates.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size), Vector3(at.x, GROUND_Y + 0.35 * size, at.z)))
				if _rng.randf() < 0.25:
					crates.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size * 0.8), Vector3(at.x, GROUND_Y + 0.98 * size, at.z)))
			for i in int(kit["barrels"]):
				var at: Vector3 = _solid_spot(centre + _edge_spot())
				if at != Vector3.INF:
					barrels.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(at.x, GROUND_Y + 0.45, at.z)))
					barrel_colors.append(_pick(BARREL_COLORS))
			for i in int(kit["bins"]):
				var at: Vector3 = _solid_spot(centre + _road_spot(_rng.randi_range(0, 3), _grid * 0.5 - _walk, _rng.randf_range(-6.0, 6.0), 0.0))
				if at != Vector3.INF:
					bins.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(at.x, GROUND_Y, at.z)))
	var story: Dictionary = _STORY.place(district_id, _STORY.hiding_spots(get_tree()), _clear, _grid)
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
	_batch("Litter", _DEBRIS, litter, litter_colors, _plain(Color.WHITE, 0.90, 0.05, true, "cracked_concrete"), false)
	_batch("Crates", _CRATE, crates, none, _plain(CRATE_COLOR, 0.9, 0.0, false, "plywood"), false)
	# Resolve whole batches after generation: re-spacing one bin must
	# never shift the seeded wells, relays, story hooks or puddles.
	var hydrants := _hydrant_spots(sb)
	var interactions := _clear.duplicate()
	_add_manholes()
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
	_add_production_props(sb)
	_add_setpieces()
	_add_rest_spot()
	_fit_furniture(hydrants, _HYDRANT, none)
	var story_barrels: Array[Transform3D] = story["barrels"]
	var story_bins: Array[Transform3D] = story["bins"]
	var story_colors: Array[Color] = story["barrel_colors"]
	_fit_furniture(story_barrels, _BARREL, story_colors, _Ground.Site.STORY)
	_fit_furniture(story_bins, _BIN, none, _Ground.Site.STORY)
	_fit_furniture(bins, _BIN, none)
	_fit_furniture(barrels, _BARREL, barrel_colors, _Ground.Site.YARD)
	story_from["Barrels"] = barrels.size()
	story_from["Bins"] = bins.size()
	barrels.append_array(story_barrels)
	barrel_colors.append_array(story_colors)
	bins.append_array(story_bins)
	_batch("Barrels", _BARREL, barrels, barrel_colors, _plain(Color.WHITE, 0.75, 0.35, true, "rusted_metal"), false)
	_batch("Bins", _BIN, bins, none, _plain(Color(0.20, 0.22, 0.25), 0.6, 0.5, false, "rusted_metal"), false)
	_batch("Hydrants", _HYDRANT, hydrants, none, _plain(Color(0.34, 0.27, 0.13), 0.55, 0.4, false, "rusted_metal"), false)
	_pool_mat = ShaderMaterial.new()
	_pool_mat.shader = preload("res://shaders/overhaul/landmark_halo.gdshader")
	_pool_mat.set_shader_parameter("tint", BRASS)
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
	_add_landmark()
	_compact_static_dressing()
	# Do not feed these already batched, visual-only portals back into the
	# furniture reservation pass; it also seats the district’s loose bodies.
	get_node("B10Setpieces").build_corridors(district_id, get_parent().ground)
	_apply_stage(PowerGrid.get_stage(_district_id))
	_apply_graphics_tier(int(SettingsManager.get_setting("graphics_tier", 2)))
	if not EventBus.district_stage_changed.is_connected(_on_stage_changed):
		EventBus.district_stage_changed.connect(_on_stage_changed)
	if not EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.connect(_on_settings_changed)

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
	var high: bool = tier >= 2
	if high and _fog_mat == null and FOG_DISTRICTS.has(_district_id):
		_add_fog()
	# All three cards share a plane. Tighten overlapping footprints on
	# High; lower tiers use depth fog and Ultra keeps its original size.
	if high and _fog_plane != null:
		_fog_plane.size = MOBILE_CARD_M if tier == 2 else FOG_CARD_M
	for child in get_children():
		if child is Node3D and (child.name == &"Litter" or String(child.name).begins_with("FogCard")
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
func _add_production_props(sb: Node) -> void:
	var production: Node3D = _PRODUCTION.new()
	production.name = "ProductionProps"
	add_child(production)
	production.call("build", _district_id, sb, _clear, _grid)

## B10: the content-plan zones (playground, keeper shed, workshop B) as visual-only set pieces, placed against the same keep-clear list.
# Reuse double stacks, never a relay stand or authored story case. Put
# one offset from each hiding place, clear of the mouth and traffic.
# The collision matches both cases, so they really break the sightline.
func _stage_loading_lane(crates: Array[Transform3D], first: int, end: int) -> void:
	var ground: _Ground = get_parent().ground
	var pair := first
	var shell := _CRATE.get_aabb()
	var cover := StaticBody3D.new()
	cover.name = "LoadingLane"
	add_child(cover)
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
			var block := BoxShape3D.new()
			block.size = shell.size * Vector3(1.12, 2.24, 1.12)
			var collider := CollisionShape3D.new()
			collider.shape = block
			collider.transform = Transform3D(turn, Vector3(at.x, ground.height(at) + tier_height, at.z))
			cover.add_child(collider)
			pair += 2
			break

func _add_setpieces() -> void:
	var setpieces: Node3D = _SETPIECES.new()
	setpieces.name = "B10Setpieces"
	add_child(setpieces)
	setpieces.call("build", _district_id, _clear, _grid)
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
	for i in poles.multimesh.instance_count:
		var pole: Vector3 = poles.multimesh.get_instance_transform(i).origin
		var best := Vector3.ZERO
		var nearest: float = INF
		for cx in [-1, 0, 1]:
			for cz in [-1, 0, 1]:
				var centre := Vector3(cx * _grid, 0.0, cz * _grid)
				if centre.distance_to(pole) < nearest:
					nearest = centre.distance_to(pole)
					best = centre
		var at: Vector3 = pole + (best - pole).normalized() * POOL_TOWARD_BLOCK_M
		out.append(Transform3D(Basis().scaled(Vector3(POOL_M, 1.0, POOL_M)), Vector3(at.x, POOL_Y, at.z)))
	return out

func _fit_furniture(poses: Array[Transform3D], mesh: Mesh, colors: Array[Color], site := _Ground.Site.WALK) -> void:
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
	mat = preload("res://scripts/world/pbr_sets.gd").apply(mat, tex)  # B6: the set `tex` names, if its files exist
	if mat.albedo_texture != null and not tinted:
		# apply() resets the tint to white, which drew the crates and bins as raw bright PBR; keep the look's colour as the set's mean (same correction as urban_set_dressing.gd)
		mat.albedo_color = Color(minf(color.r / ALBEDO_SET_MEAN, 1.0), minf(color.g / ALBEDO_SET_MEAN, 1.0), minf(color.b / ALBEDO_SET_MEAN, 1.0))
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

func _batch(node_name: String, mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color], material: Material, shadows: bool) -> void:
	if xforms.is_empty():
		return
	if node_name not in ["Puddles", "LampPools"]:
		get_parent().ground.seat(xforms, mesh, node_name == "Crates", node_name != "Litter")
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
	mmi.set_meta("spots", xforms)
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node_name in ["Litter", "Puddles"]:
		# Visibility is measured from the batch center. Allow for its full radius.
		mmi.visibility_range_end = 38.0 + mm.get_aabb().size.length() * 0.5
	add_child(mmi)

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
		t.origin.y = get_parent().ground.height(t.origin) - (t * _DEBRIS.get_aabb()).position.y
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
			(lantern.get_node(sub) as Node3D).visible = _rest_powered and _applied_tier >= 2
	if is_instance_valid(_landmark):
		_LANDMARK.apply_stage(_landmark, stage)
	if _fog_mat != null:
		_fog_mat.set_shader_parameter("alpha", FOG_BY_STAGE[clampi(stage, 0, FOG_BY_STAGE.size() - 1)])
	var pool: float = POOL_BY_STAGE[clampi(stage, 0, POOL_BY_STAGE.size() - 1)]
	_pool_mat.set_shader_parameter("strength", pool * 0.72)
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
	flare_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bloom.material_override = flare_mat
	bloom.position = bulb.position
	bloom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bloom.visibility_range_end = 42.0
	lantern.add_child(bloom)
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
	var high_names := ["Urban_Tyres", "Urban_Sacks", "B9Debris"]
	var base_nodes: Array[Node] = []
	var high_nodes: Array[Node] = []
	var urban := get_node_or_null("UrbanSetDressing")
	if urban != null:
		for ch in urban.get_children():
			if ch is MultiMeshInstance3D:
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
