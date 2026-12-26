// The player's gloves and jacket sleeves. Both hands of a weapon are one draw: UV2.y marks the supporting hand, and `support`
// carries it with the slide handle and through a reload. The relief is packed like the one of monster_sculpt.gdshader: seams,
// creases and grime in its luma, the broad height and the damp in its chroma. UV2.x is 1 on the jacket and 0 on the glove.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/viewmodel_fill.gdshaderinc"

uniform sampler2D relief : filter_linear_mipmap, repeat_disable;
uniform float relief_span = 4.0;
uniform float bump = 1.0;
uniform float pigment = 4.4;
// Cloth this dark sits in the toe of the film curve: the close bounce is lifted, and a real lamp overhead never bleaches a sleeve.
uniform float lift = 2.7;
// The night over the street is blue and so is most of the close bounce; without this grey cloth comes out teal.
uniform vec3 balance = vec3(1.085, 1.00, 0.90);
// The film curve deepens every hue: this little is left of it, or brown leather reads as bare skin.
uniform float chroma = 0.42;
uniform mat4 support = mat4(1.0);
// Past the wrist the supporting arm follows this one: it swings to the elbow of the player, who stands still while the gun moves.
uniform mat4 forearm = mat4(1.0);
// The wrist of the trigger hand and of the supporting one, and the way each sleeve was sculpted to run from it.
uniform vec3 wrist[2];
uniform vec3 bone[2];
// The thumb on the switch of the torch: where its tip rests, and how far it has moved from there.
uniform vec3 thumb = vec3(9.0);
uniform vec3 press = vec3(0.0);

// Depth of a seam in texels of the map, and of the weave the map is too coarse for in metres.
const float CUT = 0.60;
const float WEAVE_M = 0.00034;
// The key of held_bounce.
const vec3 HELD_KEY = vec3(-0.462, 0.770, 0.440);

varying vec3 cloth_tint;
varying vec3 rest;
varying float jacket;
// Metres up the sleeve from the wrist.
varying float sleeve;
varying vec3 up_arm;
// The place round the sleeve, across its bone.
varying vec2 girth;
// 1 on a supporting hand that is off the gun.
varying float loosed;

