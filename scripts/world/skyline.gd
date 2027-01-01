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
	&"suburbs": [[Color("#3f4e45"), Color("#4b4638"), Color("#3e443d")], Color(0.08, 0.09, 0.08)],
	&"residential": [[Color("#40464b"), Color("#4a453c"), Color("#3b4648")], Color(0.085, 0.085, 0.10)],
	&"park": [[Color("#2f3e34"), Color("#364236"), Color("#3c3f34")], Color(0.05, 0.10, 0.08)],
	&"school": [[Color("#6a3f30"), Color("#724835"), Color("#5f3e32")], Color(0.12, 0.08, 0.06)],
	&"hospital": [[Color("#5b6b68"), Color("#63726f"), Color("#566664")], Color(0.07, 0.12, 0.12)],
	&"gas_station": [[Color("#494c4f"), Color("#504c44"), Color("#434c54")], Color(0.12, 0.09, 0.07)],
	&"police": [[Color("#323a46"), Color("#38404d"), Color("#2d3540")], Color(0.06, 0.08, 0.15)],
	&"warehouses": [[Color("#464b4f"), Color("#4d4740"), Color("#3f464b")], Color(0.11, 0.09, 0.08)],
	&"industrial": [[Color("#4d332c"), Color("#46312a"), Color("#533830")], Color(0.13, 0.08, 0.07)],
	&"substation": [[Color("#42474b"), Color("#464c4d"), Color("#3d4245")], Color(0.09, 0.10, 0.12)],
	&"power_station": [[Color("#3b4046"), Color("#40444a"), Color("#373c42")], Color(0.10, 0.10, 0.12)],
}
const ARCH_STYLES := {
	&"suburbs": 0, &"residential": 1, &"park": 2, &"school": 3, &"hospital": 4,
	&"gas_station": 5, &"police": 6, &"warehouses": 7, &"industrial": 8,
	&"substation": 9, &"power_station": 10,
}
const WIN_BRASS := Color("#d4a94e")
## Kitchen casements, stairwell windows and workshop clerestories retain
## their matching masonry reveals; the thin glass shares one existing batch.
static func _window_profile(id: StringName) -> Vector3:
	match id:
		&"residential": return Vector3(1.10, 1.02, 1.0)
		&"school": return Vector3(1.56, 1.06, 1.0)
		&"hospital": return Vector3(1.82, 0.72, 1.0)
		&"police": return Vector3(0.86, 1.12, 1.0)
		&"warehouses": return Vector3(1.65, 0.44, 1.0)
		&"industrial": return Vector3(1.48, 1.38, 1.0)
		&"substation": return Vector3(1.10, 0.62, 1.0)
		&"power_station": return Vector3(1.06, 1.72, 1.0)
	return Vector3.ONE

