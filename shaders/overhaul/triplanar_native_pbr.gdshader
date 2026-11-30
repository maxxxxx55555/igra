shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// World-Space Triplanar PBR Shader (Anti-Slop v2.0):
// Dual-scale macro weathering kills repetitive brick stamps + cool slate-teal nocturnal bounce.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 tint_color : source_color = vec3(0.56, 0.57, 0.55);
uniform float uv_scale : hint_range(0.05, 4.0) = 0.68;
uniform float normal_depth : hint_range(0.0, 2.5) = 1.20;
uniform float roughness_scale : hint_range(0.2, 1.5) = 1.0;
uniform float metallic_amount : hint_range(0.0, 1.0) = 0.04;

uniform float ground_y : hint_range(-10.0, 20.0) = 0.0;
uniform float contact_ao_height : hint_range(0.08, 2.0) = 0.68;
uniform float contact_ao_strength : hint_range(0.0, 0.95) = 0.62;
uniform float ceiling_y : hint_range(1.0, 30.0) = 3.55;
uniform float ceiling_ao_enable : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night_fill_tint : source_color = vec3(0.115, 0.160, 0.185);
uniform float night_fill_strength : hint_range(0.0, 0.5) = 0.24;

varying vec3 v_world_pos;
varying vec3 v_world_norm;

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

vec4 triplanar_sample(sampler2D tex, vec3 p, vec3 blend) {
	return texture(tex, p.zy) * blend.x + texture(tex, p.xz) * blend.y + texture(tex, p.xy) * blend.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wn = abs(v_world_norm);
	vec3 blend = pow(wn, vec3(4.0));
	blend /= max(0.0001, blend.x + blend.y + blend.z);
	vec3 wp = v_world_pos * uv_scale;

	vec3 raw_a = triplanar_sample(albedo_tex, wp, blend).rgb;
	vec3 raw_b = triplanar_sample(albedo_tex, wp * 0.53 + vec3(0.37, 0.19, 0.61), blend).rgb;
	vec2 m_uv = vec2(v_world_pos.x + v_world_pos.z, v_world_pos.y);
	float macro_var = vnoise(m_uv * 0.42);
	float rain_streak = vnoise(vec2((v_world_pos.x + v_world_pos.z) * 2.6, v_world_pos.y * 0.35));

	float lum_a = dot(raw_a, vec3(0.2126, 0.7152, 0.0722));
	vec3 clean_a = mix(vec3(lum_a), raw_a, 0.55);
	vec3 raw_alb = mix(clean_a, raw_b, 0.25 * macro_var);
	raw_alb *= mix(0.76, 1.08, macro_var) * mix(0.84, 1.04, rain_streak);

	vec3 alb = raw_alb * tint_color;
	vec3 nrm = triplanar_sample(normal_tex, wp, blend).rgb;
	float rgh = triplanar_sample(roughness_tex, wp, blend).r * roughness_scale;

	float hg = max(0.0, v_world_pos.y - ground_y);
	float g_ao = smoothstep(0.0, contact_ao_height, hg);
	float damp = 1.0 - smoothstep(0.0, contact_ao_height * 2.1, hg);

	float hc = max(0.0, ceiling_y - v_world_pos.y);
	float c_ao = mix(1.0, smoothstep(0.0, 0.48, hc), ceiling_ao_enable);

	float total_ao = clamp(mix(1.0 - contact_ao_strength, 1.0, g_ao) * mix(0.62, 1.0, c_ao), 0.20, 1.0);
	alb *= mix(1.0, 0.70, damp * 0.65);
	alb *= mix(0.60, 1.0, total_ao);

	ALBEDO = alb;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = normal_depth;
	AO = total_ao;
	AO_LIGHT_AFFECT = 0.70;
	METALLIC = metallic_amount;
	ROUGHNESS = clamp(mix(rgh, min(rgh, 0.28), damp * 0.55), 0.16, 0.96);
	SPECULAR = mix(0.26, 0.48, damp);
	float warm_band = (1.0 - smoothstep(0.4, 3.2, hg)) * (1.0 - ceiling_ao_enable);
	vec3 fill_col = mix(night_fill_tint, vec3(0.26, 0.20, 0.12), warm_band * 0.34);
	EMISSION = raw_alb * fill_col * night_fill_strength * mix(0.55, 1.0, total_ao);
}
