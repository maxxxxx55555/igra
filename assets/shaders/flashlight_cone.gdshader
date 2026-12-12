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
uniform float flicker : hint_range(0.0, 0.5) = 0.025;

void fragment() {
	float near_in = smoothstep(0.0, 0.05, UV.y);
	float far_out = smoothstep(1.0, 0.68, UV.y);
	float axial = pow(clamp(1.0 - UV.y, 0.0, 1.0), min(axial_pow, 1.35)) * near_in * far_out;
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(smoothstep(0.14, 0.86, ndotv), mix(1.0, 1.5, clamp(edge_soft, 0.0, 1.0)));
	float mist = 0.92 + 0.08 * sin(UV.y * 7.5 - TIME * 0.7) * cos(UV.x * 12.566 + TIME * 0.35);
	float fl = 1.0 + flicker * (sin(TIME * 7.0) * sin(TIME * 4.3));
	float a = clamp(axial * fresnel * mist * fl * intensity, 0.0, 0.11);
	ALBEDO = beam_color.rgb;
	ALPHA = a;
}
