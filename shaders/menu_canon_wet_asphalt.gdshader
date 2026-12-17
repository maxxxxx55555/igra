shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/env/rain_film.gdshaderinc"

// Anti-Slop v2.0 Wet Cracked Charcoal Asphalt (Main-Menu matched, zero specular fireflies).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D puddle_mask_tex : filter_linear_mipmap, repeat_enable;

uniform vec2 uv_scale = vec2(4.0, 4.0);
uniform float world_puddle_scale : hint_range(0.01, 0.15) = 0.048;
uniform float wetness : hint_range(0.0, 1.0) = 0.72;
uniform float puddle_roughness : hint_range(0.04, 0.30) = 0.16;
uniform float dry_roughness_floor : hint_range(0.74, 0.96) = 0.88;
uniform float normal_strength : hint_range(0.2, 1.6) = 0.78;
uniform vec3 tint_color : source_color = vec3(0.56, 0.58, 0.60);
uniform vec3 mist_sky_tint : source_color = vec3(0.068, 0.090, 0.098);
uniform vec3 sodium_bounce : source_color = vec3(0.831, 0.663, 0.306);
uniform float sodium_bounce_energy : hint_range(0.0, 0.25) = 0.015;

// Menu users retain the original dry art direction. The district
// binding gates emission and enables rain on the existing opaque surface.
uniform bool district_road = false;
uniform bool road_powered = false;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.0;

varying highp vec3 v_world_pos;
varying flat float v_road_top;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_road_top = step(0.9, NORMAL.y);
}

void fragment() {
	vec2 uv_d = v_world_pos.xz * 0.42;
	vec2 uv_macro = v_world_pos.xz * world_puddle_scale;
	float macro_a = texture(puddle_mask_tex, uv_macro).r;
	float macro_b = texture(puddle_mask_tex, uv_macro * 0.43 + vec2(0.37, 0.19)).r;
	float p_field = macro_a * 0.65 + macro_b * 0.35;

	float puddle = smoothstep(0.52, 0.74, p_field * (0.70 + 0.44 * wetness));
	float damp = smoothstep(0.28, 0.58, p_field * (0.70 + 0.44 * wetness));

	vec3 raw_alb = texture(albedo_tex, uv_d).rgb;
	float lum = dot(raw_alb, vec3(0.2126, 0.7152, 0.0722));
	vec3 base_albedo = mix(vec3(lum), raw_alb, 0.35) * tint_color;
	float base_rough = texture(roughness_tex, uv_d).r;

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 3.6);

	vec3 dry_col = clamp(base_albedo, vec3(0.055), vec3(0.28));
	vec3 damp_col = dry_col * mix(1.0, 0.64, damp);
	vec3 puddle_col = damp_col * 0.46 + mist_sky_tint * (0.14 + 0.34 * fresnel);

	vec3 final_albedo = mix(damp_col, puddle_col, puddle);
	float safe_puddle_r = max(puddle_roughness, 0.15);
	float final_rough = mix(max(base_rough, dry_roughness_floor), safe_puddle_r, puddle);
	float final_spec = clamp(mix(0.22, 0.42, puddle) + fresnel * 0.08 * puddle, 0.0, 0.50);

	vec3 tex_n = texture(normal_tex, uv_d).rgb;
	vec3 final_n = mix(tex_n, vec3(0.5, 0.5, 1.0), clamp(puddle * 0.94 + (1.0 - ndotv) * 0.45, 0.0, 0.96));

	ALBEDO = clamp(final_albedo, vec3(0.045), vec3(0.32));
	METALLIC = 0.0;
	SPECULAR = final_spec;
	ROUGHNESS = clamp(final_rough, 0.15, 0.96);
	NORMAL_MAP = final_n;
	NORMAL_MAP_DEPTH = mix(normal_strength * 1.18, 0.05, puddle);
	float grazing = smoothstep(0.35, 0.90, fresnel);
	vec3 sodium_sheen = sodium_bounce * min(sodium_bounce_energy, 0.035) * grazing;
	bool allow_emission = !district_road || road_powered;
	EMISSION = allow_emission ? (mist_sky_tint * (0.04 + 0.16 * fresnel) + sodium_sheen) * puddle : vec3(0.0);

	if (rain_amount > 0.05 && v_road_top > 0.5) {
		float coverage = p_field * (0.70 + 0.44 * rain_amount);
		float water = smoothstep(0.535, 0.695, coverage);
		float soaked = smoothstep(0.44, 0.56, coverage);
		float rim = 0.0;
		float glint = 0.0;
		float footprint = max(fwidth(v_world_pos.x), fwidth(v_world_pos.z));
		if (water > 0.001) {
			NORMAL = film_normal(NORMAL, v_world_pos.xz, water, footprint, TIME, mat3(VIEW_MATRIX), glint);
			float view_edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
			rim = view_edge * view_edge;
			rim *= rim;
		}

		// Mix surface response instead of drawing the same tiles a second time.
		float film = film_opacity(water, soaked, rim) * rain_amount;
		vec3 film_color = vec3(0.011, 0.013, 0.016) + vec3(0.019, 0.023, 0.028) * water;
		ALBEDO = mix(ALBEDO, film_color, film);
		ROUGHNESS = mix(ROUGHNESS, mix(0.48, 0.044, water), film);
		SPECULAR = mix(SPECULAR, mix(0.18, 0.92, water), film);
		METALLIC = 0.14 * water * film;
		NORMAL_MAP_DEPTH *= 1.0 - film;
		if (allow_emission && water > 0.001) {
			vec3 sheen = water_sheen(v_world_pos.xz, water, rim, footprint, TIME, glint);
			if (reflection_strength > 0.0) {
				vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
				sheen += night_reflection(ray, rim, footprint) * (reflection_strength * water);
			}
			EMISSION = mix(EMISSION, sheen, film);
		}
	}
}
