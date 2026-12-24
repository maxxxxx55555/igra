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
## The drawn case by gun, from the head to the mouth: metres along it, radius, and what it is made of there. Brass has an alpha of 1.
const _BRASS := Color(0.300, 0.240, 0.150, 1.0)
const _GROOVE := Color(0.095, 0.074, 0.045, 1.0)
const _SOOT := Color(0.165, 0.118, 0.070, 1.0)
const _HULL := Color(0.120, 0.044, 0.036, 0.0)
const _BORE := Color(0.010, 0.009, 0.008, 0.0)
const _LATHE := {
	&"pistol": [[0.0, 0.0, _BRASS], [0.0, 0.0050, _BRASS], [0.0012, 0.0050, _BRASS], [0.0016, 0.0041, _GROOVE], [0.0028, 0.0041, _GROOVE],
		[0.0036, 0.0049, _BRASS], [0.0150, 0.0049, _BRASS], [0.0181, 0.0048, _SOOT], [0.0181, 0.0043, _SOOT], [0.0090, 0.0040, _BORE], [0.0090, 0.0, _BORE]],
	&"rifle": [[0.0, 0.0, _BRASS], [0.0, 0.0052, _BRASS], [0.0013, 0.0052, _BRASS], [0.0018, 0.0043, _GROOVE], [0.0030, 0.0043, _GROOVE],
		[0.0040, 0.0051, _BRASS], [0.0280, 0.0047, _BRASS], [0.0325, 0.0033, _SOOT], [0.0395, 0.0032, _SOOT], [0.0395, 0.0028, _SOOT], [0.0300, 0.0026, _BORE], [0.0300, 0.0, _BORE]],
	&"shotgun": [[0.0, 0.0, _BRASS], [0.0, 0.0112, _BRASS], [0.0018, 0.0112, _BRASS], [0.0022, 0.0103, _BRASS], [0.0160, 0.0103, _BRASS],
		[0.0162, 0.0100, _HULL], [0.0560, 0.0100, _HULL], [0.0660, 0.0106, _HULL], [0.0655, 0.0092, _HULL], [0.0300, 0.0090, _BORE], [0.0300, 0.0, _BORE]],
}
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
static var _meshes: Dictionary = {}
static var _metal: ShaderMaterial


## One material for every case: the hand that holds the gun lights it (scripts/weapons/weapon_manager.gd).
static func metal() -> ShaderMaterial:
	if _metal == null:
		_metal = ShaderMaterial.new()
		_metal.shader = preload("res://assets/shaders/vfx_case.gdshader")
	return _metal


static func case_mesh(profile: StringName) -> ArrayMesh:
	var id := profile if _LATHE.has(profile) else &"pistol"
	if not _meshes.has(id):
		_meshes[id] = _turn(_LATHE[id])
	return _meshes[id]


## Turns a profile round the long axis, its middle at the origin. Each band has its own normals, so that the rim and the groove stay crisp.
static func _turn(profile: Array) -> ArrayMesh:
	const SIDES := 10
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var middle: float = profile[profile.size() - 3][0] * 0.5
	for band in profile.size() - 1:
		var a: Array = profile[band]
		var b: Array = profile[band + 1]
		var slope := Vector2(float(b[0]) - float(a[0]), float(a[1]) - float(b[1])).normalized()
		if slope.is_zero_approx():
			continue
		for side in SIDES:
			var corners: Array[Vector3] = []
			var normals: Array[Vector3] = []
			for turn: float in [float(side), float(side + 1)]:
				var way := Vector3(cos(TAU * turn / SIDES), 0.0, sin(TAU * turn / SIDES))
				corners.append(way * float(a[1]) + Vector3.UP * (float(a[0]) - middle))
				corners.append(way * float(b[1]) + Vector3.UP * (float(b[0]) - middle))
				normals.append((way * slope.x + Vector3.UP * slope.y).normalized())
			for corner: int in [0, 1, 2, 2, 1, 3]:
				st.set_color(a[2] if corner % 2 == 0 else b[2])
				st.set_normal(normals[corner / 2])
				st.add_vertex(corners[corner])
	return st.commit()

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
	(body.get_child(1) as MeshInstance3D).mesh = case_mesh(profile)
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
	mesh.mesh = case_mesh(&"pistol")
	mesh.material_override = metal()
	# Keep the close-up brass out of the intense flashlight cone.
	mesh.layers = 2
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fresh.add_child(mesh)
	tree.root.add_child(fresh)
	_cases.append(fresh)
	return fresh

static func rest() -> void:
	for body in _cases:
		if is_instance_valid(body):
			body.park()


static func clear() -> void:
	for body in _cases:
		if is_instance_valid(body):
			body.park()
			body.queue_free()
	_cases.clear()
