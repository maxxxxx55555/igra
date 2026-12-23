class_name FirstPersonHandsRig
extends Node3D

## Camera-local wrist and lamp. The player owns aim, power and focus.
## The brass light pipe, collar and glove share the existing body surface.

const _TACTICAL_SHADER := preload("res://assets/shaders/viewmodel_tactical_pbr.gdshader")
const _CONE_SHADER := preload("res://assets/shaders/flashlight_cone.gdshader")
const _TUNGSTEN_COLOR := Color(1.0, 0.886, 0.690, 1.0)  # #ffe2b0
const _MAX_SAFE_DT: float = 0.05
const _TWILIGHT_SPOT_RANGE_M: float = 22.0
const _DUST_ORIGIN := Vector3(0.0, 0.0, -0.1425)
const _DUST_LENGTH := 3.25
const _DUST_STRENGTH := 0.024

var _player: Node3D = null
var _cam: Camera3D = null
var _torch_node: Node3D = null
var _rag_node: MeshInstance3D = null
var _cone_mesh: MeshInstance3D = null
var _body_mat: ShaderMaterial = null
var _lens_mat: ShaderMaterial = null
var _cone_mat: ShaderMaterial = null
var _reparenting: bool = false

var _bob_t: float = 0.0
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
var _rendered_ramp := -1.0
var _rendered_beam := -1.0
var _rendered_district_fill := -1.0
var _rendered_color := Color.TRANSPARENT
var _lamp: SpotLight3D
var _weapons: WeaponManager
var _tuck := 0.0
var _warning := 0.0
var _surge := 0.0
var _focused := false
var _swing := 0.0
var _follow_sec := 0.0
var _lag_basis: Basis = Basis.IDENTITY
var _lag_ready: bool = false
var _optics_synced: bool = false
var _signal_fl_on: bool = true

const _BODY_BARREL_ON: Vector3 = Vector3(0.086, 0.102, 0.118)
const _BODY_BARREL_OFF: Vector3 = Vector3(0.012, 0.015, 0.020)
const _BODY_FIN_ON: Vector3 = Vector3(0.078, 0.084, 0.092)
const _BODY_FIN_OFF: Vector3 = Vector3(0.016, 0.020, 0.026)
# Linear values (a Vector3 is not converted): tarnished brass, #7d6336 with the shine gone.
const _BODY_BRASS_ON: Vector3 = Vector3(0.118, 0.094, 0.060)
const _BODY_BRASS_OFF: Vector3 = Vector3(0.026, 0.020, 0.011)
const _BODY_TARNISH_ON: Vector3 = Vector3(0.050, 0.042, 0.030)
const _BODY_TARNISH_OFF: Vector3 = Vector3(0.018, 0.013, 0.006)
const _MOON_RIM_ON: Vector3 = Vector3(0.095, 0.120, 0.150)
const _MOON_RIM_OFF: Vector3 = Vector3(0.032, 0.048, 0.072)


func setup(player_node: Node3D) -> void:
	_player = player_node
	_rendered_beam = -1.0
	_rendered_district_fill = -1.0
	_rendered_ramp = -1.0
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
	if _rag_node == null:
		_build_rag()
	_sync_district_fill()
	_apply_viewmodel_brightness(_beam_ramp)
	call_deferred("_attach_to_camera")
	call_deferred("_sync_flashlight_optics")


func _on_flashlight_state_changed(enabled: bool) -> void:
	_signal_fl_on = enabled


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
	_lens_mat = null
	_cone_mat = null
	_cone_mesh = null
	_torch_node = null
	_rag_node = null
	_player = null
	_cam = null
	_lag_ready = false


