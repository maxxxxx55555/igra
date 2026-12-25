// The movement stick as one quad: a dish of smoked glass in a tarnished brass bezel, a brass tick for every
// bearing, and a machined thumb cap. One lamp stands at the upper left; the cap warms the glass under the
// thumb and the ticks light on the side it leans to.
shader_type canvas_item;
render_mode unshaded;

uniform vec2 pad_size = vec2(200.0);
uniform vec2 knob_offset = vec2(0.0);
uniform float knob_radius = 25.0;
uniform float press_amount = 0.0;
uniform float deflection = 0.0;
uniform vec4 base_color : source_color;
uniform vec4 base_inner : source_color;
uniform vec4 base_rim : source_color;
uniform vec4 knob_color : source_color;
uniform vec4 knob_rim : source_color;
uniform vec4 sodium : source_color;
uniform vec4 arrow_color : source_color;
varying vec2 local_point;

const vec2 LAMP = vec2(-0.485, -0.875);
// Handled for forty winters: the lacquer amber of the palette, dulled to old brass.
const vec3 TARNISH = vec3(0.70, 0.78, 1.36);

void vertex() {
	local_point = VERTEX - pad_size * 0.5;
}

float disc(float span, float radius) {
	return 1.0 - smoothstep(radius - 0.6, radius + 0.6, span);
}

vec4 over(vec4 background, vec3 color, float alpha) {
	float combined_alpha = alpha + background.a * (1.0 - alpha);
	vec3 combined_rgb = color * alpha + background.rgb * background.a * (1.0 - alpha);
	return vec4(combined_rgb / max(combined_alpha, 0.0001), combined_alpha);
}

// A turned ring mirrors the lamp where a chamfer faces it: the outer one towards the light, the inner one away.
vec3 bezel(vec3 brass, float across, float facing) {
	float outer = 0.24 + 1.05 * smoothstep(0.25, 1.0, facing) + 0.30 * smoothstep(0.72, 1.0, -facing);
	float inner = 0.16 + 0.80 * smoothstep(0.20, 1.0, -facing) + 0.16 * smoothstep(0.80, 1.0, facing);
	return brass * mix(inner, outer, smoothstep(-0.22, 0.22, across));
}

// Distance to the nearest of the ticks of one ring, tapered towards the thumb.
float tick(vec2 folded, vec2 axis, float from, float to, float half_width) {
	float along = dot(folded, axis);
	float side = abs(dot(folded, vec2(-axis.y, axis.x)));
	float taper = half_width * mix(0.45, 1.0, clamp((along - from) / (to - from), 0.0, 1.0));
	return 1.0 - smoothstep(-0.55, 0.55, max(max(from - along, along - to), side - taper));
}

