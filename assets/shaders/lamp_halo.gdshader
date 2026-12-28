// The glow a lit lamp hangs in the wet air round its head (scripts/world/street_props.gd, one MultiMesh). A billboard, additive, no
// texture: a small hot heart in a wide sodium skirt. It swells with distance, so the restored lamps lead down a street as beads.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

// Dark on purpose: see lamp_cone.gdshader.
uniform vec3 amber : source_color = vec3(0.340, 0.166, 0.048);
uniform float strength : hint_range(0.0, 1.0) = 0.0;

varying flat float v_gain;

void vertex() {
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	float metres = length(centre);
	// The strike of a lamp scales its instance (streetlight_3d.gd).
	float size = length(MODEL_MATRIX[0].xyz) * mix(1.0, 2.1, smoothstep(12.0, 60.0, metres));
	v_gain = smoothstep(0.6, 3.0, metres) * mix(1.0, 0.62, smoothstep(20.0, 70.0, metres));
	// A hand nearer than the lamp, so the shade does not cut the glow in half.
	vec3 at = centre * (1.0 - min(0.32 / max(metres, 0.01), 0.3));
	POSITION = PROJECTION_MATRIX * vec4(at + vec3(VERTEX.xy * size, 0.0), 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r2 = dot(q, q);
	float rim = max(0.0, 1.0 - r2);
	float heart = 1.0 / (1.0 + 72.0 * r2);
	float skirt = 1.0 / (1.0 + 9.0 * r2);
	ALBEDO = amber * (1.0 + 1.55 * heart + 0.25 * skirt);
	ALPHA = strength * v_gain * rim * rim * (0.28 * rim + 0.98 * heart + 0.10 * skirt);
}
