shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

global uniform bool mobile_fast;

// One skin for every sculpted creature. The mesh carries pigment and deep occlusion per vertex; one small map carries
// grime, seams and cracks in its luma (the only channel a lossy picture keeps sharp) and the broad relief and the damp in
// its chroma, three reads in all. Nothing here gives off light by itself except the embers, and the rig holds those at
// zero while the district is dark.
uniform sampler2D relief : filter_linear_mipmap, repeat_disable;
uniform float relief_span = 4.0;
uniform float bump = 1.0;
uniform float pigment = 1.0;
// Sodium lamps and the torch are both warm; without this every grey hide comes out brown.
uniform vec3 balance = vec3(0.86, 0.97, 1.15);
// How much of the hue survives the night, and how hard pale parts are held back so that no lamp can bleach them.
uniform float chroma = 0.62;
uniform float knee = 2.2;
// Shifts the line between clean hide and caked dirt: below zero the creature is cleaner.
uniform float grime = 0.0;
// What the caked dirt leaves of the tone under it. Too little on a broad body, and the patches look like camouflage.
uniform float caked = 0.62;
uniform float damp = 1.0;
uniform float gloss = 0.5;
uniform float ember = 0.0;
uniform float moon = 0.0;
uniform float warn : hint_range(0.0, 1.0) = 0.0;
uniform float wound : hint_range(0.0, 1.0) = 0.0;
uniform vec3 wound_at = vec3(0.0, 1.0, 0.0);
uniform float flutter = 0.018;
// The torch dies with the square of the distance, and past a few metres skin, bone and cloth would all sink into one black shape.
// The hide gives some of it back out there. It gives off nothing itself: without a light it stays as black as before.
uniform float carry = 0.27;
// How much more of the moonlit edge and of the wet a small or a black body needs to be made out down the street. It scales `moon`, so it
// goes out with it.
uniform float reach = 1.0;
// The broad wet side a black body turns to the light at spotting range. It scales `moon` too.
uniform float sheen = 0.0;
// How far the relief melts into one smooth wet skin at spotting range. There a scar is smaller than a pixel: left in, a black hide turns to gravel.
// Past a half the pigment evens out as well and the outline softens, which only a body that is meant to be a black mass can afford.
uniform float sleek : hint_range(0.0, 1.0) = 0.45;
// What lies under the skin and what runs over it, all of it pigment and polish: veins under a pale hide, the drawn fibre of bare muscle,
// the dead blue and the bruised red a corpse takes in patches, and dark ichor that has run down from the mouth and the hands.
uniform float veins : hint_range(0.0, 1.0) = 0.5;
uniform float sinew : hint_range(0.0, 1.0) = 0.3;
uniform float bruise : hint_range(0.0, 1.0) = 0.5;
uniform float ichor : hint_range(0.0, 1.0) = 0.4;
// The lamps that are no light of the engine (scripts/world/lamp_ground.gd): what walks through a pool of light stands in it.
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);
// A creature baked from a full sculpt (tools/blender/build_starukha_monster.py) brings its own colour, normal and occlusion-roughness maps in
// place of the vertex pigment and the relief: three reads as well, and every reaction below stays the same.
uniform bool baked = false;
uniform sampler2D skin_albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D skin_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D skin_orm : filter_linear_mipmap, repeat_disable;
#include "res://assets/shaders/micro_detail.gdshaderinc"
uniform float detail_tile = 14.0;
uniform float detail_depth = 0.55;

const float GRIT_M = 0.0022;
// Depth of a black seam in texels of the map.
const float CUT = 0.55;

