// Weathered Soviet iron pipe / sleeve / grip tape viewmodel shader (Cycle 53).
// Shares viewmodel_fill.gdshaderinc so the right hand + pipe catch flashlight spill
// and streetlights identically to the left gloved hand, and stay strictly 0.0 in blackout.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/viewmodel_fill.gdshaderinc"

// part_mode: 0 = brushed rusted iron pipe shaft/coupler, 1 = cloth grip tape, 2 = jacket sleeve
uniform int part_mode = 0;

void fragment() {
	vec3 n = normalize(NORMAL + vec3(0.0, 0.0, 1e-5));
	vec3 v = normalize(VIEW);
	float grime = held_noise(UV * vec2(11.0, 28.0));
	float fine = held_noise(UV * vec2(44.0, 110.0));
	vec3 base;
	vec3 gloss;
	float rough;
	float metal = 0.0;
	if (part_mode == 1) {
		// Wrapped dark canvas grip tape with subtle helical overlap ridge.
		float ridge = 0.5 + 0.5 * sin(UV.y * 120.0 + UV.x * 18.0);
		base = mix(vec3(0.085, 0.075, 0.065), vec3(0.155, 0.140, 0.118), ridge * 0.65 + grime * 0.35);
		gloss = vec3(0.04);
		rough = 0.92;
	} else if (part_mode == 2) {
		// Heavy wet canvas sleeve matching the player's dark coat.
		float weave = held_noise(UV * vec2(72.0, 72.0));
		base = mix(vec3(0.095, 0.115, 0.135), vec3(0.17, 0.195, 0.22), grime * 0.6 + weave * 0.4);
		gloss = vec3(0.075);
		rough = 0.86;
	} else {
		// Brushed weathered Soviet steel pipe with oxidized rust pitting.
		float rust_mask = smoothstep(0.50, 0.78, grime * 0.72 + fine * 0.28);
		vec3 steel = mix(vec3(0.13, 0.14, 0.155), vec3(0.24, 0.25, 0.27), fine);
		vec3 rust = vec3(0.22, 0.11, 0.065) * (0.76 + 0.38 * grime);
		base = mix(steel, rust, rust_mask * 0.72);
		gloss = mix(vec3(0.28, 0.30, 0.33), vec3(0.10, 0.06, 0.045), rust_mask);
		rough = mix(0.46 + 0.16 * grime, 0.84, rust_mask);
		metal = mix(0.62, 0.10, rust_mask);
	}
	NORMAL = n;
	ALBEDO = base;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = 0.38;
	IRRADIANCE = HELD_SKY;
	RADIANCE = HELD_SKY;
	vec3 near = held_bounce(n, v, base, gloss, rough, 0.88 + 0.12 * fine);
	near += base * (fill * mix(0.20, 0.52, 0.5 + 0.5 * n.y));
	EMISSION = near;
}
