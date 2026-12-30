class_name FirstPersonHandsRig
extends Node3D

## The torch in the player's hand: a lathe-turned body with a rubber grip, held overhand like a patrol torch - the fist round the grip, a
## straight wrist and the thumb on the switch in the tail cap -, its beam of dust and the rag that wipes the lens. The player owns aim,
## power and focus. The sleeve always leaves the picture at the bottom edge.

const _TACTICAL_SHADER := preload("res://assets/shaders/viewmodel_tactical_pbr.gdshader")
const _PIPE_SHADER := preload("res://assets/shaders/viewmodel_pipe.gdshader")
const _CONE_SHADER := preload("res://assets/shaders/flashlight_cone.gdshader")
const _LAMPS := preload("res://scripts/world/lamp_ground.gd")
const _ARMS := preload("res://scripts/art/viewmodel_arms.gd")
const _HANDS := preload("res://assets/mesh/mesh_hand_viewmodel.res")
const _TUNGSTEN_COLOR := Color(1.0, 0.886, 0.690, 1.0)  # #ffe2b0
const _MAX_SAFE_DT: float = 0.05
const _TWILIGHT_SPOT_RANGE_M: float = 22.0
const _DUST_ORIGIN := Vector3(0.0, 0.0, -0.127)
const _DUST_LENGTH := 3.25
const _DUST_STRENGTH := 0.10

var _player: Node3D = null
var _cam: Camera3D = null
var _torch_node: Node3D = null
var _pipe_node: Node3D = null
var _pipe_mat: ShaderMaterial = null
var _tape_mat: ShaderMaterial = null
var _sleeve_mat: ShaderMaterial = null
var _use_gesture_t: float = 0.0
var _use_gesture_dur: float = 0.0
var _use_gesture_kind: StringName = &""
var _rag_node: MeshInstance3D = null
var _cone_mesh: MeshInstance3D = null
var _body_mat: ShaderMaterial = null
var _glove_mat: ShaderMaterial = null
var _lens_mat: ShaderMaterial = null
var _cone_mat: ShaderMaterial = null
var _reparenting: bool = false

var _breath := 0.0
var _drop := 0.0
var _dip := 0.0
var _falling := 0.0
var _stride_blend := 0.0
var _sprint_blend := 0.0
var _lag_rotation := Vector3.ZERO
var _pullback_target := 0.0
var _wipe_t: float = 0.0
var _wipe_dur: float = 0.0
var _pullback: float = 0.0
var _wall_ray_cd: float = 0.0
var _wall_ray := PhysicsRayQueryParameters3D.new()
var _beam_ramp: float = 1.0
var _rendered_beam := -1.0
var _rendered_fill := -1.0
var _rendered_lamp := Vector4.ZERO
var _rendered_color := Color.TRANSPARENT
var _lamp: SpotLight3D
var _weapons: WeaponManager
var _tuck := 0.0
var _warning := 0.0
var _surge := 0.0
var _focused := false
var _swing := 0.0
var _click := 1.0
var _rendered_press := Vector3.ZERO
var _follow_sec := 0.0
var _lag_basis: Basis = Basis.IDENTITY
var _lag_ready: bool = false
var _optics_synced: bool = false
var _signal_fl_on: bool = true

## Turned on a lathe from the tail to the glass: depth, radius, part, height of the turning (0 in a groove, 1 on a lip). The parts are
## those of viewmodel_tactical_pbr.gdshader, and -1 is moulded rubber. A segment is all of the part it starts with.
const _TURNED: Array[Vector4] = [
	Vector4(0.1400, 0.0001, -1.0, 0.30), Vector4(0.1400, 0.0110, -1.0, 0.40), Vector4(0.1365, 0.0156, -1.0, 1.00), Vector4(0.1000, 0.0170, -1.0, 1.00),
	Vector4(0.0520, 0.0168, -1.0, 1.00), Vector4(0.0475, 0.0160, -1.0, 0.70), Vector4(0.0470, 0.0144, 0.0, 0.35),
	Vector4(0.0430, 0.0144, 0.0, 1.00), Vector4(-0.0200, 0.0144, 0.35, 0.30), Vector4(-0.0210, 0.0163, 0.70, 0.85),
	Vector4(-0.0258, 0.0167, 0.70, 1.00), Vector4(-0.0272, 0.0152, 0.70, 0.45), Vector4(-0.0275, 0.0148, 0.35, 0.25),
	Vector4(-0.0335, 0.0148, 0.35, 0.25), Vector4(-0.0345, 0.0184, 0.35, 0.95), Vector4(-0.0385, 0.0188, 0.35, 1.00),
	Vector4(-0.0395, 0.0156, 0.35, 0.25), Vector4(-0.0435, 0.0160, 0.35, 0.25), Vector4(-0.0445, 0.0204, 0.35, 0.95),
	Vector4(-0.0485, 0.0209, 0.35, 1.00), Vector4(-0.0495, 0.0178, 0.35, 0.30), Vector4(-0.0545, 0.0186, 0.35, 0.72),
	Vector4(-0.0640, 0.0210, 0.35, 0.90), Vector4(-0.0730, 0.0242, 0.35, 0.92), Vector4(-0.0800, 0.0266, 0.35, 0.92),
	Vector4(-0.0850, 0.0276, 0.35, 0.94), Vector4(-0.1055, 0.0280, 0.35, 0.96), Vector4(-0.1068, 0.0264, 0.35, 0.30),
	Vector4(-0.1092, 0.0264, 0.35, 0.30), Vector4(-0.1103, 0.0286, 0.70, 0.90), Vector4(-0.1225, 0.0291, 0.70, 1.00),
	Vector4(-0.1260, 0.0282, 0.70, 0.90), Vector4(-0.1272, 0.0262, 0.70, 0.62), Vector4(-0.1245, 0.0246, 0.70, 0.22),
	# The dish behind the glass, and the filament.
	Vector4(-0.1180, 0.0240, 1.0, 0.95), Vector4(-0.1080, 0.0180, 1.0, 0.72), Vector4(-0.0980, 0.0108, 1.0, 0.46),
	Vector4(-0.0920, 0.0056, 1.0, 0.20), Vector4(-0.0900, 0.0001, 1.0, 0.00)]
