// flashlight_cone.gdshader — GL Compatibility / mobile-safe, single pass.
// Soft volumetric-look cone mesh for tactical flashlight beam.
// UV.y = 0 at bezel lens, 1 at far end. Unshaded additive; smooth axial,
// radial Fresnel and seam-free edge fade.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 beam_color : source_color = vec4(0.941, 0.769, 0.424, 1.0); // #f0c46c
uniform float intensity : hint_range(0.0, 4.0) = 0.56;
uniform float axial_pow : hint_range(0.25, 8.0) = 1.55;
uniform float edge_soft : hint_range(0.0, 1.0) = 0.72;
uniform float flicker : hint_range(0.0, 0.5) = 0.04;

void fragment() {
	float near_in = smoothstep(0.0, 0.08, UV.y);
	float axial = pow(clamp(1.0 - UV.y, 0.0, 1.0), axial_pow) * near_in;
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(smoothstep(0.0, 0.95, ndotv), mix(1.0, 2.4, clamp(edge_soft, 0.0, 1.0)));
	float fl = 1.0 + flicker * (sin(TIME * 11.0) * sin(TIME * 7.3));
	float a = clamp(axial * fresnel * fl * intensity, 0.0, 0.42);
	ALBEDO = beam_color.rgb * a;
	ALPHA = a;
}
