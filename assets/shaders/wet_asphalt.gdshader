// Rain-only glaze required by StreetWetness. Match the opaque road's
// world-space pools; no screen copy or framebuffer feedback on GLES3.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

uniform sampler2D puddle_mask : filter_linear_mipmap, repeat_enable;
uniform float wetness : hint_range(0.0, 1.0) = 0.7;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.85;

varying vec2 rain_uv;

void vertex() {
	rain_uv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz * 0.048;
	VERTEX += NORMAL * 0.004;
}

void fragment() {
	float field = texture(puddle_mask, rain_uv).r;
	// The transparent overlay has no depth writes. Kill dry texels
	// before spatial lighting, including the flashlight's shadow lookup.
	float coverage = field + wetness * 0.38;
	if (coverage <= 0.67) {
		discard;
	}
	float pool = smoothstep(0.67, 0.84, coverage);
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// A broad, cool sky lobe with a narrower warm reflection at grazing
	// angles. Reuse the pool mask rather than thresholding the rain twice.
	float fresnel = rim * rim;
	float glancing = fresnel * rim;
	// Keep the aggregate and flashlight diffuse response under the film.
	ALBEDO = vec3(0.025, 0.033, 0.043);
	ROUGHNESS = mix(0.31, 0.22, glancing);
	SPECULAR = mix(0.26, 0.39, fresnel);
	ALPHA = pool * wetness * 0.64;
	vec3 sky = vec3(0.012, 0.019, 0.030);
	vec3 sodium = vec3(0.031, 0.018, 0.006) * (pool * glancing);
	EMISSION = (sky * fresnel + sodium) * reflection_strength;
}