varying vec3 skin_tint;
varying vec3 rest;
varying vec3 street;
varying vec2 broad;

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float grain(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash31(i), hash31(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash31(i + vec3(0.0, 1.0, 0.0)), hash31(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(hash31(i + vec3(0.0, 0.0, 1.0)), hash31(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash31(i + vec3(0.0, 1.0, 1.0)), hash31(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}

void vertex() {
	rest = CUSTOM0.xyz;
	// The pigment is stored as sRGB bytes; a squared curve is close enough and free.
	float away = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float give = 1.0 + carry * clamp(away - 2.6, 0.0, 11.0);
	skin_tint = COLOR.rgb * COLOR.rgb * (pigment * give);
	float light = luma(skin_tint);
	// What melts far off keeps one tone: single pale rags and scabs would sparkle there.
	float even = max(2.0 * sleek - 1.0, 0.0) * smoothstep(6.0, 12.0, away);
	skin_tint = mix(vec3(light), skin_tint, chroma) * balance * ((1.0 - 0.45 * even) / (1.0 + (knee + 16.0 * even) * light));
	// Black cloth and burnt crust would swallow every light past a few metres. Nothing wet is that black: far off they keep a dull floor.
	skin_tint += vec3(0.0260, 0.0285, 0.0320) * smoothstep(3.0, 7.0, away);
	if (baked) {
		skin_tint = balance * (pigment * give);
	}
	street = vec3(0.0);
	if (lamp_light.r > 0.0) {
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 spill = textureLod(lamp_map, (at.xz - lamp_rect.xy) * lamp_rect.zw, 0.0).ra;
		// A body stands taller than the ground and takes the light of the next lamps too: far off it fades slower than the pool.
		float pool = spill.y * mix(spill.y, 1.0, 0.6 * smoothstep(3.0, 8.0, away));
		street = lamp_light * pool * mix(vec3(0.92, 0.72, 0.48), vec3(1.0), smoothstep(0.03, 0.42, pool)) * mix(vec3(1.35, 0.40, 0.20), vec3(1.0), spill.x);
		// Pure sodium on a pale hide is orange clay; a part of its hue is enough to say where the light comes from.
		// And a lamp stands over the body, not in the player's hand: what the hide gives back to the torch is not owed to it.
		street = mix(vec3(luma(street)), street, 0.35 - 0.20 * even) * (min(1.0, 2.0 / give) * (1.0 - 0.65 * even));
	}
	// Broad as a hand: x is where the blood has sunk or pooled, y where the ichor ran. Slow enough for the vertices to carry.
	broad = vec2(grain(rest * 5.5 + 11.0), grain(rest * 4.6 + 19.0));
	float loose = UV2.x;
	if (loose > 0.01) {
		float t = TIME * 2.3 + rest.x * 5.0 + rest.y * 3.0;
		VERTEX.xz += loose * flutter * vec2(sin(t) + 0.4 * sin(t * 2.7), cos(t * 0.83 + 1.3));
	}
}

void fragment() {
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	// Relief finer than a pixel must melt into its own average, or every pixel picks a crack or a crest by chance and the
	// body turns to gravel. Depth has a say too: past some seven metres nobody makes out a scar, however sharp the screen.
	vec2 size = vec2(textureSize(relief, 0));
	float spread = sqrt(length(ux) * length(uy)) * size.x;
	float blur = smoothstep(1.8, 3.8, max(spread, -0.5 * VERTEX.z));
	float soft = 0.4 * blur;
	float melt = sleek * smoothstep(6.0, 12.0, -VERTEX.z);
	float mass = melt * max(2.0 * sleek - 1.0, 0.0);
	float bias = mix(-0.8, 0.4, blur) + 1.6 * melt;
	float stride = 1.0 + 1.5 * blur;
	vec2 texel = stride / size;
	vec2 slope;
	float dirt = 0.0;
	float swell = 0.0;
	float high = 0.5;
	float wet = 0.0;
	vec3 map = vec3(1.0, 0.9, 0.0);
	if (baked) {
		vec2 lean = texture(skin_normal, UV).rg * 2.0 - 1.0;
		slope = vec2(-lean.x, lean.y) * bump / sqrt(max(1.0 - dot(lean, lean), 0.06));
		slope /= max(1.0, length(slope) / 1.2);
		map = texture(skin_orm, UV).rgb;
	} else {
		vec3 c = texture(relief, UV, bias).rgb;
		vec3 cx = texture(relief, UV + vec2(texel.x, 0.0), bias).rgb;
		vec3 cy = texture(relief, UV + vec2(0.0, texel.y), bias).rgb;
		float y = luma(c);
		dirt = clamp((y - 0.5) * 6.0, -1.0, 1.0);
		swell = (c.b - y) * 3.0;
		high = clamp(0.5 + 0.5 * swell, 0.0, 1.0);
		wet = clamp((c.r - y) * 2.85 + 0.5, 0.0, 1.0);
		vec2 lx = vec2(luma(cx), luma(cy));
		slope = ((vec2(cx.b, cy.b) - lx) * 3.0 - vec2(swell)) * relief_span + (lx - vec2(y)) * 6.0 * CUT;
		slope *= bump * (1.0 - 0.5 * blur) * (1.0 - 0.9 * melt) / stride;
	}
	vec3 weave = micro_detail(UV * detail_tile, ux * detail_tile, uy * detail_tile, -6.0 + (VERTEX.z + 8.0) * (8.0 / 7.0));
	slope += vec2(-weave.x, weave.y) * detail_depth;

	vec3 n = normalize(NORMAL);
	vec3 px = dFdx(VERTEX);
	vec3 py = dFdy(VERTEX);
	vec3 a = cross(py, n);
	vec3 b = cross(n, px);
	float side = sign(dot(px, a));
	vec3 t = a * ux.x + b * uy.x;
	vec3 s = a * ux.y + b * uy.y;
	float inv = side * inversesqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
	// Pores and grit finer than the map, only where the camera is close enough to see them.
	float fine = 0.5;
	vec3 grit = vec3(0.0);
	float pore = mobile_fast ? 0.0 : 1.0 - smoothstep(3.2, 5.5, -VERTEX.z);
	if (pore > 0.0) {
		// Bare muscle is drawn along the limb: the coarser half of the grit stretches into fibres there.
		float fibre = grain(rest * mix(vec3(78.0), vec3(118.0, 13.0, 118.0), sinew));
		fine = mix(0.5, grain(rest * 210.0) * (0.5 - 0.2 * sinew) + fibre * (0.5 + 0.2 * sinew), pore);
		grit = (a * dFdx(fine) + b * dFdy(fine)) * (side * GRIT_M / max(abs(dot(px, a)), 1e-9));
		grit *= min(1.0, 0.9 / max(length(grit), 1e-4));
	}
	n = normalize(n - (t * slope.x + s * slope.y) * inv - grit);
	if (baked) {
		// What the eye can see the torch beside it can reach: no thread of a fold turns right away from both, or grazing cloth is soot.
		vec3 eye = normalize(VIEW);
		n = normalize(n + eye * max(0.0, 0.42 - dot(n, eye)));
	}
	// Every rag of a black mass has a side of its own, and at spotting range each of them is one pixel of light or of dark. There the light
	// goes by the hull round all of them.
	vec3 smooth_n = normalize(NORMAL);
	if (mass > 0.0) {
		vec3 hull = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(rest.x, 0.30 * (rest.y - 0.9), rest.z, 0.0)).xyz);
		hull = normalize(vec3(hull.xy, abs(hull.z) + 0.15));
		smooth_n = normalize(mix(smooth_n, hull, 0.85 * mass));
		n = normalize(mix(n, hull, 0.85 * mass));
	}
	float open = baked ? map.r : COLOR.a;
	float pit = mix(smoothstep(-0.95 - soft, -0.15 + soft, dirt + 0.5 * swell), 0.82, 0.85 * melt);
	// P1-04.07: Softer transitions & restrained contrast prevent gravel/debris speckle on cloth and flesh.
	float worn = mix(smoothstep(-0.55 - soft, 0.22 + soft, dirt - grime + 0.28 * (fine - 0.5)), 0.76, 0.85 * melt);
	vec3 tone = skin_tint * mix(caked, 1.16 + 0.45 * max(dirt, 0.0), worn) * mix(0.56, 1.12, pit) * mix(0.86, 1.12, fine);
	float soak = smoothstep(0.47 - 0.25 * soft, 0.68 + 0.25 * soft, wet * damp + 0.34 * (fine - 0.5) + 0.12 * (0.5 - high));
	soak = mix(soak, 0.62, 0.9 * mass);
	// Here the blood has sunk and left the skin the blue of lead, there it has pooled under it.
	float flesh = worn * open;
	tone = mix(tone, vec3(luma(tone)) * mix(vec3(1.22, 0.62, 0.58), vec3(0.86, 1.02, 1.16), smoothstep(0.34, 0.62, broad.x)), bruise * flesh * (0.72 - 0.4 * mass));
	if (pore * veins > 0.0) {
		// A vein is where a slow noise crosses its own middle. A second, quicker noise bends it and lets it sink under the skin and come
		// up again, or every line would close into a ring.
		vec3 bed = rest * vec3(38.0, 21.0, 38.0);
		float quick = grain(bed * 2.7 + 5.0);
		float line = abs(grain(bed) + 0.34 * (quick - 0.5) - 0.5);
		float vein = (1.0 - smoothstep(0.0, 0.060, line)) * smoothstep(0.34, 0.66, broad.y + 0.5 * (quick - 0.5)) * veins * flesh * pore;
		tone *= mix(vec3(1.0), vec3(0.42, 0.40, 0.50), vein);
	}
	// It ran down, so it lies in long drips, and only where the body bled.
	if (!mobile_fast && ichor > 0.0 && blur < 1.0) {
		float drip = grain(vec3(rest.x * 74.0, rest.y * 5.0, rest.z * 74.0) + 7.0) + 0.16 * (fine - 0.5);
		float run = smoothstep(0.66, 0.82, drip) * smoothstep(0.72 - 0.40 * ichor, 0.86 - 0.30 * ichor, broad.y) * (1.0 - blur) * (1.0 - mass);
		tone = mix(tone, vec3(0.020, 0.0045, 0.0035), 0.88 * run);
		soak = max(soak, run);
	}
	tone *= mix(1.0, 0.58, soak);
	if (baked) {
		tone = texture(skin_albedo, UV).rgb;
		float pale = smoothstep(0.018, 0.034, luma(tone));
		// The same night as for the others: hue sinks, and past a few metres nothing wet is quite black.
		// The pale parts are held back by the same knee, or a face an arm away burns out in the torch.
		tone = mix(vec3(luma(tone)), tone, chroma) * skin_tint / (1.0 + knee * luma(tone) * skin_tint) + vec3(0.0260, 0.0285, 0.0320) * smoothstep(3.0, 7.0, -VERTEX.z);
		// Bare skin by its polish; where wool turns into mud the polish passes the same value, but never as pale.
		worn = smoothstep(0.38, 0.45, map.g) * smoothstep(0.72, 0.62, map.g) * pale;
		soak = smoothstep(0.42, 0.24, map.g);
	}
	// The attack warning: blood comes up under the hide, most of it in the low places, and the cords that draw the blow stand out of it, pale and
	// running wet. All of it is pigment and polish: no light, no warning.
	float cord = warn * smoothstep(0.50, 0.80, high) * smoothstep(0.25, 0.70, open);
	// Clothes have no blood to show: on a dressed body only the bare skin flushes.
	float flush = baked ? 0.26 * worn : mix(0.56, 0.20, worn);
	tone = mix(tone, vec3(dot(tone, vec3(0.35, 0.45, 0.20))) * vec3(1.55, 0.46, 0.32), warn * flush);
	tone *= 1.0 + 0.85 * cord - 0.30 * warn * (1.0 - high);
	soak = max(soak, 0.85 * cord);
	float hit = wound * (1.0 - smoothstep(0.05, 0.42, distance(rest, wound_at) + 0.16 * fine));
	tone = mix(tone, vec3(0.030, 0.0035, 0.0025), hit * 0.85);
	soak = max(soak, hit);
	ALBEDO = tone;
	ROUGHNESS = clamp(mix(mix(0.95, 0.86, open), mix(0.56, 0.36, high), soak) + 0.08 * (fine - 0.5) + 0.24 * blur * soak, 0.32, 1.0);
	if (baked) {
		// Mud on a hem is damp, not varnished: under 0.44 every crumb of it throws the torch back as a white speck.
		ROUGHNESS = clamp(mix(map.g, 0.36, hit), 0.44, 1.0);
	}
	ROUGHNESS = clamp(ROUGHNESS + weave.z, 0.08, 1.0);
	SPECULAR = mix(baked ? 0.07 : 0.16, baked ? 0.5 * gloss : gloss, soak);
	METALLIC = 0.0;
	// Past arm's length the hollows let go of half their depth, or a body at fighting range is a hole cut in the street.
	float off = smoothstep(3.0, 8.0, -VERTEX.z);
	AO = mix(open * mix(open, 1.0, 0.7 * off), 0.30 + 0.15 * open, mass) * mix(0.55, 1.0, pit);
	AO_LIGHT_AFFECT = 0.62;
	NORMAL = n;
	vec3 zenith = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	if (lamp_light.r > 0.0) {
		// It comes from overhead: the crown and the shoulders catch it, the belly does not. Farther off the pools down the
		// street and the lit stone reach the chest and the thighs as well.
		float above = dot(n, zenith);
		float catch_l = mix(0.20 + 0.80 * smoothstep(-0.45, 0.85, above), 0.70 + 0.90 * smoothstep(-0.80, 0.70, above), off);
		IRRADIANCE = vec4(street * (20.0 * catch_l), 0.05);
	}
	vec3 glow = vec3(0.0);
	if (ember > 0.0) {
		// Heat sits at the bottom of the cracks and breathes; the crust round it stays black.
		float crack = 1.0 - smoothstep(-0.99, -0.80 + 0.8 * soft, dirt);
		float breath = 0.62 + 0.38 * sin(TIME * 1.7 + rest.y * 5.0 + 3.0 * (mobile_fast ? broad.x : grain(rest * 6.0)));
		glow += vec3(1.0, 0.24, 0.05) * (crack * breath * ember * smoothstep(0.40, 0.66, mobile_fast ? broad.y : grain(rest * 6.0 + 3.0)));
	}
	if (moon > 0.0) {
		// Cold light from behind draws the edge of a body, the wet and upturned parts most. Far off, where the hide itself
		// sinks into the night, that line is all there is to know a creature by, so there it holds.
		vec3 form = normalize(mix(n, smooth_n, off));
		float face = dot(form, normalize(VIEW));
		float edge = 1.0 - clamp(face, 0.0, 1.0);
		// On anything round the square of `face` grows evenly from the outline inwards, so over its own step it counts pixels.
		float graze = face * abs(face);
		float pace = max(fwidth(graze), 1e-4);
		// What is no wider than the line itself, a claw or a rag, takes its average: it would only break into dots.
		float line = mix((1.0 - smoothstep(0.7, 2.2 + 0.9 * melt, graze / pace)) * smoothstep(0.20, 0.55, edge), 0.35, smoothstep(0.5, 1.2, pace)) * mix(smoothstep(0.05, 0.50, open), 0.85, 0.7 * melt);
		// A line one pixel wide crawls along rags. A body that melts wears a soft rim instead, as wide as its own curve.
		line = mix(line, 1.45 * smoothstep(0.35, 0.95, edge), mass);
		float up = dot(form, zenith);
		float spot = smoothstep(5.0, 13.0, -VERTEX.z);
		float close = edge * edge * edge * open * 0.45 * (0.35 + 0.65 * soak) * (0.35 + 0.65 * smoothstep(-0.35, 0.6, up));
		line *= (0.20 + 0.32 * smoothstep(-0.25, 0.75, up)) * mix(1.2, 2.6 * reach, spot) * (1.0 + 0.8 * warn);
		glow += mix(vec3(0.20, 0.30, 0.44) * close, vec3(0.25, 0.31, 0.39) * line, smoothstep(4.0, 9.0, -VERTEX.z)) * moon;
		// Burnt crust and black cloth give the torch so little back that the line would hang on a hole. One side of the smooth form takes a
		// cold sheen, the other stays black: that is a volume, and it holds still where single wet crests would only sparkle.
		// Under the street lamps a black body is a clear cut-out already, and most of the sheen would only pale it.
		float side = clamp(dot(form, vec3(-0.48, 0.60, 0.64)), 0.0, 1.0);
		glow += vec3(0.27, 0.32, 0.38) * (sheen * spot * moon * side * side * mix(0.35 + 0.65 * open, 0.75 * side * side * side, mass) * (lamp_light.r > 0.0 ? 0.3 : 1.0));
		// A body about to strike is slick with it: the side turned to the light answers dull red. It hangs on `moon` like the rest.
		glow += vec3(0.135, 0.066, 0.052) * (warn * moon * side * (0.25 + 0.75 * side) * open * mix(1.0, 0.45 * reach, spot));
		// The wet mirrors the pale cloud overhead: broken points of light on the crests that part damp hide from dry cloth, where the
		// blurred relief alone would leave one flat tone. A fight needs them most; at spotting range the outline does the work.
		if (off > 0.0) {
			vec3 crest = normalize(form + 1.7 * (1.0 - melt) * (n - smooth_n));
			float cloud = smoothstep(0.10, 0.85, dot(reflect(-normalize(VIEW), crest), zenith));
			float glint = cloud * cloud * (0.12 + 0.88 * soak) * (0.30 + 0.70 * edge) * mix(0.35, 1.0, high) * open;
			glow += vec3(0.27, 0.32, 0.38) * (glint * off * mix(3.2, 0.9 * reach, spot) * moon);
		}
	}
	// Technique #8: Mobile-safe backlit wrap-SSS strictly gated to 0.0 in blackout (VIS-P1-04).
	if (!mobile_fast && (lamp_light.r > 0.0 || moon > 0.0)) {
		float sss_edge = 0.35 + 0.65 * (1.0 - clamp(dot(n, normalize(VIEW)), 0.0, 1.0));
		float sss_mask = (1.0 - mass) * open * (0.40 + 0.60 * worn) * sss_edge;
		BACKLIGHT = vec3(0.58, 0.14, 0.09) * (sss_mask * (baked ? worn : 1.0));
	} else {
		BACKLIGHT = vec3(0.0);
	}
	EMISSION = glow;
}