## The front plate of a panel block stands this far in front of its body, so every window sits in a real reveal: the glass is
## OPEN_X by OPEN_Y, the plate is SHELL_DEPTH deep and the wall of the block behind it is the back of the recess.
const SHELL_DEPTH := 0.30
const OPEN_X := 1.16
const OPEN_Y := 1.52
## One coherent 1K triplet per district, not three material passes per wall.
## Profile: set, repeats per metre, mortar strength, institutional limewash. The cracked_concrete set is paving slabs: it belongs on the ground.
const FABRIC := {
	&"suburbs": ["photo_sage_siding", 0.42, 0.0, 0.04],
	&"residential": ["panel_facade", 0.31, 1.0, 0.25],
	&"park": ["painted_brick", 0.46, 0.12, 0.28],
	&"school": ["red_brick_school", 0.40, 0.06, 0.08],
	&"hospital": ["mint_hospital_tile", 0.34, 0.14, 0.06],
	&"gas_station": ["photo_cream_plaster", 0.36, 0.22, 0.16],
	&"police": ["slate_stone", 0.34, 0.18, 0.02],
	&"warehouses": ["corrugated_steel", 0.38, 0.0, 0.0],
	&"industrial": ["factory_soot_brick", 0.36, 0.04, 0.0],
	&"substation": ["ribbed_concrete", 0.32, 0.24, 0.04],
	&"power_station": ["ribbed_concrete", 0.26, 0.28, 0.0],
}
const WALL_DIR := "res://assets/textures/pbr/"
const _PANE_PROFILE := preload("res://scripts/visual/emissive_windows.gd")
const _WINDOW := preload("res://assets/shaders/soviet_window.gdshader")
const _HALOS := preload("res://scripts/world/window_halos.gd")
const _FACADE := preload("res://assets/shaders/soviet_facade.gdshader")
const _ROAD := preload("res://assets/shaders/soviet_road.gdshader")
const _SIGNS := preload("res://scripts/world/soviet_signs.gd")
const _GRASS := preload("res://scripts/world/dead_grass.gd")
const _FRONTAGE := preload("res://scripts/world/facade_frontage.gd")
const _B10 := preload("res://scripts/art/b10_assets.gd")
const _HOUSES := preload("res://scripts/world/house_row.gd")
## Sodium bounce on the lower facade. DARK relies on incident light alone.
const FACADE_GAIN: Array[float] = [0.0, 0.06, 0.12, 0.18]
## How much of the hue of a district's glow the concrete keeps: 1 is the palette's own, 0 a grey wall. The police and the park stood a saturated blue and green in the store frames of launch 8; the style guide says
## desaturated.
const GLOW_HUE: float = 0.5
## The yards between the streets: loam under last year's leaves. Tint multiplies the scan, whose mean is 0.20.
const GROUND_EARTH := Vector3(0.86, 0.90, 0.88)
const GROUND_GRASS := Vector3(0.70, 0.92, 0.76)
const _LITTER := preload("res://assets/textures/pbr/dead_grass_albedo.webp")
const _LITTER_NORMAL := preload("res://assets/textures/pbr/dead_grass_normal.webp")
## Share of the windows that carry a balcony slab, by district: the flats of a panel block have them, a warehouse has none.
const BALCONIES := {&"residential": 0.35, &"hospital": 0.12, &"school": 0.08, &"police": 0.10}
## Share of windows lit per power stage: DARK, PARTIAL, STREETS, FULL.
## A dark district has no grid power, so no window is lit (the owner's plan, Session 39e; it was 0.04).
const STAGE_LIT: Array[float] = [0.0, 0.30, 0.48, 0.68]
## The last room of a restoration comes on inside this many seconds.
const WAVE_SEC: float = 8.0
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
## Seconds each pane waits for its lamp in the wave of a restoration; `_wave` is its clock, negative at rest.
var _waits := PackedFloat32Array()
var _wave := -1.0
var _wave_tween: Tween
var _lit_share := 0.0
var _gain_from := 0.0
var _tones := PackedFloat32Array()
var _boarded := PackedByteArray()
## A cottage lights its lamps as a household: some houses are up, their neighbours are asleep or gone.
var _households := PackedFloat32Array()
var _cable_anchors := PackedVector3Array()
var _concrete_detail: StandardMaterial3D
var _facade_mat: ShaderMaterial = null
var _window_mat: ShaderMaterial = null
var _halos: MultiMeshInstance3D = null
var _ground_mat: ShaderMaterial = null
var _fronts: Array[Transform3D] = []
var _widths: Array[float] = []
var _entries: Array[Vector2] = []
## Real building footprints in skyline-local XZ, recorded as the ring is built: the map draws its edges from these,
## not from a guess at the outer ring, so the alleys between blocks and the actual front widths read correctly.
var _footprints: Array[Rect2] = []
var _cur_seed := 0.0
var _frontage: Node3D

