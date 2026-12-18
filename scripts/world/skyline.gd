extends Node3D
class_name CitySkyline
## Visual-only backdrop of a district: a dark ground plane and a ring of building
## blocks around the street grid (no collision, no navigation, one draw call each
## for the blocks and the windows). Windows light up with the district's power
## stage, so the city reads as a city that is waking up (GDD 4.2, STYLE_GUIDE 1).

const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const RING_GAP := 8.0
## The ground slab is flush with the street tiles (their top is 0.05 m); the facade walls stop the player at the ring.
const GROUND_TOP := 0.05
const GROUND_THICKNESS := 0.2
const WALL_HEIGHT := 12.0
const WALL_THICKNESS := 0.4
const WIN_SIZE := Vector2(0.9, 1.3)
const FACADES: Array[Color] = [Color("#192527"), Color("#1e2a2c"), Color("#212d2f")]
const WIN_DARK := Color(0.02, 0.025, 0.04)
const FACADE_GLOW := Color(0.06, 0.08, 0.12)
## Per district: the three facade colours and the faint self-glow of the blocks (docs/DISTRICT_SIGNATURES.md). One family of hue each, dark, never over 25 % chroma (tools/qa_sim/consistency_check.py);
## a district that is not listed keeps FACADES and FACADE_GLOW.
const PALETTES := {
	&"suburbs": [[Color("#1a2628"), Color("#1e2a2c"), Color("#212d2f")], Color(0.07, 0.09, 0.09)],
	&"residential": [[Color("#1c282a"), Color("#202c2e"), Color("#253133")], Color(0.085, 0.085, 0.115)],
	&"park": [[Color("#192527"), Color("#1d292b"), Color("#212d2f")], Color(0.05, 0.11, 0.09)],
	&"hospital": [[Color("#1c282a"), Color("#202c2e"), Color("#243032")], Color(0.05, 0.10, 0.14)],
	&"gas_station": [[Color("#1c2628"), Color("#202a2c"), Color("#242e30")], Color(0.115, 0.09, 0.085)],
	&"police": [[Color("#192527"), Color("#1e2a2c"), Color("#232f31")], Color(0.05, 0.07, 0.15)],
	&"warehouses": [[Color("#1d2729"), Color("#212b2d"), Color("#263032")], Color(0.12, 0.085, 0.085)],
	&"industrial": [[Color("#1d2729"), Color("#222c2e"), Color("#273133")], Color(0.115, 0.09, 0.09)],
	&"substation": [[Color("#1b2729"), Color("#202c2e"), Color("#243032")], Color(0.09, 0.10, 0.115)],
	&"power_station": [[Color("#1c282a"), Color("#212d2f"), Color("#263234")], Color(0.10, 0.11, 0.13)],
}
const WIN_BRASS := Color("#d4a94e")
## Kitchen casements, stairwell windows and workshop clerestories retain
## their matching masonry reveals; the thin glass shares one existing batch.
static func _window_profile(id: StringName) -> Vector3:
	match id:
		&"suburbs": return Vector3(0.92, 0.86, 1.0)
		&"residential": return Vector3(1.10, 1.02, 1.0)
		&"park": return Vector3(0.87, 0.72, 1.0)
		&"warehouses", &"industrial": return Vector3(1.24, 0.58, 1.0)
		&"substation", &"power_station": return Vector3(0.90, 1.16, 1.0)
	return Vector3.ONE

