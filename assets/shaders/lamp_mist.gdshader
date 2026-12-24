// Mist that drifts through the light of a lamp at the height of a shin (scripts/world/district_dressing.gd, "LampPools"): one flat
// sheet a lamp, seen almost edge on. Additive, no texture; nothing of it is drawn while the street is dark.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

// Dark on purpose: see lamp_cone.gdshader.
uniform vec3 amber : source_color = vec3(0.320, 0.176, 0.066);
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform bool weather_motion = false;

varying highp vec2 v_air;
varying flat float v_gain;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0)), u.x), u.y);
}

void vertex() {
	float drift = weather_motion ? TIME : 0.0;
	v_air = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz * vec2(0.52, 0.74) + drift * vec2(0.060, 0.034);
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	float d2 = dot(centre, centre);
	v_gain = 1.0 - smoothstep(1296.0, 2704.0, d2);
	if (d2 >= 2704.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float lit = max(0.0, 1.0 - dot(q, q));
	float depth = -VERTEX.z;
	float air = strength * v_gain * lit * lit * smoothstep(1.4, 5.0, depth);
	ALBEDO = amber;
	ALPHA = 0.0;
	if (air > 0.002) {
		float bank = 0.62 * vnoise(v_air) + 0.38 * vnoise(v_air * 2.17 + vec2(3.4, -2.2) - v_air.yx * 0.3);
		// The flatter the eye looks through the sheet, the more of it lies on the line of sight.
		float path = min(0.22 / max(abs(dot(NORMAL, VIEW)), 0.05), 2.4);
		ALPHA = min(air * path * smoothstep(0.34, 0.78, bank), 0.6);
	}
}
