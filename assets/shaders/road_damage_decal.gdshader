shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, fog_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Match the world-projected texture even on rotated MultiMesh instances.
	TANGENT = normalize(inverse(mat3(MODEL_MATRIX)) * vec3(1.0, 0.0, 0.0));
	BINORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * vec3(0.0, 0.0, 1.0));
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float n = (value_noise(v_world_pos.xz * 7.0) - 0.5) * 0.20;
	float alpha = (1.0 - smoothstep(0.38, 0.88, r + n)) * 0.82;
	vec2 world_uv = v_world_pos.xz * 0.35;
	// Derivatives must be uniform across the quad, not under the coverage branch.
	vec2 dx = dFdx(world_uv);
	vec2 dy = dFdy(world_uv);
	ALPHA = 0.0;
	ALBEDO = vec3(0.0);
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	if (alpha >= 0.015) {
		ALPHA = alpha;
		// Broken tar soaks up more light than the wet road around it.
		ALBEDO = textureGrad(albedo_tex, world_uv, dx, dy).rgb * vec3(0.34, 0.35, 0.37);
		NORMAL_MAP = textureGrad(normal_tex, world_uv, dx, dy).rgb;
	}
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
	SPECULAR = 0.18;
}