## The front plate of a panel block stands this far in front of its body, so every window sits in a real reveal: the glass is
## OPEN_X by OPEN_Y, the plate is SHELL_DEPTH deep and the wall of the block behind it is the back of the recess.
const SHELL_DEPTH := 0.30
const OPEN_X := 1.16
const OPEN_Y := 1.52
const FACADE_TEX_LOW := {
	&"suburbs": "res://assets/textures/pbr/painted_brick_albedo.webp",
	&"residential": "res://assets/textures/pbr/painted_brick_albedo.webp",
	&"park": "res://assets/textures/pbr/cracked_concrete_albedo.webp",
	&"school": "res://assets/textures/pbr/panel_facade_albedo.webp",
	&"hospital": "res://assets/textures/pbr/panel_facade_albedo.webp",
	&"gas_station": "res://assets/textures/pbr/cracked_concrete_albedo.webp",
	&"police": "res://assets/textures/pbr/panel_facade_albedo.webp",
	&"warehouses": "res://assets/textures/pbr/cracked_concrete_albedo.webp",
	&"industrial": "res://assets/textures/visual_v2/facade_concrete_albedo_v2.webp",
	&"substation": "res://assets/textures/visual_v2/facade_concrete_albedo_v2.webp",
	&"power_station": "res://assets/textures/visual_v2/facade_concrete_albedo_v2.webp",
}
## Wave 3: the menu-canon peeling plaster for the city districts and the
## corroded cast iron for the industrial ones - the reference's raw, damp
## surfaces. The old pbr/v2 maps stay as the Low-tier fallback, so no shipped
## texture is orphaned.
const FACADE_TEX_CANON := {
	&"suburbs": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"residential": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"park": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"school": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"hospital": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"gas_station": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"police": "res://assets/textures/menu_canon_pbr/menu_facade_albedo.webp",
	&"warehouses": "res://assets/textures/menu_canon_pbr/menu_iron_albedo.webp",
	&"industrial": "res://assets/textures/menu_canon_pbr/menu_iron_albedo.webp",
	&"substation": "res://assets/textures/menu_canon_pbr/menu_iron_albedo.webp",
	&"power_station": "res://assets/textures/menu_canon_pbr/menu_iron_albedo.webp",
}
const MENU_FACADE_NORMAL := preload("res://assets/textures/menu_canon_pbr/menu_facade_normal.webp")
const MENU_IRON_NORMAL := preload("res://assets/textures/menu_canon_pbr/menu_iron_normal.webp")
const MENU_IRON_ROUGHNESS := preload("res://assets/textures/menu_canon_pbr/menu_iron_roughness.webp")
## Visual overhaul v2: weathered concrete with baked roughness in 0.72–0.98.
## The world_craft pair stays as the Low-tier fallback so the craft set is not orphaned.
const V2_FACADE_ALBEDO := "res://assets/textures/visual_v2/facade_concrete_albedo_v2.webp"
const V2_FACADE_NORMAL := preload("res://assets/textures/visual_v2/facade_concrete_normal_v2.webp")
const V2_FACADE_ROUGHNESS := preload("res://assets/textures/visual_v2/facade_concrete_roughness_v2.webp")
const CONCRETE_NORMAL := preload("res://assets/textures/world_craft/facade_concrete_normal.webp")
const CONCRETE_ROUGHNESS := preload("res://assets/textures/world_craft/facade_concrete_roughness.webp")
const _WINDOW := preload("res://assets/shaders/soviet_window.gdshader")
const _HALOS := preload("res://scripts/world/window_halos.gd")
const _FACADE := preload("res://assets/shaders/soviet_facade.gdshader")
## Wave 2 seamless PBR set (Albedo / Normal / ORM) for panel facades.
const W2_FACADE_ALBEDO := "res://assets/textures/wave2/panel_facade_albedo.png"
const _ROAD := preload("res://assets/shaders/soviet_road.gdshader")
const _SIGNS := preload("res://scripts/world/soviet_signs.gd")
const _GRASS := preload("res://scripts/world/dead_grass.gd")
const _FRONTAGE := preload("res://scripts/world/facade_frontage.gd")
const _B10 := preload("res://scripts/art/b10_assets.gd")
## Sodium bounce on the lower facade. DARK relies on incident light alone.
const FACADE_GAIN: Array[float] = [0.0, 0.06, 0.12, 0.18]
## How much of the hue of a district's glow the concrete keeps: 1 is the palette's own, 0 a grey wall. The police and the park stood a saturated blue and green in the store frames of launch 8; the style guide says
## desaturated.
const GLOW_HUE: float = 0.5
## The ground between the streets, linear: dark earth, and patches of dead grass.
const GROUND_EARTH := Vector3(0.038, 0.040, 0.038)
const GROUND_GRASS := Vector3(0.034, 0.038, 0.032)
## Share of the windows that carry a balcony slab, by district: the flats of a panel block have them, a warehouse has none.
const BALCONIES := {&"suburbs": 0.30, &"residential": 0.35, &"hospital": 0.12, &"school": 0.08, &"police": 0.10}
## Share of windows lit per power stage: DARK, PARTIAL, STREETS, FULL.
## A dark district has no grid power, so no window is lit (the owner's plan, Session 39e; it was 0.04).
const STAGE_LIT: Array[float] = [0.0, 0.30, 0.48, 0.68]
## Original lot-width ledger. No roof decision consumes the lot RNG.
const BAY_WIDTHS := {
	&"suburbs": Vector2(8.0, 11.0),
	&"residential": Vector2(9.0, 12.0),
	&"park": Vector2(8.0, 11.0),
	&"school": Vector2(10.0, 14.0),
	&"hospital": Vector2(10.0, 14.0),
	&"gas_station": Vector2(8.0, 12.0),
	&"police": Vector2(9.0, 12.0),
	&"warehouses": Vector2(12.0, 18.0),
	&"industrial": Vector2(10.0, 16.0),
	&"substation": Vector2(8.0, 12.0),
	&"power_station": Vector2(10.0, 16.0),
}

var _district_id: StringName = &""
var _stage: int = 0
var _windows: MultiMeshInstance3D
var _rolls := PackedFloat32Array()
var _tones := PackedFloat32Array()
var _concrete_detail: StandardMaterial3D
var _facade_mat: ShaderMaterial = null
var _window_mat: ShaderMaterial = null
var _halos: MultiMeshInstance3D = null
var _ground_mat: ShaderMaterial = null
var _fronts: Array[Transform3D] = []
var _widths: Array[float] = []
## Real building footprints in skyline-local XZ, recorded as the ring is built: the map draws its edges from these,
## not from a guess at the outer ring, so the alleys between blocks and the actual front widths read correctly.
var _footprints: Array[Rect2] = []
var _cur_seed := 0.0
var _frontage: Node3D

