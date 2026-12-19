// World-space night dome. All celestial detail is additive over smooth airlight:
// no compression blocks, moving noise, extra geometry or screen copies.
shader_type sky;

#include "res://assets/env/night_points.gdshaderinc"

float starlight(vec3 ray) {
	// Stereographic coordinates keep points round across the pole and yaw seam.
	highp vec2 grid = ray.xz * (68.0 / (1.0 + max(ray.y, 0.0)));
	vec3 seed = star_seed(floor(grid));
	highp vec2 dx = dFdx(grid);
	highp vec2 dy = dFdy(grid);
	if (seed.z <= 0.885) {
		return 0.0;
	}
	// Invert the local projection only in occupied cells. A round 1–2 px
	// point should not turn into a radial streak at the edge of a wide FOV.
	highp vec2 d = fract(grid) - (0.19 + 0.62 * seed.xy);
	highp vec2 tangent = vec2(-d.y, d.x);
	highp vec2 q = vec2(dot(tangent, dx), dot(tangent, dy));
	highp float area = max(abs(dx.x * dy.y - dx.y * dy.x), 0.000001);
	float mag = (seed.z - 0.885) / 0.115;
	float radius = 1.05 + 0.80 * mag;
	highp float limit = min(radius * radius * area, 0.0144) * area;
	float point = 1.0 - smoothstep(0.0, limit, dot(q, q));
	return point * mag * (0.032 + 0.072 * mag * mag);
}

void sky() {
	float altitude = EYEDIR.y;
	// No horizon gradient: airlight belongs to geometry, never to the void.
	vec3 night = vec3(0.00010, 0.00016, 0.00028);
	// Chord distance is stable even at the centre of a small lunar disc.
	highp vec3 delta = (EYEDIR - moon_direction) / 0.031;
	highp float r2 = dot(delta, delta);
	float corona = 1.0 / (1.0 + r2 * 0.56);
	float stars = starlight(EYEDIR) * smoothstep(0.065, 0.38, altitude);
	night += vec3(0.88, 0.92, 1.0) * (stars * (1.0 - corona));
	night += vec3(0.005, 0.007, 0.010) * corona;
	highp vec3 dx = dFdx(delta);
	highp vec3 dy = dFdy(delta);
	if (r2 < 5.0) {
		// Cancel off-axis stretching at the limb while preserving angular area.
		highp vec3 tangent = cross(EYEDIR, delta);
		highp vec2 q = vec2(dot(tangent, dx), dot(tangent, dy));
		highp float area = max(abs(dot(cross(dx, dy), EYEDIR)), 0.000001);
		float radius_sq = dot(q, q) / area;
		float limb = clamp(1.18 * sqrt(area), 0.032, 0.25);
		float disc = 1.0 - smoothstep(1.0 - limb, 1.0 + limb, radius_sq);
		// Broad low-contrast maria, confined to the disc rather than the whole dome.
		vec3 east = normalize(cross(moon_direction, vec3(0.0, 1.0, 0.0)));
		vec2 p = vec2(dot(delta, east), dot(delta, cross(east, moon_direction)));
		vec2 sea = p - vec2(-0.32, 0.18);
		vec2 bay = p - vec2(0.24, 0.33);
		float maria = 1.0 - smoothstep(0.02, 0.23, dot(sea, sea));
		maria += 1.0 - smoothstep(0.01, 0.12, dot(bay, bay));
		vec2 mare = p - vec2(0.48, -0.08);
		maria += 0.62 * (1.0 - smoothstep(0.0, 0.06, dot(mare, mare)));
		float phase = 1.0 - 0.19 * maria - 0.17 * radius_sq + 0.08 * (p.x - p.y);
		night = mix(night, vec3(0.092, 0.096, 0.099) * phase, disc);
	}
	COLOR = night;
}
