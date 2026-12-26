// The torch in the hand: one lathe-turned mesh, one pass, no texture (scripts/overhaul/FirstPersonHandsRig.gd).
// COLOR.r picks the part: 0 knurled anodised tube, 0.35 turned steel, 0.70 brass, 1 the reflector. COLOR.g is the height of the turning,
// 0 in a groove and 1 on a lip. COLOR.b marks moulded rubber. UV is the turn round the barrel and the metres along it.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/viewmodel_fill.gdshaderinc"

uniform vec3 tungsten_color : source_color = vec3(1.0, 0.886, 0.690); // #ffe2b0
uniform float beam_intensity : hint_range(0.0, 2.0) = 1.0;

// The part is one value per face. Interpolated, an edge-on sliver can overshoot
// into the lamp and leave a burnt white pixel on the barrel.
varying flat vec2 v_part;
varying float v_front; // metres behind the lip of the bezel
varying vec3 v_axis;

void vertex() {
	v_part = COLOR.rb;
	v_front = VERTEX.z + 0.1272;
	v_axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
}

void fragment() {
	float part = v_part.x;
	float high = clamp(COLOR.g, 0.0, 1.0);
	// Edge samples extrapolate past the face; a normal longer than one blows up in pow().
	vec3 n = normalize(NORMAL + vec3(0.0, 0.0, 1e-5));
	vec3 v = normalize(VIEW);
	float grime = held_noise(vec2(UV.x * 7.0, UV.y * 46.0));
	float nick = held_noise(vec2(UV.x * 58.0, UV.y * 520.0));
	float cavity = mix(0.30, 1.0, high);
	vec3 base;
	vec3 gloss;
	float rough;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	if (v_part.y > 0.5) {
		// Moulded rubber: broad ribs for a wet glove, dull but for a grey bloom on their tops.
		float turn = UV.y * TAU / 0.0074;
		float seen = 1.0 - smoothstep(1.3, 2.9, fwidth(turn));
		float rib = smoothstep(-0.62, 0.20, sin(turn));
		base = vec3(0.098, 0.102, 0.108) * (0.72 + 0.50 * grime) * mix(0.84, mix(0.34, 1.06, rib), seen);
		n = normalize(n - v_axis * cos(turn) * 0.42 * seen);
		gloss = vec3(0.060) * mix(0.8, rib, seen);
		rough = 0.74;
	} else if (part < 0.20) {
		// Black anodised tube under a diamond knurl, rubbed to grey metal on the points.
		vec2 pitch = vec2(UV.x * 24.0, UV.y * 175.0);
		float foot = max(fwidth(pitch.x), fwidth(pitch.y));
		vec2 lines = abs(fract(vec2(pitch.x + pitch.y, pitch.x - pitch.y)) - 0.5);
		float point = mix(smoothstep(0.05, 0.36, min(lines.x, lines.y)), 0.62, smoothstep(0.30, 0.80, foot));
		base = mix(vec3(0.082, 0.092, 0.104), vec3(0.200, 0.214, 0.228), point * point * (0.35 + 0.65 * nick));
		gloss = vec3(0.30, 0.335, 0.375) * mix(0.45, 1.0, point);
		rough = 0.46 - 0.10 * point;
		metal = 0.6;
	} else if (part < 0.52) {
		// Turned steel, blued and wiped with oil: satin, with the tool marks of the lathe and a bright lip on every edge.
		float ring = 0.5 + 0.5 * sin(UV.y * 5200.0) * (1.0 - smoothstep(1.0, 3.1, fwidth(UV.y * 5200.0)));
		base = vec3(0.076, 0.086, 0.099) * (0.86 + 0.10 * ring + 0.18 * grime);
		base = mix(base, vec3(0.300, 0.312, 0.326), smoothstep(0.93, 1.0, high) * smoothstep(0.50, 0.95, nick) * 0.55);
		gloss = vec3(0.265, 0.300, 0.345) * (0.80 + 0.30 * nick);
		rough = 0.33 + 0.10 * grime;
		metal = 0.7;
	} else if (part < 0.85) {
		// One old brass, gone brown in the turnings and yellow where the pocket has polished it.
		float worn = clamp(high * (0.42 + 0.75 * grime), 0.0, 1.0);
		base = mix(vec3(0.118, 0.086, 0.048), vec3(0.330, 0.244, 0.112), worn);
		gloss = mix(vec3(0.24, 0.17, 0.08), vec3(0.78, 0.58, 0.27), worn);
		rough = mix(0.62, 0.36, worn);
		metal = 0.8;
		// The bulb spills over the rolled lip and dies along the collar.
		float lip = 1.0 - smoothstep(0.0, 0.0065, v_front);
		glow = tungsten_color * vec3(1.0, 0.70, 0.38) * lip * lip * mix(0.26, 0.050, smoothstep(0.30, 0.80, high)) * beam_intensity;
	} else {
		// The silvered dish and the filament at its heart.
		float heart = 1.0 - smoothstep(0.14, 0.32, high);
		base = mix(vec3(0.42, 0.38, 0.30), tungsten_color, heart);
		gloss = vec3(0.70, 0.66, 0.56);
		rough = mix(0.22, 0.30, heart);
		metal = 0.9 * (1.0 - heart);
		cavity = 0.7;
		glow = tungsten_color * mix((1.0 - 0.72 * high) * 0.62, 1.85, heart) * beam_intensity;
	}
	NORMAL = n;
	ALBEDO = base;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = 0.36;
	IRRADIANCE = HELD_SKY;
	RADIANCE = HELD_SKY;
	// Black steel and rubber stay black under the blue sky; only the brass has a colour of its own.
	vec3 near = held_bounce(n, v, base, gloss, rough, cavity);
	// Down in the palm neither the key nor a lamp reaches the tail cap: the ground gives back enough to see rubber there and not a hole.
	near += base * (fill * mix(0.16, 0.48, 0.5 + 0.5 * n.y) * step(part, 0.52));
	float brass = step(0.52, part) * step(v_part.y, 0.5);
	EMISSION = mix(vec3(dot(near, vec3(0.30, 0.59, 0.11))), near, mix(0.14, 0.62, brass)) + glow;
}
