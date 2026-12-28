// height_fog_card.gdshader — GL Compatibility / mobile-safe, single pass.
// Ground-hugging fog quad: the working substitute for volumetric fog
// (Forward+ only) on BOTH profiles, and the mandated mobile fallback.
// Apply to a horizontal PlaneMesh; instances sit ~0.3 m above ground in
// valleys, creek beds, and the four fog districts. Self-fades near the
// camera (no hard pop when walking through) and at range (hands off to
// the Environment depth fog).
// Uniforms: fog_color #1a2133 canon; alpha = master density.
// Usage (wiring spec W3): district_scene_factory / street_builder place
// 2-6 cards per fog district; High and above (depth fog suffices).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, fog_disabled;

global uniform bool mobile_fast;

uniform vec4 fog_color : source_color = vec4(0.102, 0.129, 0.2, 1.0);
uniform float alpha : hint_range(0.0, 1.0) = 0.55;
uniform float air_light : hint_range(0.0, 1.0) = 0.0;
uniform float wet_air : hint_range(0.0, 1.0) = 0.0;
uniform float noise_scale : hint_range(0.5, 12.0) = 3.0;
uniform bool weather_motion = false;
uniform vec2 drift = vec2(0.02, 0.01);
uniform float fade_near : hint_range(0.5, 20.0) = 3.0;
uniform float fade_far : hint_range(10.0, 150.0) = 60.0;
uniform float edge_soft : hint_range(0.01, 0.5) = 0.15;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

varying highp vec2 v_noise_uv;

void vertex() {
	v_noise_uv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz * (0.12 * noise_scale);
	v_noise_uv += weather_motion ? TIME * drift * 1.45 + vec2(sin(TIME * 0.22) * 0.08, cos(TIME * 0.17) * 0.06) : vec2(0.0);
}

void fragment() {
	// Elliptical extinction, not a bevel along the four sides of a rectangle.
	vec2 radius = 2.0 * UV - 1.0;
	float core = 1.0 - clamp(3.0 * edge_soft, 0.25, 0.92);
	float radial = 1.0 - smoothstep(core * core, 1.0, dot(radius, radius));
	float incidence = smoothstep(0.01, 0.095, abs(dot(NORMAL, VIEW)));
	float depth = -VERTEX.z;
	float dfade = smoothstep(fade_near * 0.3, fade_near, depth)
			* (1.0 - smoothstep(fade_far * 0.6, fade_far, depth));
	// The bank thickens with distance: the ground in front of the player stays
	// legible and the far end of the street drowns.
	float gathering = mix(0.72, 1.28, smoothstep(6.0, 30.0, depth));
	float coverage = alpha * radial * incidence * dfade * air_light * mix(0.75, 1.0, wet_air) * gathering;
	ALBEDO = fog_color.rgb;
	EMISSION = vec3(0.0);
	ALPHA = 0.0;
	if (coverage > 0.001) {
		float n = vnoise(v_noise_uv * vec2(0.54, 1.2));
		float braid = mobile_fast ? n : vnoise(v_noise_uv * 1.43 + vec2(3.4, -2.2));
		// Break the silhouette of each bank before its elliptical edge.
		float bank = smoothstep(0.20, 0.80, n * 0.66 + braid * 0.34);
		ALPHA = min(coverage, 1.0) * bank * mix(radial, 1.0, bank);
	}
}
