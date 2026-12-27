shader_type canvas_item;

// The print of the film: deep blacks, full colour, cold shadows against golden lamps, and a breath of the district's own palette
// (assets/textures/luts). Every step multiplies what is there, so a black pixel leaves it black.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float grain_amount : hint_range(0.0, 0.02) = 0.0045;
uniform float vignette_strength : hint_range(0.0, 0.55) = 0.24;
uniform float grade_strength : hint_range(0.0, 1.0) = 0.62;
uniform float depth : hint_range(0.0, 1.0) = 0.34;
uniform float gain : hint_range(1.0, 2.0) = 1.28;
uniform float richness : hint_range(0.0, 1.0) = 0.36;
uniform sampler2D district_lut : filter_linear, repeat_disable, hint_default_white;  // 16 slices of 16 x 16
uniform float lut_strength : hint_range(0.0, 1.0) = 0.0;
#include "res://assets/shaders/torch_falloff.gdshaderinc"

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 palette_of(vec3 c) {
	vec3 at = clamp(c, 0.0, 1.0) * 15.0;
	float slice = min(floor(at.b), 14.0);
	vec2 cell = vec2((at.r + 0.5) / 256.0, (at.g + 0.5) / 16.0);
	return mix(texture(district_lut, cell + vec2(slice / 16.0, 0.0)).rgb, texture(district_lut, cell + vec2((slice + 1.0) / 16.0, 0.0)).rgb, at.b - slice);
}

void fragment() {
	vec3 src = texture(screen_texture, SCREEN_UV).rgb;
	float luma = dot(src, vec3(0.2126, 0.7152, 0.0722));
	float lift = luma * gain / (1.0 + luma * (gain - 1.0));  // the lows come up, the lamps roll off instead of burning out
	float curve = mix(lift, lift * lift * (3.0 - 2.0 * lift), depth);
	vec3 col = src * curve / max(luma, 0.0005);
	// what is pale gains more colour than what is already full of it
	float top = max(col.r, max(col.g, col.b));
	float full = (top - min(col.r, min(col.g, col.b))) / max(top, 0.0005);
	col = max(vec3(curve) + (col - vec3(curve)) * (1.0 + richness * (1.0 - 0.62 * full)), vec3(0.0));
	if (lut_strength > 0.0) {
		vec3 local = palette_of(col);
		float tone = dot(local, vec3(0.2126, 0.7152, 0.0722));
		col = mix(col, local * curve / max(tone, 0.02), lut_strength * smoothstep(0.04, 0.22, curve));
	}
	vec3 cool_shadow = vec3(0.86, 0.985, 1.12);
	vec3 warm_amber = vec3(1.08, 0.955, 0.80);
	col *= mix(vec3(1.0), mix(cool_shadow, warm_amber, smoothstep(0.10, 0.58, curve)), grade_strength);

	// The walls above the horizon, by the warm light of the torch: the blue sky, the white moon and red eyes are not its colour.
	if (torch_dim > 0.0) {
		float warmth = (src.r - src.b) / max(src.r, 0.004);
		float lit = smoothstep(0.015, 0.07, warmth) * (1.0 - smoothstep(0.90, 0.98, warmth));
		col *= 1.0 - torch_loss(SCREEN_UV, SCREEN_PIXEL_SIZE) * torch_sky(SCREEN_UV) * lit;
	}

	vec2 d = SCREEN_UV - vec2(0.5);
	float vig = 1.0 - smoothstep(0.34, 0.92, length(d)) * vignette_strength;
	col *= vig;

	// Apply subtle grain only in midtones (never speckles pure dark shadows)
	float mid_mask = smoothstep(0.06, 0.22, luma) * (1.0 - smoothstep(0.75, 0.98, luma));
	float g = (hash12(FRAGCOORD.xy + vec2(fract(TIME * 29.0) * 192.0, fract(TIME * 17.0) * 192.0)) - 0.5) * grain_amount;
	col = clamp(col + vec3(g) * mid_mask, 0.0, 1.0);
	COLOR = vec4(col, 1.0);
}
