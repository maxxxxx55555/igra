extends Node3D
class_name FlashlightViewmodel

## First-person worn cast-iron & brass flashlight held in a gloved hand (Sheet 1 & 2 match).
## Zero extra lights; auto-hides whenever a firearm is equipped or camera is outside FPP.

const _HAND_MESH := preload("res://assets/mesh/mesh_hand_viewmodel.res")
const _DETAIL := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")

const HOLD_OFFSET := Vector3(0.24, -0.22, -0.42)
const HOLD_ROT_DEG := Vector3(5.0, 14.0, -4.0)

var _player: Node3D = null
var _weapon_mgr: Node = null
var _lens_mat: StandardMaterial3D = null
var _bob_phase: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _has_pos: bool = false


func setup(player_node: Node3D) -> void:
	_player = player_node
	_weapon_mgr = player_node.get_node_or_null("WeaponManager")
	name = "FlashlightViewmodel"
	_build_geometry()


func _build_geometry() -> void:
	# 1. Batched cast-iron & brass flashlight body (1 draw call via ProceduralDetailMeshes.hardware())
	var body_mi := MeshInstance3D.new()
	body_mi.name = "FlashlightBody"
	body_mi.mesh = _build_barrel_mesh()
	body_mi.material_override = _DETAIL.hardware()
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body_mi)

	# 2. Warm sodium-amber emissive lens disc (toggles live with player.flashlight_enabled)
	var lens_mi := MeshInstance3D.new()
	lens_mi.name = "FlashlightLens"
	var disc := CylinderMesh.new()
	disc.top_radius = 0.036
	disc.bottom_radius = 0.036
	disc.height = 0.008
	disc.radial_segments = 14
	disc.rings = 1
	lens_mi.mesh = disc
	lens_mi.rotation.x = PI * 0.5
	lens_mi.position = Vector3(0.0, 0.0, -0.145)
	_lens_mat = StandardMaterial3D.new()
	_lens_mat.albedo_color = Color("#d4a94e")
	_lens_mat.emission_enabled = true
	_lens_mat.emission = Color("#d4a94e")
	_lens_mat.emission_energy_multiplier = 2.2
	_lens_mat.roughness = 0.20
	lens_mi.material_override = _lens_mat
	lens_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lens_mi)

	# 3. Gloved hand holding the flashlight grip (reuses existing modeled hand mesh)
	if _HAND_MESH != null:
		var hand_mi := MeshInstance3D.new()
		hand_mi.name = "FlashlightHand"
		hand_mi.mesh = _HAND_MESH
		var hmat := StandardMaterial3D.new()
		hmat.vertex_color_use_as_albedo = true
		hmat.albedo_color = Color(0.68, 0.66, 0.64)
		hmat.roughness = 0.84
		hmat.metallic = 0.0
		hand_mi.material_override = hmat
		hand_mi.position = Vector3(0.01, -0.04, 0.05)
		hand_mi.rotation_degrees = Vector3(4.0, -6.0, 0.0)
		hand_mi.scale = Vector3(0.92, 0.92, 0.92)
		hand_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(hand_mi)


func _build_barrel_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rot_z := Basis(Vector3.RIGHT, PI * 0.5)
	# Rear cap + knurled iron tube + brass collar + flared reflector head
	_append_cyl(st, rot_z, Vector3(0.0, 0.0, 0.095), 0.025, 0.025, 0.032, Color("#242c30"))
	_append_cyl(st, rot_z, Vector3(0.0, 0.0, 0.0), 0.024, 0.025, 0.165, Color("#1a2024"))
	_append_cyl(st, rot_z, Vector3(0.0, 0.0, -0.088), 0.029, 0.026, 0.024, Color("#c9a24a"))
	_append_cyl(st, rot_z, Vector3(0.0, 0.0, -0.120), 0.042, 0.029, 0.046, Color("#22282c"))
	_append_cyl(st, rot_z, Vector3(0.0, 0.0, -0.144), 0.044, 0.042, 0.012, Color("#c9a24a"))
	return st.commit()


func _append_cyl(st: SurfaceTool, basis: Basis, pos: Vector3, r_top: float, r_bot: float, h: float, tint: Color) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = r_top
	cyl.bottom_radius = r_bot
	cyl.height = h
	cyl.radial_segments = 14
	cyl.rings = 1
	var arrays := cyl.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var xf := Transform3D(basis, pos)
	for i in idxs:
		st.set_color(tint)
		st.set_normal((basis * norms[i]).normalized())
		if i < uvs.size():
			st.set_uv(uvs[i])
		st.add_vertex(xf * verts[i])


func _process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		visible = false
		return
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam == null:
		visible = false
		return
	var is_fps: bool = cam.global_position.distance_to(_player.global_position) < 2.5
	var weapon_drawn: bool = false
	if _weapon_mgr != null and is_instance_valid(_weapon_mgr) and _weapon_mgr.has_method("get_current_weapon"):
		var cur_w: Variant = _weapon_mgr.call("get_current_weapon")
		weapon_drawn = cur_w != null and is_instance_valid(cur_w) and bool((cur_w as Node3D).visible)
	var playing: bool = GameManager == null or GameManager.is_playing()
	visible = is_fps and playing and not weapon_drawn
	if not visible:
		return

	var pos_now: Vector3 = _player.global_position
	var speed: float = 0.0
	if _has_pos and delta > 0.0001:
		speed = Vector2(pos_now.x - _last_pos.x, pos_now.z - _last_pos.z).length() / delta
	_last_pos = pos_now
	_has_pos = true

	var calm: bool = SettingsManager != null and (bool(SettingsManager.get_setting("motion_comfort", false)) or bool(SettingsManager.get_setting("reduce_ui_motion", false)))
	var bob := Vector3.ZERO
	if not calm:
		_bob_phase = fposmod(_bob_phase + delta * (1.8 + minf(speed, 6.0) * 1.4), TAU)
		var amp: float = 0.003 + minf(speed / 5.0, 1.0) * 0.011
		bob = Vector3(sin(_bob_phase) * amp, absf(cos(_bob_phase)) * -amp * 0.9, 0.0)

	var rot := Basis.from_euler(Vector3(deg_to_rad(HOLD_ROT_DEG.x), deg_to_rad(HOLD_ROT_DEG.y), deg_to_rad(HOLD_ROT_DEG.z)))
	global_transform = cam.global_transform * Transform3D(rot, HOLD_OFFSET + bob)

	if _lens_mat != null:
		var lit: bool = bool(_player.get("flashlight_enabled"))
		_lens_mat.emission_enabled = lit
		_lens_mat.emission_energy_multiplier = 2.2 if lit else 0.0
