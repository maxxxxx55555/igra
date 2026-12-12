extends Node3D
class_name StreetBuilder

signal streets_ready

@export var district_id: StringName = &""
@export var tile_size: float = 2.0
@export var road_width: float = 6.0
@export var sidewalk_width: float = 2.0
@export var lane_mark_spacing: float = 2.0
## The markings are whole tiles lying on the road tiles: at the same height they z-fought, which drew stacked dark stripes and
## wedges wherever the lamp or the flashlight lit the road (the first screen of a game).
const DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const MARKING_LIFT: float = 0.02
## Height of every street tile, mesh and collision box alike.
const TILE_THICKNESS: float = 0.1
## Half of the 4 m tile the streets were laid out and graded with: a road spans -2 to length-2 m along itself at any tile size.
const LEGACY_HALF_TILE: float = 2.0
## Шаг сетки кварталов в метрах. roads хранит перекрёстки в клетках (0..3),
## и без умножения на этот шаг четыре параллельные улицы ложились на
## z = 0,1,2,3 — то есть слипались в одну полосу шириной 3 метра вместо
## квартальной сетки 48x48 м.
@export var grid_spacing: float = 16.0
@export var prop_seed: int = 0

var roads: Array[Dictionary] = []
var _center: Vector2 = Vector2.ZERO
## Milliseconds the deferred build() took, for WorldRuntime.get_last_load_stats().
var build_ms: float = 0.0

var _road_mm: MultiMeshInstance3D
var _sidewalk_mm: MultiMeshInstance3D
var _marking_mm: MultiMeshInstance3D
var _curb_mm: MultiMeshInstance3D
var _damage_mm: MultiMeshInstance3D
var _collision: StaticBody3D
var _surfaces: Array[ShaderMaterial] = []

## WAVE 6 P4: registers the item that fuels scripts/generator.gd
## (gas_station.tscn's GasGenerator instance) - previously no constant
## existed anywhere naming the real fuel item at all.
const GENERATOR_FUEL: StringName = &"gas_canister"

const _TEX_ASPHALT   := "res://assets/textures/environment/asphalt.webp"
const _TEX_CONCRETE  := "res://assets/textures/environment/concrete.webp"
## Wave 2 seamless PBR: asphalt and paving (Albedo / Normal / ORM).
const W2_ASPHALT_ALBEDO := "res://assets/textures/wave2/wet_asphalt_albedo.png"
const W2_ASPHALT_NORMAL := "res://assets/textures/wave2/wet_asphalt_normal.png"
const W2_ASPHALT_ORM := "res://assets/textures/wave2/wet_asphalt_orm.png"
const W2_SIDEWALK_ALBEDO := "res://assets/textures/wave2/concrete_sidewalk_albedo.png"
const W2_SIDEWALK_NORMAL := "res://assets/textures/wave2/concrete_sidewalk_normal.png"
const W2_SIDEWALK_ORM := "res://assets/textures/wave2/concrete_sidewalk_orm.png"
const _DAMAGE_DECAL := preload("res://assets/shaders/road_damage_decal.gdshader")
const _DAMAGE_ALBEDO := "res://assets/textures/pbr/wet_asphalt_albedo.webp"
const _DAMAGE_NORMAL := "res://assets/textures/pbr/wet_asphalt_normal.webp"
const _ROAD := preload("res://assets/shaders/soviet_road.gdshader")
const _PUDDLES := preload("res://shaders/wet_asphalt_puddle.gdshader")
## Visual overhaul v2: the craft puddle shader uses a real puddle mask and a
## dry-roughness floor so standing water reads as a dark sodium mirror instead
## of plastic. The v1 craft set stays as the Low-tier fallback below.
const _PUDDLES_V2 := preload("res://shaders/wet_asphalt_puddle_craft.gdshader")
## Wave 3: the menu-canon wet asphalt is the owner's photographic reference -
## cracked night asphalt with a dark mirror puddle that carries the cold
## #142126 mist bounce and the sodium sheen. The v2 craft shader stays as the
## Low-tier fallback so no shipped asset is orphaned.
const _PUDDLES_CANON := preload("res://shaders/menu_canon_wet_asphalt.gdshader")
const _CANON_ASPHALT_ALBEDO := "res://assets/textures/menu_canon_pbr/menu_asphalt_albedo.webp"
const _CANON_ASPHALT_ROUGH := "res://assets/textures/menu_canon_pbr/menu_asphalt_roughness.webp"
const _CANON_ASPHALT_NORMAL := "res://assets/textures/menu_canon_pbr/menu_asphalt_normal.webp"
const _CANON_PUDDLE_MASK := "res://assets/textures/menu_canon_pbr/menu_asphalt_puddle_mask.webp"
const _V2_ASPHALT_ALBEDO := "res://assets/textures/visual_v2/asphalt_wet_albedo_v2.webp"
const _V2_ASPHALT_ROUGH := "res://assets/textures/visual_v2/asphalt_wet_roughness_v2.webp"
const _V2_ASPHALT_NORMAL := "res://assets/textures/visual_v2/asphalt_wet_normal_v2.webp"
const _V2_PUDDLE_MASK := "res://assets/textures/visual_v2/asphalt_puddle_mask_v2.webp"
const _CRAFT_ASPHALT_ALBEDO := "res://assets/textures/world_craft/asphalt_wet_albedo.webp"
const _CRAFT_ASPHALT_ROUGH := "res://assets/textures/world_craft/asphalt_wet_roughness.webp"
const _CRAFT_ASPHALT_NORMAL := "res://assets/textures/world_craft/asphalt_wet_normal.webp"
## A lane dash: 1.2 m of paint every 2 m (lane_mark_spacing), 16 cm wide.
const MARK_LENGTH: float = 1.2
const MARK_WIDTH: float = 0.16

