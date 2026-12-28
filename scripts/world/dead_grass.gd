extends MultiMeshInstance3D
## The dead grass of the courtyards (the Soviet canon of Session 27): tufts of two crossed quads, one MultiMesh for the whole district (assets/shaders/dead_grass.gdshader draws the blades, swaying
## in the wind and not drawn beyond 38 m). The graphics tier decides how many tufts of every courtyard are shown, so a change of the setting shows or hides them without a rebuild;
## Motion Comfort and Reduce UI Motion hold the blades still, as they do the canopies of the street trees.

const _SHADER := preload("res://assets/shaders/dead_grass.gdshader")
## Tufts of a courtyard shown at the Low, Medium and High tier.
const PER_COURTYARD: Array[int] = [0, 8, 16]
## The courtyards are the cells of the grid between the streets: 16 m apart, 10 m across, and 1.5 m of sidewalk all round.
const CELL_STEP: float = 16.0
const CELL_REACH: float = 3.4
const SWAY_M: float = 0.08

@export var district_id: StringName = &""
var keepouts: Array[Rect2] = []
var _mat: ShaderMaterial = null
# Sixteen is the original courtyard budget. Broader, clustered tufts give
# suburbs denser verges without increasing its triangle count.
const COVER := {
	&"suburbs": 16, &"residential": 6, &"park": 24, &"school": 7,
	&"hospital": 4, &"gas_station": 3, &"police": 1, &"warehouses": 4,
	&"industrial": 2, &"substation": 1, &"power_station": 1,
}
var _cover := 16

func _ready() -> void:
	name = "DeadGrass"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("dead_grass_" + String(district_id))
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _tuft_mesh()
	var tufts: Array[Transform3D] = []
	# round and round the courtyards, so that the first N tufts of the multimesh are the first N / 9 of every one
	_cover = COVER.get(district_id, 16)
	var lush := district_id in [&"park", &"suburbs"]
	for i in 9 * _cover:
		var cell: int = i % 9
		var at := Vector3((cell % 3 - 1) * CELL_STEP + rng.randf_range(-CELL_REACH, CELL_REACH), 0.0, (cell / 3 - 1) * CELL_STEP + rng.randf_range(-CELL_REACH, CELL_REACH))
		var width: float = rng.randf_range(0.8, 1.4)
		var height := rng.randf_range(0.22, 0.46)
		if lush:
			var edge := -1.0 if (cell + i / 9) % 2 == 0 else 1.0
			var centre := float(cell / 3 - 1) * CELL_STEP
			at.z = centre + edge * 2.45 + (at.z - centre) * 0.27
			width *= 1.26
			height *= 1.22
		else:
			width *= 0.71
			height *= 0.76
		var tuft_basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(width, height, width))
		var blocked := false
		for lot: Rect2 in keepouts:
			if lot.has_point(Vector2(at.x, at.z)):
				blocked = true
				break
		if not blocked:
			tufts.append(Transform3D(tuft_basis, at))
	multimesh.instance_count = tufts.size()
	for i in tufts.size():
		multimesh.set_instance_transform(i, tufts[i])
	_mat = ShaderMaterial.new()
	_mat.shader = _SHADER
	material_override = _mat
	_apply_tier()
	_apply_sway()
	if not EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.connect(_on_setting_changed)

func _exit_tree() -> void:
	if EventBus != null and EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)

## Cycle 53: 3 fanned curved planes at 60 deg tilted slightly outward (eliminates sharp '+' X-quad look when looking straight down).
static func _tuft_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for k in 3:
		var ang := float(k) * PI / 3.0
		var across := Vector3(cos(ang), 0.0, sin(ang))
		var bow := Vector3(-sin(ang), 0.0, cos(ang)) * 0.16
		var first: int = verts.size()
		verts.append_array(PackedVector3Array([
			-across * 0.50, across * 0.50,
			across * 0.42 + Vector3.UP * 0.52 + bow * 0.4, -across * 0.42 + Vector3.UP * 0.52 + bow * 0.4,
			across * 0.34 + Vector3.UP + bow, -across * 0.34 + Vector3.UP + bow,
		]))
		uvs.append_array(PackedVector2Array([
			Vector2(0.0, 1.0), Vector2(1.0, 1.0),
			Vector2(1.0, 0.48), Vector2(0.0, 0.48),
			Vector2(1.0, 0.0), Vector2(0.0, 0.0),
		]))
		for _n in 6:
			normals.append(Vector3.UP)
		indices.append_array(PackedInt32Array([
			first, first + 1, first + 2, first, first + 2, first + 3,
			first + 3, first + 2, first + 4, first + 3, first + 4, first + 5,
		]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _apply_tier() -> void:
	var tier: int = clampi(int(SettingsManager.get_setting("graphics_tier", 2)), 0, PER_COURTYARD.size() - 1)
	multimesh.visible_instance_count = mini(multimesh.instance_count, 9 * PER_COURTYARD[tier] * _cover / PER_COURTYARD[-1])
	visible = tier > 0

func _apply_sway() -> void:
	var calm: bool = bool(SettingsManager.get_setting("reduce_camera_motion", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false))
	_mat.set_shader_parameter("sway", 0.0 if calm else SWAY_M)

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "graphics_tier":
		_apply_tier()
	elif key == "reduce_camera_motion" or key == "reduce_ui_motion":
		_apply_sway()
