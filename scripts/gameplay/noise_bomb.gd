extends RigidBody3D
## Rattles on contact before the distraction fires. The fallback fuse still
## works through a miss, and its owner is always the thrown prop.

const NOISE_RADIUS: float = 24.0
const THROW_SPEED: float = 11.0
const THROW_LIFT: float = 3.0
const FUSE_SEC: float = 2.5
const RATTLE_SEC := 0.18
const BOMB_RADIUS: float = 0.08
const CASING := Color("#2a3340")
const POP_SOUND := preload("res://assets/audio/sfx/shot_heavy.ogg")
const SPARK := preload("res://scenes/vfx/vfx_hit_spark.tscn")
const _Pool := preload("res://scripts/effects/vfx_pool.gd")

const _Parts := preload("res://scripts/art/part_mesh.gd")
const _Props := preload("res://scripts/world/physics_props.gd")

var _popped: bool = false
var _impact := Vector3.INF
var _fuse: Timer

func _ready() -> void:
	name = "NoiseBomb"
	process_mode = Node.PROCESS_MODE_PAUSABLE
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
	_fuse = Timer.new()
	_fuse.one_shot = true
	_fuse.process_callback = Timer.TIMER_PROCESS_PHYSICS
	add_child(_fuse)
	_fuse.timeout.connect(pop)
	_fuse.start(FUSE_SEC)
	body_entered.connect(_rattle)
	# The player parents throws to the scene, which survives a district swap.
	EventBus.district_entered.connect(_discard.unbind(1))
	EventBus.game_loaded.connect(_discard)
	EventBus.game_over.connect(_discard)


func _discard() -> void:
	if _popped:
		return
	_popped = true
	_fuse.stop()
	queue_free()


func _rattle(_body: Node) -> void:
	if _impact.is_finite() or _popped or is_queued_for_deletion() or not is_inside_tree():
		return
	# The casing can bounce several metres during the fuse. Both sounds and
	# the investigation must refer to the same first contact.
	_impact = global_position
	_fuse.start(clampf(_fuse.time_left, 0.08, RATTLE_SEC))
	_Props.clatter(_impact, &"canister", clampf(linear_velocity.length() * 0.12, 0.4, 1.0))

## Puts the bomb at `from` and throws it along `aim`.
func launch(from: Vector3, aim: Vector3) -> void:
	global_position = from
	angular_velocity = Vector3(8.0, -3.0, 5.5)
	linear_velocity = aim.normalized() * THROW_SPEED + Vector3.UP * THROW_LIFT

func pop() -> void:
	if _popped or is_queued_for_deletion() or not is_inside_tree():
		return
	var point := _impact if _impact.is_finite() else global_position
	_discard()
	if not point.is_finite() or get_parent().is_queued_for_deletion():
		return
	AudioManager.play_sound_3d(POP_SOUND, point)
	_Pool.spawn(SPARK, point, get_tree())
	# NoisePropagation owns hearing range, difficulty and AI state filtering.
	# A listener may unload the scene synchronously. Do nothing after emission.
	EventBus.noise_emitted.emit(Vector2(point.x, point.z), NOISE_RADIUS)
