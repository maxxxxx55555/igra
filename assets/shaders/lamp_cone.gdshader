// LampDetails' additive sodium cone with the same near/mid response.
// Beyond 48 m reject the entire instance before transparent rasterization.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

// LampDetails writes its district tint at every stage. Anchor the spectrum
// to sodium without discarding that small district-to-district variation.
uniform vec3 sodium_color : source_color = vec3(0.90980, 0.65882, 0.27451); // #e8a846
uniform vec3 cone_color : source_color = vec3(0.90980, 0.65882, 0.27451);
uniform float mesh_height = 1.0;
uniform float intensity : hint_range(0.0, 0.45) = 0.13;
uniform float fresnel_power : hint_range(1.0, 5.0) = 2.5;
uniform float vertical_fade : hint_range(0.5, 4.0) = 1.9;

varying flat float v_distance_gain;
varying float v_along;

void vertex() {
	v_along = clamp(0.5 - VERTEX.y / mesh_height, 0.0, 1.0);
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	float d2 = dot(centre, centre);
	// A cone touching the camera is a sheet of triangles, not a distant shaft.
	// Extinguish that shell before its near plane can cut diagonally across the sky.
	v_distance_gain = smoothstep(9.0, 56.25, d2) * (1.0 - smoothstep(1444.0, 2304.0, d2));
	if (d2 >= 2304.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	float axial_pixel = min(fwidth(v_along) * 0.5, 0.04);
	float head = smoothstep(0.012 - axial_pixel, 0.15 + axial_pixel, v_along);
	float tail = (1.0 - smoothstep(0.65, 0.96, v_along)) * pow(1.0 - v_along, vertical_fade * 0.55);
	float mu = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float edge = smoothstep(0.09 + min(fwidth(mu), 0.07), 0.84, mu) * pow(mu, fresnel_power * 0.55);
	// Dense air just below the shade picks up more of the wick colour.
	float wick = (1.0 - smoothstep(0.12, 0.56, v_along)) * edge;
	ALBEDO = mix(sodium_color, cone_color, 0.10) * mix(vec3(0.87, 0.83, 0.75), vec3(1.09, 1.0, 0.88), wick);
	// Additive blend multiplies by alpha once; no squared density or lit DARK stage.
	ALPHA = 0.63 * intensity * head * tail * edge * v_distance_gain * smoothstep(1.2, 3.5, -VERTEX.z);
}
