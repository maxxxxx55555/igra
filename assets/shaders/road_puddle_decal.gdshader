shader_type spatial;
// Premultiplied: ALPHA is what the water takes from the stone under it, and the mirror on top of it keeps its full strength. Blended the plain way a
// film this thin showed a fifth of its own reflection, and the street looked damp at best.
render_mode blend_premul_alpha, depth_draw_never, cull_back, fog_disabled;

global uniform bool mobile_fast;

#include "res://assets/env/rain_film.gdshaderinc"

// Four patches per block, nine blocks. One lamp assignment per existing
// instance; no per-fragment lamp list or extra lighting pass.
uniform vec4 lamp_heads[36];
uniform float sodium_power : hint_range(0.0, 1.0) = 0.0;
// Pillar 3: Real half-res planar reflection (Desktop High/Ultra) blended strictly in wet puddles.
uniform sampler2D planar_tex : filter_linear, repeat_disable, hint_default_black;
uniform float planar_strength : hint_range(0.0, 1.0) = 0.0;

uniform float film_density : hint_range(0.0, 1.0) = 0.38;

varying highp vec3 v_world;
varying flat vec4 v_lamp;
varying float v_film;  // fragment() to light(): how much mirror lies here

float bank_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(star_seed(cell).x, star_seed(cell + vec2(1.0, 0.0)).x, f.x),
		mix(star_seed(cell + vec2(0.0, 1.0)).x, star_seed(cell + vec2(1.0)).x, f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_lamp = lamp_heads[min(INSTANCE_ID, 35)];
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float footprint = max(fwidth(v_world.x), fwidth(v_world.z));
	float seep = bank_noise(v_world.xz * 2.45) - 0.5;
	p.x += 0.40 * seep + 0.23 * p.y;
	float runnel = max(abs(p.x) * 0.83, abs(p.y) * 1.14);
	float bank = mix(dot(p * vec2(0.88, 1.35), p), runnel * runnel, 0.46) + 0.47 * seep;
	float grain = bank_noise(v_world.zx * 8.3) - 0.5;
	bank += 0.14 * grain;
	float water = 1.0 - smoothstep(0.22, 0.53, bank);
	float damp = 1.0 - smoothstep(0.33, 0.76, bank);
	float wick = max(0.0, damp - water);
	// DistrictDressing centres its lanes on half-block boundaries (16 m
	// blocks, 6 m roads). Keep compressed tyre marks aligned across
	// adjacent patches even though each decal has a random rotation.
	vec2 to_road = abs(mod(v_world.xz, 16.0) - 8.0);
	float lane = min(to_road.x, to_road.y);
	float offset = abs(abs(lane - 1.5) - 0.74) + 0.04 * grain;
	float tyre = (1.0 - smoothstep(0.065, 0.15 + footprint, offset))
			* (1.0 - smoothstep(0.045, 0.14, footprint)) * wick;
	float meniscus = smoothstep(0.22, 0.36, bank) * water;
	float glint = 0.0;
	if (!mobile_fast) {
		NORMAL = film_normal(NORMAL, v_world.xz, water, footprint, TIME, mat3(VIEW_MATRIX), glint);
	}
	// A second, weaker crest follows the same impacts. Fade the echo at
	// the meniscus and at distance; a still or dry surface pays no ring cost.
	float activity = mobile_fast ? 0.0 : rain_motion * water * (1.0 - smoothstep(0.014, 0.038, footprint));
	if (activity > 0.001) {
		vec2 echo = drop_slope(v_world.xz * 1.12, TIME * 0.94 - 0.135);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(echo.x, 0.0, echo.y)
				* (0.62 * activity * (1.0 - meniscus)));
	}
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = min(rim * rim * rim * rim, 0.55);
	// Shape the BRDF + analytic grazing sky/sodium streak (zero extra draw calls on Android Low/Med).
	float trail = 0.0;
	vec3 analytic_refl = vec3(0.0);
	if (sodium_power > 0.0 && v_lamp.w > 0.0) {
		vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		vec3 lamp = normalize(v_lamp.xyz - v_world);
		float across = lamp.x * reflected.z - lamp.z * reflected.x;
		trail = (1.0 - smoothstep(0.001, 0.052, across * across))
				* max(0.0, dot(lamp, reflected)) * sodium_power * v_lamp.w;
		analytic_refl = vec3(0.032, 0.048, 0.072) * fresnel * sodium_power + vec3(0.28, 0.15, 0.055) * trail;
	}
	float slick = clamp(mix(0.13, 0.09, trail) + 0.03 * meniscus + 0.03 * fresnel, 0.07, 0.16);
	ALBEDO = vec3(0.030, 0.034, 0.040) * (1.0 - 0.18 * wick + 0.12 * grain);
	vec3 refl_out = analytic_refl * 0.65;
	if (planar_strength > 0.001 && sodium_power > 0.0) {
		vec2 suv = clamp(vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y) + NORMAL.xy * 0.018 * activity, vec2(0.002), vec2(0.998));
		vec3 planar = texture(planar_tex, suv).rgb;
		refl_out = mix(refl_out, max(refl_out * 0.65, planar * (0.20 + 0.20 * fresnel)), planar_strength * water * sodium_power);
	}
	EMISSION = refl_out * (0.42 * water);
	ROUGHNESS = mix(mix(0.86, 0.31, damp) + 0.06 * grain - 0.05 * tyre, slick, water);
	SPECULAR = mix(0.15 + 0.15 * damp, 0.30, water);
	METALLIC = 0.0;
	vec2 border = max(vec2(0.0), 1.0 - abs(UV * 2.0 - 1.0));
	float edge_fade = smoothstep(0.0, 0.24, min(border.x, border.y));
	float here = edge_fade * max(0.55 * damp, water);
	// PREMUL_ALPHA_FACTOR does not compile in GLES3, so the film is weighted by hand: colours are encoded there, and F0 goes by the square of SPECULAR.
	float share = OUTPUT_IS_SRGB ? pow(here, 0.4545) : here;
	ALBEDO *= share;
	EMISSION *= share;
	// Most of what stands over a pool is houses and wires; the bare sky of the environment, mirrored whole, turned it into a white plate.
	RADIANCE = vec4(vec3(0.0), 0.84);
	SPECULAR *= sqrt(here);
	v_film = here * mix(0.12, 1.0, water);
	// A third of the stone's light at the deepest, as in the road's own pools.
	ALPHA = here * min(0.35, 0.70 * film_density);
}

// The engine's lobe with a knee in it: on a film this flat a lamp or the torch burned a white disc, and a bulb seen in a pool keeps its colour.
void light() {
	vec3 h = normalize(LIGHT + VIEW);
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
	float lh = clamp(dot(LIGHT, h), 0.0, 1.0);
	float a2 = ROUGHNESS * ROUGHNESS * ROUGHNESS * ROUGHNESS;
	float k = nh * nh * (a2 - 1.0) + 1.0;
	float f = (1.0 - lh) * (1.0 - lh);
	float lobe = nl * a2 * (0.03 + 0.97 * f * f) / (k * k * max(0.1, lh * lh) * (4.0 * ROUGHNESS + 2.0));
	vec3 lit = LIGHT_COLOR * (ATTENUATION * SPECULAR_AMOUNT * lobe);
	// A phone has no ripples to break the lobe: at full strength it lay there as a smooth orange disc.
	float mirror = mobile_fast ? 0.022 : 0.06;
	SPECULAR_LIGHT += v_film * mirror * lit / (1.0 + 3.0 * max(lit.r, max(lit.g, lit.b)));
}