void fragment() {
	vec2 point = local_point;
	float radius = min(pad_size.x, pad_size.y) * 0.5;
	float span = length(point);
	vec2 bearing = point / max(span, 0.001);
	float facing = dot(bearing, LAMP);
	float depth = span / max(radius, 1.0);
	float wide = max(3.0, radius * 0.062);
	float glass_edge = radius - wide;
	// Two slow waves round the ring stand in for the patina of handled brass.
	float patina = 0.82 + 0.18 * sin(bearing.x * 5.3 + bearing.y * 8.1 + 1.7) * sin(bearing.y * 11.0 - bearing.x * 3.7);

	// The dish: thin in the middle so the street reads through, smokier to the rim, shaded by the upper lip.
	float lip = smoothstep(0.62, 1.0, depth - 0.10 * bearing.y);
	vec3 glass = mix(base_inner.rgb, base_color.rgb, 0.25 + 0.60 * depth);
	glass *= 1.0 - 0.62 * lip;
	glass += arrow_color.rgb * 0.075 * smoothstep(0.35, 0.95, facing) * smoothstep(0.42, 0.74, depth) * (1.0 - smoothstep(0.76, 0.93, depth));
	glass += base_rim.rgb * TARNISH * 0.13 * smoothstep(0.80, 0.97, depth) * smoothstep(0.30, 1.0, -facing);
	vec4 pad = vec4(glass, (0.42 + 0.28 * depth * depth) * disc(span, glass_edge + 0.6));
	// Outer contact halo guarantees silhouette legibility over both dark alleys and bright sodium puddles.
	float outer_halo = (1.0 - smoothstep(0.4, 3.2, abs(span - radius - 0.6))) * step(radius - 0.6, span);
	pad = over(pad, vec3(0.012, 0.016, 0.022), 0.68 * outer_halo);

	// The thumb warms the glass it rests on.
	vec2 knob = point - knob_offset;
	float reach = length(knob);
	float warmth = 1.0 - smoothstep(knob_radius * 0.70, knob_radius * 2.35, reach);
	pad = over(pad, sodium.rgb, press_amount * (0.20 + 0.16 * deflection) * warmth * warmth * disc(span, glass_edge));

	// Ticks at every 22.5 degrees, folded into one eighth of the dial.
	vec2 folded = abs(point);
	folded = folded.y > folded.x ? folded.yx : folded;
	float outer_end = glass_edge - 3.2;
	float major = tick(folded, vec2(1.0, 0.0), radius * 0.70, outer_end, radius * 0.040);
	float minor = tick(folded, vec2(0.70711, 0.70711), radius * 0.78, outer_end, radius * 0.021);
	minor = max(minor, 0.62 * tick(folded, vec2(0.92388, 0.38268), radius * 0.83, outer_end, radius * 0.015));
	float lean = smoothstep(0.68, 0.99, dot(bearing, knob_offset / max(length(knob_offset), 0.0001)));
	lean *= smoothstep(0.10, 0.42, deflection);
	vec3 brass = mix(base_rim.rgb, knob_rim.rgb, 0.20) * TARNISH * patina;
	vec3 tick_ink = mix(brass * (0.90 + 0.30 * facing), knob_rim.rgb, lean);
	pad = over(pad, base_color.rgb * 0.22, 0.58 * max(major, minor) * (1.0 - lean));
	pad = over(pad, tick_ink, mix(0.64, 1.0, lean) * major + mix(0.42, 0.88, lean) * minor * (1.0 - major));
	pad = over(pad, sodium.rgb, (0.24 * lean + 0.08 * lean * smoothstep(0.75, 0.96, depth)) * smoothstep(0.56, 0.94, depth) * disc(span, glass_edge));

	// Bezel: a dark seat, two chamfers, a blackened outer edge.
	float across = (span - radius + wide * 0.5) / (wide * 0.5);
	float ring = disc(span, radius - 0.4) * smoothstep(glass_edge - 0.6, glass_edge + 0.6, span);
	pad = over(pad, base_color.rgb * 0.18, 0.80 * (1.0 - smoothstep(0.4, 1.7, abs(span - glass_edge + 0.7))));
	vec3 metal = bezel(brass * 0.68, across, facing);
	metal = mix(metal, metal * 1.25 + sodium.rgb * 0.10, press_amount);
	pad = over(pad, metal, 0.90 * ring);
	pad = over(pad, base_color.rgb * 0.18, 0.55 * (1.0 - smoothstep(0.2, 1.3, abs(span - radius + 0.2))));

	// The cap: a soft shadow on the glass, a knurled brass collar, a dished gunmetal face.
	float shade = 1.0 - smoothstep(knob_radius * 0.72, knob_radius * 1.34, length(knob - vec2(1.0, 3.0)));
	pad = over(pad, base_color.rgb * 0.12, 0.72 * shade * disc(span, glass_edge));
	vec2 cap_bearing = knob / max(reach, 0.001);
	float cap_facing = dot(cap_bearing, LAMP);
	float collar_wide = max(2.6, knob_radius * 0.15);
	float face_edge = knob_radius - collar_wide;
	float dish = reach / max(knob_radius, 1.0);
	// Spun metal throws the lamp back in two opposite fans; the dish is lit on its far wall.
	float fans = cap_facing * cap_facing;
	vec3 face = knob_color.rgb * (0.84 + 1.10 * fans * fans * smoothstep(0.06, 0.55, dish));
	face *= 0.95 + 0.055 * sin(reach * 3.1) * smoothstep(0.12, 0.42, dish);
	face *= 1.0 - 0.50 * smoothstep(0.42, 0.85, dish + 0.12 * cap_facing);
	face += brass * 0.09 * smoothstep(0.34, 0.80, dish) * smoothstep(0.25, 1.0, -cap_facing);
	face += sodium.rgb * press_amount * (0.03 + 0.30 * smoothstep(0.50, 0.86, dish));
	pad = over(pad, face, 0.95 * disc(reach, face_edge + 0.5));
	float cap_across = (reach - knob_radius + collar_wide * 0.5) / (collar_wide * 0.5);
	float collar = disc(reach, knob_radius) * smoothstep(face_edge - 0.5, face_edge + 0.7, reach);
	vec3 cap_metal = bezel(brass * mix(0.86, 1.08, press_amount), cap_across, cap_facing);
	pad = over(pad, cap_metal, 0.97 * collar);
	pad = over(pad, base_color.rgb * 0.15, 0.70 * (1.0 - smoothstep(0.3, 1.4, abs(reach - face_edge))));
	COLOR *= pad;
}
