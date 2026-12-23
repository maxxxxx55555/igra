// soviet_road.gdshader — GL Compatibility / mobile-safe, single pass, procedural wear over the tile's own texture.
// The street tiles of a district (scripts/world/street_builder.gd): asphalt, the concrete of the sidewalks and the painted
// dashes of the lane marking, in the Soviet canon of Session 27: precast concrete slabs with their joints, asphalt with the rectangles of its repairs,
// damp where the road dips, flaked paint. The tint is the tile's mean albedo in linear light, so a lamp lights a grey road and a pale dash,
// never a slab (the old marking was a whole 4 m tile at 0.9).
// Uniforms:
//   tint     : the tile's mean albedo, linear.
//   mean_lum : the mean luminance of `tex`, so the texture only varies the tint around its mean (1.0 with no texture).
//   detail   : 0 the plain tile (Low tier), 1 patches, the damp patches and the puddles, 2 adds the slab joints or the repair rectangles
//              (`surface`) and chipped paint.
//   surface  : 1 paving flags of 0.5 m in a running bond (each its own tone, joints, cracks), 2 asphalt (dark rectangles where it was repaired), 0 neither.
//   paint    : 1 for the lane dashes (chips, never damp).
//   damp     : how much of the road reads wet (darker, and smoother in the wheel paths); from 0.25 up, the heart of a damp patch on the road or the
//              sidewalk holds standing water with a broad lamp reflection. Rain ripples belong only to the water materials.
//   tint_b, mix_b : a second tint in large patches (the dead grass and bare earth of a courtyard, the ground plane of the skyline); 0 for the street.
shader_type spatial;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint = vec3(0.040, 0.043, 0.049);
uniform float mean_lum = 0.04;
uniform float detail : hint_range(0.0, 2.0) = 2.0;
uniform float paint : hint_range(0.0, 1.0) = 0.0;
uniform float surface : hint_range(0.0, 2.0) = 0.0;
uniform float damp : hint_range(0.0, 1.0) = 0.5;
uniform vec3 tint_b = vec3(0.0);
uniform float mix_b : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D wave2_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave2_orm : filter_linear_mipmap, repeat_enable;
uniform float use_wave2_pbr : hint_range(0.0, 1.0) = 0.0;

// Opaque street batch: retain world-scale PBR and weather with no overdraw.
// The shared helper has a local 'damp' parameter. Namespace it here so
// the established Skyline 'damp' material uniform remains valid.
#define damp coating_edge
#include "res://assets/env/rain_film.gdshaderinc"
#undef damp
uniform bool district_road = false;
uniform bool road_powered = false;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D puddle_mask_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 tint_color : source_color = vec3(0.38);
uniform vec3 mist_sky_tint : source_color = vec3(0.04, 0.05, 0.06);
uniform vec3 sodium_bounce : source_color = vec3(0.8, 0.5, 0.2);
uniform float sodium_bounce_energy = 0.015;
uniform float dry_roughness_floor = 0.78;
uniform float puddle_roughness = 0.20;
uniform float normal_strength = 0.62;
uniform float world_puddle_scale = 0.048;
uniform float wetness = 0.18;
uniform float rain_amount = 0.0;
uniform float reflection_strength = 0.0;
// The renderer supplies this pigment in its native input color space.
uniform vec3 paving_tint : source_color = vec3(0.118, 0.129, 0.137);
uniform float concrete_roughness = 0.84;
uniform float concrete_specular = 0.20;
varying flat float v_top;
varying vec2 v_xz;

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

