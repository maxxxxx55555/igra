class_name AntiTunnelCollisionGuard
extends Node

## Hard anti-walk-through & anti-tunneling guard for multi-story buildings & player movement.

@export var max_delta_sec: float = 0.05
@export var max_substep_distance_m: float = 0.15
@export var max_substeps: int = 8
@export var min_safe_margin_m: float = 0.045
@export var world_collision_layer: int = 1
@export var auto_harden_world_on_ready: bool = true
@export var auto_create_missing_static_colliders: bool = true

var _last_safe_transform: Transform3D = Transform3D.IDENTITY
var _has_safe_transform: bool = false
var _sweep: PhysicsTestMotionParameters3D = PhysicsTestMotionParameters3D.new()
var _contact: PhysicsTestMotionResult3D = PhysicsTestMotionResult3D.new()

const DECORATIVE_NAME_TOKENS: Array[String] = [
	"sky", "fog", "cloud", "dust", "rain", "puddle", "decal",
	"light", "glow", "halo", "beam", "cone", "particle", "grass", "leaf", "wire", "cable"
]


func _ready() -> void:
	var parent_body: CharacterBody3D = get_parent() as CharacterBody3D
	if parent_body != null:
		if parent_body.safe_margin < min_safe_margin_m:
			parent_body.safe_margin = min_safe_margin_m
		if (parent_body.collision_mask & world_collision_layer) == 0:
			parent_body.collision_mask |= world_collision_layer
		_last_safe_transform = parent_body.global_transform
		_has_safe_transform = true
	if auto_harden_world_on_ready and get_tree() != null and get_tree().current_scene != null:
		call_deferred("harden_world_colliders", get_tree().current_scene)


static func safe_delta(delta: float) -> float:
	return clampf(delta, 0.0, 0.05) if is_finite(delta) else 0.0


func move_guarded(body: CharacterBody3D, desired_velocity: Vector3, delta: float) -> Vector3:
	if not is_instance_valid(body) or not body.is_inside_tree():
		return Vector3.ZERO
	var dt: float = minf(safe_delta(delta), safe_delta(max_delta_sec))
	var physics_dt: float = body.get_physics_process_delta_time()
	if dt <= 0.0 or not is_finite(physics_dt) or physics_dt <= 0.0:
		body.velocity = Vector3.ZERO
		return body.velocity

	var start: Transform3D = body.global_transform
	if not start.is_finite():
		if _has_safe_transform:
			body.global_transform = _last_safe_transform
		body.velocity = Vector3.ZERO
		return body.velocity

	var safe_velocity: Vector3 = _sanitize_vec3(desired_velocity)
	var motion: Vector3 = safe_velocity * dt
	var step_distance: float = maxf(0.05, max_substep_distance_m)
	var contact_normal: Vector3 = Vector3.ZERO
	var contact_position: Vector3 = start.origin
	if motion.length_squared() > step_distance * step_distance:
		var steps: int = clampi(ceili(motion.length() / step_distance), 1, maxi(1, max_substeps))
		_sweep.motion = motion / float(steps)
		_sweep.from = start
		_sweep.margin = body.safe_margin
		# Sweep the body's actual shapes in all axes, including its feet.
		for _step: int in range(steps):
			if PhysicsServer3D.body_test_motion(body.get_rid(), _sweep, _contact):
				contact_normal = _contact.get_collision_normal()
				contact_position = _sweep.from.origin + _contact.get_travel()
				break
			_sweep.from.origin += _sweep.motion

	# Step the slide solver once so it preserves floor snap and platform motion.
	var time_scale: float = dt / physics_dt
	body.velocity = safe_velocity * time_scale
	body.move_and_slide()
	var end: Transform3D = body.global_transform
	var crossed_contact: bool = contact_normal != Vector3.ZERO and not body.is_on_floor() \
		and (end.origin - contact_position).dot(contact_normal) < -body.safe_margin * 2.0
	if not end.is_finite() or (crossed_contact and body.get_slide_collision_count() == 0):
		body.global_transform = start
		body.velocity = Vector3.ZERO
		return body.velocity
	_last_safe_transform = end
	_has_safe_transform = true
	body.velocity = _sanitize_vec3(body.velocity / time_scale)
	return body.velocity


