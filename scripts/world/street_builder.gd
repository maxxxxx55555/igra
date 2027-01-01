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
var kerb_spans: Array[Rect2] = []
var kerb_top := 0.21
static var _pavement: ArrayMesh
static var _shared_damage_mesh: PlaneMesh
static var _shared_damage_mat: ShaderMaterial
static var _shared_paving_mats: Dictionary = {}

## WAVE 6 P4: registers the item that fuels scripts/generator.gd
## (gas_station.tscn's GasGenerator instance) - previously no constant
## existed anywhere naming the real fuel item at all.
const GENERATOR_FUEL: StringName = &"gas_canister"

const _PBR := preload("res://scripts/art/pbr_sets.gd")
## DistrictPreloader asks for the neighbouring streets' high-cost albedos.
const _TEX_ASPHALT := _PBR.ROOT + "wet_asphalt_albedo.webp"
const _TEX_CONCRETE := _PBR.ROOT + "soviet_panel_albedo.webp"
## Fallback for packages without a complete seamless set.
const W2_ASPHALT_ALBEDO := "res://assets/textures/wave2/wet_asphalt_albedo.png"
const W2_ASPHALT_NORMAL := "res://assets/textures/wave2/wet_asphalt_normal.png"
const _DAMAGE_DECAL := preload("res://assets/shaders/road_damage_decal.gdshader")
const _ROAD := preload("res://assets/shaders/soviet_road.gdshader")
const _GRIT := preload("res://assets/textures/pbr/detail_asphalt_grit_normal.webp")
const _CANON_PUDDLE_MASK := "res://assets/textures/menu_canon_pbr/menu_asphalt_puddle_mask.webp"
const _V2_PUDDLE_MASK := "res://assets/textures/visual_v2/asphalt_puddle_mask_v2.webp"
## A lane dash: 1.2 m of paint every 2 m (lane_mark_spacing), 16 cm wide.
const MARK_LENGTH: float = 1.2
const MARK_WIDTH: float = 0.16

# District finishes use existing opaque materials. Only their compile-time
# layout and build-time uniforms change; the road survey stays authoritative.
enum Finish { ASPHALT, WALK, KERB, GRAIN, PAINT, STRIPES }
enum Stripes { WORN, ALLEY, PATH, SCHOOL, WARD, FORECOURT, CIVIC, LOADING, WORKS, SERVICE, TURBINE }
# GRAIN: dry roughness floor, puddle roughness, world-space puddle frequency.
const FINISHES := {
	&"suburbs": [Color("#515957"), Color("#353931"), Color("#49483d"), Vector3(0.94, 0.21, 0.044), Vector3(0.074, 0.076, 0.066), Stripes.WORN],
	&"residential": [Color("#4b535e"), Color("#343b40"), Color("#707275"), Vector3(0.90, 0.17, 0.066), Vector3(0.065, 0.071, 0.077), Stripes.ALLEY],
	&"park": [Color("#59513e"), Color("#383e2e"), Color("#414735"), Vector3(0.96, 0.29, 0.095), Vector3.ZERO, Stripes.PATH],
	&"school": [Color("#525963"), Color("#41413b"), Color("#81775d"), Vector3(0.92, 0.22, 0.061), Vector3(0.14, 0.125, 0.084), Stripes.SCHOOL],
	&"hospital": [Color("#626970"), Color("#444a4d"), Color("#797e7c"), Vector3(0.87, 0.17, 0.052), Vector3(0.13, 0.14, 0.137), Stripes.WARD],
	&"gas_station": [Color("#615a50"), Color("#44413c"), Color("#8b7446"), Vector3(0.82, 0.15, 0.097), Vector3(0.19, 0.143, 0.068), Stripes.FORECOURT],
	&"police": [Color("#555f6c"), Color("#353e46"), Color("#707987"), Vector3(0.88, 0.19, 0.058), Vector3(0.10, 0.118, 0.134), Stripes.CIVIC],
	&"warehouses": [Color("#817b69"), Color("#45443c"), Color("#806c43"), Vector3(0.95, 0.25, 0.035), Vector3(0.12, 0.101, 0.069), Stripes.LOADING],
	&"industrial": [Color("#706960"), Color("#443f3a"), Color("#936d40"), Vector3(0.94, 0.24, 0.038), Vector3(0.155, 0.109, 0.061), Stripes.WORKS],
	&"substation": [Color("#727875"), Color("#404641"), Color("#897d50"), Vector3(0.92, 0.20, 0.032), Vector3(0.14, 0.132, 0.082), Stripes.SERVICE],
	&"power_station": [Color("#797c80"), Color("#46484b"), Color("#947c4d"), Vector3(0.93, 0.23, 0.028), Vector3(0.157, 0.132, 0.083), Stripes.TURBINE],
}
var _finish: Array = FINISHES[&"suburbs"]

