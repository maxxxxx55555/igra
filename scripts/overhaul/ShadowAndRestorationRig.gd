class_name ShadowAndRestorationRig
extends RefCounted

## Configures real-time shadows within mobile limits (<= 4 dynamic lights) while ensuring
## BOTH default Layer 1 props (cars, fences, crates, trees, monster heads/limbs) AND
## explicit world receiver layers receive moonlight & flashlight illumination cleanly.
## Shadow casting stays restricted to ALL_CASTER_LAYERS so small clutter costs 0 shadow passes.

const WORLD_CASTER_LAYER := 1 << 15
const LOCAL_RECEIVER_LAYER := 1 << 14
const MOON_RECEIVER_LAYER := 1 << 13
const STREET_CASTER_LAYER := 1 << 12
const ALL_CASTER_LAYERS := WORLD_CASTER_LAYER | STREET_CASTER_LAYER


static func configure_mobile_shadows(flashlight: SpotLight3D, key_moon: DirectionalLight3D, primary_lamp: Light3D = null) -> void:
	if flashlight != null and is_instance_valid(flashlight):
		flashlight.shadow_enabled = true
		flashlight.shadow_caster_mask = ALL_CASTER_LAYERS
		flashlight.light_cull_mask = 1 | LOCAL_RECEIVER_LAYER
		flashlight.shadow_bias = 0.035
		flashlight.shadow_normal_bias = 1.4
		flashlight.shadow_blur = 1.5
		flashlight.light_color = Color("#ffe2b0")
		flashlight.spot_range = 22.0
		flashlight.spot_angle = 38.0
		flashlight.spot_attenuation = 0.42
		flashlight.spot_angle_attenuation = 0.78
	if key_moon != null and is_instance_valid(key_moon):
		key_moon.shadow_enabled = true
		key_moon.shadow_caster_mask = ALL_CASTER_LAYERS
		key_moon.light_cull_mask = 1 | MOON_RECEIVER_LAYER
		key_moon.shadow_bias = 0.05
		key_moon.shadow_normal_bias = 1.6
		key_moon.shadow_blur = 2.0
		key_moon.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		key_moon.directional_shadow_max_distance = 13.0
		key_moon.shadow_opacity = 0.72
	if primary_lamp != null and is_instance_valid(primary_lamp):
		primary_lamp.shadow_enabled = false
		primary_lamp.shadow_caster_mask = 0
		primary_lamp.light_cull_mask = 1 | LOCAL_RECEIVER_LAYER


static func apply_restoration_stage(stage_0_to_3: int, streetlamps: Array, world_env: WorldEnvironment) -> float:
	var s: int = clampi(stage_0_to_3, 0, 3)
	var lit_fraction: float = [0.0, 0.42, 0.76, 1.0][s]
	var total: int = streetlamps.size()
	var active_count: int = int(roundf(float(total) * lit_fraction)) if total > 0 else 0
	for i in range(total):
		var lamp: Node = streetlamps[i]
		if not is_instance_valid(lamp):
			continue
		var on: bool = (i < active_count)
		if lamp.has_method("set_restoration_preview"):
			lamp.call("set_restoration_preview", s, on)
		elif lamp is Light3D:
			(lamp as Light3D).visible = on
	if world_env != null and world_env.environment != null:
		var env: Environment = world_env.environment
		env.background_color = Color("#05070c")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_sky_contribution = 0.0
		env.ambient_light_color = Color(0.06, 0.08, 0.10)
		env.ambient_light_energy = [0.015, 0.025, 0.06, 0.12][s]
		env.fog_light_color = Color("#0a1018")
		env.fog_light_energy = [0.008, 0.024, 0.30, 0.32][s]
		env.fog_density = [0.017, 0.017, 0.016, 0.015][s]
	return lit_fraction * 100.0
