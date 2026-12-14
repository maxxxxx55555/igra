shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, fog_disabled;

#include "res://assets/env/rain_film.gdshaderinc"

// Four patches per block, nine blocks. One lamp assignment per existing
// instance; no per-fragment lamp list or extra lighting pass.
uniform vec4 lamp_heads[36];
uniform float sodium_power : hint_range(0.0, 1.0) = 0.0;

varying highp vec3 v_world;
varying flat vec4 v_lamp;

float bank_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(star_seed(cell).x, star_seed(cell + vec2(1.0, 0.0)).x, f.x),
		mix(star_seed(cell + vec2(0.0, 1.0)).x, star_seed(cell + vec2(1.0)).x, f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_lamp = lamp_heads[min(INSTANCE_ID, 35)];
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float footprint = max(fwidth(v_world.x), fwidth(v_world.z));
	float bank = dot(p, p);
	bank += 0.40 * (bank_noise(v_world.xz * 2.45) - 0.5);
	bank += 0.14 * (bank_noise(v_world.zx * 8.3) - 0.5);
	float water = 1.0 - smoothstep(0.355, 0.485, bank);
	float damp = 1.0 - smoothstep(0.40, 0.69, bank);
	float wick = max(0.0, damp - water);
	float glint;
	NORMAL = film_normal(NORMAL, v_world.xz, water, footprint, TIME, mat3(VIEW_MATRIX), glint);
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = rim * rim * rim * rim;
	vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
	vec3 sky = night_reflection(reflected, fresnel, footprint);
	if (sodium_power > 0.0 && v_lamp.w > 0.0) {
		// A broken vertical trail, narrow across the lamp's azimuth.
		vec3 lamp = normalize(v_lamp.xyz - v_world);
		vec3 miss = reflected - lamp;
		float across = lamp.x * reflected.z - lamp.z * reflected.x;
		float error = 3.0 * across * across + 0.22 * miss.y * miss.y + 0.08 * dot(miss.xz, miss.xz);
		float trail = 1.0 - smoothstep(0.0004, 0.038, error);
		sky += vec3(0.87, 0.43, 0.11) * (trail * trail * sodium_power * v_lamp.w * (0.42 + 0.58 * fresnel));
	}
	ALBEDO = vec3(0.030, 0.036, 0.044) * (1.0 - 0.48 * wick);
	EMISSION = sky * water + water_sheen(v_world.xz, water, fresnel, footprint, TIME, glint);
	ROUGHNESS = mix(0.56, 0.036, water);
	SPECULAR = mix(0.19, 0.94, water);
	METALLIC = mix(0.0, 0.14, water);
	ALPHA = film_opacity(water, damp, fresnel);
}