func _ready() -> void:
	add_to_group(&"street_builder")  # Cartography uses this grid as the district-local origin
	_finish = FINISHES.get(district_id, FINISHES[&"suburbs"])
	if district_id in [&"suburbs", &"park"]:
		road_width = 4.0
		sidewalk_width = 1.5 if district_id == &"suburbs" else 2.0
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
	var walk: Mesh
	if district_id == &"park":
		walk = BoxMesh.new()
	else:
		walk = _pavement_mesh()
	_init_mm(_sidewalk_mm, walk)
	_sidewalk_mm.material_override = _paving(_finish[Finish.WALK], 0.085)
	if district_id == &"park":
		_sidewalk_mm.visible = false
	_sidewalk_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_init_mm(_marking_mm,  _make_marking_mesh())
	_init_mm(_curb_mm, _pavement_mesh())
	_curb_mm.material_override = _paving(_finish[Finish.KERB], 0.15)
	_curb_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_init_mm(_damage_mm,   _make_damage_mesh())
	_set_detail()
	EventBus.settings_changed.connect(_set_detail)
	call_deferred("build")

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_set_detail):
		EventBus.settings_changed.disconnect(_set_detail)

## A cast slab has one crown, four chamfers and four vertical skirts. The
## buried base and internal faces never contribute to the flashlight silhouette.
static func _pavement_mesh() -> ArrayMesh:
	if _pavement != null:
		return _pavement
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim := [Vector2(-0.50, -0.50), Vector2(0.50, -0.50), Vector2(0.50, 0.50), Vector2(-0.50, 0.50)]
	var top := PackedVector3Array()
	for i in 4:
		var a: Vector2 = rim[i]
		var b: Vector2 = rim[(i + 1) % 4]
		var lo := Vector3(a.x, -0.50, a.y)
		var hi := Vector3(b.x, -0.50, b.y)
		var lip := Vector3(a.x, 0.32, a.y)
		var edge := Vector3(b.x, 0.32, b.y)
		var cap := Vector3(a.x * 0.987, 0.50, a.y * 0.987)
		var end := Vector3(b.x * 0.987, 0.50, b.y * 0.987)
		_slab_quad(st, lo, hi, edge, lip)
		_slab_quad(st, lip, edge, end, cap)
		top.append(cap)
	_slab_quad(st, top[0], top[1], top[2], top[3])
	st.index()
	st.generate_tangents()
	_pavement = st.commit()
	return _pavement

static func _slab_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var corners := [a, b, c, a, c, d]
	var uv := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]
	for i in 6:
		st.set_color(Color.WHITE)
		st.set_normal(normal)
		st.set_uv(uv[i])
		st.add_vertex(corners[i])


func _make_road_mesh() -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(tile_size, TILE_THICKNESS, tile_size)
	m.material = _asphalt()
	return m


func _make_marking_mesh() -> PlaneMesh:
	var m := PlaneMesh.new()
	m.size = Vector2(MARK_LENGTH, MARK_WIDTH)
	m.center_offset = Vector3.UP * (TILE_THICKNESS * 0.5)
	# A pale beige dash read as a plastic block in the wet street; weathered
	# grey road paint keeps the marking legible without catching the lamp.
	var paint := ShaderMaterial.new()
	paint.shader = _ROAD
	paint.set_shader_parameter(&"paint", 1.0)
	# The table holds the paint of a dry, unlit street. Wet, it is a third as bright as a new line, and leads down the road.
	var pigment: Vector3 = _finish[Finish.PAINT]
	paint.set_shader_parameter(&"tint", pigment * 1.40 + Vector3(0.185, 0.192, 0.190))
	_surfaces.append(paint)
	m.material = paint
	return m