const _TURN_STEPS := 24
## Where the torch is held, in the space of an eye with the lens of the street (half of 80 degrees). It keeps right of the hotbar and left
## of the thumb's buttons, where the guns are, and far enough out for the whole hand to be seen.
const _HOLD := Vector3(0.165, -0.154, -0.430)
const _HOLD_TURN := Vector3(0.060, 0.115, -0.080)
const _HOLD_LENS: float = 40.0
## Metres the torch moves out for each half height the row of slots grows: a small phone draws the row larger.
const _CLEAR_SLOTS: float = 0.30
const _BREATH_PER_SEC := 1.6
## The hand swings about its wrist, and the tip of the thumb lies on the tail cap: both in the space of the torch, as it was sculpted.
const _WRIST := Vector3(0.0665, -0.0558, 0.0987)
const _THUMB := Vector3(-0.0110, 0.0150, 0.1470)
## Seconds the thumb and the wrist need to come to rest after the switch.
const _CLICK_SEC: float = 0.34


func setup(player_node: Node3D) -> void:
	_player = player_node
	_rendered_beam = -1.0
	_rendered_fill = -1.0
	var excluded: Array[RID] = []
	if _player is CollisionObject3D:
		excluded.append((_player as CollisionObject3D).get_rid())
	_wall_ray.exclude = excluded
	name = "FirstPersonHandsRig"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_signal_fl_on = bool(_player.get("flashlight_enabled")) if (_player != null and "flashlight_enabled" in _player) else true
	_beam_ramp = 1.0 if _signal_fl_on else 0.0
	var eb := get_node_or_null("/root/EventBus")
	if eb != null and eb.has_signal("flashlight_state_changed") and not eb.is_connected("flashlight_state_changed", _on_flashlight_state_changed):
		eb.connect("flashlight_state_changed", _on_flashlight_state_changed)
	if _torch_node == null:
		_build_torch()
	if _pipe_node == null:
		_build_pipe()
	if _rag_node == null:
		_build_rag()
	_sync_fill()
	call_deferred("_attach_to_camera")
	call_deferred("_sync_flashlight_optics")


## Every light on the hands that has lost its source goes out here, before the frame is drawn. A torch that burns stays.
func sync_blackout_now() -> void:
	var stage_on := PowerGrid.get_stage(StringName(DistrictManager.current_district)) > 0
	var lamp := _LAMPS.near_lamp(_cam) if (stage_on and is_instance_valid(_cam)) else Vector4(0.0, 1.0, 0.0, 0.0)
	_rendered_lamp = lamp
	for pm: ShaderMaterial in [_body_mat, _glove_mat, _pipe_mat, _tape_mat, _sleeve_mat]:
		if pm != null:
			pm.set_shader_parameter(&"lamp_near", lamp)
	if is_instance_valid(_player) and not (bool(_player.get("flashlight_enabled")) and float(_player.get("battery")) > 0.0):
		_beam_ramp = 0.0
		_rendered_beam = 0.0
		for glass: ShaderMaterial in [_body_mat, _lens_mat]:
			if glass != null:
				glass.set_shader_parameter(&"beam_intensity", 0.0)
		if _cone_mat != null:
			_cone_mat.set_shader_parameter(&"intensity", 0.0)
		if _cone_mesh != null:
			_cone_mesh.visible = false
		if _torch_node != null:
			_torch_node.visible = false
	_sync_fill()


func _sync_near_lamp() -> void:
	if not is_instance_valid(_cam):
		return
	var stage_on := PowerGrid.get_stage(StringName(DistrictManager.current_district)) > 0
	var lamp := _LAMPS.near_lamp(_cam) if stage_on else Vector4(0.0, 1.0, 0.0, 0.0)
	if not lamp.is_equal_approx(_rendered_lamp):
		_rendered_lamp = lamp
		for pm: ShaderMaterial in [_body_mat, _glove_mat, _pipe_mat, _tape_mat, _sleeve_mat]:
			if pm != null:
				pm.set_shader_parameter(&"lamp_near", lamp)

func _on_flashlight_state_changed(enabled: bool) -> void:
	if enabled != _signal_fl_on:
		_click = 0.0
	_signal_fl_on = enabled
	if not enabled:
		sync_blackout_now()


## A draw can land after this frame's _process, or while the tree is paused.
func _on_weapon_switched(weapon: WeaponBase) -> void:
	if weapon != null and _torch_node != null:
		_tuck = 1.0
		_torch_node.visible = false


func _ready() -> void:
	set_process(true)
	_attach_to_camera()


func _attach_to_camera() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam == null or not is_instance_valid(cam) or not cam.is_inside_tree():
		return
	_cam = cam
	if get_parent() != cam:
		_reparenting = true
		if get_parent() != null:
			reparent(cam, false)
		else:
			cam.add_child(self)
		_reparenting = false
		transform = Transform3D.IDENTITY
		_lag_ready = false


func _exit_tree() -> void:
	if _reparenting:
		return
	var eb := get_node_or_null("/root/EventBus") if is_inside_tree() else null
	if eb != null and eb.has_signal("flashlight_state_changed") and eb.is_connected("flashlight_state_changed", _on_flashlight_state_changed):
		eb.disconnect("flashlight_state_changed", _on_flashlight_state_changed)
	_body_mat = null
	_glove_mat = null
	_lens_mat = null
	_cone_mat = null
	_cone_mesh = null
	_torch_node = null
	_pipe_node = null
	_pipe_mat = null
	_tape_mat = null
	_sleeve_mat = null
	_rag_node = null
	_player = null
	_cam = null
	_lag_ready = false