// Sparse, interrupted fissures. Domain warp and a break mask keep the underlying
// cell edges from reading as giant paving polygons under the player's flashlight.
float crack_net(vec2 p, float aa) {
	if (aa >= 0.12) {
		return 0.0;
	}
	float warp = vnoise(p * 3.8 + vec2(5.0, 19.0)) - 0.5;
	p += vec2(warp, warp * 0.61) * 0.18;
	// Reject unbroken pavement before the 3x3 nearest-pair search. The
	// caller already evaluated the derivatives used for edge filtering.
	float crack_patch = smoothstep(0.58, 0.74, vnoise(p * 0.3 + vec2(3.0, 1.0)));
	if (crack_patch <= 0.0) {
		return 0.0;
	}
	float broken = smoothstep(0.36, 0.58, vnoise(p * 3.4 + vec2(7.0, 23.0)));
	if (broken <= 0.0) {
		return 0.0;
	}
	vec2 cell = floor(p * 1.7);
	vec2 at = fract(p * 1.7);
	float first = 64.0;
	float second = 64.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 q = g + vec2(hash12(cell + g), hash12(cell + g + 37.0)) - at;
			float d = dot(q, q);
			second = min(second, max(first, d));
			first = min(first, d);
		}
	}
	float edge = sqrt(second) - sqrt(first);
	return (1.0 - smoothstep(0.0, 0.014 + aa, edge)) * crack_patch * broken * (1.0 - smoothstep(0.04, 0.12, aa)) / (1.0 + aa * 10.0);
}

void vertex() {
	v_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	v_top = step(0.9, NORMAL.y);
}

// One world-space albedo tap preserves actual worn aggregate, even on Low.
// Compatibility samples sRGB; Forward+/Mobile decode the same source to linear.
uniform sampler2D fine_aggregate : source_color, filter_linear_mipmap, repeat_enable;

float paving_grain(vec2 uv, bool srgb) {
	float lum = dot(texture(tex, uv).rgb, vec3(0.2126, 0.7152, 0.0722));
	return clamp(lum / (srgb ? 0.47 : 0.19), 0.62, 1.38);
}