func _make_damage_mesh() -> PlaneMesh:
	if _shared_damage_mesh == null:
		_shared_damage_mat = ShaderMaterial.new()
		_shared_damage_mat.shader = _DAMAGE_DECAL
		_shared_damage_mesh = PlaneMesh.new()
		_shared_damage_mesh.size = Vector2(2.2, 0.9)
		_shared_damage_mesh.material = _shared_damage_mat
	return _shared_damage_mesh

## A sealed slab and its kerb are porous concrete, not the district's water film.
func _paving(tint: Color, height: float) -> ShaderMaterial:
	var tone := clampf(inverse_lerp(0.18, 0.49, tint.get_luminance()), 0.0, 1.0)
	var raised := height > 0.1
	var key := "%d|%d" % [roundi(tone * 1000.0), 1 if raised else 0]
	var mat := _shared_paving_mats.get(key) as ShaderMaterial
	if mat == null:
		mat = ShaderMaterial.new()
		mat.shader = _ROAD
		mat.set_shader_parameter(&"surface", 1.0)
		mat.set_shader_parameter(&"tex", preload("res://assets/textures/pbr/cracked_concrete_albedo.webp"))
		mat.set_shader_parameter(&"normal_tex", preload("res://assets/textures/pbr/cracked_concrete_normal.webp"))
		# Wet concrete, not charcoal: a flag throws back a twentieth of the light and the moon can find the edge of a walk.
		# Keep individual districts and raised kerbs distinct inside that narrow range of greys.
		mat.set_shader_parameter(&"paving_tint", Color("#373c40").lerp(Color("#4c5256"), tone))
		mat.set_shader_parameter(&"concrete_roughness", 0.88 if raised else 0.85)
		mat.set_shader_parameter(&"concrete_specular", 0.16 if raised else 0.14)
		mat.set_shader_parameter(&"limewash", 0.50 if raised else 0.0)
		_shared_paving_mats[key] = mat
	_surfaces.append(mat)
	return mat


## The table names the hue of a district's asphalt and how it stands to the others. The scan it multiplies has a mean of 0.27, so
## the pigment is lifted to a worn, wet road: 0.18 in the suburbs, 0.22 on the concrete yards of the power sites.
static func _wet_pigment(finish: Color) -> Color:
	var tone := clampf(inverse_lerp(0.33, 0.50, finish.get_luminance()), 0.0, 1.0)
	var lift := lerpf(0.68, 0.82, tone) / maxf(finish.get_luminance(), 0.05)
	# Wet tar is a cold grey under every lamp; the district keeps half of its own hue.
	var cold := Color(0.95, 1.0, 1.07) * lerpf(0.68, 0.82, tone)
	return Color(finish.r * lift, finish.g * lift, finish.b * lift).lerp(cold, 0.5)