## The ring follows the full blueprint on both axes, not the shorter legacy square grid.
## Every tier has its panes. `dressed` adds what stands round them: balconies, sills, boards, pipes and air conditioners.
func build(district_id: StringName, _half_extent: float, dressed: bool) -> void:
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
	var row: RefCounted = null
	if district_id in _HOUSES.DISTRICTS:
		row = _HOUSES.new()
		row.begin(district_id, _frontage)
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
			var gap := rng.randf_range(1.0, 3.0)
			along += w + gap
			var h := DistrictArchitect11.skyline_height(district_id, side, bay_index, cx, w, rolled)
			var open := DistrictArchitect11.in_north_opening(district_id, side, cx, w)
			bay_index += 1
			var centre := turn * Vector3(cx, 0.0, -edge - d * 0.5 - SHELL_DEPTH)
			var hx: float = w * 0.5 if side % 2 == 0 else d * 0.5
			var hz: float = d * 0.5 if side % 2 == 0 else w * 0.5
			_footprints.append(Rect2(Vector2(centre.x - hx, centre.z - hz), Vector2(hx * 2.0, hz * 2.0)))
			var tint: Color = facades[rng.randi() % facades.size()]
			_cur_seed = rng.randf()
			var block_frame := Transform3D(turn, turn * Vector3(cx, 0.0, -edge))
			if row != null:
				row.raise(block_frame, w, d, gap, side, bay_index - 1, open, tint, _cur_seed)
				continue
			_put(blocks, tints, customs, block_frame, Vector3(0.0, h * 0.5, -d * 0.5 - SHELL_DEPTH), Vector3(w, h, d), tint, Vector3(w, h, d))
			# The alley ends at a yard wall: there is nothing to see between two blocks but the edge of the ground.
			_put(blocks, tints, customs, block_frame, Vector3((w + gap) * 0.5, 1.05, -0.45), Vector3(gap + 0.2, 2.1, 0.22), tint, Vector3(gap, 2.1, 1.0))
			_cable_anchors.append(block_frame * Vector3(w * (0.31 if bay_index % 2 == 0 else -0.31), minf(h - 0.9, 6.6), 0.08))
			_fronts.append(block_frame)
			_widths.append(w)
			var entry: Vector2 = _frontage.add_block(block_frame, Vector3(w, h, d))
			_entries.append(entry)
			_build_front_shell(blocks, tints, customs, block_frame, Vector3(w, h, d), tint, entry)
			_dress_block(extra, block_frame, Vector3(w, h, d), tint, balconies if dressed else 0.0, blocks, tints, customs, entry, rolled, open)
			var y := 5.2 if district_id == &"warehouses" else 2.6
			while y < maxf(h, rolled) - 1.4:
				var keep := y < h - 1.4
				var x := cx - w * 0.5 + 1.2
				while x < cx + w * 0.5 - 1.0:
					if _entry_clear(x - cx, y, entry):
						if keep:
							panes.append(block_frame.translated_local(Vector3(x - cx, y, -0.09)).scaled_local(sash))
							_boarded.append(0)
						if dressed and y < rolled - 1.4:
							var boarded := _dress_window(extra, trim, sills, boards, acs, block_frame.translated_local(Vector3(x - cx, y, 0)).scaled_local(sash), keep)
							if keep and boarded:
								_boarded[panes.size() - 1] = 1
					x += 2.2
				if dressed and keep:
					trim.append(block_frame * Transform3D(Basis.from_scale(Vector3(w - 0.3, 0.09, 0.22)), Vector3(0.0, y - 1.32, 0.11)))
				y += 2.6
			if dressed:
				_dress_front(trim, pipes, block_frame, Vector3(w, h, d))
			# The panel bays stand in front of the ground-floor windows; the light of those rooms comes through the bays' own openings.
			for x: float in _B10.bay_axes(w):
				for glass: Vector3 in _B10.BAY_GLASS:
					panes.append(block_frame.translated_local(Vector3(x, 0.0, 0.0) + glass).scaled_local(_B10.BAY_SASH))
					_boarded.append(0)
	var solids := blocks.duplicate()
	var casings := PackedFloat32Array()
	if row != null:
		blocks.append_array(row.blocks)
		tints.append_array(row.tints)
		customs.append_array(row.customs)
		solids.append_array(row.solids)
		panes.append_array(row.panes)
		for trait_of: Vector3 in row.pane_traits:
			_boarded.append(int(trait_of.x))
			casings.append(trait_of.y)
			_households.append(trait_of.z)
		_fronts.assign(row.fronts)
		_widths.assign(row.widths)
		_cable_anchors = row.anchors
		if dressed:
			trim.append_array(row.trim)
			sills.append_array(row.sills)
			pipes.append_array(row.pipes)
			boards.append_array(row.boards)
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
	_facade_mat.set_shader_parameter("cottage", 1.0 if row != null else 0.0)
	_add_building_colliders(solids)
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
			if i < _households.size():
				_rolls[i] = lerpf(_rolls[i], _households[i], 0.6)
			_windows.multimesh.set_instance_custom_data(i, Color(_tones[i], float(_boarded[i]), casings[i] if i < casings.size() else 0.0, 1.0))
		_SIGNS.build(self, district_id, _fronts, _widths, _entries)
	_apply_gain(PowerGrid.get_stage(district_id))
	EventBus.district_stage_changed.connect(_on_stage_changed)
	EventBus.district_powered.connect(_on_power_returned)
	_add_ground()
	_add_solid_ground(bounds)
	get_tree().process_frame.connect(_release_unused_fabric, CONNECT_ONE_SHOT)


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

