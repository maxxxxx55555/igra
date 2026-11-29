shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// World-Space Triplanar PBR Shader (North-Star v1.0.5):
// Drives native WebP PBR textures with realistic ground dampness, mortar depth,
// and restrained cold slate-teal nocturnal ambient fill so front/shaded brick
// walls never collapse to pure black.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 tint_color : source_color = vec3(0.56, 0.57, 0.55);
uniform float uv_scale : hint_range(0.05, 4.0) = 0.68;
uniform float normal_depth : hint_range(0.0, 2.5) = 1.35;
uniform float roughness_scale : hint_range(0.2, 1.5) = 1.0;
uniform float metallic_amount : hint_range(0.0, 1.0) = 0.04;

uniform float ground_y : hint_range(-10.0, 20.0) = 0.0;
uniform float contact_ao_height : hint_range(0.08, 2.0) = 0.68;
uniform float contact_ao_strength : hint_range(0.0, 0.95) = 0.64;
uniform float ceiling_y : hint_range(1.0, 30.0) = 3.55;
uniform float ceiling_ao_enable : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night_fill_tint : source_color = vec3(0.105, 0.140, 0.158);
uniform float night_fill_strength : hint_range(0.0, 0.5) = 0.20;

varying vec3 v_world_pos;
varying vec3 v_world_norm;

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

	vec3 raw_alb = triplanar_sample(albedo_tex, wp, blend).rgb;
	vec3 alb = raw_alb * tint_color;
	vec3 nrm = triplanar_sample(normal_tex, wp, blend).rgb;
	float rgh = triplanar_sample(roughness_tex, wp, blend).r * roughness_scale;

	float hg = max(0.0, v_world_pos.y - ground_y);
	float g_ao = smoothstep(0.0, contact_ao_height, hg);
	float damp = 1.0 - smoothstep(0.0, contact_ao_height * 2.1, hg);

	float hc = max(0.0, ceiling_y - v_world_pos.y);
	float c_ao = mix(1.0, smoothstep(0.0, 0.48, hc), ceiling_ao_enable);

	float total_ao = clamp(mix(1.0 - contact_ao_strength, 1.0, g_ao) * mix(0.62, 1.0, c_ao), 0.18, 1.0);
	alb *= mix(1.0, 0.68, damp * 0.68);
	alb *= mix(0.58, 1.0, total_ao);

	ALBEDO = alb;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = normal_depth;
	AO = total_ao;
	AO_LIGHT_AFFECT = 0.72;
	METALLIC = metallic_amount;
	ROUGHNESS = clamp(mix(rgh, min(rgh, 0.24), damp * 0.62), 0.10, 0.96);
	SPECULAR = mix(0.32, 0.58, damp);
	// Subtle nocturnal moonlight + warm lower street bounce so front brick walls never crush to #000
	float warm_band = (1.0 - smoothstep(0.4, 3.2, hg)) * (1.0 - ceiling_ao_enable);
	vec3 fill_col = mix(night_fill_tint, vec3(0.24, 0.19, 0.11), warm_band * 0.30);
	EMISSION = raw_alb * fill_col * night_fill_strength * mix(0.48, 1.0, total_ao);
}
