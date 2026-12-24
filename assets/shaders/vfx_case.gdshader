// A spent case in the air and on the street (scripts/effects/shell_eject.gd). It belongs to the gun that threw it: the same close light
// falls on it, so brass neither glows in the dark nor burns white in the torch at arm's length.
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled;

#include "res://assets/shaders/viewmodel_fill.gdshaderinc"

varying vec4 v_metal;

void vertex() {
	// The alpha of a corner tells brass (1) from the hull of a shotgun shell (0).
	v_metal = COLOR;
}

void fragment() {
	float brass = v_metal.a;
	vec3 n = normalize(NORMAL);
	ALBEDO = held_bounce(n, VIEW, v_metal.rgb * mix(1.0, 0.42, brass), v_metal.rgb * mix(0.10, 0.85, brass), mix(0.62, 0.30, brass), 1.0);
}
