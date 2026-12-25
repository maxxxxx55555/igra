// The flash at a muzzle (scripts/effects/muzzle_flare.gd): powder that still burns as it leaves the barrel, seen from behind the gun. A ragged
// ball of it hangs at the muzzle round a small white heart, a tongue runs ahead and the wet air glows round both. Arithmetic only: it lives for two frames of a phone and every shot rolls its own.
shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform float shot = 0.0;

varying flat float v_tongue;

float roll(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float gas(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(roll(i), roll(i + vec2(1.0, 0.0)), f.x), mix(roll(i + vec2(0.0, 1.0)), roll(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	v_tongue = COLOR.r;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 seed = vec2(shot * 37.0, shot * 11.0);
	float burn;
	float core;
	float halo = 0.0;
	if (v_tongue > 0.5) {
		// UV.y runs away from the muzzle. The jet swells, breaks up and is gone.
		float along = UV.y;
		float curl = gas(vec2(p.x * 2.2, along * 5.0) + seed);
		float torn = gas(vec2(p.x * 5.0 + curl * 2.0, along * 11.0) + seed * 1.7);
		float width = 0.16 + 0.62 * sqrt(along) * (1.0 - along);
		burn = 1.0 - smoothstep(width * 0.25, width, abs(p.x + (curl - 0.5) * 0.45 * along) + (torn - 0.45) * 0.34);
		burn *= 1.0 - smoothstep(0.30, 0.96, along + (torn - 0.5) * 0.55);
		core = burn * (1.0 - smoothstep(0.05, 0.62, along)) * (1.0 - smoothstep(0.0, width * 0.60, abs(p.x)));
	} else {
		float metres = length(p);
		vec2 way = p / max(metres, 0.001);
		// The gas breaks out in a few uneven lobes; it is turbulence at every size, never a star.
		float lobes = gas(way * 1.35 + seed);
		float curl = gas(p * 2.6 - way * 0.6 + seed * 2.3);
		float torn = gas(p * 6.5 + curl * 2.4 + seed);
		float reach = 0.20 + 0.66 * lobes * lobes + 0.12 * curl;
		burn = 1.0 - smoothstep(reach * 0.30, reach, metres + (torn - 0.42) * 0.30);
		core = 1.25 * exp(-metres * metres * 62.0) * (0.80 + 0.4 * curl);
		burn *= mix(0.55, 1.0, torn);
		halo = exp(-metres * metres * 7.0) * (1.0 - smoothstep(0.72, 1.0, metres));
	}
	// Dull red where it goes out, orange in the body, straw at the heart: the film makes white of more.
	vec3 fire = mix(vec3(0.030, 0.0078, 0.0016), vec3(0.235, 0.098, 0.0270), smoothstep(0.18, 0.85, burn));
	fire = mix(fire, vec3(0.540, 0.345, 0.150), smoothstep(0.70, 1.0, burn) * 0.60);
	fire = mix(fire, vec3(0.950, 0.740, 0.430), smoothstep(0.10, 0.60, core));
	fire = mix(fire, vec3(1.150, 1.060, 0.860), smoothstep(0.55, 1.05, core));
	// It goes out from the outside in: the heart is the last to cool.
	float left = clamp(burn * heat * heat + core * sqrt(heat), 0.0, 1.0);
	ALBEDO = fire * left + vec3(0.085, 0.040, 0.012) * (halo * heat);
	ALPHA = 1.0;
}
