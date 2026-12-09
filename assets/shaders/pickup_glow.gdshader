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
	float outer_fade = 1.0 - smoothstep(0.32, 0.96, radial);
	float inner_ring = smoothstep(0.18, 0.58, radial);
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 1.8);
	// Warm brass Fresnel rim (#d99b38) without solid white center blobs.
	vec3 warm_brass = vec3(0.851, 0.608, 0.220);
	float halo = clamp(outer_fade * (0.18 + 0.82 * inner_ring) * 0.72 + fresnel * outer_fade * 0.35, 0.0, 1.0);
	ALBEDO = mix(warm_brass, clamp(v_color.rgb, vec3(0.15), vec3(0.95, 0.78, 0.44)), 0.32);
	ALPHA = clamp(halo * v_color.a * 0.42, 0.0, 0.38);
}
