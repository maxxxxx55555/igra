// dead_grass.gdshader — GL Compatibility / mobile-safe, single pass, alpha scissor (dark damp night grass).
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

uniform vec3 straw = vec3(0.075, 0.082, 0.058);
uniform float sway : hint_range(0.0, 0.3) = 0.06;
uniform float reach : hint_range(5.0, 80.0) = 32.0;

varying float v_seed;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

#include "res://assets/env/wind_front.gdshaderinc"

void vertex() {
	v_seed = hash11(MODEL_MATRIX[3].x * 1.7 + MODEL_MATRIX[3].z * 2.3);
	vec3 offset = MODELVIEW_MATRIX[3].xyz;
	if (dot(offset, offset) > reach * reach) {
		VERTEX = vec3(0.0);
	} else if (weather_motion && sway > 0.0) {
		float metres = dot(MODEL_MATRIX[3].xz, WIND_AXIS);
		float gust = gust_front(metres, TIME);
		float flutter = sin(TIME * 3.2 - metres * 0.36 + v_seed * 1.9);
		float bend = sway * (gust * 0.79 + flutter * (0.14 + 0.12 * gust));
		float root_lock = 1.0 - UV.y;
		VERTEX.xz += local_push(MODEL_MATRIX, bend * root_lock * root_lock);
	}
}

void fragment() {
	float x = UV.x * 5.0;
	float i = floor(x) + v_seed * 17.0;
	float up = 1.0 - UV.y;
	float height = 0.38 + 0.42 * hash11(i * 3.7);
	float centre = 0.5 + (hash11(i * 5.3) - 0.5) * 0.76 * up * up;
	float blade = 0.42 * max(0.0, 1.0 - up / height) * (0.63 + hash11(i * 1.8) * 0.28);
	float distance_to_blade = abs(fract(x) - centre);
	float aa = clamp(fwidth(x) * 0.4, 0.005, 0.19);
	float inside = (1.0 - smoothstep(blade - aa, blade + aa, distance_to_blade)) * (1.0 - smoothstep(height - 0.035, height, up));
	ALPHA = inside;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = straw * (0.65 + 0.45 * up) * (0.8 + 0.35 * hash11(i * 7.1));
	ROUGHNESS = 0.96;
	SPECULAR = 0.0;
}
