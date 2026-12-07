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
var _wall_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _sway: Vector3 = Vector3.ZERO
var _sway_velocity: Vector3 = Vector3.ZERO
const TORCH_REST: Vector3 = Vector3(0.27, -0.24, -0.36)
const SWAY_FREQUENCY: float = 24.0


func setup(player_node: Node3D) -> void:
	_player = player_node
	top_level = true
	if _player is CollisionObject3D:
		_wall_ray.exclude = [(_player as CollisionObject3D).get_rid()]
	_wall_ray.collision_mask = 1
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
	gunmetal.albedo_color = Color(0.10, 0.115, 0.125)
	gunmetal.metallic = 0.22
	gunmetal.roughness = 0.84
	gunmetal.metallic_specular = 0.14

	var cylinder_basis := Basis(Vector3.RIGHT, PI / 2.0)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.append_from(barrel, 0, Transform3D(cylinder_basis, Vector3.ZERO))
	surface.append_from(head, 0, Transform3D(cylinder_basis, Vector3(0.0, 0.0, -0.105)))
	surface.set_material(gunmetal)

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
	if _reduce_motion() or not is_finite(duration_sec):
		return
	_wipe_dur = maxf(0.2, duration_sec)
	_wipe_t = 0.001
	if _rag_node != null:
		_rag_node.visible = true


func _reduce_motion() -> bool:
	return bool(SettingsManager.get_setting("reduce_ui_motion", false)) \
		or bool(SettingsManager.get_setting("reduce_camera_motion", false))


func _physics_process(delta: float) -> void:
	delta = AntiTunnelCollisionGuard.safe_delta(delta)
	if delta <= 0.0 or get_tree().paused or not is_instance_valid(_player):
		return
	_cam = get_viewport().get_camera_3d()
	if not is_instance_valid(_cam) or not is_instance_valid(_torch_node):
		visible = false
		return
	visible = not _player.has_method(&"_is_fps_view") or bool(_player.call(&"_is_fps_view"))
	if not visible:
		return
	global_transform = _cam.global_transform
	var speed: float = 0.0
	if _player is CharacterBody3D:
		var velocity: Vector3 = (_player as CharacterBody3D).velocity
		speed = Vector2(velocity.x, velocity.z).length()
	var sprinting: bool = speed > 4.2
	var calm: bool = _reduce_motion()
	var bob: Vector3 = Vector3.ZERO
	if not calm:
		_bob_t = fposmod(_bob_t + delta * (8.5 if sprinting else (6.0 if speed > 0.3 else 1.4)), TAU)
		var amplitude: float = 0.014 if sprinting else (0.008 if speed > 0.3 else 0.002)
		bob = Vector3(sin(_bob_t) * amplitude, -absf(cos(_bob_t)) * amplitude * 0.8, 0.0)
		if sprinting:
			bob.y -= 0.045
		if _player.has_method(&"get_melee_pose"):
			var pose: float = float(_player.call(&"get_melee_pose"))
			bob += Vector3(-0.08, 0.075, -0.05) * pose

	_wall_ray_cd -= delta
	if _wall_ray_cd <= 0.0:
		_wall_ray_cd = 0.05
		_wall_ray.from = _cam.global_position
		_wall_ray.to = _wall_ray.from - _cam.global_basis.z * 0.75
		var hit: Dictionary = _cam.get_world_3d().direct_space_state.intersect_ray(_wall_ray)
		_pullback = clampf((0.75 - _wall_ray.from.distance_to(hit.position)) * 0.28, 0.0, 0.14) if not hit.is_empty() else 0.0

	var target: Vector3 = bob + Vector3.BACK * _pullback
	if calm:
		_sway = target
		_sway_velocity = Vector3.ZERO
		_wipe_t = 0.0
		_rag_node.visible = false
	else:
		var offset: Vector3 = _sway - target
		var slope: Vector3 = _sway_velocity + offset * SWAY_FREQUENCY
		var decay: float = exp(-SWAY_FREQUENCY * delta)
		_sway = target + (offset + slope * delta) * decay
		_sway_velocity = (_sway_velocity - slope * SWAY_FREQUENCY * delta) * decay
	_torch_node.position = TORCH_REST + _sway
	_torch_node.visible = bool(_player.get(&"flashlight_enabled")) and _wipe_t <= 0.0

	if _wipe_t > 0.0:
		_wipe_t += delta
		var progress: float = clampf(_wipe_t / _wipe_dur, 0.0, 1.0)
		_rag_node.position = Vector3(lerpf(-0.28, 0.28, progress), -0.02 + sin(progress * TAU) * 0.05, -0.30)
		_rag_node.rotation_degrees.z = lerpf(-18.0, 18.0, progress)
		if progress >= 1.0:
			_wipe_t = 0.0
			_rag_node.visible = false
