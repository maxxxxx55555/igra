// contact_shadow.gdshader — GL Compatibility / mobile-safe, single pass.
// Soft radial blob decal: grounds props (crates, poles, benches) where
// SSAO is off (mobile) and tightens contact even where SSAO is on.
// Apply to a horizontal QuadMesh/PlaneMesh ~0.02 m above the ground,
// scaled to the prop footprint. Own the fade so scene fog cannot expose the quad.
// Uniforms: strength = master opacity (0 disables); softness = edge falloff.
// Usage (wiring spec W6): street_props/city_decorator stamp one per prop;
// OFF on mobile-low (draw-call budget).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;

uniform vec4 shadow_color : source_color = vec4(0.02, 0.027, 0.043, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.55;
uniform float softness : hint_range(0.1, 1.0) = 0.45;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	// Tight contact heel and a broad penumbra; no flat core or cutoff.
	float toe = 1.0 - smoothstep(0.0, 0.14 + 0.25 * softness, r2);
	float veil = max(0.0, 1.0 - r2);
	float depth_fade = 1.0 - smoothstep(17.0, 39.0, -VERTEX.z);
	// The night exposure multiplies this colour by about ten: at full strength the blob came out as a blue pool of light.
	ALBEDO = shadow_color.rgb * 0.04;
	ALPHA = min(0.94, 1.28 * strength * depth_fade * (0.58 * toe + 0.42 * veil * veil));
}
