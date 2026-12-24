// The soft light that stands behind the crown of a landmark once its district has power.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled, shadows_disabled;

#include "res://assets/shaders/far_plane.gdshaderinc"

uniform vec4 tint : source_color = vec4(0.79, 0.63, 0.29, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	POSITION = fold_far(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), PROJECTION_MATRIX);
}

void fragment() {
	// Wide shoulders and no heart: with one it hung in the sky like a second moon.
	float falloff = 1.0 - smoothstep(0.0, 1.0, length(UV * 2.0 - 1.0));
	ALBEDO = tint.rgb * vec3(1.0, 0.80, 0.60) * (strength * 0.34 * falloff);
	ALPHA = falloff;
}
