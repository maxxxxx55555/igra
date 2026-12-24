// A falling drop over a street that has its light back (scenes/vfx/vfx_rain.tscn, bound by scripts/world_env_setup.gd). A streak is
// next to nothing against the night and catches fire where it falls through the light of a lamp (scripts/world/lamp_ground.gd) or
// through the beam of the torch. Never narrower than a pixel: a far streak goes faint, it does not sparkle.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled, ambient_light_disabled, specular_disabled;

uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);
uniform vec3 night : source_color = vec3(0.115, 0.135, 0.155);
uniform float density : hint_range(0.0, 1.0) = 0.42;

const float LAMP_HEAD_M = 4.2;

varying flat vec3 v_glow;
varying float v_share;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	float depth = max(-centre.z, 0.01);
	float pixel = 2.0 * depth / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float width = max(length(MODEL_MATRIX[0].xyz) * abs(VERTEX.x) * 2.0, 1.15 * pixel);
	v_share = clamp(length(MODEL_MATRIX[0].xyz) * abs(VERTEX.x) * 2.0 / width, 0.10, 1.0) * COLOR.a * 9.0;
	vec2 spill = textureLod(lamp_map, (at.xz - lamp_rect.xy) * lamp_rect.zw, 0.0).ra;
	float heart = spill.y;
	// The beam is narrow under the shade and there is none over it.
	float under = clamp(1.0 - at.y / LAMP_HEAD_M, 0.0, 1.0);
	float shaft = heart * heart * smoothstep(0.0, 0.10, under) * (1.0 + 1.6 * (1.0 - under) * heart);
	v_glow = lamp_light * mix(vec3(1.35, 0.40, 0.20), vec3(1.0), spill.x) * shaft;
	vec3 fall = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 side = normalize(cross(fall, centre) + vec3(0.0001, 0.0, 0.0));
	VERTEX = centre + side * sign(VERTEX.x) * 0.5 * width + fall * VERTEX.y * length(MODEL_MATRIX[1].xyz);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float tail = UV.y * (1.0 - UV.y) * 4.0;
	ALBEDO = vec3(0.16, 0.18, 0.20);
	vec3 glow = v_glow * 0.16;
	EMISSION = night + mix(12.92 * glow, 1.055 * pow(max(glow, vec3(0.0)), vec3(0.41667)) - 0.055, step(vec3(0.0031308), glow));
	ALPHA = density * tail * v_share;
}