func _ready() -> void:
	add_to_group(&"street_builder")  # Cartography uses this grid as the district-local origin
	_ensure_mm()
	if prop_seed == 0:
		prop_seed = hash(str(district_id))
	# Flat ground tiles and paint never cast a visible shadow; keeping them out
	# of the flashlight's shadow pass removes five draw calls per street.
	var street_mms: Array[MultiMeshInstance3D] = [_road_mm, _sidewalk_mm, _marking_mm, _curb_mm, _damage_mm]
	for mm in street_mms:
		mm.layers |= ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER | ShadowAndRestorationRig.MOON_RECEIVER_LAYER
		mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_init_mm(_road_mm,     _make_road_mesh())
	_init_mm(_sidewalk_mm, DETAIL.module(&"pavement"))
	_sidewalk_mm.material_override = DETAIL.weathered(Color("#1b2024"))
	_sidewalk_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_init_mm(_marking_mm,  _make_marking_mesh())
	_init_mm(_curb_mm, DETAIL.module(&"slab"))
	_curb_mm.material_override = _surface(_TEX_CONCRETE, Vector3(0.095, 0.100, 0.098), 0.1156, 0.0, 0.0)
	_curb_mm.material_override = DETAIL.weathered(Color("#202529"))
	_curb_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_init_mm(_damage_mm,   _make_damage_mesh())
	_set_detail()
	EventBus.settings_changed.connect(_set_detail)
	call_deferred("build")

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_set_detail):
		EventBus.settings_changed.disconnect(_set_detail)

func _make_road_mesh() -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(tile_size, TILE_THICKNESS, tile_size)
	m.material = _surface(_TEX_ASPHALT, Vector3(0.110, 0.115, 0.125), 0.0316, 0.0, 2.0)
	return m


func _make_marking_mesh() -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(MARK_LENGTH, TILE_THICKNESS, MARK_WIDTH)
	# A pale beige dash read as a plastic block in the wet street; weathered
	# grey road paint keeps the marking legible without catching the lamp.
	m.material = _surface("", Vector3(0.075, 0.080, 0.082), 1.0, 1.0, 0.0)
	return m


func _make_damage_mesh() -> PlaneMesh:
	var mat := ShaderMaterial.new()
	mat.shader = _DAMAGE_DECAL
	var albedo: String = _DAMAGE_ALBEDO if ResourceLoader.exists(_DAMAGE_ALBEDO) else W2_ASPHALT_ALBEDO
	var normal: String = _DAMAGE_NORMAL if ResourceLoader.exists(_DAMAGE_NORMAL) else W2_ASPHALT_NORMAL
	mat.set_shader_parameter("albedo_tex", load(albedo) as Texture2D)
	mat.set_shader_parameter("normal_tex", load(normal) as Texture2D)
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(2.2, 0.9)
	mesh.material = mat
	return mesh

