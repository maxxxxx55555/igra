
extends RigidBody3D

@export
var explosion_damage: int = 50

@export
var explosion_radius: float = 5.0

@onready
var mesh: MeshInstance3D = $MeshInstance3D

@onready
var explosion_particles: GPUParticles3D = $ExplosionParticles

@onready
var explosion_light: OmniLight3D = $ExplosionLight

var _exploded: bool = false

func _ready() -> void:
	add_to_group("barrels")

func take_damage(_amount: float, _from := Vector3.ZERO, _kind := 0) -> void:
	if _exploded or not is_inside_tree() or is_queued_for_deletion():
		return
	_exploded = true
	_explode()

func _explode() -> void:
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := SphereShape3D.new()
	shape.radius = explosion_radius
	query.shape = shape
	query.transform = global_transform
	query.exclude = [get_rid()]
	var results := space.intersect_shape(query, 96)
	var touched := {}
	for result in results:
		var body := result.collider as Node3D
		if not is_instance_valid(body) or body.is_queued_for_deletion():
			continue
		if touched.has(body):
			continue
		touched[body] = true
		var away := body.global_position - global_position
		var strength := clampf(1.0 - away.length() / maxf(explosion_radius, 0.01), 0.0, 1.0)
		if body is RigidBody3D and body.is_in_group(&"physics_props"):
			if strength > 0.0:
				away.y = 0.0
				body.strike((away.normalized() + Vector3.UP * 0.52) * 82.0 * strength, body.global_position + Vector3.UP * 0.22)
			continue
		if body.is_in_group("player") and body.has_method("apply_recoil"):
			body.apply_recoil(0.38 * strength)
		if body.is_in_group("enemy") or body.is_in_group("player"):
			if body.has_method("take_damage"):
				body.take_damage(explosion_damage, global_position, EnemyRosterData.DamageType.FIRE)
			elif body.has_node("HealthComponent"):
				body.get_node("HealthComponent").take_damage(explosion_damage)

	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	# VFX
	if explosion_particles:
		explosion_particles.emitting = true
	WowDirector.wow("explosion")
	if explosion_light:
		explosion_light.visible = true

		var tween := create_tween()
		tween.tween_property(explosion_light, "light_energy", 0.0, 0.5)

	# Hide mesh
	mesh.visible = false
	$CollisionShape3D.set_deferred(&"disabled", true)

	await get_tree().create_timer(2.0).timeout
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	queue_free()