func _build_torch() -> void:
	_torch_node = Node3D.new()
	_torch_node.name = "HeldFlashlight"

	# 1) Draw Call 1: Single lathe-machined tactical body (anodized barrel + cooling fins + brass bezel + recessed parabolic reflector/core)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 24
	# Profile points along -Z: [z, radius, zone_r (0=barrel, 0.35=fins, 0.70=brass, 1.0=reflector), detail_g, uv_y]
	var profile: Array[Array] = [
		# Rear anodized barrel (clipped cleanly off right edge of screen)
		[0.165, 0.0235, 0.00, 0.50, 0.02],
		[0.015, 0.0235, 0.00, 0.50, 0.45],
		[-0.022, 0.0238, 0.00, 0.55, 0.58],
		[-0.026, 0.0268, 0.35, 0.85, 0.60],
		# Machined cooling fins (3 crisp narrow milled heatsink rings)
		[-0.032, 0.0292, 0.35, 1.00, 0.62],
		[-0.035, 0.0292, 0.35, 1.00, 0.63],
		[-0.037, 0.0260, 0.35, 0.25, 0.64],
		[-0.041, 0.0260, 0.35, 0.25, 0.65],
		[-0.043, 0.0295, 0.35, 1.00, 0.66],
		[-0.047, 0.0295, 0.35, 1.00, 0.67],
		[-0.049, 0.0260, 0.35, 0.25, 0.68],
		[-0.053, 0.0260, 0.35, 0.25, 0.69],
		[-0.055, 0.0300, 0.35, 1.00, 0.70],
		[-0.060, 0.0300, 0.35, 1.00, 0.72],
		[-0.065, 0.0332, 0.35, 0.90, 0.74],
		# Milled tarnished brushed-brass bezel collar & tactical crown
		[-0.068, 0.0342, 0.70, 0.96, 0.76],
		[-0.075, 0.0342, 0.70, 0.84, 0.78],
		[-0.077, 0.0328, 0.35, 0.22, 0.79],
		[-0.103, 0.0328, 0.35, 0.78, 0.84],
		[-0.107, 0.0356, 0.70, 0.96, 0.85],
		[-0.116, 0.0356, 0.70, 0.88, 0.87],
		# One shallow machined waist, then a rolled lip. The lamp warms the lip
		# in a gradient: no ring thinner than a pixel is left to break up.
		[-0.121, 0.0344, 0.70, 0.42, 0.89],
		[-0.126, 0.0348, 0.70, 0.62, 0.91],
		[-0.131, 0.0362, 0.70, 0.94, 0.93],
		[-0.137, 0.0360, 0.70, 0.90, 0.95],
		[-0.141, 0.0340, 0.70, 0.80, 0.96],
		[-0.1425, 0.0312, 0.70, 0.66, 0.97],
		# The seat falls away behind the lip; the lens sits clear of it.
		[-0.139, 0.0292, 0.70, 0.30, 0.98],
		[-0.130, 0.0284, 0.70, 0.18, 0.99],
		[-0.130, 0.0272, 1.00, 0.98, 0.99],
		# Deeply recessed parabolic reflector dish + center tungsten emitter core
		[-0.118, 0.0205, 1.00, 0.74, 0.99],
		[-0.105, 0.0130, 1.00, 0.48, 0.99],
		[-0.096, 0.0062, 1.00, 0.22, 1.00],
		[-0.094, 0.0026, 1.00, 0.05, 1.00],
		[-0.093, 0.0001, 1.00, 0.00, 1.00],
	]
	for p_idx in range(profile.size() - 1):
		var a: Array = profile[p_idx]
		var b: Array = profile[p_idx + 1]
		var za: float = float(a[0])
		var ra: float = float(a[1])
		var zra: float = float(a[2])
		var dga: float = float(a[3])
		var uva: float = float(a[4])
		var zb: float = float(b[0])
		var rb: float = float(b[1])
		var zrb: float = float(b[2])
		var dgb: float = float(b[3])
		var uvb: float = float(b[4])

		var dz: float = zb - za
		var dr: float = rb - ra
		var n_len: float = maxf(0.0001, sqrt(dz * dz + dr * dr))
		var nr: float = -dz / n_len
		var nz: float = dr / n_len

		for s in range(segs):
			var u0: float = float(s) / float(segs)
			var u1: float = float(s + 1) / float(segs)
			var ang0: float = u0 * TAU
			var ang1: float = u1 * TAU
			var c0: float = cos(ang0)
			var s0: float = sin(ang0)
			var c1: float = cos(ang1)
			var s1: float = sin(ang1)

			var p00 := Vector3(c0 * ra, s0 * ra, za)
			var p10 := Vector3(c1 * ra, s1 * ra, za)
			var p11 := Vector3(c1 * rb, s1 * rb, zb)
			var p01 := Vector3(c0 * rb, s0 * rb, zb)

			var n0 := Vector3(c0 * nr, s0 * nr, nz).normalized()
			var n1 := Vector3(c1 * nr, s1 * nr, nz).normalized()
			# A segment is one material. Blending the zone across it would pass
			# through every finish in between and draw a bright hairline.
			var zone := minf(zra, zrb)
			var col_a := Color(zone, dga, 0.0, 1.0)
			var col_b := Color(zone, dgb, 0.0, 1.0)

			st.set_normal(n0); st.set_color(col_a); st.set_uv(Vector2(u0, uva)); st.add_vertex(p00)
			st.set_normal(n1); st.set_color(col_a); st.set_uv(Vector2(u1, uva)); st.add_vertex(p10)
			st.set_normal(n1); st.set_color(col_b); st.set_uv(Vector2(u1, uvb)); st.add_vertex(p11)

			st.set_normal(n0); st.set_color(col_a); st.set_uv(Vector2(u0, uva)); st.add_vertex(p00)
			st.set_normal(n1); st.set_color(col_b); st.set_uv(Vector2(u1, uvb)); st.add_vertex(p11)
			st.set_normal(n0); st.set_color(col_b); st.set_uv(Vector2(u0, uvb)); st.add_vertex(p01)

	# Rounded thumb resting across the knurled grip. Bake once, not a
	# separate material or a new model tick.
	var pad := SphereMesh.new()
	pad.radius = 1.0
	pad.height = 2.0
	pad.radial_segments = 12
	pad.rings = 5
	var data := pad.surface_get_arrays(0)
	_glove_pad(st, data, Vector3(-0.019, -0.018, 0.045), Vector3(0.032, 0.043, 0.050), -0.26)
	_glove_pad(st, data, Vector3(-0.026, 0.009, 0.009), Vector3(0.016, 0.018, 0.035), 0.38)
	_glove_pad(st, data, Vector3(-0.023, 0.017, -0.015), Vector3(0.015, 0.014, 0.018), 0.10)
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

	# 2) Draw Call 2: Tinted recessed front glass lens
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.0270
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
	front_lens.position = Vector3(0.0, 0.0, -0.1315)
	front_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	front_lens.layers = 2
	_torch_node.add_child(front_lens)

	# 3) Draw Call 3: Soft volumetric beam cone emerging from bezel
	var cone_st := SurfaceTool.new()
	cone_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c_segs: int = 24
	var r_near: float = 0.030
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

	_torch_node.position = Vector3(0.49, -0.11, -0.34)
	_torch_node.rotation_degrees = Vector3(6.0, 32.0, -6.0)
	add_child(_torch_node)


