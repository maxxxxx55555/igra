// The arc of a relay that takes the load again (scripts/effects/vfx_pool.gd): a few threads of blue-white plasma that find a new way across the
// gap with every discharge, and the glow they throw into the wet air. A card that faces the camera; arithmetic only.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform float heat : hint_range(0.0, 1.5) = 0.0;
uniform float shot = 0.0;

float roll(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

float wander(float x) {
	float i = floor(x);
	return mix(roll(i), roll(i + 1.0), fract(x)) - 0.5;
}

void vertex() {
	vec3 centre = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	// Drawn over the pole it plays on.
	VERTEX = centre + vec3(VERTEX.xy * length(MODEL_MATRIX[0].xyz), 0.22);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float y = p.y * 1.9;
	float ends = clamp(1.0 - y * y, 0.0, 1.0);
	vec3 light = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		float id = float(i) * 19.7 + shot * 53.0;
		float reach = step(float(i) * 0.24, roll(id + 3.0) + 0.24);
		float x = (wander(y * 2.6 + id) * 0.62 + wander(y * 7.0 + id * 1.7) * 0.26 + wander(y * 19.0 + id * 2.3) * 0.10) * sqrt(ends);
		float off = abs(p.x - x);
		float thread = 0.0042 / (off + 0.0042);
		light += (vec3(0.74, 0.86, 1.0) * pow(thread, 1.45) + vec3(0.030, 0.056, 0.110) * exp(-off * 11.0)) * reach * step(0.001, ends) * (i == 0 ? 1.0 : 0.45);
	}
	// The gap itself, and the air round it.
	float metres = length(p);
	light += vec3(0.022, 0.036, 0.064) * exp(-metres * metres * 6.0) * (1.0 - smoothstep(0.7, 1.0, metres));
	ALBEDO = light * heat;
}
