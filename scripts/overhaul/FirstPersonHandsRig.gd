class_name FirstPersonHandsRig
extends Node3D

## Restrained First-Person Held-Item Rig (Pack 2A Extra).
## Player sees ONLY what is currently held in their hands:
## - Weathered Soviet steel & brushed brass flashlight tube in lower-right peripheral view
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
	var body := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.022
	cyl.bottom_radius = 0.020
	cyl.height = 0.21
	cyl.radial_segments = 14
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.14, 0.16, 0.17)
	steel.metallic = 0.72
	steel.roughness = 0.48
	cyl.material = steel
	body.mesh = cyl
	body.rotation_degrees.x = 90.0
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_torch_node.add_child(body)

	var bezel := MeshInstance3D.new()
	var rim := CylinderMesh.new()
	rim.top_radius = 0.028
	rim.bottom_radius = 0.024
	rim.height = 0.036
	rim.radial_segments = 14
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.48, 0.39, 0.23)
	brass.metallic = 0.80
	brass.roughness = 0.36
	rim.material = brass
	bezel.mesh = rim
	bezel.position = Vector3(0.0, 0.0, -0.11)
	bezel.rotation_degrees.x = 90.0
	bezel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_torch_node.add_child(bezel)

	_torch_node.position = Vector3(0.24, -0.21, -0.34)
	_torch_node.rotation_degrees = Vector3(4.0, 5.0, -4.0)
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
		_torch_node.position = Vector3(0.24 + bob_x, -0.21 - bob_y + sprint_dip, -0.34 + _pullback)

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
