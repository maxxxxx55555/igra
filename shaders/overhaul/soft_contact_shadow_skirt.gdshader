shader_type spatial;
render_mode blend_mul, depth_draw_never, cull_back, unshaded, fog_disabled;

// Ultra-soft feathered multiplicative contact shadow skirt (zero pitch-black rectangular cutouts).

uniform float shadow_opacity : hint_range(0.0, 0.75) = 0.38;
uniform float inner_rect : hint_range(0.05, 0.42) = 0.18;
uniform float softness : hint_range(0.10, 0.48) = 0.30;

void fragment() {
	vec2 d = abs(UV - vec2(0.5));
	float edge = mix(max(d.x, d.y), length(d), 0.52);
	float mask = 1.0 - smoothstep(inner_rect, min(0.495, inner_rect + softness), edge);
	mask = mask * mask * (3.0 - 2.0 * mask);
	ALBEDO = vec3(mix(1.0, 1.0 - shadow_opacity, clamp(mask, 0.0, 1.0)));
	ALPHA = 1.0;
}
