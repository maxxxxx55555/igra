// Legacy rain overlay for incompatible base materials. The native road
// folds these same fields into its opaque surface instead.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, fog_disabled;

global uniform bool mobile_fast;

#include "res://assets/env/rain_film.gdshaderinc"

uniform sampler2D puddle_mask : filter_linear_mipmap, repeat_enable;
// Fail dark until the district has actually supplied power.
uniform bool powered = false;
uniform float wetness : hint_range(0.0, 1.0) = 0.7;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.85;
varying highp vec2 v_xz;
varying flat float v_top;

void vertex() {
	v_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	v_top = step(0.9, NORMAL.y);
	VERTEX += NORMAL * 0.004;
}

void fragment() {
	vec2 uv = v_xz * 0.048;
	float field = texture(puddle_mask, uv).r * 0.65
			+ texture(puddle_mask, uv * 0.43 + vec2(0.37, 0.19)).r * 0.35;
	// Frayed edges rather than perfect pond borders; local calm at grazing scale.
	float coverage = field * (0.70 + 0.44 * wetness);
	float shore = min(fwidth(coverage) * 0.5, 0.055);
	float pool = smoothstep(0.535 - shore, 0.695 + shore, coverage) * v_top;
	float soaked = smoothstep(0.38, 0.58, coverage) * v_top;
	float footprint = max(fwidth(v_xz.x), fwidth(v_xz.y));
	float near_film = 1.0 - smoothstep(0.045, 0.18, footprint);
	ALBEDO = vec3(0.048, 0.052, 0.057);
	ROUGHNESS = mix(0.84, 0.34, soaked);
	SPECULAR = mix(0.15, 0.38, soaked);
	METALLIC = 0.0;
	EMISSION = vec3(0.0);
	float fresnel = 0.0;
	if (pool > 0.001) {
		float glint = 0.0;
		if (!mobile_fast) {
			NORMAL = film_normal(NORMAL, v_xz, pool, footprint, TIME, mat3(VIEW_MATRIX), glint);
		}
		float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		fresnel = min(rim * rim * rim * rim, 0.55);
		ALBEDO *= 1.0 - 0.18 * pool;
		// Standing water is a mirror; far off its ripples are finer than a pixel and widen the light again.
		ROUGHNESS = mix(ROUGHNESS, mix(0.24, 0.10, near_film), pool);
		SPECULAR = mix(SPECULAR, 0.50, pool);
		if (powered) {
			EMISSION = 0.31 * vec3(1.0, 0.66, 0.31) * water_sheen(v_xz, pool, fresnel, footprint, TIME, glint);
			if (!mobile_fast && reflection_strength > 0.0) {
				vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
				EMISSION += min(night_reflection(ray, fresnel, footprint), vec3(0.04)) * (reflection_strength * pool);
			}
		}
	}
	EMISSION = min(EMISSION, vec3(0.022, 0.016, 0.010));
	ALPHA = 0.62 * film_opacity(pool, soaked, fresnel) * wetness;
}
