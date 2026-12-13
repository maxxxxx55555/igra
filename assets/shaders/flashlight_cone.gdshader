// flashlight_cone.gdshader — GL Compatibility / mobile-safe, single pass.
// Soft volumetric-look cone mesh for tactical flashlight beam.
// UV.y = 0 at bezel lens, 1 at far end. Unshaded additive; smooth axial,
// radial Fresnel and seam-free edge fade.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 beam_color : source_color = vec4(1.0, 0.886, 0.690, 1.0); // #ffe2b0
uniform float intensity : hint_range(0.0, 4.0) = 0.44;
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
	v_strength = intensity * (1.0 + flicker * sin(TIME * 7.0) * sin(TIME * 4.3));
}

void fragment() {
	float near_in = smoothstep(0.0, 0.05, UV.y);
	float far_out = 1.0 - smoothstep(0.68, 1.0, UV.y);
	float axial = pow(clamp(1.0 - UV.y, 0.0, 1.0), min(axial_pow, 1.35)) * near_in * far_out;
	float edge = smoothstep(0.14, 0.86, abs(dot(NORMAL, VIEW)));
	float fresnel = edge * mix(1.0, sqrt(edge), edge_soft);
	float mist = 0.92 + v_mist * sin(UV.y * 7.5 - TIME * 0.7);
	float a = clamp(axial * fresnel * mist * v_strength, 0.0, 0.11);
	ALBEDO = beam_color.rgb;
	ALPHA = a;
}
