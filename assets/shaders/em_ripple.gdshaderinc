// The mains answer whatever walks past them: a dip that travels outward from
// the source, bulb by bulb. It only ever takes light away, so a dead lamp stays dead.
// EMAnomalyDirector writes both uniforms; its gain_at() is the same curve for real lights.
global uniform vec4 em_source; // xyz: where it stands, w: strength 0..1
global uniform float em_clock; // cycles, 0..1

float em_gain(vec3 at) {
	float gap = distance(at, em_source.xyz);
	float near = em_source.w * clamp(1.0 - gap / 22.0, 0.0, 1.0);
	float wave = 0.5 + 0.5 * sin(6.2831853 * (em_clock - gap / 7.0));
	return 1.0 - 0.8 * near * smoothstep(0.35, 1.0, wave);
}