func _asphalt() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	var low := int(SettingsManager.get_setting("graphics_tier", 2)) <= 0
	mat.shader = _ROAD
	mat.set_shader_parameter(&"district_road", true)
	# PERF-P2-06: Branch Park ground BEFORE loading asphalt textures.
	if district_id == &"park":
		mat.set_shader_parameter(&"albedo_tex", preload("res://assets/textures/pbr/dead_grass_albedo.webp"))
		mat.set_shader_parameter(&"normal_tex", preload("res://assets/textures/pbr/dead_grass_normal.webp"))
		mat.set_shader_parameter(&"puddle_mask_tex", load(_V2_PUDDLE_MASK if low else _CANON_PUDDLE_MASK))
		mat.set_shader_parameter(&"tint_color", Color(1.0, 0.90, 0.74))
		mat.set_shader_parameter(&"normal_strength", 0.70)
		mat.set_shader_parameter(&"wetness", 0.42)
		var grain_p: Vector3 = _finish[Finish.GRAIN]
		mat.set_shader_parameter(&"puddle_roughness", clampf(grain_p.y, 0.18, 0.22))
		mat.set_shader_parameter(&"dry_roughness_floor", clampf(grain_p.x - 0.10, 0.68, 0.86))
		mat.set_shader_parameter(&"world_puddle_scale", grain_p.z)
		_surfaces.append(mat)
		return mat
	# W12: Unmistakable thematic ground/road PBR materials per district.
	if district_id in [&"warehouses", &"industrial", &"power_station", &"hospital"]:
		mat.set_shader_parameter(&"albedo_tex", preload("res://assets/textures/pbr/concrete_slabs_albedo.webp"))
		mat.set_shader_parameter(&"normal_tex", preload("res://assets/textures/pbr/concrete_slabs_normal.webp"))
		mat.set_shader_parameter(&"puddle_mask_tex", load(_V2_PUDDLE_MASK if low else _CANON_PUDDLE_MASK))
		var g_tint := Color(0.84, 0.90, 0.88) if district_id == &"hospital" else (Color(0.68, 0.65, 0.60) if district_id == &"industrial" else Color(0.76, 0.74, 0.70))
		mat.set_shader_parameter(&"tint_color", g_tint)
		mat.set_shader_parameter(&"normal_strength", 0.76)
		mat.set_shader_parameter(&"wetness", 0.52 if low else 0.68)
		var grain_c: Vector3 = _finish[Finish.GRAIN]
		mat.set_shader_parameter(&"puddle_roughness", clampf(grain_c.y, 0.18, 0.24))
		mat.set_shader_parameter(&"dry_roughness_floor", clampf(grain_c.x - 0.10, 0.68, 0.86))
		mat.set_shader_parameter(&"world_puddle_scale", grain_c.z)
		_surfaces.append(mat)
		return mat
	if district_id == &"substation":
		mat.set_shader_parameter(&"albedo_tex", preload("res://assets/textures/pbr/ballast_gravel_albedo.webp"))
		mat.set_shader_parameter(&"normal_tex", preload("res://assets/textures/pbr/ballast_gravel_normal.webp"))
		mat.set_shader_parameter(&"puddle_mask_tex", load(_V2_PUDDLE_MASK if low else _CANON_PUDDLE_MASK))
		mat.set_shader_parameter(&"tint_color", Color(0.76, 0.79, 0.82))
		mat.set_shader_parameter(&"normal_strength", 0.88)
		mat.set_shader_parameter(&"wetness", 0.36 if low else 0.48)
		var grain_b: Vector3 = _finish[Finish.GRAIN]
		mat.set_shader_parameter(&"puddle_roughness", 0.26)
		mat.set_shader_parameter(&"dry_roughness_floor", 0.86)
		mat.set_shader_parameter(&"world_puddle_scale", grain_b.z)
		_surfaces.append(mat)
		return mat
	var seamless := _PBR.asphalt(mat)
	if not seamless:
		mat.set_shader_parameter(&"albedo_tex", load(W2_ASPHALT_ALBEDO))
		mat.set_shader_parameter(&"normal_tex", load(W2_ASPHALT_NORMAL))
	mat.set_shader_parameter(&"puddle_mask_tex", load(_V2_PUDDLE_MASK if low else _CANON_PUDDLE_MASK))
	mat.set_shader_parameter(&"wetness", 0.62 if low else 0.78)
	var grain: Vector3 = _finish[Finish.GRAIN]
	mat.set_shader_parameter(&"puddle_roughness", clampf(grain.y, 0.18, 0.22))
	mat.set_shader_parameter(&"dry_roughness_floor", clampf(grain.x - 0.10, 0.68, 0.86))
	mat.set_shader_parameter(&"normal_strength", 0.74 if seamless else 0.58)
	var asphalt: Color = _finish[Finish.ASPHALT]
	mat.set_shader_parameter(&"tint_color", _wet_pigment(asphalt))
	# Road wetness now binds the same single opaque surface even on Low.
	mat.set_shader_parameter(&"world_puddle_scale", grain.z)
	_surfaces.append(mat)
	return mat


