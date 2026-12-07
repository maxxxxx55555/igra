shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Anti-Slop v2.0 Low-Tier Mobile Wet Charcoal Asphalt (zero specular fireflies, zero pale blotches).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform sampler2D puddle_mask_tex : filter_linear_mipmap, repeat_enable;

uniform vec2 uv_scale = vec2(4.0, 4.0);
uniform vec2 puddle_uv_scale = vec2(0.75, 0.75);
uniform float wetness : hint_range(0.0, 1.0) = 0.68;
uniform float puddle_roughness : hint_range(0.05, 0.32) = 0.17;
uniform float dry_roughness_floor : hint_range(0.72, 0.96) = 0.88;
uniform float normal_strength : hint_range(0.1, 1.5) = 0.72;
uniform float ripple_strength : hint_range(0.0, 0.05) = 0.004;
uniform vec3 tint_color : source_color = vec3(0.54, 0.56, 0.58);
uniform vec3 night_sky_reflect : source_color = vec3(0.068, 0.105, 0.125);

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_detail = v_world_pos.xz * 0.26;
	vec2 uv_macro = v_world_pos.xz * 0.048;

	vec3 raw_alb = texture(albedo_tex, uv_detail).rgb;
	float lum = dot(raw_alb, vec3(0.2126, 0.7152, 0.0722));
	vec3 base_albedo = mix(vec3(lum), raw_alb, 0.35) * tint_color;
	vec2 surface_orm = texture(roughness_tex, uv_detail).rg;
	float puddle_raw = texture(puddle_mask_tex, uv_macro).r * 0.65 + texture(puddle_mask_tex, uv_macro * 0.43 + vec2(0.37, 0.19)).r * 0.35;

	float puddle_weight = smoothstep(0.52, 0.74, puddle_raw * (0.70 + 0.44 * wetness));
	float damp_weight = smoothstep(0.28, 0.58, puddle_raw * (0.70 + 0.44 * wetness));

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 3.6);

	vec3 dry_col = clamp(base_albedo, vec3(0.055), vec3(0.26));
	vec3 damp_col = dry_col * mix(1.0, 0.64, damp_weight);
	vec3 wet_col = damp_col * 0.40 + night_sky_reflect * (0.18 + 0.48 * fresnel);
	vec3 final_albedo = mix(damp_col, wet_col, puddle_weight);

	float safe_puddle_r = max(puddle_roughness, 0.16);
	float final_rough = mix(max(surface_orm.g, dry_roughness_floor), safe_puddle_r, puddle_weight);
	float final_spec = clamp(mix(0.24, 0.60, puddle_weight) + fresnel * 0.10 * puddle_weight, 0.0, 0.68);

	vec3 tex_n = texture(normal_tex, uv_detail).rgb;
	vec3 blended_n = mix(tex_n, vec3(0.5, 0.5, 1.0), clamp(puddle_weight * 0.94 + (1.0 - ndotv) * 0.45, 0.0, 0.96));

	ALBEDO = clamp(final_albedo, vec3(0.045), vec3(0.30));
	METALLIC = 0.0;
	AO = surface_orm.r;
	SPECULAR = final_spec;
	ROUGHNESS = clamp(final_rough, 0.16, 0.96);
	NORMAL_MAP = blended_n;
	NORMAL_MAP_DEPTH = mix(normal_strength, 0.06, puddle_weight);
	EMISSION = night_sky_reflect * (0.04 + 0.16 * fresnel) * puddle_weight;
}
