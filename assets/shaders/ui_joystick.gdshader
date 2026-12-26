// The movement stick as one quad: a dish of dark glass in a steel ring and a domed puck. Under the thumb the bevel of the puck turns
// sodium and the side of the ring it leans to lights up.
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

void vertex() {
	local_point = VERTEX - pad_size * 0.5;
}

float disc(float span, float radius) {
	return 1.0 - smoothstep(radius - 0.7, radius + 0.7, span);
}

float hairline(float span, float radius, float half_width) {
	float aa = max(0.6, 0.75 * fwidth(span));
	return 1.0 - smoothstep(half_width - aa * 0.5, half_width + aa, abs(span - radius));
}

vec4 over(vec4 background, vec3 color, float alpha) {
	float combined_alpha = alpha + background.a * (1.0 - alpha);
	vec3 combined_rgb = color * alpha + background.rgb * background.a * (1.0 - alpha);
	return vec4(combined_rgb / max(combined_alpha, 0.0001), combined_alpha);
}

void fragment() {
	float radius = min(pad_size.x, pad_size.y) * 0.5 - 2.5;
	float span = length(local_point);
	vec2 bearing = local_point / max(span, 0.001);
	vec2 knob = local_point - knob_offset;
	float reach = length(knob);

	// A dish of matte dark glass, deeper at its lip, in a steel ring lit from the upper left.
	float lamp = 0.5 - 0.5 * dot(bearing, vec2(0.55, 0.84));
	float px = max(0.6, fwidth(span));
	vec4 pad = vec4(0.0, 0.0, 0.0, 0.30 * (1.0 - smoothstep(0.0, 3.0, abs(span - radius))));
	pad = over(pad, mix(base_color.rgb * 1.5, base_color.rgb * 0.45, smoothstep(0.0, radius, span)), 0.46 * disc(span, radius));
	pad = over(pad, mix(arrow_color.rgb * 0.34, arrow_color.rgb, lamp), 0.72 * hairline(span, radius - 1.0, 0.9));
	pad = over(pad, vec3(0.0), 0.34 * hairline(span, radius - 3.6, 0.8));
	// A thinner brass one inside marks where a walk becomes a run.
	pad = over(pad, sodium.rgb, mix(0.30, 0.62, press_amount) * hairline(span, radius * 0.62, 0.6));
	// Four small marks say which way is forward.
	vec2 folded = abs(local_point);
	float far = max(folded.x, folded.y);
	float mark = 1.0 - smoothstep(-px, px, max(min(folded.x, folded.y) - (radius - 7.0 - far) * 0.9, max(radius - 13.0 - far, far - radius + 7.0)));
	pad = over(pad, arrow_color.rgb, 0.55 * mark);

	float lean = smoothstep(0.55, 0.98, dot(bearing, knob_offset / max(length(knob_offset), 0.0001))) * smoothstep(0.08, 0.40, deflection);
	pad = over(pad, sodium.rgb * 1.18, lean * hairline(span, radius - 1.0, 1.6));

	// The puck: a shadow under it, a domed face and a bevel that turns to sodium under the thumb.
	vec2 up = knob / max(reach, 0.001);
	float lit = 0.5 - 0.5 * dot(up, vec2(0.55, 0.84));
	pad = over(pad, vec3(0.0), 0.42 * (1.0 - smoothstep(knob_radius - 3.0, knob_radius + 5.0, length(knob - vec2(0.0, 2.0)))));
	float dome = clamp(0.62 - dot(knob, vec2(0.30, 0.52)) / knob_radius, 0.0, 1.0);
	pad = over(pad, mix(vec3(0.055, 0.064, 0.074), vec3(0.235, 0.25, 0.265), dome), 0.90 * disc(reach, knob_radius));
	vec3 bevel = mix(arrow_color.rgb, knob_rim.rgb * 1.1, press_amount);
	pad = over(pad, mix(bevel * 0.36, bevel, lit), hairline(reach, knob_radius - 1.0, mix(0.9, 1.3, press_amount)));
	pad = over(pad, vec3(0.0), 0.30 * hairline(reach, knob_radius * 0.52, 0.9));
	pad = over(pad, bevel, mix(0.16, 0.55, press_amount) * hairline(reach, knob_radius * 0.52 + 1.2, 0.5));
	COLOR = vec4(pad.rgb, pad.a * COLOR.a);
}
