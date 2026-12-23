// World-space water shared by the persistent pools and the rain-only road film.
#include "res://assets/env/night_points.gdshaderinc"

uniform float rain_motion : hint_range(0.0, 1.0) = 0.0;

// One crest and its falling back face. With the centre in [.38,.62] and
// the outer radius < .37, a ring always dies before it reaches a cell edge.
vec2 drop_slope(vec2 grid, float clock) {
	highp vec3 seed = star_seed(floor(grid));
	highp vec2 d = fract(grid) - (0.38 + 0.24 * seed.xy);
	float age = fract(clock + seed.z);
	float r = length(d);
	float wave = clamp((r - (0.025 + 0.29 * age)) * 20.0, -1.0, 1.0);
	float envelope = (1.0 - wave * wave) * (1.0 - age);
	// d supplies the radial slope and vanishes at impact, no divide by r.
	return d * (wave * envelope * envelope);
}

// Absorption in the perimeter stays below the shallow centre. At grazing
// incidence the water takes over; never lay a second opaque rim underneath.
float film_opacity(float water, float damp, float fresnel) {
	return mix(0.22 * damp, mix(0.38, 0.86, fresnel), water);
}

vec3 film_normal(vec3 base, vec2 xz, float coverage, float footprint, float clock, mat3 view, out float glint) {
	glint = 0.0;
	float activity = rain_motion * coverage * (1.0 - smoothstep(0.018, 0.052, footprint));
	if (activity <= 0.001) {
		return base;
	}
	vec2 fine = vec2(xz.x + xz.y, xz.y - xz.x) * 1.29 + vec2(37.2, 17.8);
	vec2 small = drop_slope(fine, clock * 1.41);
	vec2 slope = drop_slope(xz * 1.12, clock * 0.94)
			+ 0.46 * vec2(small.x - small.y, small.x + small.y);
	// A slim, sky-facing arc on each ring, not a uniform glow on the pool.
	// Reuse the filtered slope; dry and motion-disabled water have none.
	glint = smoothstep(0.003, 0.019, dot(slope, moon_direction.xz)) * activity;
	return normalize(base + view * vec3(slope.x, 0.0, slope.y) * (1.62 * activity));
}

// Only the brightest points in the sky survive reflection. The physical
// lights still run through Godot's own specular lobe.
vec3 night_reflection(vec3 reflected, float grazing, float footprint) {
	float alignment = dot(reflected, moon_direction);
	float moon = smoothstep(0.9988, 0.99982, alignment) + 0.10 * smoothstep(0.982, 0.9995, alignment);
	float stars = 0.0;
	if (footprint < 0.042 && reflected.y > 0.1) {
		highp vec2 grid = reflected.xz * (68.0 / (1.0 + reflected.y));
		vec3 seed = star_seed(floor(grid));
		vec2 offset = fract(grid) - (0.19 + 0.62 * seed.xy);
		stars = smoothstep(0.95, 1.0, seed.z) * (1.0 - smoothstep(0.0, 0.024, dot(offset, offset)));
		stars *= 1.0 - smoothstep(0.013, 0.042, footprint);
	}
	// The ACES shoulder compresses narrow highlights. Meter only the
	// reflected sources, not the intervening black water.
	float specular = (0.16 + 0.84 * grazing) * (1.62 * moon + 0.72 * stars);
	return vec3(0.61, 0.78, 1.0) * (0.004 * grazing + specular);
}

vec3 water_sheen(vec2 xz, float water, float fresnel, float footprint, float clock, float glint) {
	// Keep linear sky radiance visible in the Compatibility sRGB framebuffer.
	vec3 sheen = vec3(0.14, 0.21, 0.30) * water * (0.03 * fresnel + 0.015 * glint);
	if (OUTPUT_IS_SRGB) {
		sheen = 0.59 * sqrt(sheen);
	}
	// Filter fine wave crests before they become subpixel at distance.
	float phase = dot(xz, vec2(9.0, 37.0)) + 2.0 * sin(dot(xz, vec2(5.4, -3.2))) + clock * rain_motion;
	float crest = smoothstep(0.84, 1.0, sin(phase)) * (1.0 - smoothstep(0.018, 0.052, footprint));
	float breakup = sin(dot(xz, vec2(21.4, 5.3)) - clock * rain_motion + sin(phase * 0.67));
	sheen *= 1.0 + crest * (0.65 + 2.1 * smoothstep(-0.6, 0.85, breakup));
	return sheen;
}
