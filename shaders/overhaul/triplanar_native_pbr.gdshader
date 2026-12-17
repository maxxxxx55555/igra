shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// World-space weathering, shared by the batched walls, trim and furnishings.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 tint_color : source_color = vec3(0.56, 0.57, 0.55);
uniform float uv_scale : hint_range(0.05, 4.0) = 0.68;
uniform float normal_depth : hint_range(0.0, 2.5) = 1.20;
uniform float roughness_scale : hint_range(0.2, 1.5) = 1.0;
uniform float metallic_amount : hint_range(0.0, 1.0) = 0.04;
uniform bool masonry = true;

uniform float ground_y : hint_range(-10.0, 20.0) = 0.0;
uniform float contact_ao_height : hint_range(0.08, 2.0) = 0.68;
uniform float contact_ao_strength : hint_range(0.0, 0.95) = 0.62;
uniform float ceiling_y : hint_range(1.0, 30.0) = 3.55;
uniform float ceiling_ao_enable : hint_range(0.0, 1.0) = 0.0;
// Retained for existing materials. Even a stale override cannot light a surface.
uniform float night_fill_strength : hint_range(0.0, 0.5) = 0.0;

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

vec4 triplanar_sample(sampler2D tex, vec3 p, vec2 middle_uv, vec3 blend, vec3 px, vec3 py, vec2 mx, vec2 my) {
	return textureGrad(tex, p.zy, px.zy, py.zy) * blend.x + textureGrad(tex, middle_uv, mx, my) * blend.y
		+ textureGrad(tex, p.xy, px.xy, py.xy) * blend.z;
}

// The texture's +Y points toward decreasing V. Project each slope into the
// same world frame before blending; the batch's UV tangents vary by face.
vec2 slope_at(vec2 uv, vec2 dx, vec2 dy) {
	return (textureGrad(normal_tex, uv, dx, dy).rg - 0.5) * vec2(2.0, -2.0);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 wn = normalize(v_world_norm);
	vec3 abs_n = abs(wn);
	vec3 primary = abs_n.x >= abs_n.y && abs_n.x >= abs_n.z ? vec3(1.0, 0.0, 0.0)
		: (abs_n.y >= abs_n.z ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0));
	float depth_m = length(VERTEX);
	float far_blend = smoothstep(24.0, 32.0, depth_m);
	vec3 blend = wn * wn;
	blend *= blend;
	blend /= max(0.0001, blend.x + blend.y + blend.z);
	vec3 wp = v_world_pos * uv_scale;
	vec2 wall = vec2(v_world_pos.x + v_world_pos.z, v_world_pos.y);
	vec2 weather_uv = mix(wall, v_world_pos.xz, blend.y);
	float wear = vnoise(weather_uv * 0.52);
	float runoff = smoothstep(0.48, 0.91, vnoise(weather_uv * vec2(3.6, 0.35)));

	// On flat vertical masonry the top projection has zero weight. Reuse its
	// three taps for patches of older plaster, without stamping the same
	// exposed brick every 1.5 m or separating the normal from the mortar.
	bool side = masonry && max(blend.x, blend.z) > 0.999;
	bool across_z = blend.x > blend.z;
	vec2 middle_uv = wp.xz;
	if (side) {
		middle_uv = (across_z ? wp.zy : wp.xy) * 0.79 + vec2(0.37, 0.43);
		blend = mix(blend, vec3(0.0, 1.0, 0.0), smoothstep(0.26, 0.73, wear));
	}
	// The 24–32m band converges to the exact single-axis result at the
	// branch boundary. Nearby masonry keeps its original mixed plaster.
	blend = mix(blend, primary, far_blend);
	// Use footprint gradients computed before the divergent LOD branch.
	vec3 px = dFdx(wp);
	vec3 py = dFdy(wp);
	vec2 mx = dFdx(middle_uv);
	vec2 my = dFdy(middle_uv);
	vec3 raw;
	float rgh;
	vec3 slope;
	if (depth_m >= 32.0) {
		vec2 uv = primary.x > 0.5 ? wp.zy : (primary.y > 0.5 ? wp.xz : wp.xy);
		vec2 dx = primary.x > 0.5 ? px.zy : (primary.y > 0.5 ? px.xz : px.xy);
		vec2 dy = primary.x > 0.5 ? py.zy : (primary.y > 0.5 ? py.xz : py.xy);
		vec2 single = slope_at(uv, dx, dy);
		slope = primary.x > 0.5 ? vec3(0.0, single.y, single.x)
			: (primary.y > 0.5 ? vec3(single.x, 0.0, single.y) : vec3(single, 0.0));
		raw = textureGrad(albedo_tex, uv, dx, dy).rgb;
		rgh = textureGrad(roughness_tex, uv, dx, dy).r;
	} else {
		vec2 sx = slope_at(wp.zy, px.zy, py.zy) * blend.x;
		vec2 sy = slope_at(middle_uv, mx, my) * blend.y;
		vec2 sz = slope_at(wp.xy, px.xy, py.xy) * blend.z;
		vec3 middle = vec3(sy.x, 0.0, sy.y);
		if (side) {
			middle = across_z ? vec3(0.0, sy.y, sy.x) : vec3(sy, 0.0);
		}
		slope = vec3(sz.x, sx.y + sz.y, sx.x) + middle;
		raw = triplanar_sample(albedo_tex, wp, middle_uv, blend, px, py, mx, my).rgb;
		rgh = triplanar_sample(roughness_tex, wp, middle_uv, blend, px, py, mx, my).r;
	}
	slope -= wn * dot(wn, slope);
	NORMAL = mat3(VIEW_MATRIX) * normalize(wn + slope * normal_depth);
	rgh *= roughness_scale;
	float lum = dot(raw, vec3(0.2126, 0.7152, 0.0722));
	float cavity = 1.0 - (OUTPUT_IS_SRGB ? smoothstep(0.075, 0.205, lum) : smoothstep(0.007, 0.035, lum));

	float hg = max(0.0, v_world_pos.y - ground_y);
	float wet_line = 0.65 + 0.43 * wear + 0.32 * runoff;
	float damp = 1.0 - smoothstep(0.16, wet_line, hg);
	float ground_ao = mix(1.0 - contact_ao_strength, 1.0, smoothstep(0.0, contact_ao_height, hg));
	float ceiling = 1.0 - smoothstep(0.0, 0.48, ceiling_y - v_world_pos.y);
	float contact = ground_ao * (1.0 - 0.38 * ceiling * ceiling_ao_enable);
	float occlusion = contact * (1.0 - cavity * 0.47);
	float grime = mix(0.71, 1.08, wear) * (1.0 - 0.24 * runoff) * (1.0 - 0.23 * damp);
	ALBEDO = mix(vec3(lum), raw, 0.68) * tint_color * grime * mix(0.56, 1.0, occlusion);
	AO = occlusion;
	AO_LIGHT_AFFECT = 0.70;
	METALLIC = metallic_amount;
	// Capillary dampness in porous walls, not a coat of varnish on every floor.
	float pores = smoothstep(0.52, 1.02, rgh);
	ROUGHNESS = masonry ? mix(0.85, 0.22, damp) + 0.10 * pores : clamp(rgh, 0.38, 0.94);
	SPECULAR = (masonry ? mix(0.24, 0.44, damp) : 0.28) * (1.0 - 0.45 * cavity);
	EMISSION = vec3(0.0);
}
