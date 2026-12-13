extends RigidBody3D
## Rattles on contact before the distraction fires. The fallback fuse still
## works through a miss, and its owner is always the thrown prop.

const NOISE_RADIUS: float = 24.0
const THROW_SPEED: float = 11.0
const THROW_LIFT: float = 3.0
const FUSE_SEC: float = 2.5
const BOMB_RADIUS: float = 0.08
const CASING := Color("#2a3340")
const POP_SOUND := preload("res://assets/audio/sfx/shot_heavy.ogg")
const SPARK := preload("res://scenes/vfx/vfx_hit_spark.tscn")
const _Pool := preload("res://scripts/effects/vfx_pool.gd")

const _Parts := preload("res://scripts/art/part_mesh.gd")
const _Props := preload("res://scripts/world/physics_props.gd")

var _popped: bool = false
var _clattered := false
var _fuse := Timer.new()

func _ready() -> void:
	name = "NoiseBomb"
	collision_layer = 0
	collision_mask = 1
	contact_monitor = true
	max_contacts_reported = 2
	var shape := CollisionShape3D.new()
	var drum := CylinderShape3D.new()
	drum.radius = BOMB_RADIUS
	drum.height = 0.22
	shape.shape = drum
	add_child(shape)
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.58
	physics_material_override.bounce = 0.46
	angular_damp = 0.85
	continuous_cd = true
	var mesh := MeshInstance3D.new()
	mesh.mesh = _Parts.build([
		_Parts.part(&"cyl", Vector3(0.074, 0.18, 0.074)),
		_Parts.part(&"cyl", Vector3(0.08, 0.018, 0.08), Vector3(0, -0.095, 0), Vector3.ZERO, 1),
		_Parts.part(&"cyl", Vector3(0.064, 0.026, 0.08), Vector3(0, 0.097, 0), Vector3.ZERO, 1),
		_Parts.part(&"tor", Vector3(0.015, 0.025, 0), Vector3(0.018, 0.114, 0), Vector3.ZERO, 1),
	])
	var casing := StandardMaterial3D.new()
	casing.albedo_color = CASING
	casing.metallic = 0.75
	casing.roughness = 0.44
	mesh.set_surface_override_material(0, casing)
	var seam := casing.duplicate() as StandardMaterial3D
	seam.albedo_color = Color("#b39456")
	mesh.set_surface_override_material(1, seam)
	add_child(mesh)
	_fuse.one_shot = true
	_fuse.process_callback = Timer.TIMER_PROCESS_PHYSICS
	add_child(_fuse)
	_fuse.timeout.connect(pop)
	_fuse.start(FUSE_SEC)
	body_entered.connect(_rattle)


func _rattle(_body: Node) -> void:
	if _clattered or _popped:
		return
	_clattered = true
	_Props.clatter(global_position, &"canister", clampf(linear_velocity.length() * 0.12, 0.4, 1.0))
	_fuse.start(clampf(_fuse.time_left, 0.08, 0.29))

## Puts the bomb at `from` and throws it along `aim`.
func launch(from: Vector3, aim: Vector3) -> void:
	global_position = from
	angular_velocity = Vector3(8.0, -3.0, 5.5)
	linear_velocity = aim.normalized() * THROW_SPEED + Vector3.UP * THROW_LIFT

func pop() -> void:
	if _popped or not is_inside_tree():
		return
	_popped = true
	EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), NOISE_RADIUS)
	AudioManager.play_sound_3d(POP_SOUND, global_position)
	_Pool.spawn(SPARK, global_position, get_tree())
	queue_free()
