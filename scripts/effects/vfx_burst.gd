class_name VFXBurst
extends GPUParticles3D
## One-shot burst VFX: hit/blood/muzzle scenes each set their own
## amount/lifetime/one_shot/explosiveness directly on the node and their
## look via the exports below. FINAL PERFECTION P2.2: the three vfx_*.tscn
## scenes used to share ambient_particles.gd, which overwrote every scene's
## amount/lifetime/one_shot with the same "background dust" values in
## _ready() - none of the per-scene tuning ever took effect, and nothing
## instantiated them anyway.

@export var burst_color: Color = Color(1.0, 0.6, 0.2, 1.0)
@export var burst_texture: Texture2D = null
@export var spread_deg: float = 45.0
@export var velocity_min: float = 1.5
@export var velocity_max: float = 4.0
@export var gravity: Vector3 = Vector3(0.0, -4.0, 0.0)
@export var particle_scale_min: float = 0.04
@export var particle_scale_max: float = 0.09
@export var emit_direction: Vector3 = Vector3(0.0, 1.0, 0.0)
## Set by VFXPool: a pooled burst parks itself when it finishes (replay() plays it again) instead of freeing itself.
var pooled: bool = false
var parked: bool = false

func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Keep pooled effects cheap: shape a single short impulse on creation,
	# never allocate a light or rebuild the material when the burst is replayed.
	var spark := scene_file_path.ends_with("/vfx_hit_spark.tscn")
	var blood := scene_file_path.ends_with("/vfx_blood_hit.tscn")
	var mat := ParticleProcessMaterial.new()
	if spark or blood:
		lifetime = 0.22 if spark else 0.31
		explosiveness = 1.0
		spread_deg = 47.0 if spark else 32.0
		particle_scale_max = 0.058 if spark else 0.096
		mat.damping_min = 3.0
		mat.damping_max = 5.5
	mat.direction = emit_direction
	mat.spread = spread_deg
	mat.initial_velocity_min = velocity_min
	mat.initial_velocity_max = velocity_max
	mat.gravity = gravity
	mat.scale_min = particle_scale_min
	mat.scale_max = particle_scale_max
	mat.color = burst_color
	if pooled:
		var fade := Gradient.new()
		# A hot pin cools to copper before disappearing; blood and muzzle
		# sprites retain their authored colour throughout the fade.
		var tail := Color(0.82, 0.45, 0.19, 0.62) if spark else Color.WHITE
		fade.colors = PackedColorArray([Color.WHITE, tail, Color(tail, 0.0)])
		fade.offsets = PackedFloat32Array([0.0, 0.28 if spark else 0.18, 0.80 if spark else 1.0])
		var ramp := GradientTexture1D.new()
		ramp.width = 32
		ramp.gradient = fade
		mat.color_ramp = ramp
	process_material = mat
	var mesh := QuadMesh.new()
	mesh.size = Vector2(1.0, 1.0)
	var m := StandardMaterial3D.new()  # a burst without a texture is plain squares of its colour (the confetti)
	if not blood and not scene_file_path.ends_with("/vfx_blood.tscn"):
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = burst_texture
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true  # a billboard drops the scale of a particle unless it keeps it: every particle was the 1 m of its quad and a burst filled the screen
	mesh.material = m
	draw_pass_1 = mesh
	if one_shot:
		finished.connect(_on_finished)
	emitting = true

func _on_finished() -> void:
	if pooled:
		parked = true
	else:
		queue_free()

## Points the burst along `direction` (blood leaves a hit away from where it came from); the zero vector puts the scene's own direction back.
func aim(direction: Vector3 = Vector3.ZERO) -> void:
	var mat := process_material as ParticleProcessMaterial
	if mat != null:
		mat.color = burst_color
		mat.initial_velocity_min = velocity_min
		mat.initial_velocity_max = velocity_max
		mat.direction = (direction if direction != Vector3.ZERO else emit_direction).normalized()

## Plays a pooled burst again from where the pool put it. The material and mesh built in _ready stay: nothing is rebuilt.
func replay() -> void:
	parked = false
	restart()