## One surface of the street: its texture (none for the paint), its mean albedo in linear light, the texture's mean luminance and the kind of wear it carries (`surface` of the road shader: 1 slabs, 2 asphalt); `detail` follows the graphics tier.
func _surface(texture_path: String, tint: Vector3, mean_lum: float, paint: float, surface: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if surface > 1.5:
		# Wave 3: the menu-canon asphalt shader carries a real crack field, a
		# dark mirror puddle and the cold #142126 mist bounce, so the street
		# reads as wet photographic grit under the sodium lamps. The Low tier
		# keeps the v2 craft shader (fewer textures, no puddle normals).
		if int(SettingsManager.get_setting("graphics_tier", 2)) <= 0:
			mat.shader = _PUDDLES_V2
			mat.set_shader_parameter("albedo_tex", load(W2_ASPHALT_ALBEDO))
			mat.set_shader_parameter("roughness_tex", load(W2_ASPHALT_ORM))
			mat.set_shader_parameter("normal_tex", load(W2_ASPHALT_NORMAL))
			mat.set_shader_parameter("puddle_mask_tex", load(_V2_PUDDLE_MASK))
			mat.set_shader_parameter("wetness", 0.62)
			mat.set_shader_parameter("puddle_roughness", 0.20)
			mat.set_shader_parameter("dry_roughness_floor", 0.88)
			mat.set_shader_parameter("normal_strength", 0.56)
			mat.set_shader_parameter("ripple_strength", 0.008)
			mat.set_shader_parameter("tint_color", Color(0.44, 0.47, 0.52))
			mat.set_shader_parameter("night_sky_reflect", Color(0.028, 0.040, 0.058))
			return mat
		mat.shader = _PUDDLES_CANON
		mat.set_shader_parameter("albedo_tex", load(W2_ASPHALT_ALBEDO))
		mat.set_shader_parameter("roughness_tex", load(W2_ASPHALT_ORM))
		mat.set_shader_parameter("normal_tex", load(W2_ASPHALT_NORMAL))
		mat.set_shader_parameter("puddle_mask_tex", load(_CANON_PUDDLE_MASK))
		# V4: puddles live in world space (~22 m sheets), not in repeated
		# tile UVs, so the road reads as broad rain rather than leopard spots,
		# and the ripple/two-extra-texture ALU of the old version is gone.
		mat.set_shader_parameter("uv_scale", Vector2(4.0, 4.0))
		mat.set_shader_parameter("world_puddle_scale", 0.048)
		mat.set_shader_parameter("wetness", 0.78)
		mat.set_shader_parameter("puddle_roughness", 0.20)
		mat.set_shader_parameter("dry_roughness_floor", 0.88)
		mat.set_shader_parameter("normal_strength", 0.58)
		mat.set_shader_parameter("tint_color", Color(0.42, 0.45, 0.50))
		mat.set_shader_parameter("mist_sky_tint", Color(0.028, 0.040, 0.058))
		mat.set_shader_parameter("sodium_bounce", Color("#d99b38"))
		mat.set_shader_parameter("sodium_bounce_energy", 0.024)
		return mat
	mat.shader = _ROAD
	var w2_albedo: String = W2_SIDEWALK_ALBEDO if surface < 1.5 else W2_ASPHALT_ALBEDO
	var w2_normal: String = W2_SIDEWALK_NORMAL if surface < 1.5 else W2_ASPHALT_NORMAL
	var w2_orm: String = W2_SIDEWALK_ORM if surface < 1.5 else W2_ASPHALT_ORM
	if paint < 0.5 and ResourceLoader.exists(w2_albedo):
		mat.set_shader_parameter("tex", load(w2_albedo))
		mat.set_shader_parameter("wave2_nrm", load(w2_normal))
		mat.set_shader_parameter("wave2_orm", load(w2_orm))
		mat.set_shader_parameter("use_wave2_pbr", 1.0)
	elif texture_path != "" and ResourceLoader.exists(texture_path):
		mat.set_shader_parameter("tex", load(texture_path))
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("mean_lum", mean_lum)
	mat.set_shader_parameter("paint", paint)
	mat.set_shader_parameter("surface", surface)
	_surfaces.append(mat)
	return mat

func _set_detail(key: String = "graphics_tier", _value: Variant = null) -> void:
	if key == "graphics_tier":
		var detail := float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2))
		for mat: ShaderMaterial in _surfaces:
			mat.set_shader_parameter("detail", detail)
		if _damage_mm != null:
			_damage_mm.visible = detail >= 2.0

