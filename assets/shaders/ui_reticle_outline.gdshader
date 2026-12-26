shader_type canvas_item;

// The hit marker is a picture with an outline (style 0). The crosshair is drawn here, so it stays sharp on every screen: 1 is a point of
// three pixels with a dark rim, 2 is four thin arms that open with the spread of the gun.
uniform vec4 outline_color : source_color = vec4(0.0235294, 0.0588235, 0.0745098, 0.95);
uniform vec4 fg_color : source_color = vec4(0.88, 0.76, 0.44, 1.0);
uniform float outline_px : hint_range(0.5, 3.0, 0.25) = 1.5;
uniform bool use_fg_override = true;
uniform int style = 0;
uniform vec2 rect_px = vec2(32.0);
// The scale of the node: it carries the spread, and it must move the arms apart without making them thicker.
uniform float zoom = 1.0;

varying vec4 v_tint;
varying vec2 local;

void vertex() {
	v_tint = COLOR;
	local = (VERTEX - rect_px * 0.5) * zoom;
}

float inside(float reach, float edge, float px) {
	return 1.0 - smoothstep(edge - px * 0.5, edge + px * 0.5, reach);
}

void fragment() {
	vec3 fill_rgb = use_fg_override ? fg_color.rgb : v_tint.rgb;
	float fill_mask;
	float edge;
	if (style == 0) {
		vec2 px = TEXTURE_PIXEL_SIZE * outline_px;
		float a = texture(TEXTURE, UV).a;
		float ring = max(
			max(texture(TEXTURE, UV + vec2(px.x, 0.0)).a, texture(TEXTURE, UV - vec2(px.x, 0.0)).a),
			max(texture(TEXTURE, UV + vec2(0.0, px.y)).a, texture(TEXTURE, UV - vec2(0.0, px.y)).a)
		);
		float diag = max(
			max(texture(TEXTURE, UV + vec2(px.x, px.y)).a, texture(TEXTURE, UV + vec2(-px.x, px.y)).a),
			max(texture(TEXTURE, UV + vec2(px.x, -px.y)).a, texture(TEXTURE, UV + vec2(-px.x, -px.y)).a)
		);
		edge = clamp(max(ring, diag), 0.0, 1.0);
		fill_mask = clamp(a * 1.28, 0.0, 1.0);
	} else {
		float px = fwidth(local.x);
		float unit = max(px, 1.0);  // never thinner than the pixels of a small phone
		float reach = length(local);
		if (style == 2) {
			vec2 p = abs(local);
			p = p.x > p.y ? p : p.yx;
			float gap = max(3.0, 5.0 + (zoom - 1.0) * 15.0);
			reach = max(abs(p.x - gap - 3.0) - 3.0, p.y - 0.75 * unit);
			fill_mask = inside(reach, 0.0, px);
			edge = inside(reach, unit, px);
		} else {
			fill_mask = inside(reach, 1.5 * unit, px);
			edge = inside(reach, 2.5 * unit, px);
		}
	}
	vec3 out_rgb = mix(outline_color.rgb, fill_rgb, fill_mask);
	float out_a = max(fill_mask, edge * outline_color.a) * v_tint.a;
	COLOR = vec4(out_rgb, out_a);
}