func _glove_pad(st: SurfaceTool, data: Array, center: Vector3, radii: Vector3, turn: float) -> void:
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var order: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var pad_basis := Basis(Vector3.RIGHT, turn)
	for i in order:
		st.set_normal((pad_basis * (normals[i] / radii)).normalized())
		# Blue marks the glove for the shader.
		st.set_color(Color(0.0, 0.12, 1.0))
		st.set_uv(uv[i] * 0.42 + Vector2(0.0, 0.23))
		st.add_vertex(center + pad_basis * (vertices[i] * radii))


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
	# Every gun brings both of its own hands. The torch leaves the frame at once
	# and rises again from below when the gun is lowered; the player's beam stays on.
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
	# Blend gait weights continuously: landing, walking and sprinting share one phase.
	var follow := 1.0 - exp(-delta * 12.0)
	_stride_blend = lerpf(_stride_blend, smoothstep(0.08, 2.9, speed), follow)
	_sprint_blend = lerpf(_sprint_blend, smoothstep(3.3, 4.8, speed), follow)
	_bob_t = fmod(_bob_t + delta * lerpf(1.4, minf(speed, 4.8) * 2.0, _stride_blend), TAU)
	var bob_x := 0.0 if calm else sin(_bob_t) * (0.0012 + 0.0036 * _stride_blend + 0.0030 * _sprint_blend)
	var bob_y := 0.0 if calm else (0.5 + 0.5 * cos(2.0 * _bob_t)) * (0.001 + 0.003 * _stride_blend + 0.0035 * _sprint_blend)

	# Look-lag sway (trailing camera rotation smoothly, clamped tight so bezel never enters center text)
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
		if ang > 0.055:
			trail = Quaternion(trail.get_axis(), 0.055)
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

	# Aspect-aware right-edge framing: rear half stays cleanly clipped off the right border
	# and front bezel stays well clear of the center-bottom tutorial/subtitle box at 1280x720 and mobile ratios.
	if _torch_node != null:
		var aspect: float = 16.0 / 9.0
		var half_tan_y: float = tan(deg_to_rad(40.0))
		var vp := get_viewport()
		if vp != null:
			var vsz := vp.get_visible_rect().size
			if vsz.y > 1.0:
				aspect = vsz.x / vsz.y
		if _cam != null:
			half_tan_y = tan(deg_to_rad(_cam.fov * 0.5))
		var base_z: float = -0.34
		var edge_x: float = (-base_z) * half_tan_y * aspect
		var edge_y: float = (-base_z) * half_tan_y

		var fl_on: bool = bool(_player.get("flashlight_enabled")) if "flashlight_enabled" in _player else _signal_fl_on
		_signal_fl_on = fl_on
		_torch_node.visible = _wipe_t <= 0.0 and not armed
		_update_bezel(fl_on, reduce_flash, calm, delta)
		var sprint_dip := 0.0 if calm else -0.022 * _sprint_blend

		var anchor_x := edge_x * (0.947 + lower * 0.47) + bob_x + _pullback * 0.30 - _swing * 0.037
		var anchor_y := -edge_y * (0.38 + lower * 0.82) - bob_y + sprint_dip
		anchor_y += _swing * 0.018 + _surge * 0.009 - (0.0 if calm else _warning * 0.0035)
		var anchor_z := base_z + _pullback + lower * 0.025 + _surge * 0.013 - _swing * 0.028
		_torch_node.position = Vector3(anchor_x, anchor_y, anchor_z)
		_torch_node.rotation = Vector3(
			deg_to_rad(4.5) + lag_euler.x * 0.55 - _pullback * 0.6 - lower * 0.28 + _surge * 0.042,
			deg_to_rad(12.0) + lag_euler.y * 0.55 - _pullback * 0.4,
			deg_to_rad(-4.5) + lag_euler.z * 0.35 - _swing * 0.13
		)

		# Pivot at the moving lens, not the wrist. Converge on the camera ray
		# even while the housing lags on a swipe or pulls back from a wall.
		if _cone_mesh != null and _torch_node.visible:
			var aim := Vector3(0.0, 0.0, base_z - _DUST_LENGTH)
			var local_aim := _torch_node.transform.inverse() * aim
			_cone_mesh.basis = Basis.looking_at(local_aim - _DUST_ORIGIN)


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


