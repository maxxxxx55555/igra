// The flash at a muzzle (scripts/effects/muzzle_flare.gd): the star of burning gas seen from behind the gun and the tongue it throws ahead.
// Arithmetic only. It lives for two frames of a phone, and every shot rolls its own shape.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float shot = 0.0;

varying flat float v_tongue;

float roll(float n) {
	return fract(sin(n * 12.9898 + shot * 78.233) * 43758.5453);
}

void vertex() {
	v_tongue = COLOR.r;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float flame;
	float core;
	if (v_tongue > 0.5) {
		// UV.y runs away from the muzzle: a leaf that opens fast and closes to a ragged point.
		float along = UV.y / mix(0.72, 1.0, roll(9.0));
		float leaf = 0.92 * sqrt(clamp(along, 0.0, 1.0)) * pow(clamp(1.0 - along, 0.0, 1.0), 0.8) * 1.6;
		leaf *= 0.86 + 0.14 * sin(along * 21.0 + shot * 40.0);
		flame = 1.0 - smoothstep(leaf * 0.45, leaf + 0.02, abs(p.x));
		core = (1.0 - smoothstep(0.0, leaf * 0.5 + 0.02, abs(p.x))) * (1.0 - smoothstep(0.10, 0.62, along));
	} else {
		float metres = length(p);
		float petal = (atan(p.y, p.x) / TAU + 0.5) * 7.0;
		float across = abs(fract(petal) - 0.5) * 2.0;
		float leaf = mix(0.34, 0.98, roll(mod(floor(petal), 7.0) + 1.0)) * mix(1.0, 0.24, pow(across, 0.62));
		flame = 1.0 - smoothstep(leaf * 0.42, leaf, metres);
		core = exp(-metres * metres * 34.0);
	}
	// The film takes white from the gas at the crown and amber from its edge.
	vec3 fire = mix(vec3(0.300, 0.098, 0.020), vec3(0.480, 0.270, 0.095), flame);
	ALBEDO = mix(fire, vec3(0.90, 0.78, 0.56), core);
	ALPHA = clamp(flame * 0.80 + core, 0.0, 1.0) * heat;
}