func _set_detail(key: String = "graphics_tier", _value: Variant = null) -> void:
	if key == "graphics_tier":
		var detail := float(clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, 2))
		for mat: ShaderMaterial in _surfaces:
			mat.set_shader_parameter("detail", detail)
			mat.set_shader_parameter(&"detail_normal", _GRIT)
		if _damage_mm != null:
			_damage_mm.visible = detail >= 2.0 and district_id != &"park"

func _init_mm(mm: MultiMeshInstance3D, mesh: Mesh) -> void:
	mm.multimesh = MultiMesh.new()
	mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mm.multimesh.mesh = mesh

func build() -> void:
	var started: int = Time.get_ticks_usec()
	_layout()
	_carriageways = road_footprints()
	_fill_roads()
	_fill_sidewalks()
	_fill_markings()
	_fill_curbs()
	_fill_damage()
	_set_detail()
	build_ms = float(Time.get_ticks_usec() - started) / 1000.0
	streets_ready.emit()
	# Props builds the skyline in a sibling's deferred build. Run once after
	# both builders, without polling or holding a dead district via a signal.
	_bind_facade.call_deferred()


func _bind_facade() -> void:
	if is_inside_tree():
		_PBR.facade(get_node_or_null(^"../Props/Skyline/Blocks") as MultiMeshInstance3D, district_id)

func _layout() -> void:
	roads.clear()
	var plan := DistrictArchitect11.blueprint(district_id)
	var extent := DistrictArchitect11.half_size(plan) - Vector2(9, 9)
	var axes: Array = DistrictArchitect11.AXES[int(plan.index) - 1]
	for side: float in [-1.0, 1.0]:
		_add_road(Vector2(-extent.x, side * extent.y), Vector2(extent.x, side * extent.y), "h")
		_add_road(Vector2(side * extent.x, -extent.y), Vector2(side * extent.x, extent.y), "v")
	for run: Vector3 in axes[0]:
		_add_road(Vector2(run.y, run.x), Vector2(run.z, run.x), "h")
	for run: Vector3 in axes[1]:
		_add_road(Vector2(run.x, run.y), Vector2(run.x, run.z), "v")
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

# The 235 mm iron foot clears the outer edge of the sidewalk by 15 mm. Reject the whole
# crossing, including the perpendicular walk, even on a short T-junction.
const FOOT_RADIUS := 0.235
const POST_INSET := 0.25
var _carriageways: Array[Rect2] = []

func curb_site(road: Dictionary, centre: Vector3, outward: Vector3) -> Vector3:
	var at := centre + outward * (road_width * 0.5 + sidewalk_width + POST_INSET)
	var point := Vector2(at.x, at.z)
	var axis := Vector2.RIGHT if road.dir == "h" else Vector2.DOWN
	var index := roads.find(road)
	if index < 0 or _carriageways.is_empty():
		return Vector3.INF
	var strip := _carriageways[index]
	if absf((point - strip.get_center()).dot(axis)) > strip.size.dot(axis) * 0.5 - FOOT_RADIUS:
		return Vector3.INF
	for i in _carriageways.size():
		if i == index:
			continue
		if _carriageways[i].grow(sidewalk_width + FOOT_RADIUS).has_point(point):
			return Vector3.INF
	return at


# Only visual tiles part at the sealed yard joints; physics and survey stay whole.
func _joint_pitch() -> int:
	match district_id:
		&"warehouses": return 4
		&"industrial": return 3
		&"substation": return 5
		&"power_station": return 6
	return 0

