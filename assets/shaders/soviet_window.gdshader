// Opaque PBR glass. Instance color selects a lamp, not the glass albedo.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float powered : hint_range(0.0, 1.0) = 0.0;
uniform float interior : hint_range(0.0, 1.0) = 1.0;

varying vec4 v_color;
varying vec3 v_traits;
varying float v_flicker;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_color = COLOR;
	// These traits are constant across the pane, not per fragment.
	vec2 seed = MODEL_MATRIX[3].xz * 0.37 + MODEL_MATRIX[3].y * vec2(1.71, 0.53);
	v_traits = vec3(hash12(seed), hash12(seed + 17.31), hash12(seed - 41.7));
	v_flicker = 1.0 + 0.05 * sin(TIME * (1.2 + 1.8 * v_traits.x) + v_traits.z * 29.0) * step(0.65, v_traits.y);
}

void fragment() {
	vec3 c = v_color.rgb;
	float lit = powered * smoothstep(0.10, 0.22, dot(c, vec3(0.3333)));
	vec2 d = abs(UV - 0.5);
	float border = smoothstep(0.41, 0.45, max(d.x, d.y));
	float upright = (1.0 - smoothstep(0.016, 0.036, d.x)) * step(0.25, v_traits.y);
	float transom = (1.0 - smoothstep(0.016, 0.036, abs(UV.y - 0.66))) * step(0.15, v_traits.z);
	float frame = max(border, max(upright, transom));
	ALBEDO = vec3(0.015, 0.020, 0.024);
	ROUGHNESS = mix(0.14, 0.85, frame);
	SPECULAR = mix(0.88, 0.15, frame);
	EMISSION = vec3(0.0);

	// Fade subpixel curtain detail, not the reflection. Evaluate derivatives
	// before branching, since neighbouring panes can have different lamps.
	float aa = fwidth(UV.x) + fwidth(UV.y);
	if (lit > 0.0) {
		float h1 = v_traits.x;
		float h2 = v_traits.y;
		vec3 tungsten = mix(c, vec3(0.72, 0.50, 0.22), 0.48);
		vec3 lit_c = tungsten * (0.36 + 0.36 * v_traits.z);
		if (interior > 0.5) {
			float curtain_w = 0.22 + 0.28 * h2;
			float curtain = step(0.38, h1) * step(mix(UV.x, 1.0 - UV.x, step(0.70, h1)), curtain_w);
			float grime = 0.72 + 0.28 * hash12(floor(UV * 18.0) + v_traits.xy * 11.0);
			float falloff = 1.0 - 0.55 * smoothstep(0.08, 0.52, length(d));
			float vertical_grad = mix(0.62, 1.05, smoothstep(0.0, 0.85, 1.0 - UV.y));
			float fabric = grime * falloff * vertical_grad * (1.0 - 0.78 * curtain);
			lit_c *= mix(0.52, fabric, 1.0 / (1.0 + aa * 14.0)) * v_flicker;
		}
		lit_c *= 1.0 - frame;
		EMISSION = lit_c * lit;
	}
}
