// soviet_road.gdshader — GL Compatibility / mobile-safe, single opaque pass for everything the player walks on.
// Asphalt, paving flags and kerbs, lane paint (scripts/world/street_builder.gd) and the yards between the streets
// (Skyline/DarkGround). A night is made by the light, not by black pigment: wet asphalt here is as dark as wet asphalt is,
// so the moon can draw the street, the torch can find a crack, and a lamp can lay a pool that has stone in it.
//   detail   : 0 one or two taps and no noise (Low), 1 adds relief, water and dirt, 2 adds the second cuts of the scans.
//   surface  : 1 for the paving and the kerbs.   paint : 1 for the lane dashes.   district_road : the asphalt. None of them: a yard.
//   lamp_*   : written by scripts/world/lamp_ground.gd. All of it is zero without power, so DARK stays lit by real lights only.
// Texture taps a pixel, with the lamps on: asphalt 7 / 5 / 2 (High / Medium / Low), paving 4 / 3 / 2, yard 3 / 3 / 2, paint 1.
shader_type spatial;

global uniform bool mobile_fast;

uniform float detail : hint_range(0.0, 2.0) = 2.0;
uniform float surface : hint_range(0.0, 1.0) = 0.0;
uniform float paint : hint_range(0.0, 1.0) = 0.0;
uniform bool district_road = false;
uniform bool road_powered = false;

// The flags of the paving, or the leaf litter of a yard. Pigments are written in the renderer's own input colour space.
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint = vec3(0.86);
uniform vec3 tint_b = vec3(0.80);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D puddle_mask_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 tint_color : source_color = vec3(0.74);
uniform vec3 paving_tint : source_color = vec3(0.24, 0.26, 0.27);

#include "res://assets/env/rain_film.gdshaderinc"
#include "res://assets/shaders/micro_detail.gdshaderinc"
uniform float rain_amount = 0.0;
uniform float wetness = 0.18;
uniform float world_puddle_scale = 0.048;
uniform float puddle_roughness = 0.20;
uniform float dry_roughness_floor = 0.78;
uniform float normal_strength = 0.62;
uniform float reflection_strength = 0.0;
uniform float concrete_roughness = 0.84;
uniform float concrete_specular = 0.20;
// Set on the kerbs alone: how black their arrises are worn, the gloss of their film, and what is left of the May Day limewash.
uniform float edge_bevel_ao : hint_range(0.0, 1.0) = 0.0;
uniform float wet_roughness : hint_range(0.2, 1.0) = 0.43;
uniform float limewash : hint_range(0.0, 1.0) = 0.0;

// What the lamps lay on the ground, seen from above and square-root encoded, and the heads a wet street mirrors.
const int MAX_HEADS = 6;
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);
uniform vec4 lamp_heads[MAX_HEADS];
uniform int lamp_count = 0;
// The night the water mirrors: over the roofs and straight up. The dome itself also holds the amber the streets throw back.
uniform vec3 sky_low = vec3(0.0);
uniform vec3 sky_high = vec3(0.0);

varying flat float v_top;
varying highp vec3 v_world;
varying vec2 v_xz;
varying vec2 v_lane;  // metres across the slab from its middle, and its whole width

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

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The chamfer of a slab belongs to its crown: as a riser it drew a black line across the walk.
	v_top = step(0.7, NORMAL.y);
	// The scan runs down a riser too, where the plan view drew one line of it into streaks.
	v_xz = v_top > 0.5 ? v_world.xz : vec2(v_world.x + v_world.z, v_world.y);
	// Pavement and kerb are unit slabs laid with their Z across the street.
	v_lane = vec2(VERTEX.z, 1.0) * length(MODEL_MATRIX[2].xyz);
}

// How a texel of the paving scan stands to its mean: the joints 0.62, a worn face about 1.
// Compatibility samples sRGB; Forward+/Mobile decode the same source to linear.
float paving_grain(vec3 scan, bool srgb) {
	float lum = dot(scan, vec3(0.2126, 0.7152, 0.0722));
	return clamp(lum / (srgb ? 0.47 : 0.19), 0.62, 1.38);
}