## The ring follows the full blueprint on both axes, not the shorter legacy square grid.
func build(district_id: StringName, _half_extent: float, with_windows: bool) -> void:
	_district_id = district_id
	_footprints.clear()
	add_to_group(&"city_skyline")
	var widths: Vector2 = BAY_WIDTHS.get(district_id, BAY_WIDTHS[&"suburbs"])
	var palette: Array = PALETTES.get(district_id, [FACADES, FACADE_GLOW])
	var facades: Array = palette[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("skyline_" + String(district_id))
	var extra := RandomNumberGenerator.new()
	extra.seed = hash("skyline_extra_" + String(district_id))
	var balconies: float = float(BALCONIES.get(district_id, 0.0))
	var plan := DistrictArchitect11.blueprint(district_id)
	var bounds := DistrictArchitect11.half_size(plan)
	var blocks: Array[Transform3D] = []
	var tints: Array[Color] = []
	var customs: Array[Color] = []
	var panes: Array[Transform3D] = []
	var no_tints: Array[Color] = []
	var sash := _window_profile(district_id)
	var trim: Array[Transform3D] = []
	var sills: Array[Transform3D] = []
	var pipes: Array[Transform3D] = []
	var boards: Array[Transform3D] = []
	var acs: Array[Transform3D] = []
	_frontage = _FRONTAGE.new()
	_frontage.name = "FacadeFrontage"
	add_child(_frontage)
	_frontage.begin(district_id)
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI * 0.5)
		# North and south rings run past the corners, east and west stop short of them.
		var edge := bounds.y if side % 2 == 0 else bounds.x
		var span := bounds.x + 10.0 if side % 2 == 0 else bounds.y
		var along := -span
		var bay_index := 0
		while along < span:
			var w: float = rng.randf_range(widths.x, widths.y)
			var d: float = rng.randf_range(8.0, 12.0)
			var rolled := float(rng.randi_range(plan.building_stories_min, plan.building_stories_max)) * 2.7
			rng.randf()  # Retired empty-lot roll; retain the next lot and map coordinates.
			var cx := along + w * 0.5
			along += w + rng.randf_range(1.0, 3.0)
			var h := DistrictArchitect11.skyline_height(district_id, side, bay_index, cx, w, rolled)
			var open := DistrictArchitect11.in_north_opening(district_id, side, cx, w)
			var frontage_scale := 1.0
			if not open:
				match district_id:
					&"suburbs": frontage_scale = 0.64 if bay_index % 3 == 0 else 0.78
					&"park": frontage_scale = 0.49 if bay_index % 2 == 0 else 0.68
			bay_index += 1
			# Narrow the building above its low garden boundary while retaining
			# the authored lot, footprint, road grid and stream of random draws.
			var face := turn.scaled_local(Vector3(frontage_scale, 1, 1))
			blocks.append(Transform3D(face * Basis.from_scale(Vector3(w, h, d)), turn * Vector3(cx, h * 0.5, -edge - d * 0.5 - SHELL_DEPTH)))
			var centre := turn * Vector3(cx, 0.0, -edge - d * 0.5 - SHELL_DEPTH)
			var hx: float = w * 0.5 if side % 2 == 0 else d * 0.5
			var hz: float = d * 0.5 if side % 2 == 0 else w * 0.5
			_footprints.append(Rect2(Vector2(centre.x - hx, centre.z - hz), Vector2(hx * 2.0, hz * 2.0)))
			var tint: Color = facades[rng.randi() % facades.size()]
			_cur_seed = rng.randf()
			tints.append(tint)
			customs.append(Color(w, h, 0.0, _cur_seed))
			if frontage_scale < 1.0:
				# Two low fences around the detached house, not phantom blocks.
				var flank := w * (1.0 - frontage_scale) * 0.5
				for hand: float in [-1.0, 1.0]:
					var fence := Transform3D(turn, turn * Vector3(cx, 0, -edge - SHELL_DEPTH))
					_put(blocks, tints, customs, fence, Vector3(hand * (w - flank) * 0.5, 0.38, -0.15), Vector3(flank, 0.76, 0.3), tint, Vector3(w, h, d))
			_fronts.append(Transform3D(face, turn * Vector3(cx, 0.0, -edge)))
			_widths.append(w)
			var block_frame := _fronts.back() as Transform3D
			var entry: Vector2 = _frontage.add_block(block_frame, Vector3(w, h, d))
			_build_front_shell(blocks, tints, customs, block_frame, Vector3(w, h, d), tint, entry)
			_dress_block(extra, block_frame, Vector3(w, h, d), tint, balconies if with_windows else 0.0, blocks, tints, customs, entry, rolled, open)
			if with_windows:
				var y := 2.6
				while y < maxf(h, rolled) - 1.4:
					var keep := y < h - 1.4
					var x := cx - w * 0.5 + 1.2
					while x < cx + w * 0.5 - 1.0:
						if _entry_clear(x - cx, y, entry):
							if keep:
								panes.append(block_frame.translated_local(Vector3(x - cx, y, -0.09)).scaled_local(sash))
							if y < rolled - 1.4:
								_dress_window(extra, trim, sills, boards, acs, block_frame.translated_local(Vector3(x - cx, y, 0)).scaled_local(sash), keep)
						x += 2.2
					if keep:
						trim.append(block_frame * Transform3D(Basis.from_scale(Vector3(w - 0.3, 0.09, 0.22)), Vector3(0.0, y - 1.32, 0.11)))
					y += 2.6
				_dress_front(trim, pipes, block_frame, Vector3(w, h, d))
	_frontage.finish(float(SettingsManager.get_setting("graphics_tier", 2)))
	# Keep B10 masonry and both LOD ranges, but not the kit shader's
	# permanent emission. Share the sill material before StreetProps batches it.
	var first_bay := get_child_count()
	_B10.add_facade_bays(self, district_id, _fronts, _widths)
	for index in range(first_bay, get_child_count()):
		var bay := get_child(index) as MultiMeshInstance3D
		if bay != null:
			bay.material_override = _concrete_material()
	_add_multimesh("Blocks", BoxMesh.new(), blocks, tints, false, palette[1], customs)
	_add_building_colliders(blocks)
	_add_detail_batch("FacadeTrim", DETAIL.module(&"slab"), trim, DETAIL.weathered(Color("#313739")))
	_add_detail_batch("WindowSills", DETAIL.module(&"slab"), sills, _concrete_material())
	var pipe_mesh := CylinderMesh.new()
	pipe_mesh.top_radius = 0.055
	pipe_mesh.bottom_radius = 0.055
	pipe_mesh.height = 1.0
	pipe_mesh.radial_segments = 8
	pipe_mesh.rings = 1
	_add_detail_batch("FacadePipes", pipe_mesh, pipes, _detail_material("rusted_metal", Color(0.34, 0.31, 0.27)))
	_add_detail_batch("WindowBoards", BoxMesh.new(), boards, _detail_material("plywood", Color(0.72, 0.60, 0.42)))
	_add_detail_batch("WindowUnits", BoxMesh.new(), acs, _detail_material("ceramic_tile", Color(0.62, 0.63, 0.60)))
	if not panes.is_empty():
		var quad := QuadMesh.new()
		quad.size = WIN_SIZE
		_add_multimesh("Windows", quad, panes, no_tints, true)
		_windows = get_node("Windows") as MultiMeshInstance3D
		_halos = _HALOS.build(self, panes, WIN_SIZE)
		for i in panes.size():
			_rolls.append(rng.randf())
			_tones.append(rng.randf())
		_SIGNS.build(self, district_id, _fronts, _widths)
	_apply_gain(PowerGrid.get_stage(district_id))
	EventBus.district_stage_changed.connect(_on_stage_changed)
	_add_ground()
	_add_solid_ground(bounds)


