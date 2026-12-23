// Bounce light on the things the player holds. Street lamps compete for the
// few light slots of a mesh, so the close fill is evaluated here instead.
// `fill` stays 0 while the beam and the district are both off: DARK is black.
uniform float fill : hint_range(0.0, 1.0) = 0.0;

float held_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float held_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(held_hash(i), held_hash(i + vec2(1.0, 0.0)), f.x),
			mix(held_hash(i + vec2(0.0, 1.0)), held_hash(i + vec2(1.0)), f.x), f.y);
}

// n and v in view space. `gloss` is the reflectance at normal incidence. The
// film curve squares dark tones, so pigments are authored paler than they read.
vec3 held_bounce(vec3 n, vec3 v, vec3 albedo, vec3 gloss, float rough, float cavity) {
	const vec3 KEY = vec3(-0.462, 0.770, 0.440);
	const vec3 COOL = vec3(0.62, 0.78, 1.0);
	const vec3 WARM = vec3(1.0, 0.88, 0.74);
	float up = 0.5 + 0.5 * n.y;
	float key = max(dot(n, KEY), 0.0);
	vec3 lit = albedo * (COOL * (0.075 + 0.150 * up * up) + WARM * 0.40 * key);
	float sharp = mix(120.0, 7.0, sqrt(rough));
	float lobe = pow(max(dot(n, normalize(KEY + v)), 0.0), sharp) * (sharp + 8.0) * 0.040;
	// A soft night-sky strip overhead gives rounded steel its long highlight.
	vec3 r = reflect(-v, n);
	float strip = smoothstep(0.05, 0.85, r.y) * (1.0 - rough);
	float rim = 1.0 - clamp(dot(n, v), 0.0, 1.0);
	vec3 shine = gloss * (WARM * lobe * 0.20 + COOL * strip * 0.15)
			+ COOL * (rim * rim * rim) * up * 0.0040 * (1.0 - 0.6 * rough);
	return (lit + shine) * cavity * fill;
}