// The lamps in sight, mirrored by a film of roughness `rough`: the mobile form of the GGX lobe. At a grazing angle the lobe
// draws out by itself into the long streak that runs from a lamp to the feet of the player. Looked down on it closes to an oval, where
// the ripples of a real film still smear it toward the eye: `draw` stretches it along the line of sight and thins it across.
float lamp_streaks(vec3 at, vec3 n, vec3 v, float rough, float draw) {
	float a = rough * rough;
	float a2 = a * a;
	vec2 sight = normalize(v.xz + vec2(0.0001));
	vec2 tilt = n.xz / n.y;
	float sum = 0.0;
	for (int i = 0; i < min(lamp_count, mobile_fast ? 3 : MAX_HEADS); i++) {
		vec3 to = lamp_heads[i].xyz - at;
		float d2 = dot(to, to);
		vec3 l = to * inversesqrt(d2);
		vec3 h = normalize(l + v);
		float nh = clamp(dot(n, h), 0.0, 1.0);
		float lh = clamp(dot(l, h), 0.0, 1.0);
		vec2 off = h.xz / h.y - tilt;
		off = vec2(dot(off, sight) / draw, (off.x * sight.y - off.y * sight.x) * draw);
		float k = nh * nh * (a2 + dot(off, off));
		float f = (1.0 - lh) * (1.0 - lh);
		sum += lamp_heads[i].w * (0.04 + 0.96 * f * f) * a2 * max(l.y, 0.0)
				/ (k * k * max(0.1, lh * lh) * (4.0 * rough + 2.0) * (d2 + 9.0));
	}
	return sum;
}