## Where the cables from the street poles reach the houses (scripts/world/lamp_hardware.gd).
func get_cable_anchors() -> PackedVector3Array:
	return _cable_anchors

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
		&"warehouses":
			# The loading sheds repeat north lights.
			var angle := deg_to_rad(12.0 if opening else 18.0 + fmod(absf(offset) * 3.0, 5.0))
			var run := w * 0.475
			var rise := run * tan(angle)
			var depth := rise / cos(angle)
			var normal := Vector3(-sin(angle), cos(angle), 0.0)
			for side: float in [-1.0, 1.0]:
				var mid := Vector3(side * run * 0.5, h + rise * 0.5, -0.52 * d)
				var roof_size := Vector3(run / cos(angle), depth, d * 0.90 + side * 0.04)
				_put(blocks, tints, customs, frame, mid - normal * depth * 0.5, roof_size, tint, size, angle)
		&"residential":
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 1.46, span, lighter, size)
			_put(blocks, tints, customs, frame, deck + Vector3.UP * 2.97, span * Vector3(1.08, 0.055, 1.06), tint, size)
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
					var loggia := _district_id == &"residential" and y > 3.0
					var depth := 0.91 if loggia else 0.75
					var balcony_width := 1.84 if loggia else 1.5
					_put(blocks, tints, customs, frame, Vector3(x, y - 0.72, depth * 0.5), Vector3(balcony_width, 0.14, depth), lighter, size)
					if _frontage != null:
						if loggia:
							var guard := frame.translated_local(Vector3(x, 0, 0)).scaled_local(Vector3(balcony_width / 1.5, 1, depth / 0.75))
							_frontage.add_balcony(guard, 0.0, y)
						else:
							_frontage.add_balcony(frame, x, y)
					if has_case:
						_put(blocks, tints, customs, frame, Vector3(x + shift, y - 0.16, 0.42), Vector3(0.5, 1.0, 0.45), lighter, size)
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
func _dress_window(rng: RandomNumberGenerator, trim: Array[Transform3D], sills: Array[Transform3D], boards: Array[Transform3D], acs: Array[Transform3D], frame: Transform3D, keep: bool = true) -> bool:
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
			return false
		for side in [-1.0, 1.0]:
			trim.append(frame * Transform3D(Basis.from_scale(Vector3(0.56, 1.46, 0.05)), Vector3(side * 0.60, 0.0, 0.05)))
	elif roll < 0.44:
		var under := rng.randf_range(0.7, 1.3)
		if not keep:
			return false
		acs.append(frame * Transform3D(Basis.from_scale(Vector3(0.52, 0.36, 0.32)), Vector3(under - 0.75, -1.05, 0.20)))
		acs.append(frame * Transform3D(Basis.from_scale(Vector3(0.06, 0.52, 0.06)), Vector3(under - 0.75, -0.80, 0.05)))
	return roll < 0.16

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

## The coping and sill are poured concrete, even on a brick house.
func _concrete_material() -> StandardMaterial3D:
	if _concrete_detail == null:
		_concrete_detail = _detail_material("panel_facade", Color("#817d70"))
		_concrete_detail.uv1_world_triplanar = true
		_concrete_detail.normal_scale = 0.46
		_concrete_detail.metallic_specular = 0.20
	return _concrete_detail

