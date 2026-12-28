shader_type canvas_item;

// Technique #11: Cinema-grade Gaussian-weighted radial sprint + directional camera-velocity blur.
// Strictly gated off on Android Low and whenever Reduce Motion / Motion Blur Off is enabled.
uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float strength : hint_range(0.0, 0.5) = 0.0;
uniform vec2 turn_vel = vec2(0.0);

const int TAPS = 6;
const float REACH = 0.16;

void fragment() {
	if (strength <= 0.001 && dot(turn_vel, turn_vel) <= 0.000001) {
		COLOR = textureLod(screen_texture, SCREEN_UV, 0.0);
	} else {
		vec2 dir = (vec2(0.5) - SCREEN_UV) * strength * REACH + clamp(turn_vel, vec2(-0.025), vec2(0.025));
		vec3 sum = vec3(0.0);
		float wsum = 0.0;
		for (int i = 0; i < TAPS; i++) {
			float t = float(i) / float(TAPS - 1);
			float w = 1.0 - 0.55 * t;
			sum += textureLod(screen_texture, clamp(SCREEN_UV + dir * t, vec2(0.001), vec2(0.999)), 0.0).rgb * w;
			wsum += w;
		}
		COLOR = vec4(sum / max(wsum, 0.001), 1.0);
	}
}