func dress_courtyards(keepouts: Array[Rect2]) -> void:
	var grass := _GRASS.new()
	grass.district_id = _district_id
	grass.keepouts = keepouts
	add_child(grass)

## True when a skyline-local XZ point falls inside a recorded building footprint. The map queries this
## instead of guessing at the outer ring, so alleys and real front widths classify as street, not wall.
func occupies_local(point: Vector2) -> bool:
	for rect in _footprints:
		if rect.has_point(point):
			return true
	return false

func has_footprints() -> bool:
	return not _footprints.is_empty()

func get_footprints() -> Array[Rect2]:
	return _footprints.duplicate()

## The front plate of the block: a sill band below the windows, a lintel band above them, an upright pier between every pair
## of windows and a jamb at each end, all SHELL_DEPTH deep. The body of the block stands behind it, so every opening is a
## real recess with jamb, lintel and sill faces that catch the lamp, which is what a panel block actually is.
func _build_front_shell(blocks: Array[Transform3D], tints: Array[Color], customs: Array[Color], frame: Transform3D, size: Vector3, tint: Color, entry: Vector2 = Vector2(INF, 0.0)) -> void:
	var sash := _window_profile(_district_id)
	var opening := Vector2(OPEN_X * sash.x, OPEN_Y * sash.y)
	var cols: Array[float] = []
	var x := 1.2 - size.x * 0.5
	while x < size.x * 0.5 - 1.0:
		cols.append(x)
		x += 2.2
	var rows: Array[float] = []
	var y := 2.6
	while y < size.y - 1.4:
		rows.append(y)
		y += 2.6
	if cols.is_empty() or rows.is_empty():
		return
	var z := -SHELL_DEPTH * 0.5
	var sill := rows[0] - opening.y * 0.5
	var head := rows[rows.size() - 1] + opening.y * 0.5
	# the wall across the front, in bands: under the first sill, between the floors, and above the top lintel up to the parapet
	for row in rows.size() + 1:
		var bottom: float = 0.0 if row == 0 else rows[row - 1] + opening.y * 0.5
		var top: float = size.y if row == rows.size() else rows[row] - opening.y * 0.5
		var height := top - bottom
		if height > 0.02:
			_put(blocks, tints, customs, frame, Vector3(0.0, bottom + height * 0.5, z), Vector3(size.x, height, SHELL_DEPTH), tint, size)
	# and the piers that separate the openings, jamb to jamb across the window strip
	for col in cols.size() + 1:
		var left: float = -size.x * 0.5 if col == 0 else cols[col - 1] + opening.x * 0.5
		var right: float = size.x * 0.5 if col == cols.size() else cols[col] - opening.x * 0.5
		var width := right - left
		if width > 0.02:
			_put(blocks, tints, customs, frame, Vector3(left + width * 0.5, (sill + head) * 0.5, z), Vector3(width, head - sill, SHELL_DEPTH), tint, size)

	# Door bays suppress their first-row panes; close those openings in the shell,
	# otherwise the blank backing wall appears as two stray holes above the canopy.
	for column: float in cols:
		if not _entry_clear(column, rows[0], entry):
			_put(blocks, tints, customs, frame, Vector3(column, rows[0], z), Vector3(opening.x, opening.y, SHELL_DEPTH), tint, size)

static func _entry_clear(x: float, y: float, entry: Vector2) -> bool:
	return y > 3.5 or absf(x - entry.x) > entry.y * 0.5 + 0.7

