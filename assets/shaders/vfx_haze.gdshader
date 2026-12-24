// The smoke of a shot, the dust of a struck wall and the dark mist that a hit leaves in the rain (scripts/effects/vfx_pool.gd): all that hangs
// in the air is one draw. A puff carries its whole life with it, its basis holds its speed, its sizes and its clock, so that nothing is sent
// again once it is born. It is lit like anything else on the street: in the dark, without a torch, there is nothing to see of it.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled, specular_disabled, diffuse_lambert_wrap;

uniform float now = 0.0;
// The lamps that are no light of the engine (scripts/world/lamp_ground.gd).
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);

const float DRAG = 3.4;
const vec3 GUN_FIRE = vec3(0.420, 0.170, 0.050);

varying flat vec4 v_tint;
varying flat vec3 v_glow;
varying flat vec2 v_turn;
varying flat float v_seed;
varying flat float v_share;

void vertex() {
	vec3 speed = MODEL_MATRIX[0].xyz;
	vec3 size = MODEL_MATRIX[1].xyz;
	vec3 clock = MODEL_MATRIX[2].xyz;
	float age = now - clock.x;
	v_share = age / max(size.z, 0.01);
	v_seed = clock.y;
	float alive = step(0.0, age) * step(v_share, 1.0);
	vec3 at = MODEL_MATRIX[3].xyz + speed * (1.0 - exp(-DRAG * age)) / DRAG + vec3(0.0, clock.z * age, 0.0);
	vec3 centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	float radius = mix(size.x, size.y, 1.0 - pow(1.0 - clamp(v_share, 0.0, 1.0), 2.4)) * alive;
	float turn = v_seed * TAU + (fract(v_seed * 7.3) - 0.5) * 1.6 * age;
	v_turn = vec2(cos(turn), sin(turn));
	VERTEX = centre + vec3(VERTEX.x * v_turn.x - VERTEX.y * v_turn.y, VERTEX.x * v_turn.y + VERTEX.y * v_turn.x, 0.0) * radius;
	NORMAL = vec3(0.0, 0.0, 1.0);
	v_tint = COLOR;
	// It opens in a twentieth of a second, thins out over its life and never fogs the lens.
	v_tint.a *= smoothstep(0.0, 0.05, age) * pow(1.0 - clamp(v_share, 0.0, 1.0), 1.25) * smoothstep(0.22, 0.62, -centre.z);
	vec2 spill = textureLod(lamp_map, (at.xz - lamp_rect.xy) * lamp_rect.zw, 0.0).ra;
	v_glow = lamp_light * mix(vec3(1.35, 0.40, 0.20), vec3(1.0), spill.x) * spill.y * (0.35 + 0.65 * spill.y) * 0.95 * v_tint.rgb;
	v_glow += GUN_FIRE * INSTANCE_CUSTOM.x * exp(-age * 34.0);
}

float roll(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float cloud(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(roll(i), roll(i + vec2(1.0, 0.0)), f.x), mix(roll(i + vec2(0.0, 1.0)), roll(i + vec2(1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	vec2 q = p * 1.55 + vec2(v_seed * 41.0, v_seed * 17.0);
	float curl = cloud(q + p * v_share * -0.7);
	float wisps = 0.58 * curl + 0.42 * cloud(q * 2.3 + curl * 1.7);
	// Ragged outside, and eaten hollow from the inside as it thins out.
	float body = 1.0 - smoothstep(0.10, 0.92, r + (wisps - 0.42) * 0.95);
	body *= smoothstep(v_share * 0.62 - 0.12, v_share * 0.62 + 0.30, wisps);
	vec2 round = vec2(p.x * v_turn.x - p.y * v_turn.y, p.x * v_turn.y + p.y * v_turn.x);
	NORMAL = normalize(vec3((round + (wisps - 0.5) * 0.8) * 0.95, 0.55));
	ALBEDO = v_tint.rgb * mix(0.62, 1.12, wisps);
	ROUGHNESS = 1.0;
	EMISSION = v_glow * mix(0.55, 1.0, wisps);
	ALPHA = clamp(v_tint.a * body, 0.0, 1.0);
}
