extends RefCounted
## Spent cases (docs/VFX_BUDGET.md). A shot throws a little brass case to the right of the aim; it falls, bounces on the street and lies there
## for LIFE_SEC before it goes back to the pool. At most POOL cases exist: with all of them in the air the oldest is thrown again. The Effects
## setting at Low throws none.

const POOL: int = 10
const LIFE_SEC: float = 2.0
const CASE_LENGTH: float = 0.045
const CASE_RADIUS: float = 0.009
const CASE_MASS: float = 0.02
const BOUNCE: float = 0.45
const CASE_COLOR := Color("#6b5628")
## The drawn case against the body that bounces: a pistol round is a third of a shotgun shell.
const CASE_SHAPE := {&"pistol": Vector3(0.56, 0.44, 0.56), &"rifle": Vector3(0.64, 0.88, 0.64), &"shotgun": Vector3(1.10, 1.40, 1.10)}
const THROW_SIDE: float = 1.3  # m/s to the right of the aim
const THROW_UP: float = 1.6  # m/s up
const THROW_BACK: float = 0.4  # m/s away from the muzzle
const SPIN: float = 18.0
# Cosmetic variation must not consume the gameplay random sequence.
static var _spin_rng := RandomNumberGenerator.new()

class Case extends RigidBody3D:
	var life := 0.0

	func _physics_process(delta: float) -> void:
		life -= delta
		if life <= 0.0:
			park()

	func park() -> void:
		life = 0.0
		collision_mask = 0
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		freeze = true
		hide()
		set_physics_process(false)


static var _cases: Array[Case] = []

## Throws a case from `from` (the weapon) with `aim` the direction of the shot. Returns it, or null at Effects Low.
static func eject(tree: SceneTree, from: Vector3, aim: Vector3, profile: StringName = &"pistol") -> RigidBody3D:
	if not from.is_finite() or not aim.is_finite() or aim.is_zero_approx():
		return null
	if tree == null or tree.root == null or int(SettingsManager.get_setting("effects", 2)) < 1:
		return null
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false)):
		return null
	var body := _take(tree)
	var side: Vector3 = aim.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_transform = Transform3D(Basis(Vector3.FORWARD, 1.1), from)
	body.reset_physics_interpolation()
	body.life = LIFE_SEC
	body.set_physics_process(true)
	body.collision_mask = 1
	body.freeze = false
	body.sleeping = false
	body.visible = true
	(body.get_child(1) as Node3D).scale = CASE_SHAPE.get(profile, Vector3.ONE)
	# Broad tumbling pump arc versus a tighter, lower automatic stream.
	var impulse := Vector3(THROW_SIDE, THROW_UP, THROW_BACK)
	if profile == &"shotgun":
		impulse *= Vector3(0.81, 1.22, 1.24)
	elif profile == &"rifle":
		impulse *= Vector3(1.26, 0.83, 0.74)
	body.linear_velocity = side * impulse.x + Vector3.UP * impulse.y - aim.normalized() * impulse.z
	body.linear_velocity *= _spin_rng.randf_range(0.94, 1.06)
	body.angular_velocity = (side + Vector3.UP * _spin_rng.randf_range(-0.65, 0.65)) * _spin_rng.randf_range(SPIN * 0.8, SPIN * 1.2)
	return body

static func _take(tree: SceneTree) -> Case:
	var parked: Case
	for i in range(_cases.size() - 1, -1, -1):
		var body := _cases[i]
		if not is_instance_valid(body) or body.is_queued_for_deletion():
			_cases.remove_at(i)
		elif not body.visible:
			parked = body
	if parked == null and _cases.size() >= POOL:
		parked = _cases[0]
	if parked != null:
		_cases.erase(parked)
		_cases.append(parked)
		return parked
	return _create(tree)


static func warm(tree: SceneTree) -> void:
	if tree == null or tree.root == null or int(SettingsManager.get_setting("effects", 2)) < 1:
		return
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false)):
		return
	while _cases.size() < POOL:
		_create(tree)


static func _create(tree: SceneTree) -> Case:
	var fresh := Case.new()
	fresh.name = "ShellCase"
	fresh.mass = CASE_MASS
	fresh.collision_layer = 0
	fresh.park()
	fresh.continuous_cd = true
	var bounce := PhysicsMaterial.new()
	bounce.bounce = BOUNCE
	bounce.friction = 0.6
	fresh.physics_material_override = bounce
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = CASE_RADIUS
	shape.height = CASE_LENGTH
	collider.shape = shape
	fresh.add_child(collider)
	var mesh := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = CASE_RADIUS
	cylinder.bottom_radius = CASE_RADIUS
	cylinder.height = CASE_LENGTH
	cylinder.radial_segments = 10
	cylinder.rings = 1
	var material := StandardMaterial3D.new()
	material.albedo_color = CASE_COLOR
	material.metallic = 0.9
	material.roughness = 0.28
	cylinder.material = material
	mesh.mesh = cylinder
	# Keep the close-up brass out of the intense flashlight cone.
	mesh.layers = 2
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fresh.add_child(mesh)
	tree.root.add_child(fresh)
	_cases.append(fresh)
	return fresh

static func clear() -> void:
	for body in _cases:
		if is_instance_valid(body):
			body.park()
			body.queue_free()
	_cases.clear()
