class_name FirstPersonHandsRig
extends Node3D

## Restrained First-Person Held-Item Rig (Pack 2A Extra).
## Player sees ONLY what is currently held in their hands:
## - Matte gunmetal flashlight tube in lower-right peripheral view
##   with natural walk bob, smooth sprint dip, and wall-proximity pull-back (never clips walls).
## - Textured damp rag sweeping cleanly across the camera lens when wiping raindrops.

var _player: Node3D = null
var _cam: Camera3D = null
var _torch_node: Node3D = null
var _rag_node: MeshInstance3D = null
var _bob_t: float = 0.0
var _wipe_t: float = 0.0
var _wipe_dur: float = 0.0
var _pullback: float = 0.0
var _wall_ray_cd: float = 0.0


func setup(player_node: Node3D) -> void:
	_player = player_node
	name = "FirstPersonHandsRig"
	if _torch_node == null:
		_build_torch()
	if _rag_node == null:
		_build_rag()


func _build_torch() -> void:
	_torch_node = Node3D.new()
	_torch_node.name = "HeldFlashlight"
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.021
	barrel.bottom_radius = 0.019
	barrel.height = 0.20
	barrel.radial_segments = 12
	barrel.rings = 0

	var head := CylinderMesh.new()
	head.top_radius = 0.025
	head.bottom_radius = 0.021
	head.height = 0.032
	head.radial_segments = 12
	head.rings = 0

	var gunmetal := StandardMaterial3D.new()
	gunmetal.albedo_color = Color(0.086, 0.102, 0.118)  # #161a1e matte anodized
	gunmetal.metallic = 0.10
	gunmetal.roughness = 0.95
	gunmetal.metallic_specular = 0.05

	# Tarnished brushed-brass bezel (#c99236) — warm, never a white blob.
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.788, 0.573, 0.212)
	brass.metallic = 0.72
	brass.roughness = 0.46

	# Recessed reflector + tinted lens with a restrained tungsten glow (#f0c46c).
	var lens := StandardMaterial3D.new()
	lens.albedo_color = Color(0.32, 0.24, 0.12)
	lens.emission = Color(0.941, 0.769, 0.424)
	lens.emission_energy_multiplier = 0.35
	lens.metallic = 0.30
	lens.roughness = 0.25

	var cylinder_basis := Basis(Vector3.RIGHT, PI / 2.0)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(gunmetal)
	# Front half only: barrel, then three subtle cooling fins. Rear half is off-screen.
	surface.append_from(barrel, 0, Transform3D(cylinder_basis, Vector3.ZERO))
	for fin_i in range(3):
		var fin := CylinderMesh.new()
		fin.top_radius = 0.0208
		fin.bottom_radius = 0.0208
		fin.height = 0.003
		fin.radial_segments = 12
		fin.rings = 0
		surface.append_from(fin, 0, Transform3D(cylinder_basis, Vector3(0.0, 0.0, -0.040 + float(fin_i) * 0.018)))
	surface.append_from(head, 0, Transform3D(cylinder_basis, Vector3(0.0, 0.0, -0.105)))
	# Brass bezel ring at the front lip.
	var bezel := CylinderMesh.new()
	bezel.top_radius = 0.0255
	bezel.bottom_radius = 0.0255
	bezel.height = 0.009
	bezel.radial_segments = 12
	bezel.rings = 0
	surface.set_material(brass)
	surface.append_from(bezel, 0, Transform3D(cylinder_basis, Vector3(0.0, 0.0, -0.124)))
	# Recessed reflector / tinted lens (third and final draw).
	var glass := CylinderMesh.new()
	glass.top_radius = 0.020
	glass.bottom_radius = 0.020
	glass.height = 0.002
	glass.radial_segments = 12
	glass.rings = 0
	surface.set_material(lens)
	surface.append_from(glass, 0, Transform3D(cylinder_basis, Vector3(0.0, 0.0, -0.130)))

	var torch_mesh := MeshInstance3D.new()
	torch_mesh.name = "TorchMesh"
	torch_mesh.mesh = surface.commit()
	torch_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_torch_node.add_child(torch_mesh)

	_torch_node.position = Vector3(0.27, -0.24, -0.36)
	_torch_node.rotation_degrees = Vector3(4.0, 6.0, -4.0)
	add_child(_torch_node)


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
	add_child(_rag_node)


func trigger_rag_wipe(duration_sec: float = 0.75) -> void:
	if bool(SettingsManager.get_setting("reduce_camera_motion", false)):
		return
	_wipe_dur = maxf(0.2, duration_sec)
	_wipe_t = 0.001
	if _rag_node != null:
		_rag_node.visible = true


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if _player == null or not is_instance_valid(_player):
		return
	if _cam == null or not is_instance_valid(_cam):
		_cam = get_viewport().get_camera_3d()
		if _cam != null and get_parent() != _cam:
			if get_parent() != null:
				get_parent().remove_child(self)
			_cam.add_child(self)
			transform = Transform3D.IDENTITY

	var speed: float = 0.0
	if _player is CharacterBody3D:
		var vel := (_player as CharacterBody3D).velocity
		speed = Vector2(vel.x, vel.z).length()
	var sprinting: bool = speed > 4.2
	_bob_t += delta * (8.5 if sprinting else (6.0 if speed > 0.3 else 1.4))
	var bob_x: float = sin(_bob_t) * (0.014 if sprinting else (0.008 if speed > 0.3 else 0.002))
	var bob_y: float = absf(cos(_bob_t)) * (0.012 if sprinting else (0.007 if speed > 0.3 else 0.0015))

	if bool(SettingsManager.get_setting("reduce_camera_motion", false)):
		bob_x = 0.0
		bob_y = 0.0

	# Wall proximity pullback (throttled to 10 Hz) so held torch never clips into doors/walls
	_wall_ray_cd -= delta
	if _wall_ray_cd <= 0.0 and _cam != null and _cam.is_inside_tree():
		_wall_ray_cd = 0.10
		var w3d := _cam.get_world_3d()
		if w3d != null:
			var f := -_cam.global_transform.basis.z
			var q := PhysicsRayQueryParameters3D.create(_cam.global_position, _cam.global_position + f * 0.75)
			if _player is CollisionObject3D:
				q.exclude = [(_player as CollisionObject3D).get_rid()]
			var hit := w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var d: float = _cam.global_position.distance_to(hit["position"] as Vector3)
				_pullback = clampf((0.75 - d) * 0.28, 0.0, 0.14)
			else:
				_pullback = 0.0

	if _torch_node != null:
		var fl_on: bool = bool(_player.get("flashlight_enabled")) if "flashlight_enabled" in _player else true
		_torch_node.visible = fl_on and _wipe_t <= 0.0
		var sprint_dip: float = -0.045 if sprinting else 0.0
		_torch_node.position = Vector3(0.27 + bob_x, -0.24 - bob_y + sprint_dip, -0.36 + _pullback)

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
