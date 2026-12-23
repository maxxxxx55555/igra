// flashlight_cone.gdshader — GL Compatibility / mobile-safe, single pass.
// Soft volumetric-look cone mesh for tactical flashlight beam.
// The hand mesh uses lengthwise UVs; the third-person CylinderMesh has a
// cap UV atlas. Measure that mesh along local Y so its end is always black.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 beam_color : source_color = vec4(1.0, 0.886, 0.690, 1.0); // #ffe2b0
uniform float intensity : hint_range(0.0, 4.0) = 0.024;
uniform float cylinder_height = 0.0;
uniform float axial_pow : hint_range(0.25, 8.0) = 1.55;
uniform float edge_soft : hint_range(0.0, 1.0) = 0.88;
uniform float mist_motion : hint_range(0.0, 1.0) = 1.0;
uniform float flicker : hint_range(0.0, 0.5) = 0.025;

// Both end rings share the same angular phase. Interpolate the
// two-lobed modulation over the existing slices, not over the axis.
varying float v_mist;
varying float v_along;
varying flat float v_strength;

void vertex() {
	v_along = cylinder_height > 0.0 ? clamp(0.5 - VERTEX.y / max(cylinder_height, 0.001), 0.0, 1.0) : UV.y;
	v_mist = 0.08 * mist_motion * cos(UV.x * 12.5663706 + TIME * 0.35);
	v_strength = intensity * (1.0 + mist_motion * flicker * sin(TIME * 7.0) * sin(TIME * 4.3));
}

void fragment() {
	float near_in = smoothstep(0.0, 0.14, v_along) * smoothstep(0.0324, 0.2304, dot(VERTEX, VERTEX));
	// Start the tail before the mesh's far ring; the end cap must not print.
	float far_out = 1.0 - smoothstep(0.18, 0.86, v_along);
	float axial = pow(clamp(1.0 - v_along, 0.0, 1.0), axial_pow) * near_in * far_out;
	// Projected thickness: the centre ray crosses the full mist column,
	// the silhouette only grazes it. No opaque rim or flat clipped centre.
	float incidence = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	// Filter the grazing shoulder over its projected pixel footprint;
	// give it a transparent band before either polygon silhouette.
	float band = 0.045 + min(fwidth(incidence), 0.065);
	float shoulder = smoothstep(band, mix(0.44, 0.76, edge_soft), incidence);
	float column = incidence * shoulder * mix(0.64, 1.0, shoulder);
	float mist = 0.94 + v_mist;
	ALBEDO = beam_color.rgb * mix(vec3(0.88, 0.82, 0.70), vec3(1.0, 0.98, 0.92), column);
	EMISSION = vec3(0.0);
	float density = max(0.0, axial * column * mist * v_strength);
	ALPHA = density / (1.0 + 34.0 * density);
}
