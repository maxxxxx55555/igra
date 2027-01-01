class_name DragMarks
extends MultiMeshInstance3D
## The wet smears a dragged hem leaves on the ground: one draw, no light of their own, dry in a few seconds.

const CAPACITY := 40
const LIFE := 9.0

static var _here: DragMarks

var _born := PackedFloat32Array()
var _next := 0
var _clock := 0.0


static func lay(tree: SceneTree, at: Vector3, yaw: float) -> void:
	if tree == null or tree.current_scene == null:
		return
	if not is_instance_valid(_here) or _here.get_parent() != tree.current_scene:
		_here = DragMarks.new()
		tree.current_scene.add_child(_here)
	_here._lay(at, yaw)


func _init() -> void:
	name = "DragMarks"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	var smear := PlaneMesh.new()
	smear.size = Vector2(0.56, 0.46)
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	fade.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	var blot := GradientTexture2D.new()
	blot.width = 32
	blot.height = 32
	blot.fill = GradientTexture2D.FILL_RADIAL
	blot.fill_from = Vector2(0.5, 0.5)
	blot.fill_to = Vector2(1.0, 0.5)
	blot.gradient = fade
	var wet := StandardMaterial3D.new()
	wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wet.vertex_color_use_as_albedo = true
	wet.albedo_texture = blot
	wet.albedo_color = Color(0.030, 0.027, 0.023)
	wet.roughness = 0.20
	material_override = wet
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = smear
	multimesh.instance_count = CAPACITY
	_born.resize(CAPACITY)
	_born.fill(-LIFE)
	for i in CAPACITY:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	set_process(false)


func _lay(at: Vector3, yaw: float) -> void:
	multimesh.set_instance_transform(_next, Transform3D(Basis(Vector3.UP, yaw), at))
	_born[_next] = _clock
	_next = (_next + 1) % CAPACITY
	set_process(true)


func _process(delta: float) -> void:
	_clock += delta
	var wet := false
	for i in CAPACITY:
		var left := 1.0 - (_clock - _born[i]) / LIFE
		if left > -0.1:
			multimesh.set_instance_color(i, Color(1, 1, 1, 0.8 * clampf(left, 0.0, 1.0)))
			wet = true
	set_process(wet)
