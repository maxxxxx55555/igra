shader_type canvas_item;

uniform vec4 outline_color : source_color = vec4(0.0235294, 0.0588235, 0.0745098, 0.95);
uniform vec4 fg_color : source_color = vec4(0.88, 0.76, 0.44, 1.0);
uniform float outline_px : hint_range(0.5, 3.0, 0.25) = 1.5;
uniform bool use_fg_override = true;

varying vec4 v_tint;

void vertex() {
	v_tint = COLOR;
}

void fragment() {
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
	float edge = clamp(max(ring, diag), 0.0, 1.0);
	float fill_mask = clamp(a * 1.28, 0.0, 1.0);
	vec3 fill_rgb = use_fg_override ? fg_color.rgb : v_tint.rgb;
	vec3 out_rgb = mix(outline_color.rgb, fill_rgb, fill_mask);
	float out_a = max(fill_mask, edge * outline_color.a) * v_tint.a;
	COLOR = vec4(out_rgb, out_a);
}
