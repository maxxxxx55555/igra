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

float disc(vec2 point, float radius) {
	return 1.0 - smoothstep(radius - 0.6, radius + 0.6, length(point));
}

float ring(vec2 point, float radius, float width) {
	return 1.0 - smoothstep(width * 0.5 - 0.5, width * 0.5 + 0.5, abs(length(point) - radius));
}

vec4 over(vec4 background, vec3 color, float alpha) {
	float combined_alpha = alpha + background.a * (1.0 - alpha);
	vec3 combined_rgb = color * alpha + background.rgb * background.a * (1.0 - alpha);
	return vec4(combined_rgb / max(combined_alpha, 0.0001), combined_alpha);
}

void fragment() {
	vec2 point = local_point;
	float radius = min(pad_size.x, pad_size.y) * 0.5;
	vec4 pad = vec4(0.0);
	pad = over(pad, base_color.rgb, 0.56 * disc(point, radius));
	pad = over(pad, base_inner.rgb, 0.42 * disc(point, radius * 0.84));
	// One glass disc. The top lip catches the lamp even when idle;
	// the inner halo responds to a stationary thumb as well as a drag.
	float top = smoothstep(0.15, 0.96, -point.y / max(radius, 1.0));
	float halo = smoothstep(0.68, 1.0, length(point) / max(radius, 1.0));
	pad = over(pad, sodium.rgb, press_amount * 0.24 * halo * disc(point, radius));
	pad = over(pad, mix(base_rim.rgb, knob_rim.rgb, top), (0.38 + top * 0.40) * ring(point, radius - 1.0, 1.5));
	pad = over(pad, base_rim.rgb, 0.16 * ring(point, radius * 0.84, 1.0));
	for (int index = 0; index < 4; index++) {
		float angle = float(index) * 1.570796327;
		vec2 direction = vec2(sin(angle), -cos(angle));
		vec2 perpendicular = vec2(-direction.y, direction.x);
		float behind_tip = radius * 0.74 + 4.0 - dot(point, direction);
		float triangle_edge = max(-behind_tip, max(behind_tip - 5.175, abs(dot(point, perpendicular)) - behind_tip * 0.869565));
		float arrow = 1.0 - smoothstep(-0.6, 0.6, triangle_edge);
		float lit_arrow = step(0.15, deflection) * step(0.65, dot(knob_offset / max(length(knob_offset), 0.0001), direction));
		pad = over(pad, mix(arrow_color.rgb, sodium.rgb, lit_arrow), mix(0.42, 0.85, lit_arrow) * arrow);
	}
	float glow = step(0.02, deflection) * (0.25 + 0.55 * clamp(deflection, 0.0, 1.0));
	pad = over(pad, sodium.rgb, glow * ring(point, max(2.0, radius - 3.5), 2.0));
	vec2 knob = point - knob_offset;
	pad = over(pad, base_color.rgb, 0.60 * disc(knob - vec2(0.0, 2.0), knob_radius));
	float sheen = 1.0 - smoothstep(0.0, 1.3, length(knob / knob_radius + vec2(0.30, 0.64)));
	pad = over(pad, knob_color.rgb + knob_rim.rgb * sheen * 0.14, 0.94 * disc(knob, knob_radius));
	pad = over(pad, knob_rim.rgb, mix(0.46, 0.92, step(0.05, deflection)) * ring(knob, knob_radius - 1.0, 1.6));
	pad = over(pad, sodium.rgb, (0.22 + 0.35 * press_amount) * disc(knob, knob_radius * 0.32));
	COLOR *= pad;
}