func _init_mm(mm: MultiMeshInstance3D, mesh: Mesh) -> void:
	mm.multimesh = MultiMesh.new()
	mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm.multimesh.mesh = mesh

func build() -> void:
	var started: int = Time.get_ticks_usec()
	_layout()
	_fill_roads()
	_fill_sidewalks()
	_fill_markings()
	_fill_curbs()
	_fill_damage()
	_set_detail()
	build_ms = float(Time.get_ticks_usec() - started) / 1000.0
	streets_ready.emit()

func _layout() -> void:
	roads.clear()
	var plan := DistrictArchitect11.blueprint(district_id)
	var extent := DistrictArchitect11.half_size(plan) - Vector2(9, 9)
	var axes: Array = DistrictArchitect11.AXES[int(plan.index) - 1]
	var index := int(plan.index)
	for row: float in axes[1]:
		var west := -extent.x
		var east := extent.x
		# Alternate dead ends open a plaza or a pedestrian strip instead of
		# laying asphalt through every block. The complete perimeter still links all streets.
		if absf(row) < 0.8:
			match index:
				3, 7, 10:
					east = float(axes[0][-2]) * extent.x
				5:
					west = float(axes[0][1]) * extent.x
				8, 9:
					if row > 0.0:
						west = float(axes[0][1]) * extent.x
		_add_road(Vector2(west, row * extent.y), Vector2(east, row * extent.y), "h")
	for column: float in axes[0]:
		_add_road(Vector2(column * extent.x, -extent.y), Vector2(column * extent.x, extent.y), "v")
	_center = Vector2.ZERO


func _add_road(start: Vector2, end: Vector2, direction: String) -> void:
	roads.append({"start": start / grid_spacing, "end": end / grid_spacing,
		"dir": direction, "length": start.distance_to(end)})

## Точка на дороге по номеру плитки. Начало дороги переводится из клеток
## сетки в метры (× grid_spacing), иначе улицы строятся вплотную друг к другу.
func road_step_pos(road: Dictionary, step: int) -> Vector3:
	return road_pos_at(road, float(step) * tile_size - (LEGACY_HALF_TILE - tile_size * 0.5))

## Точка на дороге по расстоянию от её начала в метрах.
## Сетка центрируется на нуле: лут (радиус 6..22 м) и точки появления врагов
## (±17 м) рассчитаны от начала координат района, а не от его угла.
func road_pos_at(road: Dictionary, distance_m: float) -> Vector3:
	var dir: Vector2 = (Vector2(road.end) - Vector2(road.start)).normalized()
	var p: Vector2 = Vector2(road.start) * grid_spacing + dir * distance_m - _center
	return Vector3(p.x, 0.01, p.y)

## Половина габарита квартальной сетки — сдвиг, центрирующий район на нуле.
## Считается один раз в _layout(): road_pos_at вызывается на каждую плитку.
func _update_center() -> void:
	var mx := 0.0
	var mz := 0.0
	for r in roads:
		mx = maxf(mx, float(r.end.x) * grid_spacing)
		mz = maxf(mz, float(r.end.y) * grid_spacing)
	_center = Vector2(mx, mz) * 0.5

## The asphalt bounds in district-local XZ, using the same tile origins and lane count as the mesh.
func road_footprints() -> Array[Rect2]:
	var footprints: Array[Rect2] = []
	var lanes := maxi(1, roundi(road_width / tile_size))
	for road: Dictionary in roads:
		var first := road_step_pos(road, 0)
		var length := int(road.length / tile_size) * tile_size
		var along := Rect2(-tile_size * 0.5, -road_width * 0.5, length, lanes * tile_size)
		if road.dir == "v":
			along = Rect2(along.position.y, along.position.x, along.size.y, along.size.x)
		footprints.append(Rect2(Vector2(first.x, first.z) + along.position, along.size))
	return footprints

