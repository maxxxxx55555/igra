// Bounce light on the things the player holds. Street lamps compete for the
// few light slots of a mesh, so the close fill is evaluated here instead.
// `fill` stays 0 while the beam and the district are both off: DARK is black.
uniform float fill : hint_range(0.0, 1.0) = 0.0;
// The street lamps round the player gathered into one: where they shine from, in the space of the eye, and in w how much of it
// arrives (scripts/world/lamp_ground.gd). A shot borrows it for the blink of its own flash.
uniform vec4 lamp_near = vec4(0.0, 1.0, 0.0, 0.0);
// 1 while a round of this gun burns at the muzzle, 0 otherwise (scripts/effects/muzzle_flare.gd).
uniform float flash = 0.0;
// A street with power throws the glow of its ground up at everything. Steel at arm's length mirrored so much of it that it turned to plaster:
// a held thing keeps this little of the dome, and takes its shape from the light below.
const vec4 HELD_SKY = vec4(0.0, 0.0, 0.0, 0.80);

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

// What a bead of rain with the normal `n` throws back to the eye: the lamp as one hot point, and nothing where no lamp burns.
vec3 held_drop(vec3 n, vec3 v) {
	float point = max(dot(n, normalize(lamp_near.xyz + v)), 0.0);
	point *= point;
	point *= point;
	return vec3(1.0, 0.76, 0.46) * (min(lamp_near.w, 1.4) * (0.05 + 0.95 * point * point * point));
}

// n and v in view space. `gloss` is the reflectance at normal incidence. The
// film curve squares dark tones, so pigments are authored paler than they read.
vec3 held_bounce(vec3 n, vec3 v, vec3 albedo, vec3 gloss, float rough, float cavity) {
	const vec3 KEY = vec3(-0.462, 0.770, 0.440);
	const vec3 COOL = vec3(0.62, 0.78, 1.0);
	const vec3 WARM = vec3(1.0, 0.88, 0.74);
	const vec3 SODIUM = vec3(1.0, 0.66, 0.30);
	float up = 0.5 + 0.5 * n.y;
	float key = max(dot(n, KEY), 0.0);
	vec3 lit = albedo * (COOL * (0.070 + 0.150 * up * up) + WARM * 0.33 * key);
	float sharp = mix(120.0, 7.0, sqrt(rough));
	float lobe = pow(max(dot(n, normalize(KEY + v)), 0.0), sharp) * (sharp + 8.0) * 0.040;
	// A soft night-sky strip overhead gives rounded steel its long highlight, and the moon a cold line along whatever turns away.
	vec3 r = reflect(-v, n);
	float strip = smoothstep(0.05, 0.85, r.y) * (1.0 - rough);
	float turned = dot(n, v);
	float rim = 1.0 - clamp(turned, 0.0, 1.0);
	// The far slope of a groove faces away from the eye: it has no rim to show.
	float graze = rim * rim * rim * smoothstep(-0.20, 0.0, turned);
	vec3 shine = gloss * (WARM * lobe * 0.20 + COOL * (strip * 0.22 + graze * up * 0.34 * (1.0 - 0.5 * rough)));
	vec3 light = (lit + shine) * fill;
	if (lamp_near.w > 0.0) {
		float facing = dot(n, lamp_near.xyz);
		// A lamp behind the player would light every flat face of a gun at once and turn blue steel to plaster: it keeps an eighth.
		float glint = pow(max(dot(n, normalize(lamp_near.xyz + v)), 0.0), sharp) * (sharp + 8.0) * 0.040;
		glint *= mix(1.0, 0.12, smoothstep(-0.10, 0.60, dot(lamp_near.xyz, v)));
		light += SODIUM * lamp_near.w * (albedo * 0.44 * max(facing, 0.0) + gloss * (0.20 * glint + 0.62 * graze * smoothstep(-0.35, 0.65, facing)));
	}
	return light * cavity;
}
