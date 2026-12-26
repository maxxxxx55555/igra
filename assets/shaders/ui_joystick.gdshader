// The movement stick as one quad: a hairline ring on the glass and a thinner one for the thumb. At rest it is two quiet lines; under the
// thumb the inner ring turns sodium and the side of the outer one it leans to lights up.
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

	// A breath of shade keeps the lines readable over a lit pool; it ends with the ring.
	vec4 pad = vec4(base_color.rgb * 0.35, 0.17 * disc(span, radius));
	pad = over(pad, vec3(0.01, 0.014, 0.02), 0.30 * (1.0 - smoothstep(0.0, 3.2, abs(span - radius))));
	pad = over(pad, arrow_color.rgb, 0.52 * hairline(span, radius, 0.7));
	// Four short cuts say which way is forward.
	vec2 folded = abs(local_point);
	float cut_ = step(max(folded.x, folded.y), radius - 4.0) * step(radius - 10.0, max(folded.x, folded.y));
	pad = over(pad, arrow_color.rgb, 0.50 * cut_ * (1.0 - smoothstep(0.4, 1.3, min(folded.x, folded.y))));

	float lean = smoothstep(0.55, 0.98, dot(bearing, knob_offset / max(length(knob_offset), 0.0001))) * smoothstep(0.08, 0.40, deflection);
	pad = over(pad, sodium.rgb * 1.12, lean * hairline(span, radius, 1.5));

	pad = over(pad, knob_color.rgb * 0.5, 0.30 * disc(reach, knob_radius));
	vec3 thumb = mix(arrow_color.rgb, knob_rim.rgb, press_amount);
	pad = over(pad, thumb, mix(0.72, 1.0, press_amount) * hairline(reach, knob_radius, mix(0.8, 1.3, press_amount)));
	pad = over(pad, thumb, mix(0.55, 1.0, press_amount) * disc(reach, 2.0));
	COLOR = vec4(pad.rgb, pad.a * COLOR.a);
}