void fragment() {
	bool walk = surface > 0.5;
	float verge = 0.5 * v_lane.y - abs(v_lane.x);
	bool slab = v_lane.y > 0.6;  // anything narrower is the kerb
	// The film of rain that carries the lamps: how much of it lies here, how rough it is and how the stone leans under it.
	float film = 0.0;
	float gloss = 0.5;
	vec2 lean = vec2(0.0);
	float draw = 1.0;
	float sheen = 1.0;
	float sunken = 1.0;  // what water on the stone leaves of the light a lamp lays on it
	METALLIC = 0.0;
	EMISSION = vec3(0.0);
	if (detail < 0.5) {
		// No noise, mask, normal map, rain film or derivative on min-spec.
		ROUGHNESS = district_road ? mix(0.80, 0.48, rain_amount) : 0.80;
		SPECULAR = 0.16;
		if (district_road) {
			vec3 cut = texture(albedo_tex, v_xz * 0.42).rgb;
			// Two sines stand in for the basins: the film lies between the stones, and lower parts of the street hold more of it.
			float basin = 0.5 + 0.5 * sin(v_xz.x * 0.31 + 1.7 * sin(v_xz.y * 0.23));
			float soaked = smoothstep(0.30, 0.90, 0.55 * basin + 0.45 - 2.0 * (dot(cut, vec3(0.333)) - 0.20)) * v_top;
			ALBEDO = clamp(cut * tint_color, vec3(0.06), vec3(0.42)) * (1.0 - 0.30 * soaked);
			// With no relief to break it a tighter or stronger lobe lays a smooth disc of paint under the nearest lamp.
			ROUGHNESS = mix(ROUGHNESS, 0.56, soaked);
			SPECULAR = mix(0.10, 0.13, soaked);
		} else if (walk) {
			// VIS-P2-03: One texture tap, deterministic per-flag atlas cell & half-turn (breaks periodic 2.08m repeat on Low).
			vec2 slab_uv = v_xz * 0.48;
			vec2 dx = dFdx(slab_uv);
			vec2 dy = dFdy(slab_uv);
			vec2 course = slab_uv * 4.0 + 0.02;
			course.x += 0.5 * mod(floor(course.y), 2.0);
			vec2 flag = floor(course);
			vec2 dice = vec2(hash12(flag + 3.0), hash12(flag + 41.0));
			float about = fract(dice.x * 7.0) < 0.5 ? 1.0 : -1.0;
			vec2 flag_uv = (floor(dice * 4.0) + 0.5 + about * (course - flag - 0.5) - 0.02) * 0.25;
			float grain = paving_grain(textureGrad(tex, flag_uv, dx, dy).rgb, OUTPUT_IS_SRGB);
			ALBEDO = paving_tint * grain * (0.90 + 0.18 * fract(dice.y * 5.3));
			ALBEDO *= slab ? mix(0.78, 1.0, smoothstep(0.0, 0.34, verge)) : 1.0 - edge_bevel_ao * (1.0 - smoothstep(0.0, 0.05, verge));
			ALBEDO = mix(ALBEDO, vec3(OUTPUT_IS_SRGB ? 0.38 : 0.119) * grain, 0.60 * limewash);
		} else if (paint > 0.5) {
			ALBEDO = tint * 0.88;
		} else {
			ALBEDO = texture(tex, v_xz * 0.30).rgb * tint;
		}
	} else if (walk) {
		vec2 slab_uv = v_xz * 0.48;
		float span = max(fwidth(v_xz.x), fwidth(v_xz.y));
		// The scan is a sheet of sixteen flags. Lay them one at a time in a running
		// bond, each a random one of the sixteen and half of them turned about, so
		// neither a flag nor the sheet comes round again. All share one gradient.
		vec2 dx = dFdx(slab_uv);
		vec2 dy = dFdy(slab_uv);
		vec2 course = slab_uv * 4.0 + 0.02;
		course.x += 0.5 * mod(floor(course.y), 2.0);
		vec2 flag = floor(course);
		vec2 dice = vec2(hash12(flag + 3.0), hash12(flag + 41.0));
		float about = fract(dice.x * 7.0) < 0.5 ? 1.0 : -1.0;
		vec2 flag_uv = (floor(dice * 4.0) + 0.5 + about * (course - flag - 0.5) - 0.02) * 0.25;
		float grain = paving_grain(textureGrad(tex, flag_uv, dx, dy).rgb, OUTPUT_IS_SRGB);
		float grime = vnoise(v_xz * 0.33 + vec2(13.1, 7.4));
		// The rain lies in basins wider than any flag and deepest where the aggregate
		// is worn low. It films over the stone; in a joint it is sunk out of the light.
		float basin = 0.62 * vnoise(v_xz * 0.23 + vec2(2.7, 31.4)) + 0.38 * grime - 0.18 * (grain - 1.0);
		float face = smoothstep(0.64, 0.82, grain) * v_top;
		float soak = smoothstep(0.24, 0.50, basin) * v_top;
		film = smoothstep(0.45, 0.62, basin) * face;
		vec3 stone = paving_tint * grain * mix(0.80, 1.05, grime);
		vec2 relief = (textureGrad(normal_tex, flag_uv, dx, dy).rg * 2.0 - 1.0) * about;
		// Each flag was cast, laid and trodden on its own: it has its own tone and
		// leans its own way, which breaks up the reflection of a lamp.
		vec2 laid = (fract(dice * 13.0) - 0.5) * (1.0 - smoothstep(0.05, 0.18, span));
		stone *= 1.0 + 0.17 * laid.x;
		vec3 grit = micro_detail(slab_uv * 10.0, dx * 10.0, dy * 10.0, -6.0 + (VERTEX.z + 8.0) * (8.0 / 7.0));
		relief += 0.75 * grit.xy;
		// Street dirt creeps in from the gutter and from the foot of the walls,
		// never in a ruled line, and cakes on the risers. A kerb is worn black
		// along both its arrises.
		float creep = slab ? 1.0 - smoothstep(0.0, 0.10 + 0.44 * grime, verge) : 0.0;
		float worn = slab ? 0.0 : edge_bevel_ao * (1.0 - smoothstep(0.0, 0.05, verge));
		stone *= (1.0 - 0.30 * creep) * (1.0 - worn) * (1.0 - 0.24 * soak - 0.09 * film);
		stone *= mix(slab ? 0.50 : 0.74, 1.0, v_top);
		if (limewash > 0.0) {
			// Every kerb was whitewashed for the First of May. What years of boots and slush have left of it is the one
			// pale line that runs down an unlit street.
			float flake = 0.62 * vnoise(v_xz * 2.6 + vec2(8.0, 21.0)) + 0.38 * vnoise(v_xz * 9.0 + vec2(3.0, 11.0));
			flake += 0.45 * (grain - 1.0) + 0.30 * (grime - 0.5);
			float wash = limewash * smoothstep(0.34, 0.60, flake) * (1.0 - worn);
			stone = mix(stone, vec3(OUTPUT_IS_SRGB ? 0.40 : 0.133) * vec3(0.96, 1.0, 1.0) * grain * mix(0.82, 1.0, v_top), wash);
		}
		// GLES3 decodes ALBEDO after fragment(); sRGB 0.48 = linear 0.196.
		ALBEDO = min(stone, vec3(OUTPUT_IS_SRGB ? 0.48 : 0.196));
		float dry = clamp(concrete_roughness + 0.055 * (grain - 1.0) - 0.045 * grime, 0.76, 0.90);
		// Never a mirror: a lamp draws a broken amber streak in the film, and at a
		// grazing angle the streak widens and fades instead of burning out white.
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		edge *= edge;
		gloss = wet_roughness - 0.06 + 0.12 * edge;
		ROUGHNESS = mix(mix(dry, 0.52, soak) + grit.z, gloss, film);
		SPECULAR = mix(mix(concrete_specular, 0.24 - 0.05 * edge, soak), 0.42 - 0.10 * edge, film) * mix(0.35, 1.0, face);
		// Grit bites close up and is averaged away before it can sparkle.
		float bite = mix(1.9, 0.30, smoothstep(0.008, 0.060, span)) * (1.0 - 0.45 * film);
		vec2 slope = (relief * bite + laid.yx * 0.055) * v_top;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, slope.y));
		lean = slope * 0.30;
		film = max(film, 0.22 * soak * face);
	} else if (district_road) {
		vec2 uv = v_xz * 0.42;
		// Cycle 53 Technique #2: Mobile-safe 4-step height parallax relief on High (Med/Low keep fast single tap).
		if (!mobile_fast && detail > 1.5) {
			vec3 eye_tan = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
			vec2 p_dir = eye_tan.xz / max(abs(eye_tan.y), 0.35);
			p_dir = clamp(p_dir, vec2(-1.4), vec2(1.4)) * 0.018;
			float h_cur = 1.0 - dot(textureLod(albedo_tex, uv, 0.0).rgb, vec3(0.333));
			vec2 step_uv = p_dir * 0.25;
			for (int k = 0; k < 3; k++) {
				uv -= step_uv * h_cur;
				h_cur = 1.0 - dot(textureLod(albedo_tex, uv, 0.0).rgb, vec3(0.333));
			}
		}
		vec2 macro = v_xz * world_puddle_scale;
		float broad = texture(puddle_mask_tex, macro * 0.43 + vec2(0.37, 0.19)).r;
		float field = 0.65 * texture(puddle_mask_tex, macro).r + 0.35 * broad;
		float coverage = field * (0.70 + 0.44 * max(wetness, rain_amount));
		// Under its lamps a street shows how wet it is: the same water, but the film between the pools carries light as well.
		float brim = road_powered ? 0.095 + 0.07 * rain_amount : 0.05 * rain_amount;
		vec3 aggregate = texture(albedo_tex, uv).rgb;
		if (detail > 1.5) {
			// A turned, larger cut of the same scan takes over across the broad
			// field: no 2.4 m square of the road comes round again.
			vec3 turned = texture(albedo_tex, vec2(uv.y, -uv.x) * 0.71 + vec2(0.31, 0.57)).rgb;
			aggregate = mix(aggregate, turned, smoothstep(0.36, 0.64, broad)) * mix(0.90, 1.06, broad);
		}
		float lum = dot(aggregate, vec3(0.2126, 0.7152, 0.0722));
		vec3 stone = clamp(mix(vec3(lum), aggregate, 0.35) * tint_color, vec3(0.06), vec3(0.42));
		// The pale stones of the scan stand proud: water leaves their crowns first and the tar between them last, so the shore of a
		// pool is drawn stone by stone. Far off a stone is smaller than a pixel, and the level alone decides.
		float span = max(fwidth(v_xz.x), fwidth(v_xz.y));
		float near = 1.0 - smoothstep(0.04, 0.20, span);
		// Proud of its own scan: what is a pale stone in asphalt is the plain face of a concrete slab. The last mip is that mean.
		float plain = dot(textureLod(albedo_tex, uv, 12.0).rgb, vec3(0.2126, 0.7152, 0.0722));
		float crown = smoothstep(plain - 0.15, plain + 0.15, lum);
		float sunk = (0.5 - crown) * near;
		float level = (coverage - 0.16 + brim) / 0.38;
		float water = smoothstep(0.32, 0.64, (coverage - 0.46 + brim) / 0.22 + 0.36 * sunk) * v_top;
		float dampness = smoothstep(0.24, 0.60, level + 0.44 * sunk) * (1.0 - 0.80 * crown * near * (1.0 - smoothstep(0.62, 1.05, level))) * v_top;
		dampness = max(dampness, water);
		// Water in the pores lets the light in and not out again. These are encoded values: a third off here is over half off the light.
		ALBEDO = stone * (1.0 - 0.35 * dampness - 0.20 * water);
		sunken = 1.0 - 0.25 * dampness - 0.45 * water;
		// Three surfaces with no haze between them: the dry crown, the film in the tar and the mirror of a pool.
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rough = clamp(dry_roughness_floor + 0.08 + 0.34 * (0.27 - lum), 0.78, 0.92);
		float film_rough = mix(0.38, clamp(0.28 + 0.10 * crown + 0.05 * edge, 0.24, 0.38), near);
		float wet_rough = clamp(0.70 * puddle_roughness - 0.05 * edge * edge, 0.07, 0.16);
		ROUGHNESS = mix(mix(rough, film_rough, dampness), wet_rough, water);
		// Under lit lamps the streaks below already draw every lamp: the engine's own lobe at the feet only has to carry the torch.
		float lobe = road_powered ? near : 0.0;
		SPECULAR = mix(mix(0.18, mix(0.32, 0.22, lobe), dampness), mix(0.38, 0.20, lobe), water);
		vec3 bump = texture(normal_tex, uv).rgb;
		// Grit stands in the tar between the stones of the scan, and drowns with them. The distance is stretched: whole to 8 m, gone at 15.
		vec2 fine_uv = v_xz * 5.0;
		vec3 grit = micro_detail(fine_uv, dFdx(fine_uv), dFdy(fine_uv), -6.0 + (VERTEX.z + 8.0) * (8.0 / 7.0)) * (1.0 - 0.45 * dampness - 0.50 * water);
		bump.xy = clamp(bump.xy + 0.70 * grit.xy, vec2(0.0), vec2(1.0));
		ROUGHNESS += grit.z;
		NORMAL_MAP = bump;
		// A grazing footprint averages aggregate peaks that the normal map can
		// no longer resolve. Widen the highlight rather than bleaching the road.
		NORMAL_MAP_DEPTH = normal_strength * (1.0 - 0.42 * dampness - 0.45 * water) * mix(0.36, 1.0, near);
		float crest = 0.0;
		if (!mobile_fast && rain_amount > 0.05 && water > 0.001) {
			NORMAL = film_normal(NORMAL, v_xz, water, span, TIME, mat3(VIEW_MATRIX), crest);
		}
		// At the feet a lamp catches the wet crowns and dies in the tar and the cracks; only standing water holds it whole. Further
		// off the eye averages the stones, and the plain lobe is right.
		film = max(1.45 * water, 0.62 * dampness) * mix(1.0, mix(mix(0.20, 0.58, crown), mix(0.60, 1.0, crown), water), near);
		// Rings and wind tip the water to and fro, and the eye adds it up: the streak of a lamp is wider than the mirror is rough.
		gloss = mix(0.37, wet_rough + 0.08 + 0.05 * rain_amount, water);
		// The wide lobe of a film takes in the black of the street with the sky; only a pool mirrors the sky alone.
		sheen = mix(1.0, mix(0.30, 1.0, water), dampness);
		draw = 1.0 + 0.9 * (1.0 - smoothstep(0.04, 0.45, span));
		lean = ((bump.rg * 2.0 - 1.0) * mix(0.66, 0.26, water) + vec2(broad - field, field - broad) * 0.05) * near;
	} else if (paint > 0.5) {
		// Worn road paint: tyres have taken it off the crown of every stone, down to the asphalt.
		float chip = vnoise(v_xz * 6.3 + vec2(2.0, 5.0));
		float age = vnoise(v_xz * 0.8 + vec2(9.0, 1.0));
		ALBEDO = tint * mix(0.52, 1.0, smoothstep(0.34, 0.66, chip + 0.60 * (age - 0.5)));
		ROUGHNESS = 0.58;
		SPECULAR = 0.28;
	} else {
		// A yard: trodden loam under last year's leaves, barer in patches wider than a room, and soft where the rain stands.
		vec2 uv = v_xz * 0.30;
		float stretch = vnoise(v_xz * 0.085 + vec2(31.4, 14.2));
		float tread = vnoise(v_xz * 0.47 + vec2(7.1, 22.8));
		float bog = smoothstep(0.50, 0.74, 0.62 * (1.0 - stretch) + 0.38 * tread);
		vec3 litter = texture(tex, uv).rgb;
		vec3 sod = litter * mix(tint, tint_b, smoothstep(0.42, 0.62, stretch)) * (0.80 + 0.40 * tread) * (1.0 - 0.30 * bog);
		// The eye keeps little of the green of grass at night: under the blue of the sky a full green turns to teal.
		ALBEDO = mix(vec3(dot(sod, vec3(0.32, 0.56, 0.12))), sod, 0.62);
		float span = max(fwidth(v_xz.x), fwidth(v_xz.y));
		NORMAL_MAP = texture(normal_tex, uv).rgb;
		NORMAL_MAP_DEPTH = 0.95 * (1.0 - smoothstep(0.03, 0.14, span)) * (1.0 - 0.5 * bog);
		ROUGHNESS = mix(0.92, 0.46, bog);
		SPECULAR = mix(0.12, 0.36, bog);
	}

	if (lamp_light.r > 0.0) {
		vec2 spill = texture(lamp_map, (v_world.xz - lamp_rect.xy) * lamp_rect.zw).ra;  // the heat of the arc, the light it lays
		// A lamp that has just struck throws its first red light wide; as it heats the pool draws together.
		float pool = spill.y * mix(1.0, spill.y, spill.x);
		// Sodium light reddens as it thins: an amber heart, an ochre penumbra. Added to the ambient term, which the
		// renderer multiplies by the albedo: the stone shows in the pool, and nothing veils it.
		vec3 lit = lamp_light * pool * mix(vec3(0.92, 0.72, 0.48), vec3(1.0), smoothstep(0.03, 0.42, pool)) * mix(vec3(1.70, 0.46, 0.21), vec3(1.0), spill.x);
		IRRADIANCE = vec4(lit * (20.0 * mix(0.55, 1.0, v_top) * sunken), 0.05);
		vec3 eye = mat3(INV_VIEW_MATRIX) * VIEW;
		vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL + vec3(lean.x, 0.0, lean.y));
		float climb = 1.0 - clamp(0.7 * reflect(-eye, n).y, 0.0, 1.0);
		RADIANCE = vec4(mix(sky_high, sky_low, climb * climb * climb) * mix(sheen, 1.0, climb * climb), 1.0);
		if (lamp_count > 0 && film > 0.02) {
			float streak = film * lamp_streaks(v_world, n, eye, gloss, draw);
			// Rolls off well under white, so the amber keeps its hue at the exposure of the lit street.
			streak = streak / (1.0 + streak * 6.5);
			vec3 amber = lamp_light * mix(vec3(0.94, 0.80, 0.62), vec3(1.0, 0.95, 0.95), smoothstep(0.02, 0.13, streak)) * streak;
			EMISSION = OUTPUT_IS_SRGB ? pow(amber, vec3(0.4545)) : amber;
		}
	}
}
