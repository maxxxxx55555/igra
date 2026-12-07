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
var _authored_amount: int = 1
const MOBILE_AMOUNT_CAP: int = 24

func _ready() -> void:
	_authored_amount = amount
	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.direction = emit_direction
	mat.spread = spread_deg
	mat.initial_velocity_min = velocity_min
	mat.initial_velocity_max = velocity_max
	mat.gravity = gravity
	mat.scale_min = particle_scale_min
	mat.scale_max = particle_scale_max
	mat.color = burst_color
	process_material = mat
	var mesh := QuadMesh.new()
	mesh.size = Vector2(1.0, 1.0)
	var m := StandardMaterial3D.new()  # a burst without a texture is plain squares of its colour (the confetti)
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
	_apply_budget()
	EventBus.settings_changed.connect(_on_setting_changed)
	emitting = not pooled

func _on_finished() -> void:
	if pooled:
		parked = true
	else:
		queue_free()

## Points the burst along `direction` (blood leaves a hit away from where it came from); the zero vector puts the scene's own direction back.
func aim(direction: Vector3 = Vector3.ZERO) -> void:
	var mat := process_material as ParticleProcessMaterial
	if mat != null:
		mat.direction = (direction if direction.is_finite() and direction != Vector3.ZERO else emit_direction).normalized()

## Plays a pooled burst again from where the pool put it. The material and mesh built in _ready stay: nothing is rebuilt.
func replay() -> void:
	parked = false
	_apply_budget()
	restart()

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "graphics_tier" or key == "reduce_flash":
		_apply_budget()

func _apply_budget() -> void:
	var limited: bool = OS.has_feature("mobile") and int(SettingsManager.get_setting("graphics_tier", 2)) <= 1
	var target: int = mini(_authored_amount, MOBILE_AMOUNT_CAP) if limited else _authored_amount
	if amount != target:
		amount = target
	var quad: QuadMesh = draw_pass_1 as QuadMesh
	var surface: StandardMaterial3D = quad.material as StandardMaterial3D
	var color: Color = Color(1.0, 1.0, 1.0, 0.5) if bool(SettingsManager.get_setting("reduce_flash", false)) else Color.WHITE
	surface.albedo_color = color