void fragment() {
	bool walk = surface > 0.5 && surface < 1.5;
	vec2 slab_uv = v_xz * 0.48;
	if (detail < 0.5) {
		// No noise, mask, normal map, rain film or derivative on min-spec.
		ROUGHNESS = 0.84;
		SPECULAR = 0.10;
		if (district_road) {
			vec3 aggregate = texture(albedo_tex, v_xz * 0.42).rgb;
			ALBEDO = clamp(aggregate * tint_color, vec3(0.048), vec3(0.25));
		} else if (walk) {
			float grain = dot(texture(fine_aggregate, v_xz * 1.6).rgb, vec3(0.2126, 0.7152, 0.0722));
			ALBEDO = paving_tint * mix(0.96, 1.04, smoothstep(0.07, 0.53, grain));
		} else if (paint < 0.5 && mean_lum < 1.0) {
			float grain = dot(texture(tex, UV).rgb, vec3(0.3333)) / max(mean_lum, 0.001);
			ALBEDO = tint * clamp(grain, 0.55, 1.55);
		} else {
			ALBEDO = tint;
		}
	} else if (walk) {
		float grain = paving_grain(slab_uv, OUTPUT_IS_SRGB);
		float grime = vnoise(v_xz * 0.33 + vec2(13.1, 7.4));
		vec3 stone = paving_tint * grain * mix(0.78, 1.04, grime);
		if (detail > 1.5) {
			// Irregular recessed mortar. Break and fray the joint with the
			// actual aggregate; its deepest visible part is only 15% darker.
			vec2 flags = (v_xz + (grime - 0.5) * vec2(0.030, 0.019)) * 2.0;
			flags.x += 0.5 * mod(floor(flags.y), 2.0);
			vec2 seam = (0.5 - abs(fract(flags) - 0.5)) * 0.5;
			float aa = max(fwidth(v_xz.x), fwidth(v_xz.y));
			float mortar = (1.0 - smoothstep(0.002, 0.009 + aa, min(seam.x, seam.y))) / (1.0 + 22.0 * aa);
			stone *= 1.0 - 0.09 * mortar * smoothstep(0.62, 1.13, grain);
		}
		// GLES3 decodes ALBEDO after fragment(); sRGB 0.41002 = linear 0.14.
		ALBEDO = min(stone, vec3(OUTPUT_IS_SRGB ? 0.41002 : 0.14));
		ROUGHNESS = clamp(concrete_roughness + 0.055 * (grain - 1.0) - 0.045 * grime, 0.76, 0.90);
		SPECULAR = concrete_specular;
		vec2 relief = texture(normal_tex, slab_uv).rg * 2.0 - 1.0;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(relief.x, 0.0, relief.y) * (0.13 * v_top));
	} else if (district_road) {
		vec2 uv = v_xz * 0.42;
		vec2 macro = v_xz * world_puddle_scale;
		float field = 0.65 * texture(puddle_mask_tex, macro).r
				+ 0.35 * texture(puddle_mask_tex, macro * 0.43 + vec2(0.37, 0.19)).r;
		float coverage = field * (0.70 + 0.44 * max(wetness, rain_amount));
		float water = smoothstep(0.53, 0.73, coverage) * v_top;
		float dampness = smoothstep(0.30, 0.62, coverage) * v_top;
		vec3 aggregate = texture(albedo_tex, uv).rgb;
		float lum = dot(aggregate, vec3(0.2126, 0.7152, 0.0722));
		vec3 stone = clamp(mix(vec3(lum), aggregate, 0.35) * tint_color, vec3(0.055), vec3(0.28));
		// Standing water swallows light: a pool is darker than the stone round it.
		ALBEDO = stone * (1.0 - 0.28 * dampness - 0.34 * water);
		float rough = clamp(max(texture(roughness_tex, uv).r, dry_roughness_floor), 0.68, 0.86);
		// A grazing footprint averages aggregate peaks that the normal map can
		// no longer resolve. Widen the highlight rather than bleaching the road.
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float wet_rough = clamp(puddle_roughness, 0.20, 0.22) + 0.20 * edge * edge;
		ROUGHNESS = mix(rough, wet_rough, water);
		SPECULAR = mix(0.14, 0.54 - 0.09 * edge, water);
		METALLIC = 0.0;
		NORMAL_MAP = texture(normal_tex, uv).rgb;
		float span = max(fwidth(v_xz.x), fwidth(v_xz.y));
		NORMAL_MAP_DEPTH = normal_strength * (1.0 - 0.85 * water) * mix(1.0, 0.36, smoothstep(0.04, 0.20, span));
		float crest = 0.0;
		if (rain_amount > 0.05 && water > 0.001) {
			NORMAL = film_normal(NORMAL, v_xz, water, span, TIME, mat3(VIEW_MATRIX), crest);
		}
		float grazing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rim = grazing * grazing * (0.75 - 0.30 * grazing);
		EMISSION = vec3(0.0);
		if (road_powered && water > 0.001) {
			// Keep the sky cool in the shallows; the deepest water carries amber.
			vec3 bounce = 0.05 * mist_sky_tint + sodium_bounce * min(sodium_bounce_energy, 0.018) * mix(0.65, 1.2, water);
			if (reflection_strength > 0.0 && rain_amount > 0.05) {
				vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
				bounce += min(night_reflection(ray, rim, span), vec3(0.032)) * reflection_strength;
			}
			EMISSION = min(bounce * water * (rim + 0.03 * crest), vec3(0.020, 0.016, 0.010));
		}
	} else {
		// Paint has no texture; earth has no puddles. Only evaluate the
		// expensive surface branches for batches that can display them.
		float grain = 1.0;
		if (paint < 0.5 && (surface > 0.5 || mean_lum < 1.0)) {
			grain = dot(texture(tex, UV).rgb, vec3(0.3333)) / max(mean_lum, 0.001);
		}
		// Lane dashes have no wet or masonry path. Keep their chipped edge
		// but reuse the broad field on painted tiles and distant earth.
		// Dual-scale noise breaks repeating tile frequency across road and sidewalk strips.
		float macro_var = vnoise(v_xz * 0.085 + vec2(31.4, 14.2));
		float micro_var = macro_var;
		if (paint < 0.5 && detail > 0.5 && surface > 0.5) {
			micro_var = vnoise(v_xz * 0.44 + vec2(7.1, 22.8));
		}
		float g = clamp(grain, 0.35, 2.15) * (0.86 + 0.28 * (macro_var * 0.6 + micro_var * 0.4));
		vec3 c = tint * g;
		float wet = 0.0;
		float tracks = 0.0;
		float puddle = 0.0;
		if (detail > 0.5) {
			// Reuse the fine field; an independent broad field still controls grass.
			float blotch = micro_var;
			c *= 0.80 + 0.46 * (blotch * 0.6 + macro_var * 0.4);
			if (mix_b > 0.0) {
				c = mix(c, tint_b * g, smoothstep(0.45, 0.62, macro_var) * mix_b);
			}
			if (detail > 1.5) {
				if (surface > 1.5) {
					vec2 cell = floor(v_xz / vec2(3.2, 5.0));
					vec2 inside = fract(v_xz / vec2(3.2, 5.0)) - 0.5 - 0.2 * (vec2(hash12(cell + 3.0), hash12(cell + 5.0)) - 0.5);
					vec2 reach = abs(inside) - (vec2(0.18, 0.2) + 0.12 * vec2(hash12(cell + 7.0), hash12(cell + 13.0)));
					float repaired = step(max(reach.x, reach.y), 0.0) * step(0.86, hash12(cell));
					c *= 1.0 - 0.28 * repaired - 0.2 * repaired * step(-0.012, max(reach.x, reach.y));
					c *= 1.0 - 0.24 * crack_net(v_xz + vec2(40.0, 17.0), fwidth(v_xz.x) + fwidth(v_xz.y));
				}
				if (paint > 0.0) {
					c *= 1.0 - 0.5 * paint * smoothstep(0.52, 0.62, vnoise(v_xz * 6.0 + vec2(2.0, 5.0)));
				}
			}
		}
		if (detail > 0.5 && damp > 0.0 && paint < 0.5) {
			float sheet = vnoise(v_xz * 0.19 + vec2(11.0, 4.0)) * 0.65 + macro_var * 0.35;
			// Follow the tile's lateral axis even where the street turns. Soften
			// the two compacted wheel paths before they become subpixel.
			if (surface > 1.5) {
				float lane = abs(UV.y - 0.5) + (micro_var - 0.5) * 0.03;
				float width = fwidth(UV.y);
				tracks = (1.0 - smoothstep(0.026, 0.075 + width, abs(lane - 0.32)))
						* (1.0 - smoothstep(0.03, 0.14, width)) * damp;
			}
			wet = max(smoothstep(0.48, 0.72, sheet) * damp * (1.0 - paint), tracks);
			puddle = smoothstep(0.72, 0.80, sheet) * smoothstep(0.22, 0.52, damp) * (1.0 - paint) * step(0.5, surface);
		}
		float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rim = 1.0 - ndotv;
		float fres = rim * rim * rim;
		puddle *= step(1.5, surface);
		vec3 slate = mix(vec3(0.022, 0.030, 0.042), vec3(0.013, 0.019, 0.029), puddle);
		ALBEDO = min(mix(c * (1.0 - 0.34 * wet), slate, puddle * 0.70), vec3(mix(0.32, 0.28, paint)));
		float aggregate = clamp(0.5 + (g - 1.0) * 0.9, 0.0, 1.0);
		float grit = mix(0.72, 0.86, aggregate);
		float film = mix(0.32, 0.56, aggregate);
		ROUGHNESS = mix(grit, film, wet);
		EMISSION = vec3(0.0);
		SPECULAR = mix(0.15 + 0.20 * wet + 0.10 * tracks, 0.32 + 0.08 * fres, puddle);
		if (use_wave2_pbr > 0.5) {
			vec2 pbr_uv = UV * 3.0;
			vec3 n2 = texture(wave2_nrm, pbr_uv).rgb * 2.0 - 1.0;
			vec3 tilt = mat3(VIEW_MATRIX) * vec3(n2.x, 0.0, n2.y);
			NORMAL = normalize(NORMAL + tilt * (0.24 * (1.0 - 0.85 * puddle) * (1.0 - 0.42 * tracks)));
			ROUGHNESS = mix(ROUGHNESS, clamp(texture(wave2_orm, pbr_uv).g, 0.58, 0.92), 0.55 * (1.0 - wet));
		}
		ROUGHNESS = mix(mix(ROUGHNESS, 0.27, tracks), 0.20, puddle);
	}
}