func _fill_roads() -> void:
	# round, а не int: при road_width 6 м и плитке 4 м усечение давало одну
	# полосу вместо двух, и проезжая часть выходила уже тротуара.
	var lanes: int = maxi(1, int(round(road_width / tile_size)))
	var total := 0
	for r in roads:
		total += int(r.length / tile_size) * lanes
	_road_mm.multimesh.instance_count = total
	var idx := 0
	for r in roads:
		var steps := int(r.length / tile_size)
		var w := lanes
		for s in range(steps):
			var pos: Vector3 = road_step_pos(r, s)
			for wi in range(w):
				var off: float = -road_width * 0.5 + float(wi) * tile_size + tile_size * 0.5
				var t := Transform3D()
				t.origin = pos + (Vector3(0, 0, off) if r.dir == "h" else Vector3(off, 0, 0))
				if r.dir == "v":
					t.basis = t.basis.rotated(Vector3.UP, PI * 0.5)
				_road_mm.multimesh.set_instance_transform(idx, t)
				if s == 0:
					_create_collision(t.origin, r, steps, &"asphalt_dry")
				idx += 1

func _fill_sidewalks() -> void:
	# sidewalk_width (1.5 м) меньше плитки (4 м), поэтому int(1.5/4.0) давал 0
	# и тротуары не строились ни разу. Полоса всегда хотя бы одна.
	var lanes: int = maxi(1, int(round(sidewalk_width / tile_size)))
	var total := 0
	for r in roads:
		total += 2 * int(r.length / tile_size) * lanes
	_sidewalk_mm.multimesh.instance_count = total
	var idx := 0
	for r in roads:
		var steps := int(r.length / tile_size)
		var w := lanes
		for s in range(steps):
			var pos: Vector3 = road_step_pos(r, s)
			for side in [-1, 1]:
				for wi in range(w):
					var off: float = (road_width * 0.5 + sidewalk_width * 0.5 - float(wi) * tile_size) * float(side)
					var t := Transform3D()
					t.basis = Basis.from_scale(Vector3(tile_size,TILE_THICKNESS,sidewalk_width))
					t.origin = pos + (Vector3(0, 0, off) if r.dir == "h" else Vector3(off, 0, 0))
					if r.dir == "v":
						t.basis = t.basis.rotated(Vector3.UP, PI * 0.5)
					if s == 0:
						_create_collision(t.origin, r, steps, &"concrete")
					if _on_crossing(r, s):
						continue
					_sidewalk_mm.multimesh.set_instance_transform(idx, t)
					idx += 1
	_sidewalk_mm.multimesh.visible_instance_count = idx

## Разметка идёт со своим шагом, а не с шагом плитки дороги, и лежит над дорогой на MARKING_LIFT.
func marking_origin(road: Dictionary, step: int) -> Vector3:
	return road_pos_at(road, float(step) * lane_mark_spacing) + Vector3(0.0, MARKING_LIFT, 0.0)

func _fill_markings() -> void:
	var total := 0
	for r in roads:
		total += int(r.length / lane_mark_spacing)
	_marking_mm.multimesh.instance_count = total
	var idx := 0
	for r in roads:
		var count := int(r.length / lane_mark_spacing)
		for s in range(count):
			var t := Transform3D()
			t.origin = marking_origin(r, s)
			if r.dir == "v":
				t.basis = t.basis.rotated(Vector3.UP, PI * 0.5)
			_marking_mm.multimesh.set_instance_transform(idx, t)
			idx += 1

## Whether the tile of step `s` lies on the carriageway of a cross street (one every grid_spacing along a road): the walk and the kerb stop there, so no tile lies flush on the asphalt of the crossing.
func _on_crossing(road: Dictionary, step: int) -> bool:
	var point := road_step_pos(road, step)
	for cross: Dictionary in roads:
		if cross.dir == road.dir:
			continue
		var origin := road_pos_at(cross, 0.0)
		var distance := absf(point.x - origin.x) if road.dir == "h" else absf(point.z - origin.z)
		var along := point.z if road.dir == "h" else point.x
		var cross_end := road_pos_at(cross, cross.length)
		var start := origin.z if road.dir == "h" else origin.x
		var finish := cross_end.z if road.dir == "h" else cross_end.x
		if along >= start - tile_size and along <= finish + tile_size and distance < (road_width + tile_size) * 0.5:
			return true
	return false

