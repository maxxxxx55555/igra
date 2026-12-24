// A square of old tar (scripts/world/street_builder.gd, RoadDamageMM). It only takes light away from the road under it: black laid on thinly, so the
// passes the renderer adds for a lamp add nothing, and the patch is as dark as its street, never a hole in the pool of a lamp. No texture, no light.
shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_back, fog_disabled, shadows_disabled;

uniform float depth_of_tone : hint_range(0.0, 1.0) = 0.21;

varying highp vec2 v_at;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(cell), hash21(cell + vec2(1.0, 0.0)), f.x),
		mix(hash21(cell + vec2(0.0, 1.0)), hash21(cell + vec2(1.0)), f.x), f.y);
}

void vertex() {
	v_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 q = abs(UV * 2.0 - 1.0);
	float coarse = value_noise(v_at * 2.3);
	float ragged = coarse * 0.62 + value_noise(v_at * 8.7) * 0.38 - 0.5;
	// Cut square with a saw, then eaten at the corners by the wheels. A line of bitumen seals the cut; without it the patch reads as a shadow.
	float edge = max(q.x, q.y) - 0.72 + 0.30 * smoothstep(0.40, 0.72, min(q.x, q.y)) + ragged * 0.15;
	float soft = max(fwidth(edge), 0.012);
	float patch_of = 1.0 - smoothstep(-soft, soft, edge);
	float seam = (1.0 - smoothstep(0.018, 0.018 + 1.5 * soft, abs(edge + 0.012))) * (0.45 + 0.75 * coarse);
	float tone = depth_of_tone * (0.60 + 0.80 * ragged + 0.40 * coarse) * patch_of + 0.22 * seam;
	ALBEDO = vec3(0.0);
	ALPHA = min(tone, 0.6) * (1.0 - smoothstep(0.90, 1.0, max(q.x, q.y))) * (1.0 - smoothstep(26.0, 44.0, -VERTEX.z));
}
