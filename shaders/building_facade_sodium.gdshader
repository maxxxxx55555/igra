shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Ground-floor masonry only. Keep the B10 material parameter, but never bake in light.
uniform vec4 wall_tint : source_color = vec4(0.115, 0.118, 0.112, 1.0);
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.0;
uniform float rain_streaks : hint_range(0.0, 1.0) = 0.55;
uniform float ground_y = 0.0;

varying vec3 world_pos;
varying vec3 world_normal;

float hash_cell(vec2 cell) {
	vec3 h = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float band_noise(float x) {
	float t = fract(x);
	return mix(hash_cell(vec2(floor(x), 11.0)), hash_cell(vec2(floor(x) + 1.0, 11.0)),
			t * t * (3.0 - 2.0 * t));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec2 facing = n.xz / max(length(n.xz), 0.0001);
	float frontage = dot(world_pos.xz, vec2(facing.y, -facing.x));
	float plane_id = floor(dot(world_pos.xz, facing) * 0.5 + 0.37);

	// Dark weathered charcoal-umber concrete/masonry matching surrounding night brick walls
	vec3 base = min(wall_tint.rgb, vec3(0.14, 0.14, 0.13)) * vec3(0.72, 0.70, 0.66);
	float stripe = band_noise(frontage * 2.1 + plane_id);
	float fine = hash_cell(floor(vec2(frontage * 14.0, (world_pos.y - ground_y) * 14.0)));
	float h_ground = max(0.0, world_pos.y - ground_y);
	float damp = 1.0 - smoothstep(0.0, 1.35, h_ground);
	float grime = (1.0 - smoothstep(0.0, 2.8, h_ground)) * (0.28 + 0.36 * stripe);
	float runoff = smoothstep(0.45, 0.90, stripe) * rain_streaks * 0.42;

	// Measure joints in metres so the short and long edges catch the same shadow.
	vec2 block_size = vec2(0.48, 0.17);
	vec2 brick = vec2(frontage, h_ground) / block_size;
	brick.x += mod(floor(brick.y), 2.0) * 0.5;
	vec2 jd = (0.5 - abs(fract(brick) - 0.5)) * block_size;
	float joint = smoothstep(0.002, 0.009, min(jd.x, jd.y));

	vec3 col = base * (1.0 - grime) * (1.0 - runoff);
	col *= mix(0.70, 1.04, joint) * (0.88 + 0.22 * fine);
	col *= mix(1.0, 0.62, damp * 0.72);

	ALBEDO = col;
	AO = mix(0.58, 1.0, joint) * (1.0 - 0.35 * grime);
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = mix(0.85, 0.22, damp) + 0.10 * fine;
	SPECULAR = mix(0.26, 0.44, damp) * mix(0.55, 1.0, joint);
	EMISSION = vec3(0.0);
}