# The park's walking line wanders within the graded shoulder. Both the local
# centre and the width vary continuously, so consecutive quads share an edge.
func _park_path() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var index := 0
	for road in roads:
		var h: bool = road.dir == "h"
		var steps := int(road.length / tile_size)
		var across := Vector3.BACK if h else Vector3.RIGHT
		var along := Vector3.RIGHT if h else Vector3.BACK
		var first := road_step_pos(road, 0)
		for lane in 2:
			_create_collision(first + across * (-1.0 + 2.0 * lane), road, steps, &"gravel")
		var previous := PackedVector3Array()
		for n in range(steps + 1):
			var d := float(n) * tile_size
			var wave := sin(d * 0.103 + index * 1.73) + 0.32 * sin(d * 0.21 - index)
			var width := 1.37 + 0.20 * sin(d * 0.17 + index) + 0.08 * cos(d * 0.74)
			var centre := first + along * (d - tile_size * 0.5) + across * (wave * 0.86)
			centre.y = 0.060 + (0.002 if h else 0.0)
			var edge := PackedVector3Array([centre - across * width, centre + across * width])
			if not previous.is_empty():
				var corners := PackedVector3Array([previous[0], previous[1], edge[0], edge[1]])
				var order := [0, 2, 1, 2, 3, 1] if h else [0, 1, 2, 2, 1, 3]
				for i: int in order:
					var point := corners[i]
					st.set_normal(Vector3.UP)
					st.set_uv(Vector2(point.x, point.z))
					st.add_vertex(point)
			previous = edge
		index += 1
	st.index()
	st.generate_tangents()
	var gravel := st.commit()
	gravel.surface_set_material(0, _road_mm.multimesh.mesh.surface_get_material(0))
	_road_mm.multimesh.mesh = gravel
	_road_mm.multimesh.instance_count = 1
	_road_mm.multimesh.set_instance_transform(0, Transform3D.IDENTITY)

func _fill_roads() -> void:
	if district_id == &"park":
		_park_path()
		return
	# round, а не int: при road_width 6 м и плитке 4 м усечение давало одну
	# полосу вместо двух, и проезжая часть выходила уже тротуара.
	var lanes: int = maxi(1, int(round(road_width / tile_size)))
	var total := 0
	for r in roads:
		total += int(r.length / tile_size) * lanes
	var pitch := _joint_pitch()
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
				if s == 0:
					_create_collision(t.origin, r, steps, &"asphalt_dry")
				if district_id == &"suburbs" and w > 1 and (wi == 0 or wi == w - 1):
					var across := Vector3.BACK if r.dir == "h" else Vector3.RIGHT
					t.origin += across * (0.13 if wi == 0 else -0.13)
					t.basis = t.basis.scaled_local(Vector3(1, 1, 1.0 - 0.26 / tile_size))
				elif pitch > 0:
					var left := 0.027 if s > 0 and s % pitch == 0 else 0.0
					var right := 0.027 if s + 1 < steps and (s + 1) % pitch == 0 else 0.0
					t.basis = t.basis.scaled_local(Vector3(1.0 - (left + right) / tile_size, 1, 1))
					t.origin += (Vector3.RIGHT if r.dir == "h" else Vector3.BACK) * ((left - right) * 0.5)
				_road_mm.multimesh.set_instance_transform(idx, t)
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
						_create_collision(t.origin, r, steps, &"grass" if district_id == &"park" else &"concrete")
					if _on_crossing(r, s):
						continue
					if district_id == &"suburbs":
						t.origin -= (Vector3.BACK if r.dir == "h" else Vector3.RIGHT) * float(side) * 0.13
						t.basis = t.basis.scaled_local(Vector3(1, 1, 1.0 + 0.26 / sidewalk_width))
					_sidewalk_mm.multimesh.set_instance_transform(idx, t)
					idx += 1
	_sidewalk_mm.multimesh.visible_instance_count = idx

## Разметка идёт со своим шагом, а не с шагом плитки дороги, и лежит над дорогой на MARKING_LIFT.
func marking_origin(road: Dictionary, step: int) -> Vector3:
	return road_pos_at(road, float(step) * lane_mark_spacing) + Vector3(0.0, MARKING_LIFT, 0.0)