func _sync_district_fill() -> void:
	var fill := 1.0 if PowerGrid.get_stage(StringName(DistrictManager.current_district)) > DistrictData.Stage.DARK else 0.0
	if fill == _rendered_district_fill:
		return
	_rendered_district_fill = fill
	if _body_mat != null:
		_body_mat.set_shader_parameter(&"district_fill", fill)
	if _lens_mat != null:
		_lens_mat.set_shader_parameter(&"district_fill", fill)


func _update_bezel(on: bool, steady: bool, calm: bool, delta: float) -> void:
	_sync_district_fill()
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
	if _beam_ramp != _rendered_ramp:
		_rendered_ramp = _beam_ramp
		_apply_viewmodel_brightness(clampf(_beam_ramp, 0.0, 1.0))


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


func _apply_viewmodel_brightness(light_mix: float) -> void:
	if _body_mat == null:
		return
	var m: float = clampf(light_mix, 0.0, 1.0)
	_body_mat.set_shader_parameter("barrel_color", _BODY_BARREL_OFF.lerp(_BODY_BARREL_ON, m))
	_body_mat.set_shader_parameter("fin_color", _BODY_FIN_OFF.lerp(_BODY_FIN_ON, m))
	_body_mat.set_shader_parameter("brass_color", _BODY_BRASS_OFF.lerp(_BODY_BRASS_ON, m))
	_body_mat.set_shader_parameter("brass_tarnish", _BODY_TARNISH_OFF.lerp(_BODY_TARNISH_ON, m))
	_body_mat.set_shader_parameter("moon_rim_color", _MOON_RIM_OFF.lerp(_MOON_RIM_ON, m))