func _build_torch() -> void:
	_torch_node = Node3D.new()
	_torch_node.name = "HeldFlashlight"

	# 1) The body, one draw: the lathe work and the switch on its back.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_turn(st)
	_key(st, Vector3(0.0092, 0.0044, 0.0300), Vector3(0.0, 0.0156, 0.0120), Color(0.35, 0.90, 0.0))
	_key(st, Vector3(0.0066, 0.0034, 0.0110), Vector3(0.0, 0.0189, 0.0065), Color(0.0, 1.0, 1.0))
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = _TACTICAL_SHADER
	_body_mat.set_shader_parameter("beam_intensity", 1.0)

	var torch_mesh := MeshInstance3D.new()
	# Both meshes are camera-local flashlight decorations, not street
	# geometry for the automatic collision pass.
	torch_mesh.name = "FlashlightBody"
	torch_mesh.mesh = st.commit()
	torch_mesh.material_override = _body_mat
	torch_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	torch_mesh.layers = 2
	_torch_node.add_child(torch_mesh)

	# The hand was closed on this very body and shares its frame.
	_glove_mat = _ARMS.material(_HANDS, &"torch")
	_glove_mat.set_shader_parameter(&"thumb", _THUMB)
	var glove := MeshInstance3D.new()
	glove.name = "TorchHand"
	glove.mesh = _ARMS.kit(_HANDS, &"torch").get("mesh")
	glove.material_override = _glove_mat
	glove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glove.layers = 2
	_torch_node.add_child(glove)

	# 2) Draw Call 2: Tinted recessed front glass lens
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.0240
	lens_mesh.height = 0.009
	lens_mesh.radial_segments = 20
	lens_mesh.rings = 4
	_lens_mat = ShaderMaterial.new()
	var lens_shader := Shader.new()
	lens_shader.code = "shader_type spatial;\n" \
		+ "render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;\n" \
		+ "uniform vec3 tint_color : source_color = vec3(0.40, 0.32, 0.22);\n" \
		+ "uniform vec3 core_color : source_color = vec3(0.941, 0.769, 0.424);\n" \
		+ "uniform float district_fill = 0.0;\nuniform float beam_intensity : hint_range(0.0, 2.0) = 1.0;\n" \
		+ "void fragment() {\n" \
		+ "  float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);\n" \
		+ "  float fres = smoothstep(0.12, 0.89, 1.0 - ndotv);\n" \
		+ "  float center = pow(clamp(1.0 - length(UV - 0.5) * 2.0, 0.0, 1.0), 1.8);\n" \
		+ "  ALBEDO = tint_color;\n" \
		+ "  ROUGHNESS = mix(0.19, 0.43, fres);\n" \
		+ "  SPECULAR = mix(0.43, 0.19, fres);\n" \
		+ "  EMISSION = core_color * center * 0.45 * beam_intensity + tint_color * fres * mix(0.012 * district_fill, 0.075, clamp(beam_intensity, 0.0, 1.0));\n" \
		+ "  ALPHA = mix(0.17, 0.29, fres);\n" \
		+ "}"
	_lens_mat.shader = lens_shader
	_lens_mat.set_shader_parameter("beam_intensity", 1.0)

	var front_lens := MeshInstance3D.new()
	front_lens.name = "FlashlightLens"
	front_lens.mesh = lens_mesh
	front_lens.material_override = _lens_mat
	front_lens.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	front_lens.position = Vector3(0.0, 0.0, -0.1170)
	front_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	front_lens.layers = 2
	_torch_node.add_child(front_lens)

	# 3) Draw Call 3: Soft volumetric beam cone emerging from bezel
	var cone_st := SurfaceTool.new()
	cone_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_segs: int = 24
	var r_near: float = 0.024
	var r_far: float = 0.60
	var slope := (r_far - r_near) / _DUST_LENGTH
	for s in range(c_segs):
		var u0: float = float(s) / float(c_segs)
		var u1: float = float(s + 1) / float(c_segs)
		var a0: float = u0 * TAU
		var a1: float = u1 * TAU
		var x0: float = cos(a0)
		var y0: float = sin(a0)
		var x1: float = cos(a1)
		var y1: float = sin(a1)
		var p00 := Vector3(x0 * r_near, y0 * r_near, 0.0)
		var p10 := Vector3(x1 * r_near, y1 * r_near, 0.0)
		var p11 := Vector3(x1 * r_far, y1 * r_far, -_DUST_LENGTH)
		var p01 := Vector3(x0 * r_far, y0 * r_far, -_DUST_LENGTH)
		var n0 := Vector3(x0, y0, slope).normalized()
		var n1 := Vector3(x1, y1, slope).normalized()
		cone_st.set_normal(n0); cone_st.set_uv(Vector2(u0, 0.0)); cone_st.add_vertex(p00)
		cone_st.set_normal(n1); cone_st.set_uv(Vector2(u1, 0.0)); cone_st.add_vertex(p10)
		cone_st.set_normal(n1); cone_st.set_uv(Vector2(u1, 1.0)); cone_st.add_vertex(p11)
		cone_st.set_normal(n0); cone_st.set_uv(Vector2(u0, 0.0)); cone_st.add_vertex(p00)
		cone_st.set_normal(n1); cone_st.set_uv(Vector2(u1, 1.0)); cone_st.add_vertex(p11)
		cone_st.set_normal(n0); cone_st.set_uv(Vector2(u0, 1.0)); cone_st.add_vertex(p01)

	_cone_mat = ShaderMaterial.new()
	_cone_mat.shader = _CONE_SHADER
	_cone_mat.set_shader_parameter("beam_color", _TUNGSTEN_COLOR)
	_cone_mat.set_shader_parameter("intensity", _DUST_STRENGTH)
	_cone_mat.set_shader_parameter("axial_pow", 1.55)
	_cone_mat.set_shader_parameter("edge_soft", 0.88)
	_cone_mat.set_shader_parameter("flicker", 0.025)

	_cone_mesh = MeshInstance3D.new()
	_cone_mesh.name = "BeamCone"
	_cone_mesh.position = _DUST_ORIGIN
	_cone_mesh.mesh = cone_st.commit()
	_cone_mesh.material_override = _cone_mat
	_cone_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cone_mesh.layers = 2
	_torch_node.add_child(_cone_mesh)

	_torch_node.position = _HOLD
	_torch_node.rotation = _HOLD_TURN
	add_child(_torch_node)


## Spins the profile. The seam of the turn lies under the barrel, where nobody looks; a soft bend is smooth and a step is sharp.
func _turn(st: SurfaceTool) -> void:
	var slopes: Array[Vector2] = []
	for i in _TURNED.size() - 1:
		slopes.append(Vector2(_TURNED[i].x - _TURNED[i + 1].x, _TURNED[i + 1].y - _TURNED[i].y).normalized())
	for i in slopes.size():
		var a := _TURNED[i]
		var b := _TURNED[i + 1]
		var before := slopes[i]
		var after := slopes[i]
		if i > 0 and slopes[i].dot(slopes[i - 1]) > 0.80:
			before = (slopes[i] + slopes[i - 1]).normalized()
		if i + 1 < slopes.size() and slopes[i].dot(slopes[i + 1]) > 0.80:
			after = (slopes[i] + slopes[i + 1]).normalized()
		var rubber := 1.0 if a.z < 0.0 else 0.0
		var part := maxf(a.z, 0.0)
		for step in _TURN_STEPS:
			var ring: Array[Vector3] = []
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var turn := float(step + corner.x) / _TURN_STEPS
				var out := Vector2.from_angle(turn * TAU - PI * 0.5)
				var key := a if corner.y == 0 else b
				var slope := before if corner.y == 0 else after
				st.set_normal(Vector3(out.x * slope.x, out.y * slope.x, -slope.y))
				st.set_color(Color(part, key.w, rubber))
				st.set_uv(Vector2(turn, key.x))
				ring.append(Vector3(out.x * key.y, out.y * key.y, key.x))
				st.add_vertex(ring.back())


