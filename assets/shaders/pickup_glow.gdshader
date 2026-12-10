// pickup_glow.gdshader — GL Compatibility / mobile-safe, single pass, additive, no textures.
// The pool of light a pickup throws on the ground in place of a real light (scripts/world/contact_shadows.gd, the "PickupGlow" MultiMesh: a few quads, the nearest pickups that glow).
// The instance colour is the colour of the pickup and its alpha the strength, already faded with the distance; a soft disc, brightest in the middle.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

varying vec4 v_color;

void vertex() {
	v_color = COLOR;
}

void fragment() {
	float radial = length((UV - 0.5) * 2.0);
	float outer_fade = 1.0 - smoothstep(0.36, 0.96, radial);
	float inner_ring = smoothstep(0.24, 0.64, radial);
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.2);
	// Subtle warm brass rim (#d99b38 -> #f0c46c), never bright white blobs.
	vec3 warm_brass = vec3(0.851, 0.608, 0.220);
	vec3 warm_rim = vec3(0.941, 0.769, 0.424);
	float rim_mask = clamp(outer_fade * (0.08 + 0.92 * inner_ring) * 0.55 + fresnel * outer_fade * 0.42, 0.0, 1.0);
	vec3 tinted = mix(warm_brass, min(v_color.rgb, warm_rim), 0.22);
	ALBEDO = mix(tinted, warm_rim, fresnel * 0.35);
	ALPHA = clamp(rim_mask * v_color.a * 0.32, 0.0, 0.28);
}