func _fill_markings() -> void:
	var style: int = _finish[Finish.STRIPES]
	var paint: Array[Transform3D] = []
	if style != Stripes.PATH:
		for r: Dictionary in roads:
			if style == Stripes.WORN and r.length < 0.78 * DistrictArchitect11.blueprint(district_id).width_m:
				continue
			var count := int(r.length / lane_mark_spacing)
			var axis := Basis(Vector3.UP, PI * 0.5) if r.dir == "v" else Basis.IDENTITY
			for step in count:
				# W15: Never emit lane/forecourt/service markings inside intersections (0 perpendicular overlaps,
				# removes visible D5 white plus & D6 amber crosses).
				var tile := roundi(float(step) * lane_mark_spacing / tile_size)
				if _on_crossing(r, tile):
					continue
				var pair := false
				var verge := 0.0
				var size := Vector3.ONE
				match style:
					Stripes.WORN, Stripes.ALLEY:
						if step % (3 if style == Stripes.ALLEY else 2) != 0:
							continue
						size.x = 0.68 if style == Stripes.WORN else 0.84
					Stripes.SCHOOL, Stripes.WARD, Stripes.CIVIC:
						# Stop stripe placed just before a crossing approach, never across both intersecting roads.
						var ahead := _on_crossing(r, tile + 1)
						if ahead:
							size = Vector3(0.32, 1.0, minf(road_width - 1.2, 4.4))
						elif step % (4 if style == Stripes.WARD else 3) != 0:
							continue
					Stripes.FORECOURT:
						if step % 3 != 0:
							continue
						pair = true
						verge = road_width * 0.34
						size = Vector3(1.15, 1.0, 0.24)
					_:
						# A concrete service lane: edge ticks instead of centre paint.
						var interval := 2 if style in [Stripes.LOADING, Stripes.TURBINE] else 3
						if step % interval != 0:
							continue
						pair = style in [Stripes.SERVICE, Stripes.TURBINE]
						verge = road_width * (0.39 if style == Stripes.WORKS else 0.42)
						size = Vector3(0.72 if style == Stripes.LOADING else 1.18, 1.0, 0.28)
				var origin := marking_origin(r, step)
				var frame := axis * Basis.from_scale(size)
				# Extra guard: skip any stripe whose footprint intrudes on a perpendicular crossing band.
				var half_ext := Vector2(size.x * 0.5, size.z * 0.5) if r.dir == "h" else Vector2(size.z * 0.5, size.x * 0.5)
				var skip_cross := false
				for cross: Dictionary in roads:
					if cross.dir == r.dir:
						continue
					var co := road_pos_at(cross, 0.0)
					var dist_c := absf(origin.x - co.x) if r.dir == "h" else absf(origin.z - co.z)
					var pad_c := half_ext.x if r.dir == "h" else half_ext.y
					if dist_c < road_width * 0.5 + pad_c + 0.35:
						skip_cross = true
						break
				if skip_cross:
					continue
				paint.append(Transform3D(frame, origin + axis.z * verge))
				if pair:
					paint.append(Transform3D(frame, origin - axis.z * verge))
	# Stencilled kerb crowns use the existing weathered marking batch.
	var pitch := _joint_pitch()
	if pitch > 0 or style == Stripes.FORECOURT:
		for r: Dictionary in roads:
			var axis := Basis(Vector3.UP, PI * 0.5) if r.dir == "v" else Basis.IDENTITY
			for step in range(0, int(r.length / tile_size), maxi(2, pitch - 1)):
				if _on_crossing(r, step):
					continue
				var at := road_step_pos(r, step)
				at.y = 0.214 - TILE_THICKNESS * 0.5
				for side: float in [-1.0, 1.0]:
					var band := axis * Basis.from_scale(Vector3(0.62, 1, 1.05))
					paint.append(Transform3D(band, at + axis.z * (road_width * 0.5 + 0.17) * side))
	_marking_mm.multimesh.instance_count = paint.size()
	for i in paint.size():
		_marking_mm.multimesh.set_instance_transform(i, paint[i])
	_marking_mm.set_meta(&"spots", paint)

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
	kerb_spans.clear()
	var style: int = _finish[Finish.STRIPES]
	kerb_top = 0.125 if style == Stripes.WORN else 0.21
	var width := 0.22
	match style:
		Stripes.PATH:
			# Gravel and the moss shoulder meet at grade.
			_curb_mm.multimesh.instance_count = 0
			return
		Stripes.FORECOURT: width = 0.38
		Stripes.LOADING, Stripes.WORKS, Stripes.SERVICE, Stripes.TURBINE: width = 0.34
	var rise := kerb_top - 0.035
	for r: Dictionary in roads:
		var steps := int(r.length / tile_size)
		var axis := Basis(Vector3.UP, PI * 0.5) if r.dir == "v" else Basis.IDENTITY
		var across := Vector3.BACK if r.dir == "h" else Vector3.RIGHT
		for step in steps:
			if _on_crossing(r, step):
				continue
			var pos := road_step_pos(r, step)
			for side: float in [-1.0, 1.0]:
				var along := tile_size
				var inset := 0.0
				if style == Stripes.WORN:
					var beat := posmod(step * 13 + (7 if side < 0.0 else 0) + steps, 11)
					if beat == 4:
						continue
					along *= 0.64 + beat * 0.03
					inset = -0.26 + 0.015 * (beat % 3)
				var off := road_width * 0.5 + width * 0.5 + inset
				var base := pos + across * side * off
				base.y = kerb_top - rise * 0.5
				var span := Vector2(along, width) if r.dir == "h" else Vector2(width, along)
				kerb_spans.append(Rect2(Vector2(base.x, base.z) - span * 0.5, span))
				xforms.append(Transform3D(axis * Basis.from_scale(Vector3(along, rise, width)), base))
	if DisplayServer.get_name() == "headless":
		# Dummy rendering drops the transforms of these non-colliding kerbs.
		_curb_mm.set_meta(&"spots", xforms)
	_curb_mm.multimesh.instance_count = xforms.size()
	for i in xforms.size():
		_curb_mm.multimesh.set_instance_transform(i, xforms[i])
	# P1-A3-05: Emit matching concrete curb colliders aligned to exact rendered kerb_top.
	if _collision == null:
		_collision = StaticBody3D.new()
		_collision.name = "StreetCollision"
		_collision.collision_layer = 1
		_collision.collision_mask = 0
		add_child(_collision)
	for old in _collision.get_children():
		if old.has_meta(&"tls_curb_col"):
			old.free()
	for i in xforms.size():
		var xf := xforms[i]
		var sz := xf.basis.get_scale().abs()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(0.12, sz.x), maxf(0.06, rise), maxf(0.12, sz.z))
		var cs := CollisionShape3D.new()
		cs.shape = box
		cs.position = Vector3(xf.origin.x, kerb_top - box.size.y * 0.5, xf.origin.z)
		cs.basis = xf.basis.orthonormalized()
		cs.set_meta(&"surface", &"concrete")
		cs.set_meta(&"tls_curb_col", true)
		_collision.add_child(cs)