## A small box with sharp edges, laid on the barrel.
func _key(st: SurfaceTool, size: Vector3, at: Vector3, ink: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	var data := box.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	for i: int in PackedInt32Array(data[Mesh.ARRAY_INDEX]):
		st.set_normal(normals[i])
		st.set_color(ink)
		st.set_uv(Vector2(points[i].x * 10.0, at.z + points[i].z))
		st.add_vertex(at + points[i])


func _build_pipe() -> void:
	# Cycle 53: Lit weathered Soviet iron pipe + cloth tape + canvas sleeve via viewmodel_pipe.gdshader
	# (shares viewmodel_fill.gdshaderinc with the torch hand -> never a #000000 silhouette, strict 0.0 in blackout!).
	_pipe_node = Node3D.new()
	_pipe_node.name = "HeldIronPipe"
	_pipe_mat = ShaderMaterial.new()
	_pipe_mat.shader = _PIPE_SHADER
	_pipe_mat.set_shader_parameter(&"part_mode", 0)
	_tape_mat = ShaderMaterial.new()
	_tape_mat.shader = _PIPE_SHADER
	_tape_mat.set_shader_parameter(&"part_mode", 1)
	_sleeve_mat = ShaderMaterial.new()
	_sleeve_mat.shader = _PIPE_SHADER
	_sleeve_mat.set_shader_parameter(&"part_mode", 2)
	var shaft_m := CylinderMesh.new()
	shaft_m.top_radius = 0.0155
	shaft_m.bottom_radius = 0.0155
	shaft_m.height = 0.36
	shaft_m.radial_segments = 12
	shaft_m.material = _pipe_mat
	var shaft := MeshInstance3D.new()
	shaft.name = "PipeShaft"
	shaft.mesh = shaft_m
	shaft.position = Vector3(0.0, 0.11, 0.0)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shaft.layers = 2
	_pipe_node.add_child(shaft)
	var head_m := CylinderMesh.new()
	head_m.top_radius = 0.0215
	head_m.bottom_radius = 0.0215
	head_m.height = 0.058
	head_m.radial_segments = 12
	head_m.material = _pipe_mat
	var head := MeshInstance3D.new()
	head.name = "PipeCoupler"
	head.mesh = head_m
	head.position = Vector3(0.0, 0.275, 0.0)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	head.layers = 2
	_pipe_node.add_child(head)
	var grip_m := CylinderMesh.new()
	grip_m.top_radius = 0.0185
	grip_m.bottom_radius = 0.0180
	grip_m.height = 0.13
	grip_m.radial_segments = 12
	grip_m.material = _tape_mat
	var grip := MeshInstance3D.new()
	grip.name = "PipeGripTape"
	grip.mesh = grip_m
	grip.position = Vector3(0.0, -0.015, 0.0)
	grip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grip.layers = 2
	_pipe_node.add_child(grip)
	# Cycle 53: Share _glove_mat with PipeRightHand & ActionGestureHand so _sync_fill()/lamp_near light BOTH gloves
	# identically (fixes #000000 silhouette right glove!) and stay strict 0.0 in blackout.
	var pipe_glove_mat: Material = _glove_mat
	if pipe_glove_mat == null and _ARMS != null:
		pipe_glove_mat = _ARMS.material(_HANDS, &"torch")
	if pipe_glove_mat == null:
		pipe_glove_mat = StandardMaterial3D.new()
	var pipe_hand := MeshInstance3D.new()
	pipe_hand.name = "PipeRightHand"
	var hand_kit: Variant = _ARMS.kit(_HANDS, &"torch").get("mesh") if _ARMS != null else null
	if hand_kit is Mesh:
		pipe_hand.mesh = hand_kit
		pipe_hand.material_override = pipe_glove_mat
		pipe_hand.position = Vector3(-0.014, -0.016, 0.008)
		pipe_hand.rotation_degrees = Vector3(-84.0, 26.0, -6.0)
		pipe_hand.scale = Vector3(-1.0, 1.0, 1.0)
	else:
		var fist := BoxMesh.new()
		fist.size = Vector3(0.068, 0.088, 0.072)
		pipe_hand.mesh = fist
		pipe_hand.material_override = _tape_mat
		pipe_hand.position = Vector3(0.0, -0.015, 0.0)
	pipe_hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pipe_hand.layers = 2
	_pipe_node.add_child(pipe_hand)
	var sleeve_m := CylinderMesh.new()
	sleeve_m.top_radius = 0.040
	sleeve_m.bottom_radius = 0.052
	sleeve_m.height = 0.24
	sleeve_m.radial_segments = 12
	sleeve_m.material = _sleeve_mat
	var sleeve := MeshInstance3D.new()
	sleeve.name = "PipeForearmSleeve"
	sleeve.mesh = sleeve_m
	sleeve.position = Vector3(0.032, -0.135, 0.105)
	sleeve.rotation_degrees = Vector3(-52.0, -10.0, 14.0)
	sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sleeve.layers = 2
	_pipe_node.add_child(sleeve)
	_pipe_node.visible = false
	add_child(_pipe_node)
	# P1-04.06 / P2-04.09: Dedicated action hand node visible even when a firearm is equipped.
	var act_hand := Node3D.new()
	act_hand.name = "ActionGestureHand"
	act_hand.visible = false
	var act_glove := MeshInstance3D.new()
	act_glove.name = "GestureGlove"
	if hand_kit is Mesh:
		act_glove.mesh = hand_kit
		act_glove.material_override = pipe_glove_mat
	else:
		var gm := BoxMesh.new()
		gm.size = Vector3(0.065, 0.085, 0.070)
		act_glove.mesh = gm
		act_glove.material_override = _tape_mat
	act_glove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	act_glove.layers = 2
	act_hand.add_child(act_glove)
	var act_prop := MeshInstance3D.new()
	act_prop.name = "GestureProp"
	act_prop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	act_prop.layers = 2
	act_hand.add_child(act_prop)
	add_child(act_hand)


func trigger_use_gesture(kind: StringName = &"use", duration_sec: float = 0.24) -> void:
	# P1-04.06 / P2-04.09: Brief non-blocking hand gesture for throws and consumables.
	if bool(SettingsManager.get_setting("reduce_camera_motion", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	_use_gesture_kind = kind
	_use_gesture_dur = maxf(0.12, duration_sec)
	_use_gesture_t = 0.001


func _build_rag() -> void:
	_rag_node = MeshInstance3D.new()
	_rag_node.name = "HeldRag"
	var q := QuadMesh.new()
	q.size = Vector2(0.25, 0.19)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.56, 0.54, 0.49)
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if ResourceLoader.exists("res://assets/textures/items/rag_cloth.webp"):
		m.albedo_texture = load("res://assets/textures/items/rag_cloth.webp") as Texture2D
	q.material = m
	_rag_node.mesh = q
	_rag_node.visible = false
	_rag_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rag_node.layers = 2
	add_child(_rag_node)


func trigger_rag_wipe(duration_sec: float = 0.75) -> void:
	if bool(SettingsManager.get_setting("reduce_camera_motion", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return
	_wipe_dur = maxf(0.2, duration_sec)
	_wipe_t = 0.001
	if _rag_node != null:
		_rag_node.visible = true


func _process(delta: float) -> void:
	delta = clampf(delta, 0.0, _MAX_SAFE_DT) if is_finite(delta) else 0.0
	if _player == null or not is_instance_valid(_player):
		queue_free()
		return
	if not _optics_synced:
		_sync_flashlight_optics()
	if not is_instance_valid(_cam) or not _cam.is_inside_tree() or get_parent() != _cam:
		_attach_to_camera()
	if not is_instance_valid(_cam) or not _cam.is_inside_tree() or get_tree().paused:
		_lag_ready = false
		return

	var reduce_cam: bool = bool(SettingsManager.get_setting("reduce_camera_motion", false))
	var reduce_ui: bool = bool(SettingsManager.get_setting("reduce_ui_motion", false))
	var reduce_flash: bool = bool(SettingsManager.get_setting("reduce_flash", false))
	var calm: bool = reduce_cam or reduce_ui
	if calm and _wipe_t > 0.0:
		_wipe_t = 0.0
		_rag_node.hide()
	if not is_instance_valid(_weapons):
		_weapons = _player.get_node_or_null(^"WeaponManager") as WeaponManager
		if _weapons != null and not _weapons.weapon_switched.is_connected(_on_weapon_switched):
			_weapons.weapon_switched.connect(_on_weapon_switched)
	# The torch leaves the frame at once when a gun is drawn and rises again from
	# below when it is lowered; the player's beam stays on.
	var armed := _weapons != null and _weapons.has_weapon_equipped()
	_tuck = 1.0 if armed else (0.0 if calm else move_toward(_tuck, 0.0, delta / 0.21))
	var lower := smoothstep(0.0, 1.0, _tuck)
	# A landed hit can leave the active phase in just one physics tick.
	# Finish the gesture even if the rendering frame straddled that tick.
	var phase := String(_player.get("_attack_phase")) if "_attack_phase" in _player else ""
	if calm or phase == "windup":
		_follow_sec = 0.0
	elif phase == "active" or (phase == "recovery" and _swing < 0.0):
		_follow_sec = 0.085
	else:
		_follow_sec = maxf(0.0, _follow_sec - delta)
	var swing_target := -0.42 if phase == "windup" else (1.0 if _follow_sec > 0.0 else 0.0)
	_swing = 0.0 if calm else move_toward(_swing, swing_target, delta * 16.0)

	var speed: float = 0.0
	if _player is CharacterBody3D and (_player as CharacterBody3D).is_on_floor():
		var vel := (_player as CharacterBody3D).velocity
		speed = Vector2(vel.x, vel.z).length()
	# Blend gait weights continuously: landing, walking and sprinting share one phase, the one the eye and the steps keep.
	var follow := 1.0 - exp(-delta * 12.0)
	_stride_blend = lerpf(_stride_blend, smoothstep(0.08, 2.9, speed), follow)
	_sprint_blend = lerpf(_sprint_blend, smoothstep(3.3, 4.8, speed), follow)
	var phase_of_step: float = (_player.call("view_stride") as Vector3).x if _player.has_method("view_stride") else 0.0
	_breath = fmod(_breath + delta * _BREATH_PER_SEC, TAU * 2.0)
	var bob := Vector3.ZERO
	var roll := 0.0
	if not calm:
		var rest := 1.0 - 0.72 * _stride_blend
		var weight := 0.0074 * _stride_blend + 0.0050 * _sprint_blend
		bob = Vector3(sin(phase_of_step * 0.5) * weight + sin(_breath * 0.5 + 0.8) * 0.0013 * rest,
				sin(phase_of_step) * weight * 0.72 + sin(_breath) * 0.0026 * rest, sin(_breath + 0.9) * 0.0012 * rest)
		roll = sin(phase_of_step * 0.5) * (0.014 * _stride_blend + 0.016 * _sprint_blend)
	_drop = 0.0 if calm else _weigh(delta)

	# Look-lag sway: the hand trails the eye, clamped so that the bezel never swings over the text in the middle.
	var lag_euler := Vector3.ZERO
	if _cam != null and not calm:
		var cam_b := _cam.global_transform.basis.orthonormalized()
		# Camera cuts and checkpoint turns should not drag a stale wrist pose.
		if not _lag_ready or _lag_basis.z.dot(cam_b.z) < 0.0:
			_lag_rotation = Vector3.ZERO
			_lag_basis = cam_b
			_lag_ready = true
		_lag_basis = _lag_basis.slerp(cam_b, 1.0 - exp(-delta * 14.0))
		var trail := Quaternion(cam_b.inverse() * _lag_basis).normalized()
		if trail.w < 0.0:
			trail = -trail
		var ang := trail.get_angle()
		if ang > 0.085:
			trail = Quaternion(trail.get_axis(), 0.085)
		# The housing catches up a beat after the wrist, not after the light ray.
		var target := trail.get_euler()
		# Accelerate the catch-up at a reversal so a fast swipe never drags
		# the bezel across the next input. No inertial delay on the actual ray.
		var settle := 32.0 if _lag_rotation.dot(target) < 0.0 else 22.0
		_lag_rotation = _lag_rotation.lerp(target, 1.0 - exp(-delta * settle))
		lag_euler = _lag_rotation
	else:
		_lag_rotation = Vector3.ZERO
		_lag_ready = false

	# Wall proximity pullback (throttled 10 Hz, smoothed per frame with delta <= 0.05)
	_wall_ray_cd -= delta
	if _wall_ray_cd <= 0.0 and _cam != null and _cam.is_inside_tree():
		_wall_ray_cd = 0.10
		var w3d := _cam.get_world_3d()
		if w3d != null:
			var f := -_cam.global_transform.basis.z
			_wall_ray.from = _cam.global_position
			_wall_ray.to = _cam.global_position + f * 0.75
			var hit := w3d.direct_space_state.intersect_ray(_wall_ray)
			if not hit.is_empty():
				var d: float = _cam.global_position.distance_to(hit["position"] as Vector3)
				_pullback_target = clampf((0.75 - d) * 0.14, 0.0, 0.08)
			else:
				_pullback_target = 0.0
	_pullback = lerpf(_pullback, _pullback_target, 1.0 - exp(-delta * 14.0))

	var gest_dip := 0.0
	var gest_fwd := 0.0
	var act_hand_node := get_node_or_null("ActionGestureHand") as Node3D
	if _use_gesture_t > 0.0:
		_use_gesture_t += delta
		var gp := clampf(_use_gesture_t / maxf(0.01, _use_gesture_dur), 0.0, 1.0)
		var gbell := sin(gp * PI)
		gest_dip = 0.08 * gbell
		gest_fwd = 0.11 * gbell if _use_gesture_kind in [&"throw", &"throw_molotov", &"throw_firework"] else -0.03 * gbell
		# P1-04.06 / P2-04.09: Drive visible left/off-hand gesture with distinct motion per action, even when armed!
		if act_hand_node != null:
			act_hand_node.visible = true
			var prop_mi := act_hand_node.get_node_or_null("GestureProp") as MeshInstance3D
			if prop_mi != null and prop_mi.get_meta(&"kind", &"") != _use_gesture_kind:
				prop_mi.set_meta(&"kind", _use_gesture_kind)
				var prop_mat := StandardMaterial3D.new()
				prop_mat.roughness = 0.55
				if _use_gesture_kind in [&"throw", &"throw_molotov", &"throw_firework"]:
					var is_fw := _use_gesture_kind == &"throw_firework"
					var pm := CylinderMesh.new()
					pm.top_radius = 0.017 if is_fw else 0.022
					pm.bottom_radius = 0.017 if is_fw else 0.024
					pm.height = 0.14 if is_fw else 0.12
					prop_mat.albedo_color = Color(0.66, 0.16, 0.14) if is_fw else Color(0.24, 0.34, 0.18)
					prop_mat.roughness = 0.45 if is_fw else 0.18
					pm.material = prop_mat
					prop_mi.mesh = pm
					prop_mi.position = Vector3(0.0, 0.04, -0.04)
					# Clear previous attachment and add distinct rag (Molotov) or brass cap/nosecone (Firework).
					for ch: Node in prop_mi.get_children():
						prop_mi.remove_child(ch)
						ch.queue_free()
					var cap := MeshInstance3D.new()
					var cm: PrimitiveMesh = null
					var cmat := StandardMaterial3D.new()
					if is_fw:
						var cone_m := CylinderMesh.new()
						cone_m.top_radius = 0.002
						cone_m.bottom_radius = 0.020
						cone_m.height = 0.045
						cm = cone_m
						cmat.albedo_color = Color(0.76, 0.62, 0.24)
						cmat.metallic = 0.6
						cap.position = Vector3(0.0, 0.09, 0.0)
					else:
						var rag_m := BoxMesh.new()
						rag_m.size = Vector3(0.022, 0.055, 0.012)
						cm = rag_m
						cmat.albedo_color = Color(0.78, 0.72, 0.56)
						cmat.roughness = 0.92
						cap.position = Vector3(0.006, 0.075, 0.0)
						cap.rotation_degrees = Vector3(0.0, 0.0, -24.0)
					cap.mesh = cm
					cap.material_override = cmat
					prop_mi.add_child(cap)
				elif _use_gesture_kind == &"medkit":
					var bm := BoxMesh.new()
					bm.size = Vector3(0.09, 0.07, 0.04)
					prop_mat.albedo_color = Color(0.68, 0.22, 0.20)
					bm.material = prop_mat
					prop_mi.mesh = bm
					prop_mi.position = Vector3(0.02, 0.03, -0.02)
				elif _use_gesture_kind == &"serum":
					var sm := CylinderMesh.new()
					sm.top_radius = 0.014
					sm.bottom_radius = 0.014
					sm.height = 0.10
					prop_mat.albedo_color = Color(0.24, 0.62, 0.56)
					sm.material = prop_mat
					prop_mi.mesh = sm
					prop_mi.position = Vector3(0.0, 0.04, -0.02)
				else:
					var batm := CylinderMesh.new()
					batm.top_radius = 0.016
					batm.bottom_radius = 0.016
					batm.height = 0.07
					prop_mat.albedo_color = Color(0.76, 0.58, 0.22)
					batm.material = prop_mat
					prop_mi.mesh = batm
					prop_mi.position = Vector3(0.0, 0.025, -0.02)
			if _use_gesture_kind in [&"throw", &"throw_molotov", &"throw_firework"]:
				act_hand_node.position = Vector3(-0.18 + gp * 0.16, -0.26 + sin(gp * PI) * 0.18, -0.28 - gp * 0.24)
				act_hand_node.rotation = Vector3(-0.3 - gp * 1.1, 0.2, 0.15)
				if prop_mi != null:
					prop_mi.visible = gp < 0.55
			elif _use_gesture_kind == &"medkit":
				act_hand_node.position = Vector3(-0.20 + sin(gp * PI) * 0.10, -0.28 + sin(gp * PI) * 0.09, -0.32 + sin(gp * PI) * 0.06)
				act_hand_node.rotation = Vector3(-0.15, 0.35 + sin(gp * PI * 2.0) * 0.2, -0.2)
				if prop_mi != null:
					prop_mi.visible = true
			elif _use_gesture_kind == &"serum":
				act_hand_node.position = Vector3(-0.14 + sin(gp * PI) * 0.10, -0.26 + sin(gp * PI) * 0.14, -0.27)
				act_hand_node.rotation = Vector3(-0.55 * sin(gp * PI), 0.1, 0.4 * sin(gp * PI))
				if prop_mi != null:
					prop_mi.visible = true
			else:
				act_hand_node.position = Vector3(-0.22 + sin(gp * PI) * 0.06, -0.30 + sin(gp * PI) * 0.08, -0.30)
				act_hand_node.rotation = Vector3(0.2 * sin(gp * PI), 0.1, 0.0)
				if prop_mi != null:
					prop_mi.visible = true
		if gp >= 1.0:
			_use_gesture_t = 0.0
			if act_hand_node != null:
				act_hand_node.visible = false
	elif act_hand_node != null and act_hand_node.visible:
		act_hand_node.visible = false
	if _pipe_node != null:
		var show_pipe := _wipe_t <= 0.0 and not armed
		_pipe_node.visible = show_pipe
		if show_pipe:
			var aspect_p := get_viewport().get_visible_rect().size.aspect()
			var p_at := Vector3(0.285 * clampf(aspect_p * 0.5, 0.82, 1.08), -0.325 - gest_dip * 0.6, -0.375 - gest_fwd * 0.5) + bob * 0.85
			p_at += Vector3(-0.165 * _swing, 0.085 * _swing, -0.085 * _swing)
			p_at += Vector3(-lag_euler.y * 0.11, lag_euler.x * 0.09, _pullback * 0.5)
			p_at.y += _drop * 0.75
			var p_rot := Vector3(-0.62, 0.28, 0.52)
			p_rot += Vector3(lag_euler.x * 0.65, lag_euler.y * 0.65, roll * 0.8)
			p_rot += Vector3(-0.88 * _swing, 0.36 * _swing, 0.68 * _swing)
			var p_depth := tan(deg_to_rad(_HOLD_LENS)) / tan(deg_to_rad(_cam.fov) * 0.5)
			_pipe_node.transform = Transform3D(Basis.from_scale(Vector3(1.0, 1.0, p_depth))) * Transform3D(Basis.from_euler(p_rot), p_at)
	if _torch_node != null:
		var fl_on: bool = bool(_player.get("flashlight_enabled")) if "flashlight_enabled" in _player else _signal_fl_on
		_signal_fl_on = fl_on
		# Off-hand left patrol torch while Slot 1 iron pipe owns the right hand.
		_torch_node.visible = _wipe_t <= 0.0 and not armed and fl_on
		_update_bezel(fl_on, reduce_flash, calm, delta)

		# A narrow tablet brings its edge in and the torch with it; a long phone gives it a little more room.
		var aspect := get_viewport().get_visible_rect().size.aspect()
		var run := 0.0 if calm else _sprint_blend
		var at := Vector3(-_HOLD.x * 1.12, _HOLD.y - 0.024 - gest_dip * 0.5, _HOLD.z - gest_fwd * 0.4) + bob
		at.x *= clampf(aspect * 0.5, 0.80, 1.10)
		if is_instance_valid(_weapons):
			at.x -= _weapons.slots_over * _CLEAR_SLOTS * 0.35
		at += Vector3(0.012, -0.028, 0.018) * run + Vector3(0.0, _drop, 0.0)
		at += Vector3(-lag_euler.y * 0.13, lag_euler.x * 0.11, 0.0)
		at += Vector3(0.018, 0.008, -0.010) * maxf(0.0, _swing) + Vector3(0.0, 0.009, 0.013) * _surge
		at.y -= 0.0 if calm else _warning * 0.0035
		at.z += _pullback
		at += Vector3(-0.075, -0.300, 0.030) * lower
		var turn := Vector3(_HOLD_TURN.x, -_HOLD_TURN.y * 1.15, -_HOLD_TURN.z) + Vector3(lag_euler.x * 0.75, lag_euler.y * 0.75, lag_euler.z * 0.45 + roll)
		if not calm:
			# A hand is never quite still: the lens writes a slow, small loop while the player stands.
			turn += Vector3(sin(_breath + 0.5) * 0.0070, sin(_breath * 0.5) * 0.0085, sin(_breath * 0.5 + 1.9) * 0.0060) * (1.0 - 0.65 * _stride_blend)
		turn += Vector3(0.055, -0.140, 0.110) * run + Vector3(-0.60, 0.45, 0.0) * _pullback
		turn += Vector3(0.042, 0.0, 0.0) * _surge
		turn.x += _drop * 1.6 - 0.55 * lower
		var kick := _work_switch(calm, delta)
		at.z -= 0.0060 * kick
		turn += Vector3(0.034, -0.010, 0.022) * kick
		at += Basis.from_euler(Vector3(_HOLD_TURN.x, -_HOLD_TURN.y * 1.15, -_HOLD_TURN.z)) * _WRIST - Basis.from_euler(turn) * _WRIST
		# A room narrows the lens. Stretched along the view by as much, the torch keeps its exact outline in the picture.
		var depth := tan(deg_to_rad(_HOLD_LENS)) / tan(deg_to_rad(_cam.fov) * 0.5)
		_torch_node.transform = Transform3D(Basis.from_scale(Vector3(1.0, 1.0, depth))) * Transform3D(Basis.from_euler(turn), at)
		# Pivot at the moving lens, not the wrist. Converge on the camera ray
		# even while the housing lags on a swipe or pulls back from a wall.
		if _cone_mesh != null and _torch_node.visible:
			var aim := Vector3(0.0, 0.0, -_DUST_LENGTH - 0.34)
			var local_aim := _torch_node.transform.inverse() * aim
			_cone_mesh.basis = Basis.looking_at(local_aim - _DUST_ORIGIN)
	# A01: Recompute/clear lamp_near for ALL held items even when torch is OFF.
	_sync_near_lamp()


	if _wipe_t > 0.0 and _rag_node != null:
		_wipe_t += delta
		var p: float = clampf(_wipe_t / _wipe_dur, 0.0, 1.0)
		var sx: float = lerpf(-0.28, 0.28, p)
		var sy: float = -0.02 + sin(p * PI * 2.0) * 0.05
		_rag_node.position = Vector3(sx, sy, -0.30)
		_rag_node.rotation_degrees = Vector3(0.0, 0.0, lerpf(-18.0, 18.0, p))
		if p >= 1.0:
			_wipe_t = 0.0
			_rag_node.visible = false


## The thumb on the tail cap: it goes in with the click, springs off and comes back to rest. Returns the jolt it gives the torch, 1 to 0.
func _work_switch(calm: bool, delta: float) -> float:
	_click = 1.0 if calm else minf(1.0, _click + delta / _CLICK_SEC)
	var press := Vector3.ZERO
	var kick := 0.0
	if _click < 1.0:
		var t := _click * _CLICK_SEC
		press.z = -0.0034 * (1.0 - smoothstep(0.05, 0.11, t)) + 0.0070 * sin(PI * clampf((t - 0.08) / (_CLICK_SEC - 0.08), 0.0, 1.0))
		press.y = maxf(press.z, 0.0) * 0.45
		kick = exp(-t * 17.0) * cos(t * 24.0)
	if press != _rendered_press and _glove_mat != null:
		_rendered_press = press
		_glove_mat.set_shader_parameter(&"press", press)
	return kick


## The weight of the body in the hand: it hangs back when the player drops, and dips when the feet find the ground.
func _weigh(delta: float) -> float:
	var body := _player as CharacterBody3D
	if body == null:
		return 0.0
	if body.is_on_floor():
		if _falling < -1.2:
			_dip = clampf(_falling * 0.0075, -0.050, 0.0)
		_falling = 0.0
	else:
		_falling = body.velocity.y
	_dip *= exp(-delta * 8.5)
	return lerpf(_drop, _dip + clampf(-_falling * 0.0042, -0.012, 0.024), 1.0 - exp(-delta * 16.0))


## The close light on the housing: the street's own by power stage, or what comes back from the beam. DARK without a beam is black.
func _sync_fill() -> void:
	var stage := clampi(PowerGrid.get_stage(StringName(DistrictManager.current_district)), 0, WeaponManager.FILL_BY_STAGE.size() - 1)
	var fill := maxf(ShadowAndRestorationRig.waking(WeaponManager.FILL_BY_STAGE, stage), WeaponManager.BEAM_FILL * clampf(_beam_ramp, 0.0, 1.0))
	if is_equal_approx(fill, _rendered_fill):
		return
	_rendered_fill = fill
	if _body_mat != null:
		_body_mat.set_shader_parameter(&"fill", fill)
		_glove_mat.set_shader_parameter(&"fill", fill)
	for pm: ShaderMaterial in [_pipe_mat, _tape_mat, _sleeve_mat]:
		if pm != null:
			pm.set_shader_parameter(&"fill", fill)
	if _lens_mat != null:
		_lens_mat.set_shader_parameter(&"district_fill", 1.0 if stage > 0 else 0.0)


func _update_bezel(on: bool, steady: bool, calm: bool, delta: float) -> void:
	# Mirror the real spot, including its charge ramp, stability upgrades,
	# power upgrades, UV/Patron tint and post-Overdrive recovery. No second
	# random flicker oscillator running out of phase with the world light.
	var core_col := _TUNGSTEN_COLOR
	var eff_beam := 1.0 if on else 0.0
	_beam_ramp = eff_beam
	_warning = 0.0
	if is_instance_valid(_lamp):
		core_col = _lamp.light_color
		_beam_ramp = float(_player.get("_beam_ramp"))
		var nominal := maxf(0.001, float(_player.get("_scene_flashlight_energy")))
		var energy := float(_player.get("_base_flashlight_energy")) * _beam_ramp if steady else _lamp.light_energy
		eff_beam = clampf(energy / nominal, 0.0, 1.85) if _lamp.visible else 0.0
		if on and not steady and float(_player.get("battery")) < 0.15 * float(_player.get("battery_max")):
			_warning = smoothstep(0.01, 0.08, 1.0 - float(_player.get("_held_flicker_scale")))
			core_col = core_col.lerp(Color(1.0, 0.42, 0.08), _warning * 0.86)
	var focused := on and _player.has_method("is_beam_focused") and bool(_player.call("is_beam_focused"))
	if steady or calm or not focused:
		_surge = 0.0
	elif not _focused:
		_surge = 1.0
	else:
		_surge = move_toward(_surge, 0.0, delta / 0.19)
	_focused = focused
	# Motion and wipe animation remain per-frame. Steady beam parameters
	# and finish colours need no further render-thread writes.
	if eff_beam != _rendered_beam or core_col != _rendered_color:
		_rendered_beam = eff_beam
		_rendered_color = core_col
		if _body_mat != null:
			_body_mat.set_shader_parameter("beam_intensity", eff_beam)
			_body_mat.set_shader_parameter("tungsten_color", Vector3(core_col.r, core_col.g, core_col.b))
		if _lens_mat != null:
			_lens_mat.set_shader_parameter("beam_intensity", eff_beam)
			_lens_mat.set_shader_parameter("core_color", Vector3(core_col.r, core_col.g, core_col.b))
		if _cone_mat != null and _cone_mesh != null:
			_cone_mesh.visible = eff_beam > 0.015
			_cone_mat.set_shader_parameter("beam_color", core_col)
			_cone_mat.set_shader_parameter("intensity", _DUST_STRENGTH * eff_beam)
	_sync_fill()


func _sync_flashlight_optics() -> void:
	if _player == null or not is_instance_valid(_player) or not _player.is_inside_tree():
		return
	_optics_synced = true
	var fl := _player.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight") as SpotLight3D
	_lamp = fl
	if fl == null:
		return
	_player.set("_scene_flashlight_range", _TWILIGHT_SPOT_RANGE_M)
	if _player.has_method("refresh_flashlight_range"):
		_player.call("refresh_flashlight_range")
	else:
		fl.spot_range = _TWILIGHT_SPOT_RANGE_M
	_player.set("_scene_flashlight_energy", 56.0)
	if _player.has_method("refresh_shop_flashlight_upgrades"):
		_player.set("_default_flashlight_color", _TUNGSTEN_COLOR)
		_player.call("refresh_shop_flashlight_upgrades")
	else:
		fl.light_energy = 56.0
	fl.spot_attenuation = 0.44
	# Do not overwrite the player-owned focus, upgrade or UV cone on reparent.
	if _player.has_method("refresh_flashlight_optics"):
		_player.call("refresh_flashlight_optics")
	else:
		fl.spot_angle = 56.0
		fl.spot_angle_attenuation = 1.8
	if not _player.has_method("refresh_shop_flashlight_upgrades") and not bool(_player.get("_uv_on")):
		fl.light_color = _TUNGSTEN_COLOR
		_player.set("_flashlight_color", _TUNGSTEN_COLOR)