## The generic street decorator may still submit its old texture triplet
## after both builders finish. Its district oxide and damp grade are useful;
## its obsolete map handles must not keep a second set resident on a phone.
func _release_unused_fabric() -> void:
	if _facade_mat == null:
		return
	for key: StringName in [&"facade_tex", &"facade_nrm", &"facade_roughness"]:
		_facade_mat.set_shader_parameter(key, null)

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
	if is_window or not customs.is_empty():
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
		_facade_mat.set_shader_parameter(&"detail_normal", preload("res://assets/textures/pbr/detail_plaster_brick_normal.webp"))
		var hue := Vector3.ONE.lerp(Vector3(glow.r, glow.g, glow.b) / maxf(glow.r, maxf(glow.g, glow.b)), _glow_hue(glow))
		_facade_mat.set_shader_parameter("glow", hue / ((hue.x + hue.y + hue.z) / 3.0))
		var fabric: Array = FABRIC.get(_district_id, FABRIC[&"residential"])
		var path := WALL_DIR + String(fabric[0])
		_facade_mat.set_shader_parameter("masonry_albedo", load(path + "_albedo.webp"))
		_facade_mat.set_meta(&"pbr_base", path)
		_facade_mat.set_shader_parameter("masonry_repeat", float(fabric[1]))
		_facade_mat.set_shader_parameter("panel_joint", float(fabric[2]))
		_facade_mat.set_shader_parameter("limewash", float(fabric[3]))
		_facade_mat.set_shader_parameter("arch_style", int(ARCH_STYLES.get(_district_id, 1)))
		var soot := 0.58 if _district_id in [&"industrial", &"power_station"] else 0.14
		_facade_mat.set_shader_parameter("soot", soot)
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
	_ground_mat.set_shader_parameter("tex", _LITTER)
	_ground_mat.set_shader_parameter("normal_tex", _LITTER_NORMAL)
	_ground_mat.set_shader_parameter("tint", GROUND_EARTH)
	_ground_mat.set_shader_parameter("tint_b", GROUND_GRASS)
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

## Every building instance that could stop a bullet becomes a real static collider (a cottage's roof sheets, boards and
## aerial do not). The source transform already carries rotation and mesh scale; the BoxShape3D size comes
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
	var yard_surf: StringName = &"concrete"
	match _district_id:
		&"suburbs", &"residential", &"park", &"school":
			yard_surf = &"grass"
		&"gas_station", &"warehouses", &"industrial", &"substation", &"power_station":
			yard_surf = &"gravel"
	_add_box(body, Vector3(reach.x * 2.0, GROUND_THICKNESS, reach.y * 2.0), Vector3(0.0, GROUND_TOP - GROUND_THICKNESS * 0.5, 0.0), yard_surf)
	for side in [-1.0, 1.0]:
		_add_box(body, Vector3(WALL_THICKNESS, WALL_HEIGHT, reach.y * 2.0), Vector3(side * bounds.x, WALL_HEIGHT * 0.5, 0.0), &"concrete")
		_add_box(body, Vector3(reach.x * 2.0, WALL_HEIGHT, WALL_THICKNESS), Vector3(0.0, WALL_HEIGHT * 0.5, side * bounds.y), &"concrete")

func _add_box(body: StaticBody3D, size: Vector3, at: Vector3, surface: StringName = &"concrete") -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	shape.set_meta(&"surface", surface)
	body.add_child(shape)

func _bind_facade_pbr(tier: int) -> void:
	if _facade_mat == null or not _facade_mat.has_meta(&"pbr_base"):
		return
	var path := String(_facade_mat.get_meta(&"pbr_base"))
	var mobile_fast_on: bool = tier <= 1
	var want_maps := (tier >= 2) if mobile_fast_on else (tier >= 1)
	if want_maps:
		if _facade_mat.get_shader_parameter(&"masonry_normal") == null:
			_facade_mat.set_shader_parameter(&"masonry_normal", load(path + "_normal.webp"))
		if _facade_mat.get_shader_parameter(&"masonry_roughness") == null:
			_facade_mat.set_shader_parameter(&"masonry_roughness", load(path + "_rough.webp"))
	else:
		if _facade_mat.get_shader_parameter(&"masonry_normal") != null:
			_facade_mat.set_shader_parameter(&"masonry_normal", null)
		if _facade_mat.get_shader_parameter(&"masonry_roughness") != null:
			_facade_mat.set_shader_parameter(&"masonry_roughness", null)

func _set_detail(key: String = "graphics_tier", _value: Variant = null) -> void:
	if key != "graphics_tier":
		return
	var detail := float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2))
	if _facade_mat != null:
		_facade_mat.set_shader_parameter("detail", detail)
		_bind_facade_pbr(int(detail))
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("detail", minf(detail, 1.0))  # the earth between the streets has no cracks or damp, and it fills a third of the screen
	if _window_mat != null:
		_window_mat.set_shader_parameter("interior", 1.0 if detail >= 1.0 else 0.0)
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
		_gain_from = float(_facade_mat.get_shader_parameter("gain"))
		if stage <= 0 and _wave >= 0.0:
			# DARK is dark at once, whatever the wave was doing.
			_wave_tween.kill()
			_wave = -1.0
			_window_mat.set_shader_parameter("wave", 99.0)
		_apply_gain(stage)

