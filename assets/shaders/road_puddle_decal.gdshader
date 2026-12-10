shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, fog_disabled;

uniform vec4 sky_tint : source_color = vec4(0.028, 0.040, 0.058, 1.0);
uniform vec4 water_tint : source_color = vec4(0.018, 0.026, 0.038, 1.0);

varying vec3 v_world_pos;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), f.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0)), f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float angle = r > 0.001 ? atan(p.y, p.x) : 0.0;
	float phase = dot(v_world_pos.xz, vec2(0.71, 0.47));
	float warp = 0.052 * sin(angle * 3.0 + phase) + 0.032 * sin(angle * 5.0 - phase);
	float n = (value_noise(v_world_pos.xz * 5.0) - 0.5) * 0.06;
	float alpha = (1.0 - smoothstep(0.42, 0.88, r + warp + n)) * 0.78;
	if (alpha < 0.01) {
		discard;
	}
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.2);
	ALBEDO = water_tint.rgb;
	vec3 warm_sheen = vec3(0.851, 0.608, 0.220) * 0.022 * fresnel;
	EMISSION = sky_tint.rgb * (0.04 + 0.30 * fresnel) + warm_sheen;
	ROUGHNESS = 0.20;
	METALLIC = 0.02;
	SPECULAR = 0.44;
	ALPHA = alpha;
}
