extends Node
## One depth-tested reflection, attached to the reticle target only. This is a
## lit material, not additive emission: switching the torch off leaves DARK black.
const RIM_CODE := "shader_type spatial;\n" \
	+ "render_mode blend_mix, depth_draw_never;\n" \
	+ "uniform vec3 rim_color : source_color = vec3(0.92, 0.79, 0.53);\n" \
	+ "void fragment() {\n" \
	+ "\tfloat rim = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);\n" \
	+ "\tALBEDO = rim_color;\n" \
	+ "\tMETALLIC = 0.38;\n" \
	+ "\tROUGHNESS = 0.47;\n" \
	+ "\tALPHA = smoothstep(0.41, 0.91, rim) * mix(0.62, 0.37, smoothstep(0.84, 1.0, rim));\n" \
	+ "}\n"

static var _rim: ShaderMaterial = null

var player: Node3D
var _focus: Node3D
var _lit: Array[MeshInstance3D] = []


func _enter_tree() -> void:
	EventBus.district_entered.connect(_on_district_entered)


func _on_district_entered(_district: StringName) -> void:
	clear()


func _ready() -> void:
	set_process(false)


func focus(target: Node3D) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
		clear()
		return
	if target != _focus:
		clear()
		_focus = target
		_focus.tree_exiting.connect(clear)
	elif not _lit.is_empty():
		return
	refresh()
	set_process(not _lit.is_empty())


func _process(_delta: float) -> void:
	# Drop a rim immediately on turning away, even between interaction scans.
	if _focus == null:
		# FlashlightReveal also scans the beam without a reticle target.
		refresh()
	elif not _has_focus() or not direct(_focus):
		clear()


func _has_focus() -> bool:
	return is_instance_valid(_focus) and _focus.is_inside_tree() and not _focus.is_queued_for_deletion()


func direct(target: Node3D) -> bool:
	if not is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
		return false
	if not is_instance_valid(target) or not target.is_inside_tree() or not target.is_visible_in_tree() or target.is_queued_for_deletion():
		return false
	if player.global_position.distance_squared_to(target.global_position) > 4.0 * 4.0:
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var beam := player.get("flashlight") as SpotLight3D
	var item := target.is_in_group(&"pickups") or target.is_in_group(&"pickup")
	var point := target.global_position + Vector3.UP * 0.15
	var axis := -cam.global_basis.z
	# Ground-level origins on tall cabinets and switches are not their handles.
	if not item:
		var along := (point - cam.global_position).dot(axis)
		point.y = clampf(cam.global_position.y + along * axis.y, point.y, point.y + 1.30)
	if axis.dot((point - cam.global_position).normalized()) < 0.986:
		return false
	var lit := is_instance_valid(beam) and beam.is_visible_in_tree() and beam.light_energy > 0.001 and bool(player.get("flashlight_enabled"))
	if lit:
		var to_item := point - beam.global_position
		lit = -beam.global_basis.z.dot(to_item.normalized()) >= cos(deg_to_rad(beam.spot_angle))
	return lit or (bool(SettingsManager.get_setting("edge_highlight", false)) and LightGrid.is_lit(point, 0.3))


func wanted() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if not _has_focus() or not direct(_focus):
		return out
	for child: Node in _focus.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.mesh != null and (mesh.material_overlay == null or mesh.material_overlay == _rim):
			out.append(mesh)
	return out


func refresh() -> void:
	if not is_inside_tree() or (_focus != null and not _has_focus()):
		clear()
		return
	var now := wanted()
	for mesh in _lit:
		if is_instance_valid(mesh) and mesh.material_overlay == _rim and not now.has(mesh):
			mesh.material_overlay = null
	for mesh: MeshInstance3D in now:
		mesh.material_overlay = _material()
	_lit = now


func _exit_tree() -> void:
	EventBus.district_entered.disconnect(_on_district_entered)
	clear()


func clear() -> void:
	set_process(false)
	if is_instance_valid(_focus) and _focus.tree_exiting.is_connected(clear):
		_focus.tree_exiting.disconnect(clear)
	_focus = null
	for mesh in _lit:
		if is_instance_valid(mesh) and mesh.material_overlay == _rim:
			mesh.material_overlay = null
	_lit.clear()


static func _material() -> ShaderMaterial:
	if _rim == null:
		var shader := Shader.new()
		shader.code = RIM_CODE
		_rim = ShaderMaterial.new()
		_rim.shader = shader
	return _rim