## The rooms do not light as one: they come on behind the wave of the street lamps, near ones first and each household in its own time.
## The panes and their halos hold their own delay (the alpha of the instance), so that the whole wave costs one uniform a frame.
func _on_power_returned(id: StringName) -> void:
	if id != _district_id or _windows == null or not is_inside_tree() or not GameManager.is_playing():
		return
	if _wave < 0.0:
		_wave_tween = create_tween()
		_wave_tween.tween_method(_wave_to, 0.0, WAVE_SEC, WAVE_SEC)
		_wave_tween.tween_callback(func() -> void: _wave = -1.0)
	_wave_to(maxf(_wave, 0.0))

func _wave_to(seconds: float) -> void:
	_wave = seconds
	_window_mat.set_shader_parameter("wave", seconds)
	if _halos != null:
		(_halos.material_override as ShaderMaterial).set_shader_parameter("wave", seconds)
	_facade_mat.set_shader_parameter("gain", lerpf(_gain_from, FACADE_GAIN[_stage], smoothstep(0.5, 5.0, seconds)))

func _apply_gain(stage: int) -> void:
	_stage = stage if stage >= 0 and stage < FACADE_GAIN.size() else 0
	_facade_mat.set_shader_parameter("gain", FACADE_GAIN[_stage])
	if _windows != null:
		_window_mat.set_shader_parameter("powered", [0.0, 0.66, 0.88, 1.0][_stage])
		_light_windows(_stage)
	if _halos != null:
		_HALOS.set_stage(_halos, _stage, float(SettingsManager.get_setting("graphics_tier", 2)))
	var signs := get_node_or_null("Signs") as MultiMeshInstance3D
	if signs != null:
		_SIGNS.set_stage(signs, _stage)

func _light_windows(stage: int) -> void:
	var lit_share: float = STAGE_LIT[stage]
	var mm := _windows.multimesh
	if _wave < 0.0:
		_waits.resize(mm.instance_count)
		_waits.fill(0.0)
	var relay := to_local((GameManager.player as Node3D).global_position) if is_inside_tree() and is_instance_valid(GameManager.player) else Vector3.ZERO
	for i in mm.instance_count:
		var color := WIN_DARK
		var glow := Color.BLACK
		if _rolls[i] < lit_share and _boarded[i] == 0 and _tones[i] >= _PANE_PROFILE.BROKEN_SHARE:
			color = _PANE_PROFILE.lamp_color(_tones[i])
			glow = color.darkened(0.35) if _tones[i] > _PANE_PROFILE.COOL_START else color.lerp(WIN_BRASS, 0.14).darkened(0.14)
			if _rolls[i] >= _lit_share:
				var metres := relay.distance_to(mm.get_instance_transform(i).origin)
				var wait := ShadowAndRestorationRig.WINDOWS_AFTER + metres / (ShadowAndRestorationRig.WAVE_SPEED * 1.15) + 2.1 * fposmod(_tones[i] * 41.7, 1.0)
				_waits[i] = minf(maxf(_wave, 0.0) + wait, WAVE_SEC - 0.5)
			color.a = _waits[i]
			glow.a = _waits[i]
		mm.set_instance_color(i, color)
		if _halos != null:
			_halos.multimesh.set_instance_color(i, glow)
	_lit_share = lit_share

## B13: the share of the glow's hue a facade keeps is GLOW_HUE, and no more than what holds the saturation of the facade band inside 0.30 to 0.36 in every district: the police and the hospital, whose glows are the most
## chromatic, stood at 0.46 and 0.45 against 0.27 to 0.34 elsewhere (KNOWN_ISSUES, Session 27). The product of the share and the chroma of the glow is held at GLOW_CHROMA_CAP.
const GLOW_CHROMA_CAP: float = 0.12

static func _glow_hue(glow: Color) -> float:
	var top: float = maxf(glow.r, maxf(glow.g, glow.b))
	var chroma: float = 1.0 - minf(glow.r, minf(glow.g, glow.b)) / maxf(top, 0.001)
	return minf(GLOW_HUE, GLOW_CHROMA_CAP / maxf(chroma, 0.01))