## Preserve the dressing stream even for rows above a lowered eave. A shifted
## first-floor balcony would change the capsule pass under it in later lots.
func _dress_block(rng: RandomNumberGenerator, frame: Transform3D, size: Vector3, tint: Color, balconies: float, blocks: Array[Transform3D], tints: Array[Color], customs: Array[Color], entry: Vector2 = Vector2(INF, 0.0), rolled: float = 0.0, opening := false) -> void:
	var lighter := tint.lightened(0.18)
	# Use the existing opaque Blocks batch, not a second roof pass. Sloping
	# solids sink into the body so neither end reveals a hollow triangle.
	var w := size.x
	var d := size.z
	var h := size.y
	var span := Vector3(w * rng.randf_range(0.42, 0.48), 2.92, d * rng.randf_range(0.50, 0.56))
	var offset := rng.randf_range(-0.21, 0.21) * w
	var deck := Vector3(offset, h, -d * rng.randf_range(0.46, 0.58))
	if rng.randf() < 0.5:
		rng.randf()  # Retired tank position.
	var aerial := rng.randf() < 0.4
	var mast_x := rng.randf_range(-0.16, 0.16) * w if aerial else 0.0
	match _district_id:
		&"suburbs", &"warehouses":
			var gable := _district_id == &"suburbs"
			var angle := deg_to_rad(20.0)
			if not opening:
				angle = deg_to_rad(24.0 + absf(offset) if gable else 18.0 + fmod(absf(offset) * 3.0, 5.0))
			elif not gable:
				angle = deg_to_rad(12.0)
			var run := w * (0.495 if gable else 0.475)
			var rise := run * tan(angle)
			var depth := rise / cos(angle)
			for side: float in [-1.0, 1.0]:
				# A gable faces the street; the loading sheds repeat north lights.
				var turn := -angle * side if gable else angle
				var mid := Vector3(side * run * 0.5, h + rise * 0.5, -0.52 * d)
				var normal := Vector3(-sin(turn), cos(turn), 0.0)
				var roof_size := Vector3(run / cos(angle), depth, d * 0.90 + side * 0.04)
				_put(blocks, tints, customs, frame, mid - normal * depth * 0.5, roof_size, tint, size, turn)
		&"residential":
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 1.46, span, lighter, size)
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 2.97, span * Vector3(1.08, 0.055, 1.06), tint, size)
		&"park":
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 0.16, Vector3(w * 0.56, 0.32, d * 0.39), tint, size)
		&"school":
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 0.65, Vector3(w * 0.48, 1.3, d * 0.45), tint, size)
		&"hospital":
			_put(blocks, tints, customs, frame, Vector3(0, h + 0.54, -0.5 * d), Vector3(w * 0.84, 1.08, d * 0.68), lighter, size)
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 1.7, Vector3(w * 0.34, 1.3, d * 0.31), tint, size)
		&"gas_station":
			_put(blocks, tints, customs, frame, Vector3(0, h + 0.17, -0.93), Vector3(w, 0.34, 1.8), lighter, size)
		&"police":
			_put(blocks, tints, customs, frame, deck + Vector3.UP, Vector3(w * 0.51, 2.0, d * 0.58), tint, size)
			if aerial:
				_put(blocks, tints, customs, frame, deck + Vector3(mast_x, 3.14, 0), Vector3(0.23, 2.4, 0.23), lighter, size)
		&"industrial":
			for side: float in [-1.0, 1.0]:
				var vent := Vector3(side * w * 0.24, h + 1.5, -d * 0.6)
				_put(blocks, tints, customs, frame, vent, Vector3(w * 0.12, 3.0, d * 0.32), tint, size)
		&"substation":
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 0.78, Vector3(0.64, 1.56, 0.64), tint, size)
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 1.7, Vector3(w * 0.47, 0.32, 0.64), lighter, size)
		&"power_station":
			_put(blocks, tints, customs, frame, Vector3(0, h + 1.32, -0.53 * d), Vector3(w * 0.73, 2.64, d * 0.59), tint, size)
			_put(blocks, tints, customs, frame, Vector3(0, h + 2.97, -0.53 * d), Vector3(w * 0.64, 0.68, d * 0.24), lighter, size)
	if balconies <= 0.0:
		return
	var y := 2.6
	while y < rolled - 1.4:
		var x := 1.2 - size.x * 0.5
		while x < size.x * 0.5 - 1.0:
			if rng.randf() < balconies and _entry_clear(x, y, entry):
				var has_case := rng.randf() < 0.4
				var shift := rng.randf_range(-0.4, 0.4) if has_case else 0.0
				if y < size.y - 1.4:
					# A cottage's projecting first-floor porch spans its garden
					# frontage; the narrower room and roof sit behind it.
					var loggia := _district_id == &"residential" and y > 3.0
					var depth := 0.91 if loggia else 0.75
					var balcony_width := 1.84 if loggia else 1.5
					var porch := frame.orthonormalized() if _district_id == &"suburbs" and y < 3.0 else frame
					_put(blocks, tints, customs, porch, Vector3(x, y - 0.72, depth * 0.5), Vector3(balcony_width, 0.14, depth), lighter, size)
					if _frontage != null:
						if loggia:
							var guard := porch.translated_local(Vector3(x, 0, 0)).scaled_local(Vector3(balcony_width / 1.5, 1, depth / 0.75))
							_frontage.add_balcony(guard, 0.0, y)
						else:
							_frontage.add_balcony(porch, x, y)
					if has_case:
						_put(blocks, tints, customs, porch, Vector3(x + shift, y - 0.16, 0.42), Vector3(0.5, 1.0, 0.45), lighter, size)
			x += 2.2
		y += 2.6

