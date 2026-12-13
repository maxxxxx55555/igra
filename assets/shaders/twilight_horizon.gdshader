// World-space night dome. All celestial detail is additive over smooth airlight:
// no compression blocks, moving noise, extra geometry or screen copies.
shader_type sky;

uniform highp vec3 moon_direction = vec3(-0.3349219, 0.5150381, -0.7890267);

vec3 star_seed(vec2 cell) {
	highp vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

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
	return point * mag * (0.044 + 0.055 * mag * mag);
}

void sky() {
	float altitude = EYEDIR.y;
	float mist = 1.0 - smoothstep(0.0, 0.50, abs(altitude));
	vec3 night = mix(vec3(0.0020, 0.0031, 0.0068), vec3(0.011, 0.017, 0.023), mist);
	// Chord distance is stable even at the centre of a small lunar disc.
	highp vec3 delta = (EYEDIR - moon_direction) / 0.031;
	highp float r2 = dot(delta, delta);
	float corona = 1.0 / (1.0 + r2 * 0.24);
	float stars = starlight(EYEDIR) * smoothstep(0.065, 0.38, altitude);
	night += vec3(0.88, 0.92, 1.0) * (stars * (1.0 - corona));
	night += vec3(0.009, 0.013, 0.019) * corona;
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
		vec2 p = delta.xy;
		vec2 sea = p - vec2(-0.32, 0.18);
		vec2 bay = p - vec2(0.24, 0.33);
		float maria = 1.0 - smoothstep(0.02, 0.23, dot(sea, sea));
		maria += 1.0 - smoothstep(0.01, 0.12, dot(bay, bay));
		float phase = 1.0 - 0.18 * maria - 0.19 * radius_sq + 0.11 * (p.x - p.y);
		night = mix(night, vec3(0.088, 0.092, 0.095) * phase, disc);
	}
	COLOR = night;
}
