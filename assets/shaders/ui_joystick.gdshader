// The movement stick as one quad, in the language of the keys on the right (tools/gen_hud_etch.py): a flat disc of smoked glass in a
// hairline of pale metal and a flat puck. Under the thumb the rims brighten, and so does the side of the ring the puck leans to.
shader_type canvas_item;
render_mode unshaded;

uniform vec2 pad_size = vec2(200.0);
uniform vec2 knob_offset = vec2(0.0);
uniform float knob_radius = 25.0;
uniform float press_amount = 0.0;
uniform float deflection = 0.0;
uniform vec4 base_color : source_color;
uniform vec4 knob_color : source_color;
uniform vec4 knob_rim : source_color;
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
	float reach = length(local_point - knob_offset);
	float px = max(0.6, fwidth(span));

	vec4 pad = vec4(base_color.rgb, 0.30 * disc(span, radius));
	pad = over(pad, arrow_color.rgb, mix(0.38, 0.62, press_amount) * hairline(span, radius - 0.6, 0.35));
	// Where a walk becomes a run: of use only while the thumb is down.
	pad = over(pad, arrow_color.rgb, 0.26 * press_amount * hairline(span, radius * 0.62, 0.3));
	// Four small marks say which way is forward.
	vec2 folded = abs(local_point);
	float far = max(folded.x, folded.y);
	float mark = 1.0 - smoothstep(-px, px, max(min(folded.x, folded.y) - (radius - 8.0 - far) * 0.9, max(radius - 13.0 - far, far - radius + 8.0)));
	pad = over(pad, arrow_color.rgb, 0.50 * mark);

	float lean = smoothstep(0.55, 0.98, dot(bearing, knob_offset / max(length(knob_offset), 0.0001))) * smoothstep(0.08, 0.40, deflection);
	pad = over(pad, knob_rim.rgb, 0.95 * lean * hairline(span, radius - 0.9, 1.0));

	pad = over(pad, vec3(0.0), 0.28 * (1.0 - smoothstep(knob_radius - 2.0, knob_radius + 4.0, reach)));
	pad = over(pad, mix(knob_color.rgb, arrow_color.rgb, mix(0.10, 0.30, press_amount)), mix(0.62, 0.74, press_amount) * disc(reach, knob_radius));
	pad = over(pad, mix(arrow_color.rgb, knob_rim.rgb, press_amount), mix(0.62, 0.95, press_amount) * hairline(reach, knob_radius - 0.7, mix(0.4, 0.8, press_amount)));
	COLOR = vec4(pad.rgb, pad.a * COLOR.a);
}