## Dark, shallow patches break the tiling of the asphalt without changing its collision or wetness.
func _fill_damage() -> void:
	if district_id == &"park":
		_damage_mm.multimesh.instance_count = 0
		return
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
			# Two thin blacks laid over each other show both outlines: a street is patched beside an old patch, not on top of it.
			if not xforms.any(func(old: Transform3D) -> bool: return old.origin.distance_squared_to(t.origin) < 2.6 * 2.6):
				xforms.append(t)
	_damage_mm.multimesh.instance_count = xforms.size()
	for i in xforms.size():
		_damage_mm.multimesh.set_instance_transform(i, xforms[i])
	_damage_mm.set_meta(&"spots", xforms)

## The wells are placed after the street. Old tar laid across one shows on its lid as a film and hangs in the air over an open shaft.
func clear_damage(well: Vector3) -> void:
	for layer: MultiMeshInstance3D in [_damage_mm, _marking_mm]:
		if layer == null or layer.multimesh == null or layer.multimesh.mesh == null:
			continue
		var lies := layer.multimesh.mesh.get_aabb()
		var spots: Array = layer.get_meta(&"spots", [])
		spots = spots.filter(func(pose: Transform3D) -> bool: return not (pose * lies).grow(0.5).has_point(well))
		layer.set_meta(&"spots", spots)
		layer.multimesh.instance_count = spots.size()
		for i in spots.size():
			layer.multimesh.set_instance_transform(i, spots[i])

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