func _put(blocks: Array[Transform3D], tints: Array[Color], customs: Array[Color], frame: Transform3D, at: Vector3, size: Vector3, tint: Color, block: Vector3, turn: float = 0.0) -> void:
	var axes := Basis.from_scale(size)
	if turn != 0.0:
		axes = Basis(Vector3.BACK, turn) * axes
	blocks.append(frame * Transform3D(axes, at))
	tints.append(tint)
	# The piece carries its own block into the shader: the width the panel grid is measured against, where the piece sits along
	# that width and up the storey, and the seed of the weathering. A pier, a lintel and the wall behind them then draw the same
	# seams, the same stain under the same window and the same peeled patch, so the front reads as one building and not as boxes.
	customs.append(Color(block.x, block.y, at.x, _cur_seed))

## A window gets a projecting metal frame, a concrete sill and a deeper drip ledge: the pane sits behind
## them, so the opening reads as a real recess from an oblique view instead of a lit sticker on a box.
## Some of them are boarded from the inside, some lost their glass and got shutters, and under a few a
## condenser unit hangs on two brackets — the three ways a flat facade ages.
func _dress_window(rng: RandomNumberGenerator, trim: Array[Transform3D], sills: Array[Transform3D], boards: Array[Transform3D], acs: Array[Transform3D], frame: Transform3D, keep: bool = true) -> void:
	if keep:
		for side in [-0.55, 0.55]:
			trim.append(frame * Transform3D(Basis.from_scale(Vector3(0.08, 1.52, 0.20)), Vector3(side, 0.0, 0.10)))
		trim.append(frame * Transform3D(Basis.from_scale(Vector3(1.28, 0.09, 0.20)), Vector3(0.0, 0.74, 0.10)))
		trim.append(frame * Transform3D(Basis.from_scale(Vector3(1.36, 0.07, 0.26)), Vector3(0.0, -0.70, 0.13)))
		sills.append(frame * Transform3D(Basis.from_scale(Vector3(1.34, 0.10, 0.36)), Vector3(0.0, -0.76, 0.16)))
		sills.append(frame * Transform3D(Basis.from_scale(Vector3(1.16, 0.06, 0.52)), Vector3(0.0, -0.84, 0.23)))
	var roll := rng.randf()
	if roll < 0.16:
		for plank in 3:
			var tilt := rng.randf_range(-0.14, 0.14)
			var shift := rng.randf_range(-0.05, 0.05)
			if keep:
				boards.append(frame * Transform3D(Basis.from_euler(Vector3(0.0, 0.0, tilt)) * Basis.from_scale(Vector3(1.22, 0.22, 0.05)),
						Vector3(shift, -0.52 + plank * 0.52, -0.04)))
	elif roll < 0.30:
		if not keep:
			return
		for side in [-1.0, 1.0]:
			trim.append(frame * Transform3D(Basis.from_scale(Vector3(0.56, 1.46, 0.05)), Vector3(side * 0.60, 0.0, 0.05)))
	elif roll < 0.44:
		var under := rng.randf_range(0.7, 1.3)
		if not keep:
			return
		acs.append(frame * Transform3D(Basis.from_scale(Vector3(0.52, 0.36, 0.32)), Vector3(under - 0.75, -1.05, 0.20)))
		acs.append(frame * Transform3D(Basis.from_scale(Vector3(0.06, 0.52, 0.06)), Vector3(under - 0.75, -0.80, 0.05)))

## Base course, cornice, parapet and a rain pipe with brackets give the block a hand-built silhouette.
func _dress_front(trim: Array[Transform3D], pipes: Array[Transform3D], frame: Transform3D, size: Vector3) -> void:
	# Wave 2 silhouette: two-step plinth and an intermediate cornice band.
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x + 0.50, 0.30, 0.42)), Vector3(0.0, 0.15, 0.20)))
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x + 0.18, 0.58, 0.30)), Vector3(0.0, 0.31, 0.14)))
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x + 0.10, 0.16, 0.30)), Vector3(0.0, size.y * 0.52, 0.13)))
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x + 0.22, 0.22, 0.36)), Vector3(0.0, 0.12, 0.13)))
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x, 0.82, 0.18)), Vector3(0.0, 0.41, 0.09)))
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x + 0.24, 0.26, 0.34)), Vector3(0.0, size.y - 0.14, 0.12)))
	trim.append(frame * Transform3D(Basis.from_scale(Vector3(size.x - 0.18, 0.34, 0.42)), Vector3(0.0, size.y + 0.10, -size.z * 0.34)))
	pipes.append(frame * Transform3D(Basis.from_scale(Vector3(1.0, size.y - 0.6, 1.0)),
		Vector3(size.x * 0.5 - 0.24, 0.35 + (size.y - 0.6) * 0.5, 0.19)))
	for y in [0.82, size.y - 0.82]:
		trim.append(frame * Transform3D(Basis.from_scale(Vector3(0.16, 0.07, 0.12)), Vector3(size.x * 0.5 - 0.24, y, 0.22)))

func _add_detail_batch(node_name: String, mesh: Mesh, xforms: Array[Transform3D], material: Material) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

## The facade map of this district: the menu-canon plaster (city) or the
## corroded cast iron (industrial) from the owner's reference, and the old
## pbr/v2 maps on the Low tier.
func _facade_tex_path() -> String:
	var canon_first: String = String(FACADE_TEX_CANON.get(_district_id, FACADE_TEX_CANON[&"suburbs"]))
	if ResourceLoader.exists(canon_first):
		return canon_first
	if int(SettingsManager.get_setting("graphics_tier", 2)) > 0 and ResourceLoader.exists(W2_FACADE_ALBEDO):
		return W2_FACADE_ALBEDO
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 0:
		return String(FACADE_TEX_LOW.get(_district_id, FACADE_TEX_LOW[&"suburbs"]))
	var canon: String = String(FACADE_TEX_CANON.get(_district_id, FACADE_TEX_CANON[&"suburbs"]))
	if ResourceLoader.exists(canon):
		return canon
	return String(FACADE_TEX_LOW.get(_district_id, V2_FACADE_ALBEDO))


