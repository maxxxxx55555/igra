shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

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
uniform float caked = 0.30;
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
// The lamps that are no light of the engine (scripts/world/lamp_ground.gd): what walks through a pool of light stands in it.
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);

const float GRIT_M = 0.0022;
// Depth of a black seam in texels of the map.
const float CUT = 0.55;

varying vec3 skin_tint;
varying vec3 rest;
varying vec3 street;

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
	skin_tint = COLOR.rgb * COLOR.rgb * (pigment * (1.0 + carry * clamp(away - 2.6, 0.0, 11.0)));
	float light = dot(skin_tint, vec3(0.30, 0.59, 0.11));
	skin_tint = mix(vec3(light), skin_tint, chroma) * balance / (1.0 + knee * light);
	street = vec3(0.0);
	if (lamp_light.r > 0.0) {
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 spill = textureLod(lamp_map, (at.xz - lamp_rect.xy) * lamp_rect.zw, 0.0).ra;
		float pool = spill.y * spill.y;
		street = lamp_light * pool * mix(vec3(0.92, 0.72, 0.48), vec3(1.0), smoothstep(0.03, 0.42, pool)) * mix(vec3(1.35, 0.40, 0.20), vec3(1.0), spill.x);
	}
	float loose = UV2.x;
	if (loose > 0.01) {
		float t = TIME * 2.3 + rest.x * 5.0 + rest.y * 3.0;
		VERTEX.xz += loose * flutter * vec2(sin(t) + 0.4 * sin(t * 2.7), cos(t * 0.83 + 1.3));
	}
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec2 size = vec2(textureSize(relief, 0));
	vec3 c = texture(relief, UV, -0.8).rgb;
	float y = luma(c);
	float dirt = clamp((y - 0.5) * 6.0, -1.0, 1.0);
	float swell = (c.b - y) * 3.0;
	float high = clamp(0.5 + 0.5 * swell, 0.0, 1.0);
	float wet = clamp((c.r - y) * 2.85 + 0.5, 0.0, 1.0);
	vec2 texel = 1.0 / size;
	vec3 cx = texture(relief, UV + vec2(texel.x, 0.0), -0.8).rgb;
	vec3 cy = texture(relief, UV + vec2(0.0, texel.y), -0.8).rgb;
	vec2 lx = vec2(luma(cx), luma(cy));
	vec2 slope = ((vec2(cx.b, cy.b) - lx) * 3.0 - vec2(swell)) * relief_span + (lx - vec2(y)) * 6.0 * CUT;
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	float spread = max(length(ux), length(uy)) * size.x;
	float near = 1.0 - smoothstep(2.0, 8.0, spread);
	slope *= bump * mix(0.45, 1.0, near);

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
	if (near > 0.05) {
		fine = mix(0.5, grain(rest * 210.0) * 0.5 + grain(rest * 78.0) * 0.5, near);
		grit = (a * dFdx(fine) + b * dFdy(fine)) * (side * GRIT_M / max(abs(dot(px, a)), 1e-9));
		grit *= min(1.0, 0.9 / max(length(grit), 1e-4));
	}
	n = normalize(n - (t * slope.x + s * slope.y) * inv - grit);
	float open = COLOR.a;
	float pit = smoothstep(-0.95, -0.15, dirt + 0.5 * swell);
	// Grime and water end at an edge; a soft ramp between clean and dirty is what makes a body look like painted clay.
	float worn = smoothstep(-0.46, 0.06, dirt - grime + 0.42 * (fine - 0.5));
	vec3 tone = skin_tint * mix(caked, 1.22 + 0.9 * max(dirt, 0.0), worn) * mix(0.34, 1.20, pit) * mix(0.74, 1.26, fine);
	float soak = smoothstep(0.47, 0.68, wet * damp + 0.34 * (fine - 0.5) + 0.12 * (0.5 - high));
	tone *= mix(1.0, 0.58, soak);
	// The attack warning: blood comes up under the hide, most of it in the low places.
	tone = mix(tone, vec3(dot(tone, vec3(0.35, 0.45, 0.20))) * vec3(1.40, 0.50, 0.36), warn * mix(0.46, 0.16, worn));
	float hit = wound * (1.0 - smoothstep(0.05, 0.42, distance(rest, wound_at) + 0.16 * fine));
	tone = mix(tone, vec3(0.030, 0.0035, 0.0025), hit * 0.85);
	soak = max(soak, hit);
	ALBEDO = tone;
	ROUGHNESS = clamp(mix(mix(0.95, 0.86, open), mix(0.42, 0.28, high), soak) + 0.10 * (fine - 0.5) + 0.10 * (1.0 - near) * soak, 0.2, 1.0);
	SPECULAR = mix(0.16, gloss, soak);
	METALLIC = 0.0;
	AO = open * open * mix(0.55, 1.0, pit);
	AO_LIGHT_AFFECT = 0.62;
	NORMAL = n;
	if (lamp_light.r > 0.0) {
		// It comes from overhead: the crown and the shoulders catch it, the belly does not.
		float above = dot(n, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		IRRADIANCE = vec4(street * (20.0 * (0.20 + 0.80 * smoothstep(-0.45, 0.85, above))), 0.05);
	}
	vec3 glow = vec3(0.0);
	if (ember > 0.0) {
		// Heat sits at the bottom of the cracks and breathes; the crust round it stays black.
		float crack = 1.0 - smoothstep(-0.99, -0.80, dirt);
		float breath = 0.62 + 0.38 * sin(TIME * 1.7 + rest.y * 5.0 + 3.0 * grain(rest * 6.0));
		glow += vec3(1.0, 0.24, 0.05) * (crack * breath * ember * smoothstep(0.40, 0.66, grain(rest * 6.0 + 3.0)));
	}
	if (moon > 0.0) {
		float edge = 1.0 - clamp(dot(n, normalize(VIEW)), 0.0, 1.0);
		glow += vec3(0.20, 0.30, 0.44) * (edge * edge * edge * moon * open * (0.35 + 0.65 * soak));
	}
	EMISSION = glow;
}
