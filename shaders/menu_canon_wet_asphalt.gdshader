shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Final Main-Menu-Matched Wet Cracked Charcoal Asphalt Shader (zero greenish wash, zero mustard blobs).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D puddle_mask_tex : filter_linear_mipmap, repeat_enable;

uniform vec2 uv_scale = vec2(4.0, 4.0);
uniform float world_puddle_scale : hint_range(0.01, 0.15) = 0.048;
uniform float wetness : hint_range(0.0, 1.0) = 0.72;
uniform float puddle_roughness : hint_range(0.04, 0.24) = 0.055;
uniform float dry_roughness_floor : hint_range(0.74, 0.96) = 0.86;
uniform float normal_strength : hint_range(0.2, 1.6) = 1.10;
uniform vec3 tint_color : source_color = vec3(0.56, 0.58, 0.60);
uniform vec3 mist_sky_tint : source_color = vec3(0.055, 0.082, 0.098);
uniform vec3 sodium_bounce : source_color = vec3(0.831, 0.643, 0.265);
uniform float sodium_bounce_energy : hint_range(0.0, 0.25) = 0.015;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_d = v_world_pos.xz * 0.28;
	vec2 uv_macro = v_world_pos.xz * world_puddle_scale;
	float macro_a = texture(puddle_mask_tex, uv_macro).r;
	float macro_b = texture(puddle_mask_tex, uv_macro * 0.43 + vec2(0.37, 0.19)).r;
	float p_field = macro_a * 0.65 + macro_b * 0.35;

	float puddle = smoothstep(0.52, 0.74, p_field * (0.70 + 0.44 * wetness));
	float damp = smoothstep(0.28, 0.58, p_field * (0.70 + 0.44 * wetness));

	vec3 raw_alb = texture(albedo_tex, uv_d).rgb;
	// Desaturate slightly toward neutral wet charcoal so tarmac never reads greenish under warm lamps
	float lum = dot(raw_alb, vec3(0.2126, 0.7152, 0.0722));
	vec3 base_albedo = mix(vec3(lum), raw_alb, 0.35) * tint_color;
	float base_rough = texture(roughness_tex, uv_d).r;

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 3.4);

	vec3 dry_col = clamp(base_albedo, vec3(0.045), vec3(0.28));
	vec3 damp_col = dry_col * mix(1.0, 0.62, damp);
	vec3 puddle_col = damp_col * 0.36 + mist_sky_tint * (0.14 + 0.62 * fresnel);

	vec3 final_albedo = mix(damp_col, puddle_col, puddle);
	float final_rough = mix(max(base_rough, dry_roughness_floor), puddle_roughness, puddle);
	float final_spec = clamp(mix(0.36, 0.94, puddle) + fresnel * 0.12 * puddle, 0.0, 0.96);

	vec3 tex_n = texture(normal_tex, uv_d).rgb;
	vec3 final_n = mix(tex_n, vec3(0.5, 0.5, 1.0), puddle * 0.92);

	ALBEDO = clamp(final_albedo, vec3(0.035), vec3(0.34));
	METALLIC = 0.0;
	SPECULAR = final_spec;
	ROUGHNESS = clamp(final_rough, 0.045, 0.96);
	NORMAL_MAP = final_n;
	NORMAL_MAP_DEPTH = normal_strength;
	EMISSION = (mist_sky_tint * (0.03 + 0.14 * fresnel) + sodium_bounce * sodium_bounce_energy * fresnel) * puddle;
}
