// flashlight_cone.gdshader — GL Compatibility / mobile-safe, single pass.
// Soft volumetric-look cone mesh for tactical flashlight beam.
// UV.y = 0 at bezel lens, 1 at far end. Unshaded additive; smooth axial,
// radial Fresnel and seam-free edge fade.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 beam_color : source_color = vec4(1.0, 0.886, 0.690, 1.0); // #ffe2b0
uniform float intensity : hint_range(0.0, 4.0) = 0.024;
uniform float axial_pow : hint_range(0.25, 8.0) = 1.55;
uniform float edge_soft : hint_range(0.0, 1.0) = 0.88;
uniform float mist_motion : hint_range(0.0, 1.0) = 1.0;
uniform float flicker : hint_range(0.0, 0.5) = 0.025;

// Both end rings share the same angular phase. Interpolate the
// two-lobed modulation over the existing slices, not over the axis.
varying float v_mist;
varying flat float v_strength;

void vertex() {
	v_mist = 0.08 * mist_motion * cos(UV.x * 12.5663706 + TIME * 0.35);
	v_strength = intensity * (1.0 + mist_motion * flicker * sin(TIME * 7.0) * sin(TIME * 4.3));
}

// Two drifting, continuously interpolated density layers. No UV.x seam
// or time-dependent texture; angular breakup is shared by both rings.
float air(float p) {
	float i = floor(p);
	vec2 h = fract(vec2(i, i + 1.0) * 0.1031);
	h *= h + 33.33;
	h = fract(h * (h + h));
	return mix(h.x, h.y, smoothstep(0.0, 1.0, fract(p))) - 0.5;
}

void fragment() {
	float near_in = smoothstep(0.0, 0.14, UV.y) * smoothstep(0.0324, 0.2304, dot(VERTEX, VERTEX));
	float far_out = 1.0 - smoothstep(0.32, 0.94, UV.y);
	float axial = pow(clamp(1.0 - UV.y, 0.0, 1.0), axial_pow) * near_in * far_out;
	// Fade both faces at the tangent, before a diagonal can reveal a mesh slice.
	float incidence = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float edge = smoothstep(0.025, mix(0.34, 0.61, edge_soft), incidence);
	float fresnel = edge * mix(1.0, edge, 0.48 * edge_soft);
	float drift = TIME * (0.16 * mist_motion);
	float axis = UV.y * 5.2 + v_mist;
	float mist = 0.94 + 0.22 * air(axis - drift) + 0.09 * air(axis * 2.73 - drift * 1.7);
	ALBEDO = beam_color.rgb;
	EMISSION = vec3(0.0);
	ALPHA = clamp(axial * fresnel * mist * v_strength, 0.0, 0.012);
}