## Sills and trim use the same poured concrete and retain their existing instance batches.
func _concrete_material() -> StandardMaterial3D:
	if _concrete_detail == null:
		_concrete_detail = _detail_material("panel_facade", Color("#283436"))
		_concrete_detail.normal_enabled = true
		# Low tier keeps the world_craft maps; the menu-canon plaster (city) or
		# the corroded cast iron (industrial) otherwise.
		var low_tier: bool = int(SettingsManager.get_setting("graphics_tier", 2)) <= 0
		var industrial: bool = FACADE_TEX_CANON.get(_district_id, "") == "res://assets/textures/menu_canon_pbr/menu_iron_albedo.webp"
		if low_tier:
			_concrete_detail.normal_texture = CONCRETE_NORMAL
			_concrete_detail.roughness_texture = CONCRETE_ROUGHNESS
		elif industrial:
			_concrete_detail.normal_texture = MENU_IRON_NORMAL if ResourceLoader.exists("res://assets/textures/menu_canon_pbr/menu_iron_normal.webp") else V2_FACADE_NORMAL
			_concrete_detail.roughness_texture = MENU_IRON_ROUGHNESS if ResourceLoader.exists("res://assets/textures/menu_canon_pbr/menu_iron_roughness.webp") else V2_FACADE_ROUGHNESS
		else:
			_concrete_detail.normal_texture = MENU_FACADE_NORMAL if ResourceLoader.exists("res://assets/textures/menu_canon_pbr/menu_facade_normal.webp") else V2_FACADE_NORMAL
			_concrete_detail.roughness_texture = V2_FACADE_ROUGHNESS
		_concrete_detail.normal_scale = 0.46
		_concrete_detail.metallic_specular = 0.20
		# The maps are baked inside [0.72, 0.98]; multiply by 1.0 to keep them exact.
		_concrete_detail.roughness = 1.0
		_concrete_detail.metallic = 0.0
	return _concrete_detail

func _exit_tree() -> void:
	_concrete_detail = null
	_facade_mat = null
	_window_mat = null

func _detail_material(material_set: String, tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.88
	mat = preload("res://scripts/world/pbr_sets.gd").apply(mat, material_set)
	mat.albedo_color = tint
	mat.emission_enabled = false
	return mat

func _add_multimesh(node_name: String, mesh: Mesh, xforms: Array[Transform3D], tints: Array[Color], is_window: bool, glow: Color = FACADE_GLOW, customs: Array[Color] = []) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	if not customs.is_empty():
		# four floats per instance: the block the piece belongs to. The flag only turns on while the mesh is still empty.
		mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, tints[i] if i < tints.size() else WIN_DARK)
		if not customs.is_empty():
			mm.set_instance_custom_data(i, customs[i])
	var mat: Material
	if is_window:
		# The instance colour selects a lamp behind the PBR glass.
		_window_mat = ShaderMaterial.new()
		_window_mat.shader = _WINDOW
		_set_detail()
		mat = _window_mat
	else:
		_facade_mat = ShaderMaterial.new()
		_facade_mat.shader = _FACADE
		var hue := Vector3.ONE.lerp(Vector3(glow.r, glow.g, glow.b) / maxf(glow.r, maxf(glow.g, glow.b)), _glow_hue(glow))
		_facade_mat.set_shader_parameter("glow", hue / ((hue.x + hue.y + hue.z) / 3.0))
		var facade_tex_path: String = _facade_tex_path()
		# The packed fallback stores occlusion in red; use the authored roughness
		# texture when the facade has one, since this shader samples red.
		var roughness: Texture2D = V2_FACADE_ROUGHNESS
		if facade_tex_path != FACADE_TEX_CANON[&"suburbs"]:
			var roughness_path := facade_tex_path.replace("_albedo", "_roughness")
			if ResourceLoader.exists(roughness_path):
				roughness = load(roughness_path)
		_facade_mat.set_shader_parameter("facade_roughness", roughness)
		_facade_mat.set_shader_parameter("rust", Vector3(0.19, 0.14, 0.11))
		if ResourceLoader.exists(facade_tex_path):
			_facade_mat.set_shader_parameter("facade_tex", load(facade_tex_path))
		var facade_nrm_path: String = facade_tex_path.replace("_albedo", "_normal")
		if ResourceLoader.exists(facade_nrm_path):
			_facade_mat.set_shader_parameter("facade_nrm", load(facade_nrm_path))
		_set_detail()
		EventBus.settings_changed.connect(_set_detail)
		mat = _facade_mat
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	var cast_block := (not is_window) and node_name == "Blocks"
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_block else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not is_window:
		var layer_mask: int = ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER | ShadowAndRestorationRig.MOON_RECEIVER_LAYER
		if cast_block:
			layer_mask |= ShadowAndRestorationRig.STREET_CASTER_LAYER
		mmi.layers |= layer_mask
	add_child(mmi)

