extends Node3D
class_name EmAshMotes
## Batched GPU drifting ash / grid-spore motes driven directly by EMAnomalyDirector.
## Zero emissive glow in blackout when flashlight is off (`ash_visible == false`).

const MOTE_TEXTURE := preload("res://assets/textures/visual_v2/fx_sodium_mote_soft_128.webp")
const BASE_AMOUNT := 48

var _particles: GPUParticles3D
var _proc_mat: ParticleProcessMaterial
var _draw_mat: StandardMaterial3D
var _tier_ok := true


func _ready() -> void:
	name = "EmAshMotes"
	add_to_group(&"em_ash")
	_build()
	_sync_tier()
	if EventBus != null and not EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.connect(_on_setting)


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting):
		EventBus.settings_changed.disconnect(_on_setting)


func _on_setting(key: String, _value: Variant) -> void:
	if key in ["graphics_tier", "effects", "reduce_ui_motion", "reduce_flash"]:
		_sync_tier()


func _sync_tier() -> void:
	var tier := int(SettingsManager.get_setting("graphics_tier", 2))
	var fx := int(SettingsManager.get_setting("effects", 2))
	var reduce := bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_flash", false))
	_tier_ok = tier > 0 and fx > 0 and not reduce
	if not _tier_ok:
		settle()


## The last light is out: gone at once, not with the next frame.
func settle() -> void:
	if _particles != null and _particles.visible:
		_particles.visible = false
		_particles.emitting = false


func _build() -> void:
	_particles = GPUParticles3D.new()
	_particles.name = "AshSporeParticles"
	_particles.amount = BASE_AMOUNT
	_particles.lifetime = 5.5
	_particles.preprocess = 1.5
	_particles.emitting = false
	_particles.visible = false
	_particles.local_coords = false
	_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_particles.visibility_aabb = AABB(Vector3(-12.0, -4.0, -12.0), Vector3(24.0, 9.0, 24.0))

	_proc_mat = ParticleProcessMaterial.new()
	_proc_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_proc_mat.emission_box_extents = Vector3(8.5, 2.8, 8.5)
	_proc_mat.direction = Vector3(0.45, -0.35, 0.22).normalized()
	_proc_mat.spread = 70.0
	_proc_mat.initial_velocity_min = 0.08
	_proc_mat.initial_velocity_max = 0.24
	_proc_mat.gravity = Vector3(0.03, -0.02, 0.01)
	_proc_mat.damping_min = 0.08
	_proc_mat.damping_max = 0.18
	_proc_mat.scale_min = 0.024
	_proc_mat.scale_max = 0.056
	_proc_mat.color = Color(0.76, 0.78, 0.80, 0.26)
	_particles.process_material = _proc_mat

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_draw_mat = StandardMaterial3D.new()
	_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_draw_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_draw_mat.disable_fog = true
	_draw_mat.vertex_color_use_as_albedo = true
	_draw_mat.albedo_texture = MOTE_TEXTURE
	_draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_draw_mat.billboard_keep_scale = true
	_draw_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_draw_mat.distance_fade_min_distance = 0.6
	_draw_mat.distance_fade_max_distance = 2.0
	quad.material = _draw_mat
	_particles.draw_pass_1 = quad
	add_child(_particles)


func _process(_delta: float) -> void:
	if _particles == null:
		return
	var active := _tier_ok and GameManager.is_playing() and EMAnomalyDirector.ash_visible
	if not active:
		settle()
		return
	var actor := GameManager.player as Node3D
	if is_instance_valid(actor) and actor.is_inside_tree():
		global_position = actor.global_position + Vector3.UP * 1.8
	var density := clampf(EMAnomalyDirector.anomaly_density, 0.0, 1.0)
	_particles.visible = true
	_particles.emitting = true
	_particles.amount_ratio = lerpf(0.18, 1.0, density)
	_particles.speed_scale = lerpf(0.65, 1.65, density)
	var warm := Color(0.84, 0.72, 0.56, lerpf(0.18, 0.34, density))
	var cool := Color(0.66, 0.72, 0.76, lerpf(0.14, 0.28, density))
	_proc_mat.color = cool.lerp(warm, density)