func harden_world_colliders(root: Node) -> Dictionary:
	var hardened_concave: int = 0
	var fixed_layers: int = 0
	var generated_colliders: int = 0
	var stack: Array[Node] = [root]

	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)

		if node is CollisionShape3D:
			var cs: CollisionShape3D = node as CollisionShape3D
			if cs.shape is ConcavePolygonShape3D:
				var concave: ConcavePolygonShape3D = cs.shape as ConcavePolygonShape3D
				if not concave.backface_collision:
					concave.backface_collision = true
					hardened_concave += 1
		elif node is StaticBody3D and not _is_inside_dynamic_entity(node):
			var sb: StaticBody3D = node as StaticBody3D
			if (sb.collision_layer & world_collision_layer) == 0:
				sb.collision_layer |= world_collision_layer
				fixed_layers += 1
		elif auto_create_missing_static_colliders and node is MeshInstance3D:
			var mi: MeshInstance3D = node as MeshInstance3D
			if mi.visible and mi.mesh != null and not _is_decorative(mi.name) and not _has_associated_collider(mi):
				if not _is_inside_dynamic_entity(mi):
					var local_aabb: AABB = mi.get_aabb()
					if local_aabb.size.x >= 0.35 and local_aabb.size.y >= 1.2 and local_aabb.size.z >= 0.35 and _is_boxy_building_or_wall(mi.name, local_aabb):
						_attach_box_collider(mi, local_aabb)
					else:
						mi.create_trimesh_collision()
						for new_child in mi.get_children():
							if new_child is StaticBody3D:
								(new_child as StaticBody3D).collision_layer |= world_collision_layer
								for gc in new_child.get_children():
									if gc is CollisionShape3D and (gc as CollisionShape3D).shape is ConcavePolygonShape3D:
										((gc as CollisionShape3D).shape as ConcavePolygonShape3D).backface_collision = true
					generated_colliders += 1

	return {
		"hardened_concave_shapes": hardened_concave,
		"fixed_static_layers": fixed_layers,
		"runtime_generated_colliders": generated_colliders,
	}


func _attach_box_collider(mi: MeshInstance3D, local_aabb: AABB) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = "AutoSolidBody"
	sb.collision_layer = world_collision_layer
	sb.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(maxf(0.4, local_aabb.size.x), maxf(0.4, local_aabb.size.y), maxf(0.4, local_aabb.size.z))
	cs.shape = box
	cs.position = local_aabb.get_center()
	sb.add_child(cs)
	mi.add_child(sb)


func _is_boxy_building_or_wall(node_name: String, aabb: AABB) -> bool:
	var ln: String = node_name.to_lower()
	for tok in ["building", "house", "block", "tower", "facade", "wall", "fence", "pillar", "khrushch", "panel"]:
		if ln.contains(tok):
			return true
	return aabb.size.y >= 3.5 and aabb.size.x >= 2.0 and aabb.size.z >= 2.0


func _is_decorative(node_name: String) -> bool:
	var lower: String = node_name.to_lower()
	for tok in DECORATIVE_NAME_TOKENS:
		if lower.contains(tok):
			return true
	return false


func _is_inside_dynamic_entity(node: Node) -> bool:
	var p: Node = node.get_parent()
	while p != null:
		if p is CharacterBody3D or p is RigidBody3D or p is Skeleton3D or p is Area3D:
			return true
		var ln: String = p.name.to_lower()
		if ln.contains("pickup") or ln.contains("scrap") or ln.contains("item") or ln.contains("player") or ln.contains("enemy"):
			return true
		p = p.get_parent()
	return false


func _has_associated_collider(mi: MeshInstance3D) -> bool:
	if mi.get_parent() is CollisionObject3D:
		return true
	for child in mi.get_children():
		if child is CollisionObject3D or child is CollisionShape3D:
			return true
	var parent: Node = mi.get_parent()
	if parent != null:
		for sibling in parent.get_children():
			if sibling is CollisionObject3D or sibling is CollisionShape3D:
				return true
	return false


func _sanitize_vec3(v: Vector3) -> Vector3:
	return Vector3(
		0.0 if (is_nan(v.x) or is_inf(v.x)) else clampf(v.x, -60.0, 60.0),
		0.0 if (is_nan(v.y) or is_inf(v.y)) else clampf(v.y, -60.0, 60.0),
		0.0 if (is_nan(v.z) or is_inf(v.z)) else clampf(v.z, -60.0, 60.0)
	)