void vertex() {
	rest = CUSTOM0.xyz;
	jacket = UV2.x;
	// The pigment is stored as sRGB bytes; a squared curve is close enough and free.
	cloth_tint = COLOR.rgb * COLOR.rgb * pigment;
	cloth_tint = mix(vec3(dot(cloth_tint, vec3(0.30, 0.59, 0.11))), cloth_tint, chroma) * balance * mix(0.92, 0.80, jacket);
	VERTEX += press * (1.0 - smoothstep(0.010, 0.052, distance(rest, thumb)));
	int arm = UV2.y > 0.5 ? 1 : 0;
	loosed = 0.0;
	sleeve = dot(VERTEX - wrist[arm], bone[arm]);
	up_arm = bone[arm];
	// A cuff is gathered at the wrist and the sleeve fills out toward the elbow: a tube of one width reads as a post.
	vec3 core = wrist[arm] + bone[arm] * sleeve;
	vec3 across = normalize(cross(bone[arm], vec3(1.0, 0.0, 0.0)));
	girth = vec2(dot(VERTEX - core, across), dot(VERTEX - core, cross(bone[arm], across)));
	VERTEX = mix(core, VERTEX, mix(1.0, mix(1.0, 0.80, smoothstep(0.02, 0.08, sleeve)) * mix(1.0, 1.12, smoothstep(0.06, 0.40, sleeve)), jacket));
	// Its far end stays below the picture wherever the gun is held.
	VERTEX += bone[arm] * (1.20 * max(sleeve - 0.08, 0.0) * jacket);
	if (arm == 1) {
		mat4 carry = support + (forearm - support) * smoothstep(-0.01, 0.07, sleeve);
		// The gun shades the palm that holds it. In a reload the hand is far from it and the palm lies open to the light.
		loosed = smoothstep(0.09, 0.17, distance((support * vec4(wrist[1], 1.0)).xyz, wrist[1])) * (1.0 - jacket);
		COLOR.a = max(COLOR.a, 0.85 * loosed);
		VERTEX = (carry * vec4(VERTEX, 1.0)).xyz;
		NORMAL = mat3(carry) * NORMAL;
		up_arm = mat3(carry) * up_arm;
	}
	up_arm = (MODELVIEW_MATRIX * vec4(up_arm, 0.0)).xyz;
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

float grain(vec3 p) {
	return 0.5 * held_noise(p.xy + p.zz * 0.71) + 0.5 * held_noise(p.yz * 1.13 + p.xx * 0.83 + 9.0);
}

void fragment() {
	vec2 size = vec2(textureSize(relief, 0));
	vec3 c = texture(relief, UV, -0.6).rgb;
	float y = luma(c);
	float dirt = clamp((y - 0.5) * 6.0, -1.0, 1.0);
	float swell = (c.b - y) * 3.0;
	float wet = clamp((c.r - y) * 2.85 + 0.5, 0.0, 1.0);
	vec2 texel = 1.0 / size;
	vec3 cx = texture(relief, UV + vec2(texel.x, 0.0), -0.6).rgb;
	vec3 cy = texture(relief, UV + vec2(0.0, texel.y), -0.6).rgb;
	vec2 lx = vec2(luma(cx), luma(cy));
	vec2 slope = ((vec2(cx.b, cy.b) - lx) * 3.0 - vec2(swell)) * relief_span + (lx - vec2(y)) * 6.0 * CUT;
	slope *= bump;
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	vec3 form = normalize(NORMAL);
	vec3 n = form;
	vec3 px = dFdx(VERTEX);
	vec3 py = dFdy(VERTEX);
	vec3 a = cross(py, n);
	vec3 b = cross(n, px);
	float side = sign(dot(px, a));
	vec3 t = a * ux.x + b * uy.x;
	vec3 s = a * ux.y + b * uy.y;
	float inv = side * inversesqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
	// Leather grain on the glove, a coarser waxed weave on the jacket: fibres that break up every highlight.
	float fine = grain(rest * mix(620.0, 430.0, jacket));
	float broad = grain(rest * 74.0);
	vec3 grit = (a * dFdx(fine) + b * dFdy(fine)) * (side * WEAVE_M / max(abs(dot(px, a)), 1e-9));
	grit *= min(1.0, 0.55 / max(length(grit), 1e-4));
	n = normalize(n - (t * slope.x + s * slope.y) * inv - grit);
	// A heavy canvas jacket, matte and worn: it gathers over the cuff, then hangs in a few slack folds that lean across the arm and
	// lose themselves. Everything is a height field, so no fold closes a ring and nothing repeats round the sleeve.
	float hollow = 1.0;
	if (jacket > 0.5) {
		vec2 round_arm = normalize(girth + vec2(1e-5));
		float wander = held_noise(rest.xy * 23.0 + rest.zz * 15.0);
		float slack = held_noise(round_arm * 1.25 + sleeve * vec2(17.0, -11.0) + 4.0);
		float drape = held_noise(round_arm * 2.1 + sleeve * vec2(-31.0, 38.0) + 11.0);
		// A crease is the sharp bottom between two soft rolls.
		float crumple = abs(held_noise(round_arm * 1.7 + sleeve * vec2(46.0, 29.0) + 27.0) * 2.0 - 1.0);
		float worked = smoothstep(0.30, 0.70, held_noise(round_arm * 1.4 + sleeve * 13.0 + 51.0));
		float cuff = smoothstep(0.012, 0.040, sleeve) * (1.0 - smoothstep(0.055, 0.130, sleeve));
		float pleat = 0.5 + 0.5 * sin(sleeve * 170.0 + 6.0 * wander + 3.0 * round_arm.x);
		float slung = smoothstep(0.015, 0.070, sleeve);
		float cloth = (slack * 0.0090 + drape * 0.0046 + sqrt(crumple + 0.02) * 0.0052 * worked) * slung + pleat * wander * 0.0022 * cuff;
		vec3 fall = (a * dFdx(cloth) + b * dFdy(cloth)) * (side / max(abs(dot(px, a)), 1e-9));
		n = normalize(n - fall * min(1.0, 0.60 / max(length(fall), 1e-4)));
		hollow = 1.0 - 0.22 * smoothstep(0.62, 0.20, 0.55 * slack + 0.45 * drape) - 0.16 * cuff * smoothstep(0.45, 0.05, pleat);
		hollow *= 1.0 - 0.42 * worked * slung * (1.0 - smoothstep(0.0, 0.22, crumple));
	}
	NORMAL = n;

	float open = COLOR.a;
	// The hand round the torch lies open to the eye between the thumb and the palm, too: shaded leather is seen there, not a hole.
	float cup = step(thumb.x, 5.0) * (1.0 - jacket);
	float bare = max(loosed, 0.8 * cup);
	float pit = max(smoothstep(-0.95, -0.10, dirt + 0.4 * swell), 0.55 * bare);
	// Handling scuffs the glove pale on its knuckles and pads and leaves the dirt in its seams.
	float scuffed = smoothstep(0.30, 0.95, dirt + 0.5 * (broad - 0.5) + 0.35 * (fine - 0.5));
	vec3 base = cloth_tint * mix(mix(0.36, 0.60, jacket), 1.18, pit) * mix(0.80, 1.18, broad) * mix(0.84, 1.14, fine);
	// Charcoal canvas with a breath of olive, worn unevenly: grey rubs through on the rolls and never in a line.
	base = mix(base, vec3(luma(base)) * vec3(0.76, 0.75, 0.64), 0.78 * jacket);
	// Old leather folds in fine closed creases; the hand has polished what stands between them.
	float fold = abs(held_noise(rest.xy * 128.0 + rest.zz * 91.0) * 2.0 - 1.0);
	float crease = (1.0 - smoothstep(0.02, 0.30, fold)) * smoothstep(0.35, 0.80, broad) * (1.0 - jacket);
	base *= 1.0 - 0.20 * crease;
	base = mix(base, vec3(luma(base)) * vec3(1.04, 1.0, 0.94) + vec3(0.010), scuffed * mix(0.55, 0.30, jacket));
	// The palm was left unpainted under the gun: an open hand shows plain dark leather there.
	base = max(base, vec3(0.025, 0.0222, 0.0190) * (bare * mix(0.7, 1.3, broad) * mix(0.8, 1.2, fine)));
	// Rain darkens the jacket where it has soaked in; the sheen it leaves there stays broken.
	float soak = smoothstep(0.50, 0.74, wet + 0.30 * (broad - 0.5) + 0.20 * (fine - 0.5)) * mix(0.35, 1.0, jacket);
	base *= mix(1.0, 0.76, soak);
	float rough = mix(clamp(mix(0.84, 0.92, jacket) - 0.06 * scuffed + 0.08 * (fine - 0.5), 0.78, 0.92) - 0.20 * (1.0 - jacket) * (1.0 - crease) * smoothstep(0.35, 0.75, broad), 0.50, soak);
	float cavity = mix(0.10 + 0.34 * cup, 1.0, open) * mix(mix(0.42, 0.66, jacket), 1.0, pit) * hollow;
	ALBEDO = base * cavity;
	METALLIC = 0.0;
	ROUGHNESS = rough;
	SPECULAR = mix(0.12, 0.30, soak);
	IRRADIANCE = HELD_SKY;
	RADIANCE = HELD_SKY;
	vec3 near = held_bounce(n, VIEW, base * lift * mix(0.94, 1.04, jacket), vec3(mix(mix(0.060, 0.034, jacket), 0.090, soak)), rough, cavity);
	// With the lamp behind it, dark cloth falls under the toe of the film curve and the hand is a hole in the picture. The cool sky and the
	// amber ground give back enough to tell the fingers apart, least where the key or a lamp already lights. It goes out with `fill`.
	// Where no lamp burns there is no amber ground, and the torch alone needs less of it: pale cloth would read as clay.
	float lamps = smoothstep(0.0, 0.25, lamp_near.w);
	vec3 dome = mix(mix(vec3(0.70, 0.82, 0.92), vec3(1.0, 0.84, 0.66), lamps), vec3(0.62, 0.80, 1.0), 0.5 + 0.5 * n.y);
	float shade = mix(0.36, 1.0, lamps) * (1.0 - 0.5 * smoothstep(-0.35, 0.35, dot(n, HELD_KEY)));
	shade *= 1.0 - min(lamp_near.w, 1.0) * smoothstep(0.0, 0.6, dot(n, lamp_near.xyz));
	float edge = 1.0 - clamp(dot(form, VIEW), 0.0, 1.0);
	vec3 floor_light = base * lift * mix(0.64, 0.36, jacket) * shade + vec3(0.14 * edge * edge * edge);
	floor_light *= 1.0 + 0.35 * loosed;
	near += dome * floor_light * (fill * mix(0.30 + 0.45 * cup, 1.0, open) * mix(0.30, 1.0, pit) * hollow);
	// Sodium light holds one colour only, and the film deepens it: on dark leather the whole of it looks like the skin of a bare hand.
	float glare = luma(near);
	near = mix(vec3(glare) * mix(vec3(1.16, 1.0, 0.80), vec3(1.03, 1.0, 0.84), jacket), near, mix(0.20, 0.42, jacket));
	// Under a lamp it stays dark cloth: the brighter the light, the less of it the leather gives back.
	EMISSION = near / (1.0 + glare * mix(7.0, 5.0, jacket));
	if (lamp_near.w > 0.0) {
		// Beads of rain on waxed leather and on the weave, a few millimetres apart.
		vec3 yard = rest * mix(165.0, 125.0, jacket);
		vec3 cell = floor(yard);
		float pick = held_hash(cell.xy + cell.zz * 7.0 + 1.3);
		vec3 off = fract(yard) - 0.5 - 0.40 * (vec3(pick, fract(pick * 13.7), fract(pick * 41.3)) - 0.5);
		float bulge = 1.0 - dot(off, off) / mix(0.040, 0.110, fract(pick * 5.1));
		vec3 fall = (a * dFdx(bulge) + b * dFdy(bulge)) * (side / max(abs(dot(px, a)), 1e-9));
		float drop = smoothstep(0.42, 0.66, broad) * step(0.62, pick) * smoothstep(0.0, 0.35, bulge) * (1.0 - smoothstep(0.25, 0.55, length(fwidth(yard)) * 0.6)) * mix(0.25, 1.0, open);
		EMISSION += (0.100 - 0.080 * flash) * drop * held_drop(normalize(form - 0.0022 * fall), VIEW);
	}
}
