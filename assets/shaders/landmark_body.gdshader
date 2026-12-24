// The tall silhouette behind a district: cooling towers, tanks, masts. One draw, one read of a scan; the rest is worked out from
// metres. Poured concrete shows its lifts, its form panels and ribs, forty years of rain and rust, and a damp foot. Steel shows its
// plates. It gives off light only by the shares below, and the district holds those at zero while it is dark.
// UV: metres along and up a flat face, or the form panels round a shell and metres up it. UV2: the axis of a shell.
// COLOR: r contact shade, g light (0.5 a beacon, 1 a lit part), b round, a share of the height.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/far_plane.gdshaderinc"

uniform sampler2D scan : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float iron : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night = vec3(0.024, 0.059, 0.075);
uniform float night_share = 0.0;
uniform vec3 lamp : source_color = vec3(0.66, 0.40, 0.076);
uniform float lamp_share = 0.0;
uniform float flood = 0.0;

varying vec3 at;
varying flat vec2 axis;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float drift(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	at = VERTEX;
	axis = UV2;
	POSITION = fold_far(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), PROJECTION_MATRIX);
}

void fragment() {
	float px = max(length(dFdx(at)), length(dFdy(at)));  // metres in a pixel
	bool round_wall = COLOR.b > 0.5;
	vec2 spoke = at.xz - axis;
	float turn = atan(spoke.y, spoke.x) / TAU;
	float u = round_wall ? turn * UV.x : UV.x / 1.9;
	float panel_m = round_wall ? TAU * length(spoke) / max(UV.x, 1.0) : 1.9;
	float y = at.y;
	float under = (1.0 - COLOR.a) * 40.0;
	vec2 grain_at = round_wall ? vec2(turn * floor(UV.x * 0.62), y * 0.31) : UV * 0.31;
	vec3 grain = textureGrad(scan, grain_at, vec2(px * 0.31, 0.0), vec2(0.0, px * 0.31)).rgb;
	float pore = dot(grain, vec3(0.30, 0.59, 0.11));

	// Lifts of 1.35 m, poured one on the other, each a shade of its own; panels of form within them.
	float lift_m = mix(1.35, 2.7, iron);
	float lift = y / lift_m;
	float row = floor(lift);
	float gap = min(fract(lift), 1.0 - fract(lift)) * lift_m;
	float line = (1.0 - smoothstep(0.02, 0.06 + px, gap)) * min(1.0, 0.09 / px);
	float col = floor(u);
	float side = (fract(u) - 0.5) * panel_m;
	float seam = (1.0 - smoothstep(0.012, 0.045 + px, 0.5 * panel_m - abs(side))) * min(1.0, 0.06 / px);
	float bolt = abs(side) - 0.28 * panel_m;
	float tie = 1.0 - smoothstep(0.05, 0.10 + px, length(vec2(bolt, (fract(lift) - 0.5) * lift_m)));
	tie *= min(1.0, 0.11 / px);
	float pour = hash12(vec2(row, 3.7 + axis.x));
	float form = hash12(vec2(col, row) + axis.yx);

	// Rain runs down from the rim and from every lift; it washes some stretches pale and leaves the soot in the others.
	float reach = drift(vec2(u * 1.3, 7.0)) * 16.0 + 5.0;
	float run = drift(vec2(u * 2.6, y * 0.075)) * 0.58;
	run += mix(drift(vec2(u * 7.3, y * 0.19 + 5.0)), 0.5, smoothstep(0.12, 0.34, px)) * 0.42;  // a thread under a pixel would crawl
	float streak = smoothstep(0.47, 0.74, run + 0.24 * (1.0 - smoothstep(0.0, reach, under)));
	float lime = smoothstep(0.66, 0.86, drift(vec2(u * 3.9 + 40.0, y * 0.11))) * (1.0 - streak);
	float cloud = drift(vec2(u * 0.31 + 9.0, y * 0.12)) * 0.62 + drift(vec2(u * 0.83, y * 0.33 + 2.0)) * 0.38;
	float tide = 5.2 + 4.4 * drift(vec2(u * 0.9, 1.5)) + 1.6 * drift(vec2(u * 3.7, 8.0));
	float damp = 1.0 - smoothstep(tide * 0.55, tide, y);
	float bleed = step(0.80, hash12(vec2(floor(u * 1.7), 11.3))) * (1.0 - smoothstep(0.06, 0.34, abs(fract(u * 1.7) - 0.5)));
	bleed *= smoothstep(9.0 * hash12(vec2(floor(u * 1.7), 2.1)) + 3.0, 0.0, under) * smoothstep(0.10, 0.45, run);

	vec3 tone;
	float rough;
	if (iron < 0.5) {
		// Water weeps out of the joint over every lift, and rust out of the holes the form ties left.
		float weep = 1.0 - smoothstep(0.0, 0.02 + 1.5 * run, (1.0 - fract(lift)) * lift_m);
		float dice = hash12(vec2(col * 2.0 + step(0.0, side), floor(lift + 0.5)) + axis);
		float drip = step(0.40, dice) * (1.0 - smoothstep(0.0, 0.02 + 1.5 * dice, fract(0.5 - fract(lift)) * lift_m));
		drip *= (1.0 - smoothstep(0.03, 0.08 + 0.7 * px, abs(bolt))) * min(1.0, 0.13 / px);
		tone = vec3(0.168, 0.166, 0.155) * mix(0.52, 1.40, cloud) * mix(0.80, 1.17, pour) * mix(0.90, 1.09, form) * (0.52 + 1.45 * pore);
		tone *= mix(1.0, 0.30, streak * 0.90);
		tone = mix(tone, vec3(0.255, 0.253, 0.234), lime * 0.42);
		tone *= (1.0 - 0.36 * weep) * (1.0 - 0.58 * line - 0.30 * seam - 0.55 * tie);
		tone = mix(tone, vec3(0.200, 0.084, 0.034), max(0.78 * drip, 0.62 * bleed));
		tone = mix(tone, vec3(0.046, 0.053, 0.043) * (0.7 + 1.2 * pore) * (1.0 - 0.45 * line), damp * 0.78);
		rough = mix(0.93, 0.62, max(damp, 0.55 * streak));
	} else {
		float worn = smoothstep(0.40, 0.70, cloud * 0.55 + run * 0.45 + 0.35 * (pore - 0.25));
		tone = mix(vec3(0.082, 0.092, 0.092), vec3(0.098, 0.048, 0.025), worn) * mix(0.80, 1.18, form) * (0.55 + 1.6 * pore);
		tone *= mix(1.0, 0.50, streak * 0.7) * (1.0 - 0.55 * line - 0.45 * seam);
		rough = mix(0.62, 0.88, worn);
	}
	tone *= COLOR.r;

	vec3 n = normalize(NORMAL);
	// Ribs against the wind stand on the seams of the forms; a lift overhangs the one under it by a finger.
	vec3 across = normalize(cross(vec3(0.0, 1.0, 0.0), (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz) + vec3(0.0001, 0.0, 0.0));
	float rib = clamp(side / (0.13 * panel_m), -1.0, 1.0) * (1.0 - smoothstep(0.10, 0.22, abs(side) / panel_m));
	float seen = clamp(0.30 * panel_m / px, 0.0, 1.0) * (1.0 - iron) * step(0.5, COLOR.b);
	n = normalize(n + (VIEW_MATRIX * vec4(across, 0.0)).xyz * rib * 0.55 * seen);
	n = normalize(n - (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz * (line * 0.30 + (pore - 0.30) * 0.35 * min(1.0, 0.4 / px)));
	NORMAL = n;
	ALBEDO = tone;
	ROUGHNESS = rough;
	SPECULAR = mix(0.12, 0.30, max(damp, streak * 0.5));
	AO = COLOR.r * (1.0 - 0.45 * max(line, seam));

	// Concrete throws back more of the town than painted steel does, and in a greyer blue.
	vec3 shine = night_share * mix(mix(night, night.ggg, 0.45) * (0.10 + 17.0 * tone), night * (0.35 + 9.0 * tone), iron);
	// Floodlights stand round the foot and rake the ribs from below.
	if (flood > 0.0 && COLOR.g < 0.25) {
		float beams = 0.5 + 0.5 * cos(TAU * (turn * 5.0 + 0.07 * axis.x));
		beams = round_wall ? 0.16 + 0.84 * beams * beams : 0.42;
		float rake = 0.55 + 0.45 * dot(n, normalize((VIEW_MATRIX * vec4(0.35, -0.9, 0.25, 0.0)).xyz));
		shine += tone * vec3(1.0, 0.60, 0.27) * (flood * beams * rake * exp(-max(y - 3.0, 0.0) / 21.0) * smoothstep(0.0, 3.0, y));
	}
	if (COLOR.g > 0.75) {
		// Caged lamps along a round rim, one to every fifth form; the ledge between them only catches their spill.
		float cage = round_wall ? abs(fract(u / 5.0) - 0.5) * 5.0 * panel_m : 0.0;
		float near_lamp = round_wall ? 0.16 + 1.5 * exp(-cage * cage * 1.7) : 0.55;
		shine = lamp * lamp_share * near_lamp * (0.35 + 1.6 * pore);
	} else if (COLOR.g > 0.25) {
		// A red obstruction light, on for a second and off for one, never in step with its neighbours'.
		float beat = smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(TIME * 2.3 + axis.x + at.x * 0.21));
		shine = vec3(1.0, 0.035, 0.012) * step(0.0001, lamp_share) * mix(0.05, 0.55, beat);
	}
	EMISSION = shine;
}
