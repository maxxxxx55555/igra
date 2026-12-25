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
	vec3 n = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	// Its pigments sit in the toe of the film curve like those of the gloves: lifted, and rolled off before the torch can bleach them.
	vec3 near = held_bounce(n, VIEW, v_metal.rgb * mix(3.4, 2.0, brass), v_metal.rgb * mix(0.40, 2.6, brass), mix(0.62, 0.34, brass), 1.0);
	// One hard glint as the brass turns through the light of the lamp or of its own shot.
	ALBEDO = near / (1.0 + 2.2 * max(near.r, near.g)) + 0.60 * brass * held_drop(n, VIEW) * v_metal.r * 3.3;
}
