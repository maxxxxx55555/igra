// Vapour over the cooling towers, the one sign of life that is seen from the whole town. UV2.x tells the two plumes apart.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, shadows_disabled, cull_disabled;

#include "res://assets/shaders/far_plane.gdshaderinc"

uniform float strength : hint_range(0.0, 1.0) = 0.0;
// Water vapour has no colour of its own. The night sky fills it, the moon draws the edge of each billow, and of the lamps far
// below only a breath of amber reaches its foot: any more, and against a blue sky the plume burns like a torch.
uniform vec3 sky_light = vec3(0.092, 0.116, 0.142);
uniform vec3 moon_light = vec3(0.205, 0.242, 0.282);
uniform vec3 bounce = vec3(0.070, 0.048, 0.026);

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
	float bend = 0.30 * up * up + 0.05 * up * sin(up * 5.0 - t * 4.0);
	// It leaves the tower as wide as the mouth and swells at once: a narrow tongue over a lit rim is a flame.
	float across = (UV.x - 0.30 - bend) / mix(0.172, 0.330, sqrt(up));
	vec2 at = vec2(across * mix(0.8, 1.3, up) + which * 13.0, up * 3.0 - t * 3.0);
	float slow = drift(at * 1.3);
	vec2 curl = at * 2.3 + vec2(0.9 * slow, -t);
	float fold = drift(curl);
	float puff = slow * 0.52 + fold * 0.34 + drift(at * 5.3 + vec2(t, -t * 2.0)) * 0.14;
	// One column at the mouth; only higher up does the wind pick it apart.
	float torn = mix(0.45, 1.0, smoothstep(0.05, 0.60, up));
	float body = 1.0 - smoothstep(0.30, 1.05, abs(across) - 0.70 * torn * (puff - 0.5));
	float thin = smoothstep(0.0, 0.035, up) * (1.0 - smoothstep(0.18, 0.92, up));
	// The side of a billow that turns to the moon, by the slope of the fold toward it.
	float lit = clamp(0.44 - 0.24 * across + 0.60 * (fold - drift(curl + vec2(-0.42, 0.42))), 0.0, 1.0);
	ALBEDO = mix(sky_light, moon_light, lit) * (0.78 + 0.44 * puff) + bounce * ((1.0 - smoothstep(0.0, 0.34, up)) * (1.0 - 0.5 * lit));
	ALPHA = clamp(body * thin * strength * mix(1.05, 1.55 * puff, torn) * exp(-away * 0.0040), 0.0, 1.0);
}
