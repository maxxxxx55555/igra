// dead_grass.gdshader — GL Compatibility / mobile-safe, single pass, alpha scissor (dark damp night grass).
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

uniform vec3 straw = vec3(0.145, 0.148, 0.102);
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

// The light the lamps lay on the ground (scripts/world/lamp_ground.gd): read once a corner, a tuft is smaller than a texel.
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);

// Stalks across a tuft close by; half as many each time the distance doubles, so a far tuft does not boil.
const float BLADES = 40.0;

varying flat vec3 v_lamp;
varying flat float v_blades;

void vertex() {
	v_seed = hash11(MODEL_MATRIX[3].x * 1.7 + MODEL_MATRIX[3].z * 2.3);
	v_lamp = vec3(0.0);
	vec3 offset = MODELVIEW_MATRIX[3].xyz;
	v_blades = BLADES * exp2(-clamp(floor(log2(max(length(offset), 0.1) / 4.5)) + 1.0, 0.0, 3.0));
	if (dot(offset, offset) > reach * reach) {
		VERTEX = vec3(0.0);
	} else {
		if (lamp_light.r > 0.0) {
			float heart = textureLod(lamp_map, (MODEL_MATRIX[3].xz - lamp_rect.xy) * lamp_rect.zw, 0.0).a;
			v_lamp = lamp_light * (heart * heart);
		}
		if (weather_motion && sway > 0.0) {
			float metres = dot(MODEL_MATRIX[3].xz, WIND_AXIS);
			float gust = gust_front(metres, TIME);
			float flutter = sin(TIME * 3.2 - metres * 0.36 + v_seed * 1.9);
			float bend = sway * (gust * 0.79 + flutter * (0.14 + 0.12 * gust));
			float root_lock = 1.0 - UV.y;
			VERTEX.xz += local_push(MODEL_MATRIX, bend * root_lock * root_lock);
		}
	}
}

// One rank of sparse tapered dark-olive/mud stalks across the quad: thin at root, curving sharply to tip.
float rank(vec2 at, float up, float seed, float aa, out float stalk) {
	stalk = floor(at.x) + seed * 17.0 + at.y;
	float keep = step(0.28, hash11(stalk * 11.3));
	float height = 0.28 + 0.58 * hash11(stalk * 3.7);
	float curve = (hash11(stalk * 5.3) - 0.5) * 1.15;
	float centre = 0.5 + curve * up * up / max(height, 0.15);
	float half_width = 0.105 * pow(max(0.0, 1.0 - up / height), 0.72) + 0.22 * aa;
	return keep * (1.0 - smoothstep(half_width - aa, half_width + aa, abs(fract(at.x) - centre))) * (1.0 - step(height, up));
}

void fragment() {
	float up = 1.0 - UV.y;
	float x = UV.x * v_blades;
	float aa = clamp(fwidth(x) * 0.5, 0.01, 0.24);
	float near_stalk;
	float far_stalk;
	float front = rank(vec2(x, 0.0), up, v_seed, aa, near_stalk);
	float back = rank(vec2(x * 1.31 + 0.47, 37.0), up, v_seed, aa, far_stalk);
	// Cycle 54: Smooth 0..0.55 m near-camera fade kills glowing X-quads when looking down at -76 deg.
	float near_fade = smoothstep(0.0, 0.55, -VERTEX.z);
	ALPHA = max(front, back) * smoothstep(0.0, 0.06, 1.0 - up * 0.12) * near_fade;
	ALPHA_SCISSOR_THRESHOLD = 0.58;
	float tone = hash11(mix(far_stalk, near_stalk, step(back, front)) * 7.1);
	// Deep wet-mud root-to-tip AO & dark olive-straw tint (0 dark glow, 0 yellow X-stars).
	float root_ao = smoothstep(0.0, 0.46, up);
	vec3 olive_mud = straw * vec3(0.56, 0.60, 0.42);
	ALBEDO = olive_mud * (0.12 + 0.36 * root_ao * (0.45 + 0.55 * up)) * (0.64 + 0.42 * tone);
	ROUGHNESS = 0.96;
	SPECULAR = 0.03;
	IRRADIANCE = vec4(v_lamp * 0.72, 0.02);
}
