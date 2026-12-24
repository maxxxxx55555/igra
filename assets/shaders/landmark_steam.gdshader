// Vapour over the cooling towers, the one sign of life that is seen from the whole town. UV2.x tells the two plumes apart.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, shadows_disabled, cull_disabled;

#include "res://assets/shaders/far_plane.gdshaderinc"

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 foot_light = vec3(0.330, 0.225, 0.138);
uniform vec3 sky_light = vec3(0.088, 0.118, 0.148);

varying flat float which;
varying float away;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float drift(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	which = UV2.x;
	away = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	POSITION = fold_far(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), PROJECTION_MATRIX);
}

void fragment() {
	// UV.y runs from the mouth of the tower up; the wind bends the column over and pulls it apart.
	float up = 1.0 - UV.y;
	float t = TIME * 0.055 + which * 7.0;
	float bend = 0.30 * up * up + 0.05 * sin(up * 5.0 - t * 4.0);
	float across = (UV.x - 0.30 - bend) / mix(0.17, 0.34, up);
	vec2 at = vec2(across * mix(1.1, 2.0, up) + which * 13.0, up * 4.2 - t * 3.0);
	float puff = drift(at * 1.7) * 0.55 + drift(at * 3.9 + vec2(0.0, -t)) * 0.30 + drift(at * 8.3 + vec2(t, -t * 2.0)) * 0.15;
	float body = 1.0 - smoothstep(0.30, 1.0, abs(across) + 0.62 * (puff - 0.42));
	float thin = smoothstep(0.0, 0.06, up) * (1.0 - smoothstep(0.35, 1.0, up));
	float lit = clamp(0.5 - 0.42 * across + 0.9 * (puff - 0.5), 0.0, 1.0);
	ALBEDO = mix(sky_light, foot_light, (1.0 - smoothstep(0.0, 0.50, up)) * (0.25 + 0.75 * lit)) * (0.62 + 0.76 * lit);
	ALPHA = clamp(body * thin * strength * (0.42 + 0.58 * puff) * exp(-away * 0.0040), 0.0, 1.0);
}