func _add_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(260.0, 260.0)
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = _ROAD
	_ground_mat.set_shader_parameter("tint", GROUND_EARTH)
	_ground_mat.set_shader_parameter("mean_lum", 1.0)
	_ground_mat.set_shader_parameter("tint_b", GROUND_GRASS)
	_ground_mat.set_shader_parameter("mix_b", 1.0)
	_ground_mat.set_shader_parameter("damp", 0.0)
	_set_detail()
	var ground := MeshInstance3D.new()
	ground.name = "DarkGround"
	ground.layers |= ShadowAndRestorationRig.MOON_RECEIVER_LAYER
	ground.mesh = plane
	ground.material_override = _ground_mat
	ground.position.y = -0.05
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

## The dark ground is a floor, not a picture: the blocks between the streets can be walked, and four walls along the
## building fronts keep the player inside the district (the buildings themselves stay visual).
var building_collider_count: int = 0

## Every visual building instance becomes a real static collider. The source
## transform already carries rotation and mesh scale; the BoxShape3D size comes
## from that matrix and is clamped to the 0.40 m minimum thickness.
func _add_building_colliders(transform_list: Array[Transform3D]) -> void:
	var host := StaticBody3D.new()
	host.name = "BuildingColliders"
	host.collision_layer = 1
	host.collision_mask = 0
	add_child(host)
	var created_colliders: int = 0
	for xf: Transform3D in transform_list:
		var scale3: Vector3 = xf.basis.get_scale()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(0.4, scale3.x), maxf(0.4, scale3.y), maxf(0.4, scale3.z))
		var cs := CollisionShape3D.new()
		cs.shape = box
		cs.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
		host.add_child(cs)
		created_colliders += 1
	building_collider_count = created_colliders
	print("TLS_BUILDING_COLLIDERS=%d" % created_colliders)

func _add_solid_ground(bounds: Vector2) -> void:
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var reach := bounds + Vector2(12, 12)
	_add_box(body, Vector3(reach.x * 2.0, GROUND_THICKNESS, reach.y * 2.0), Vector3(0.0, GROUND_TOP - GROUND_THICKNESS * 0.5, 0.0))
	for side in [-1.0, 1.0]:
		_add_box(body, Vector3(WALL_THICKNESS, WALL_HEIGHT, reach.y * 2.0), Vector3(side * bounds.x, WALL_HEIGHT * 0.5, 0.0))
		_add_box(body, Vector3(reach.x * 2.0, WALL_HEIGHT, WALL_THICKNESS), Vector3(0.0, WALL_HEIGHT * 0.5, side * bounds.y))

func _add_box(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)

func _set_detail(key: String = "graphics_tier", _value: Variant = null) -> void:
	if key != "graphics_tier":
		return
	var detail := float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2))
	if _facade_mat != null:
		_facade_mat.set_shader_parameter("detail", detail)
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("detail", minf(detail, 1.0))  # the earth between the streets has no cracks or damp, and it fills a third of the screen
	if _window_mat != null:
		_window_mat.set_shader_parameter("interior", 1.0)
	if _halos != null:
		_HALOS.set_stage(_halos, _stage, detail)
	if _frontage != null:
		_frontage.set_detail(detail)
	for node_name in ["FacadeTrim", "WindowSills", "FacadePipes", "WindowBoards", "WindowUnits", "Signs", "DeadGrass"]:
		var node := get_node_or_null(node_name) as Node3D
		if node != null:
			node.visible = detail >= 2.0

func _on_stage_changed(id: StringName, stage: int) -> void:
	if id == _district_id:
		_apply_gain(stage)

func _apply_gain(stage: int) -> void:
	_stage = stage if stage >= 0 and stage < FACADE_GAIN.size() else 0
	_facade_mat.set_shader_parameter("gain", FACADE_GAIN[_stage])
	if _windows != null:
		_window_mat.set_shader_parameter("powered", 1.0 if _stage > 0 else 0.0)
		_light_windows(_stage)
	if _halos != null:
		_HALOS.set_stage(_halos, _stage, float(SettingsManager.get_setting("graphics_tier", 2)))
	var signs := get_node_or_null("Signs") as MultiMeshInstance3D
	if signs != null:
		_SIGNS.set_stage(signs, _stage)

func _light_windows(stage: int) -> void:
	var lit_share: float = STAGE_LIT[stage]
	var mm := _windows.multimesh
	for i in mm.instance_count:
		var color := WIN_DARK
		var glow := Color.BLACK
		if _rolls[i] < lit_share:
			color = WIN_BRASS.darkened(0.30 * (1.0 - _tones[i]))
			glow = color
		mm.set_instance_color(i, color)
		if _halos != null:
			_halos.multimesh.set_instance_color(i, glow)

## B13: the share of the glow's hue a facade keeps is GLOW_HUE, and no more than what holds the saturation of the facade band inside 0.30 to 0.36 in every district: the police and the hospital, whose glows are the most
## chromatic, stood at 0.46 and 0.45 against 0.27 to 0.34 elsewhere (KNOWN_ISSUES, Session 27). The product of the share and the chroma of the glow is held at GLOW_CHROMA_CAP.
const GLOW_CHROMA_CAP: float = 0.12

static func _glow_hue(glow: Color) -> float:
	var top: float = maxf(glow.r, maxf(glow.g, glow.b))
	var chroma: float = 1.0 - minf(glow.r, minf(glow.g, glow.b)) / maxf(top, 0.001)
	return minf(GLOW_HUE, GLOW_CHROMA_CAP / maxf(chroma, 0.01))