## Raised kerbs separate the road from the walk on every block edge; the gaps at crossings read as
## dropped kerbs and keep the old visual road grid from looking like one poured slab.
func _fill_curbs() -> void:
	var xforms: Array[Transform3D] = []
	for r in roads:
		var steps := int(r.length / tile_size)
		for s in range(steps):
			if _on_crossing(r, s):
				continue
			var pos: Vector3 = road_step_pos(r, s)
			for side in [-1.0, 1.0]:
				var off: float = (road_width * 0.5 + 0.11) * side
				var t := Transform3D()
				t.basis = Basis.from_scale(Vector3(tile_size,0.17,0.22))
				t.origin = pos + (Vector3(0.0, 0.115, off) if r.dir == "h" else Vector3(off, 0.115, 0.0))
				if r.dir == "v":
					t.basis = t.basis.rotated(Vector3.UP, PI * 0.5)
				xforms.append(t)
	_curb_mm.multimesh.instance_count = xforms.size()
	for i in xforms.size():
		_curb_mm.multimesh.set_instance_transform(i, xforms[i])

## Dark, shallow patches break the tiling of the asphalt without changing its collision or wetness.
func _fill_damage() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(district_id) + "_road_damage")
	var chance: float = [0.16, 0.26, 0.38][clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2)]
	var xforms: Array[Transform3D] = []
	for r in roads:
		var steps := int(r.length / tile_size)
		for s in range(steps):
			if s % 4 == 0 or rng.randf() >= chance:
				continue
			var pos: Vector3 = road_step_pos(r, s)
			var off: float = rng.randf_range(-road_width * 0.42, road_width * 0.42)
			var t := Transform3D()
			t.origin = pos + (Vector3(0.0, 0.068, off) if r.dir == "h" else Vector3(off, 0.068, 0.0))
			t.basis = Basis(Vector3.UP, rng.randf_range(-0.10, 0.10))
			var decal_width: float = rng.randf_range(0.55, 1.35)
			t.basis = t.basis.scaled(Vector3(decal_width, 1.0, rng.randf_range(0.45, 0.95)))
			if r.dir == "v":
				t.basis = t.basis.rotated(Vector3.UP, PI * 0.5)
			xforms.append(t)
	_damage_mm.multimesh.instance_count = xforms.size()
	for i in xforms.size():
		_damage_mm.multimesh.set_instance_transform(i, xforms[i])

func _ensure_mm() -> void:
	if _road_mm == null:
		_road_mm = MultiMeshInstance3D.new()
		_road_mm.name = "RoadMM"
		add_child(_road_mm)
		_road_mm.add_child(preload("res://scripts/world/street_wetness.gd").new())  # W5: the road reads wet in rain
	if _sidewalk_mm == null:
		_sidewalk_mm = MultiMeshInstance3D.new()
		_sidewalk_mm.name = "SidewalkMM"
		add_child(_sidewalk_mm)
	if _marking_mm == null:
		_marking_mm = MultiMeshInstance3D.new()
		_marking_mm.name = "MarkingMM"
		add_child(_marking_mm)
	if _curb_mm == null:
		_curb_mm = MultiMeshInstance3D.new()
		_curb_mm.name = "CurbMM"
		add_child(_curb_mm)
	if _damage_mm == null:
		_damage_mm = MultiMeshInstance3D.new()
		_damage_mm.name = "RoadDamageMM"
		add_child(_damage_mm)

## One long box per lane strip instead of one body per tile (about 384 bodies per district): `first` is the origin of the
## strip's first tile and the box runs from it along the road over `steps` tiles. The strips share one StreetCollision body
## and are made from build(), deferred exactly as the tile bodies were.
func _create_collision(first: Vector3, road: Dictionary, steps: int, surface: StringName) -> void:
	if _collision == null:
		_collision = StaticBody3D.new()
		_collision.name = "StreetCollision"
		_collision.collision_layer = 1
		_collision.collision_mask = 0
		add_child(_collision)
	var horizontal: bool = road.dir == "h"
	var length: float = float(steps) * tile_size
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(0.4, length), maxf(0.4, TILE_THICKNESS), maxf(0.4, tile_size)) if horizontal else Vector3(maxf(0.4, tile_size), maxf(0.4, TILE_THICKNESS), maxf(0.4, length))
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.set_meta(&"surface", surface)  # what the footsteps sound like (footstep_system.gd)
	shape.position = first + (Vector3.RIGHT if horizontal else Vector3.BACK) * (length - tile_size) * 0.5
	# Keep the thick collider below the rendered road surface.
	shape.position.y += (TILE_THICKNESS - box.size.y) * 0.5
	_collision.add_child(shape)
