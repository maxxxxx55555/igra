// wet_asphalt.gdshader — GL Compatibility / mobile-safe, single pass.
// Wet-road surface: procedural puddle mask (no new textures), roughness
// variation, wet darkening, and a cheap screen-space reflection that is
// the Compatibility substitute for SSR (SSR is Forward+ only).
// The screen tap uses filter_linear WITHOUT mipmaps: mipmap blur reads
// show renderer-specific artifacts on Compatibility.
// Uniforms:
//   reflection_strength : float — 0 disables the screen tap entirely
//                         (mobile-low), mask + roughness still read wet.
//   wetness             : float — 0 dry .. 1 soaked (drive from weather).
// Usage (wiring spec W5): scripts/world/street_wetness.gd lays mat_wet_asphalt.tres over the road tiles
// as a blended overlay in rain, so the puddles (alpha) sit on the textured soviet_road and the dry
// road shows between them; the overlay stands a hair above the road so that the two never fight.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform vec4 puddle_color : source_color = vec4(0.03, 0.038, 0.055, 1.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.7;
uniform float puddle_scale : hint_range(0.05, 2.0) = 0.35;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.85;
uniform float distort : hint_range(0.0, 0.2) = 0.06;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	VERTEX += NORMAL * 0.004;
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = wp.xz * puddle_scale;
	// Dual-scale noise breaks tile repetition across macro puddles and micro ripples.
	float n_macro = vnoise(p * 0.38 + vec2(17.3, 9.1));
	float n_mid = vnoise(p);
	float n_micro = vnoise(p * 2.7 + 13.7);
	float n = n_macro * 0.34 + n_mid * 0.46 + n_micro * 0.20;
	float puddle = smoothstep(0.72 - wetness * 0.52, 0.84 - wetness * 0.52, n);
	float ripple = vnoise(wp.xz * 2.8 + vec2(TIME * 0.03, TIME * 0.017));
	vec3 N = normalize(NORMAL);
	vec3 V = normalize(VIEW);
	float ndotv = clamp(dot(N, V), 0.0, 1.0);
	float fres = pow(1.0 - ndotv, 2.2);
	vec3 slate_water = mix(puddle_color.rgb, vec3(0.018, 0.028, 0.044), 0.55);
	ALBEDO = slate_water;
	ROUGHNESS = mix(0.145, 0.09, clamp(fres, 0.0, 1.0));
	SPECULAR = mix(0.45, 0.62, fres);
	ALPHA = puddle * 0.88;
	if (reflection_strength > 0.001 && puddle > 0.001) {
		vec2 suv = SCREEN_UV + (vec2(ripple, vnoise(wp.xz * 2.8 - TIME * 0.021)) - 0.5) * distort * puddle;
		vec3 refl = texture(screen_tex, clamp(suv, vec2(0.001), vec2(0.999))).rgb;
		vec3 sky_sheen = vec3(0.020, 0.032, 0.048) * (0.25 + 0.75 * fres);
		EMISSION = (refl * reflection_strength * (0.42 + 0.58 * fres) + sky_sheen) * puddle;
	}
}
