extends MultiMeshInstance3D
## One draw for the whole volley. Camera-facing ribbons use only cosmetic
## endpoints from the existing query, never another ray or a Light3D.

const CAPACITY := 10
const LIFE := 0.045

var _life := PackedFloat32Array()
var _tints := PackedColorArray()
var _stored: Array[Transform3D] = []
var _active := 0
var _next := 0


func _ready() -> void:
	name = "TracerStreaks"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_life.resize(CAPACITY)
	_tints.resize(CAPACITY)
	_stored.resize(CAPACITY)
	var strip := SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	# Short soft tail, hot filament, taper to a pin. Local +Y is the ray.
	for knot: Vector3 in [Vector3(0.0, 0.12, 0.0), Vector3(0.09, 0.50, 0.95),
			Vector3(0.48, 0.76, 0.74), Vector3(1.0, 0.15, 0.0)]:
		strip.set_color(Color(1.0, 1.0, 1.0, knot.z))
		strip.add_vertex(Vector3(-knot.y, knot.x, 0.0))
		strip.add_vertex(Vector3(knot.y, knot.x, 0.0))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material_override = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = strip.commit()
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	hide()
	set_process(false)


func streak(eye: Vector3, start: Vector3, end: Vector3, spread: bool) -> void:
	var along := end - start
	var side := along.cross(eye - start)
	if along.length_squared() < 0.01 or side.is_zero_approx():
		return
	side = side.normalized()
	var width := 0.0030 if spread else 0.0040
	var frame := Basis(side * width, along, side.cross(along).normalized())
	var slot := _active
	if _active == CAPACITY:
		slot = _next
		_next = (_next + 1) % CAPACITY
	else:
		_active += 1
	_life[slot] = LIFE
	_tints[slot] = Color(0.62, 0.36, 0.15, 0.26 if spread else 0.40)
	_stored[slot] = Transform3D(frame, start)
	multimesh.set_instance_transform(slot, _stored[slot])
	multimesh.set_instance_color(slot, _tints[slot])
	multimesh.visible_instance_count = _active
	show()
	set_process(true)


func clear() -> void:
	_active = 0
	_next = 0
	multimesh.visible_instance_count = 0
	hide()
	set_process(false)


func _process(delta: float) -> void:
	var live := 0
	for i in _active:
		var left := _life[i] - delta
		if left <= 0.000001:
			continue
		if i != live:
			_stored[live] = _stored[i]
			_tints[live] = _tints[i]
			multimesh.set_instance_transform(live, _stored[live])
		var color := _tints[live]
		color.a *= smoothstep(0.0, LIFE, left)
		multimesh.set_instance_color(live, color)
		_life[live] = left
		live += 1
	_active = live
	multimesh.visible_instance_count = live
	if live == 0:
		hide()
		set_process(false)
