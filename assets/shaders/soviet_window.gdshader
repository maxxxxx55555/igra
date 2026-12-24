// Single opaque pass: the street and flashlight reflect in unpowered glass;
// only the occupied parts of a powered window supply their own light.
shader_type spatial;
render_mode depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float powered : hint_range(0.0, 1.0) = 0.0;
uniform float interior : hint_range(0.0, 1.0) = 1.0;
// Seconds since the power came back; a pane lights when the clock passes the alpha of its instance (scripts/world/skyline.gd).
uniform float wave = 99.0;
// The light the lamps lay on the street (scripts/world/lamp_ground.gd): a painted casing takes it as the wall round it does.
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);

varying flat vec3 v_lamp;
varying flat vec4 v_room; // floorplan, casement, occupant tone, physical boarding
varying flat vec4 v_pane; // width and height in metres, painted casing, quiet television
varying flat vec3 v_street;
varying flat float v_on;
varying vec3 v_sight; // from the eye to the glass, along the window's own right, up and out

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec2 seed = MODEL_MATRIX[3].xz * 0.37 + MODEL_MATRIX[3].y * vec2(1.71, 0.53);
	v_lamp = COLOR.rgb;
	v_on = smoothstep(COLOR.a, COLOR.a + 0.22, wave);
	v_room = vec4(hash12(seed), hash12(seed + 17.31), INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g);
	vec2 scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	// Only quiet TV rooms vary. No flashing or tier-dependent timers.
	v_pane = vec4(abs(VERTEX.xy) * 2.0 * scale, step(0.5, INSTANCE_CUSTOM.b), 1.0 + step(0.965, v_room.z) * 0.027 * sin(TIME * 1.37 + v_room.x * 21.0));
	vec3 away = normalize(MODEL_MATRIX[2].xyz);
	vec3 sight = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
	v_sight = vec3(dot(sight, MODEL_MATRIX[0].xyz) / scale.x, dot(sight, MODEL_MATRIX[1].xyz) / scale.y, dot(sight, away));
	v_street = vec3(0.0);
	if (lamp_light.r > 0.0) {
		float heart = textureLod(lamp_map, (MODEL_MATRIX[3].xz + away.xz * 1.7 - lamp_rect.xy) * lamp_rect.zw, 0.0).a;
		float climb = MODEL_MATRIX[3].y - 1.9;
		v_street = lamp_light * (heart * heart / (1.0 + 0.16 * climb * climb));
	}
}

// How brightly the room behind the glass at `p` (metres from its middle) stands in the light of its one bulb: back wall,
// side walls, ceiling and floor of a box, a wardrobe against the wall and the shade itself, all where the eye should see them.
float room_light(vec2 p, vec3 sight) {
	vec2 ray = sight.xy / max(-sight.z, 0.05);
	ray += mix(vec2(-0.0002), vec2(0.0002), step(vec2(0.0), ray));
	float deep = 2.2 + 1.3 * v_room.x;
	vec2 far = mix(vec2(-1.35 - 0.6 * v_room.y, -1.40), vec2(1.95 - 0.6 * v_room.y, 1.10), step(vec2(0.0), ray));
	vec2 reach = (far - p) / ray;
	float t = min(deep, min(reach.x, reach.y));
	vec3 hit = vec3(p + ray * t, t);
	vec3 bulb = vec3(0.9 * v_room.y - 0.45, 0.60, 1.15);
	vec3 gap = hit - bulb;
	float paint = t >= deep ? 1.0 : (reach.y < reach.x ? mix(0.30, 1.10, step(0.0, ray.y)) : 0.66);
	float wardrobe = step(deep, t) * step(abs(hit.x - 1.1 + 2.0 * v_room.x), 0.45) * step(hit.y, 0.30 + 0.3 * v_room.y);
	float lit = paint * (1.0 - 0.72 * wardrobe) * 1.45 / (0.75 + dot(gap, gap));
	vec2 shade = (p + ray * bulb.z - bulb.xy) * vec2(1.0, 1.5);
	return sqrt(lit) + 0.55 * (1.0 - smoothstep(0.10, 0.19, length(shade)));
}

void fragment() {
	vec2 border = 0.105 * v_pane.z / v_pane.xy;
	vec2 g = (UV - border) / (1.0 - 2.0 * border);
	float aa = max(fwidth(g.x), fwidth(g.y));
	float fine = 1.0 - smoothstep(0.035, 0.16, aa);
	vec2 d = abs(g - 0.5);
	float fringe = min(aa, 0.045);
	float casing = v_pane.z * smoothstep(0.5 - fringe, 0.5 + fringe, max(d.x, d.y));
	float steel = step(0.51, v_room.y) * (1.0 - v_pane.z);
	float stile_x = mix(0.43, 0.63, steel);
	float frame = smoothstep(0.445 - fringe, 0.465 + fringe, max(d.x, d.y));
	float upright = 1.0 - smoothstep(0.012, 0.027 + fringe, abs(g.x - stile_x));
	float transom = 1.0 - smoothstep(0.012, 0.027 + fringe, abs(g.y - mix(0.31, 0.24, v_room.x)));
	frame = max(frame, max(upright, transom) * fine);
	float shattered = 1.0 - step(0.075, v_room.z);
	float fracture = g.y - (0.25 + 0.60 * g.x + 0.10 * abs(g.x * 4.0 - 2.4));
	float missing = shattered * smoothstep(-0.01, 0.04 + fringe, fracture);
	float crack = shattered * (1.0 - smoothstep(0.003, 0.023 + fringe, abs(fracture))) * fine;
	float bar = abs(fract((g.y + 0.17 * (g.x - 0.5)) * 2.8 + v_room.x) - 0.5);
	float board = v_room.w * (1.0 - smoothstep(0.19, 0.24 + fringe, bar)) * (1.0 - casing);
	vec3 timber = mix(vec3(0.100, 0.068, 0.045), vec3(0.054, 0.066, 0.064), steel);
	// The casing of a cottage is painted; its sash bars wear the same white.
	vec3 paint = vec3(0.420, 0.432, 0.412) * (0.86 + 0.14 * v_room.x);
	timber = mix(timber, paint * 0.80, v_pane.z);
	float sill = smoothstep(0.0, 0.27, g.y);
	vec3 glass = mix(vec3(0.013, 0.020, 0.025), vec3(0.007), missing) * mix(0.79, 1.0, sill);
	vec3 front = mix(mix(glass, timber, frame) + vec3(0.055) * crack, vec3(0.121, 0.077, 0.041), board);
	ALBEDO = mix(front, paint, casing);
	float solid = max(max(board, casing), max(missing, frame));
	ROUGHNESS = mix(0.20 + 0.12 * v_room.x, 0.83, solid);
	METALLIC = 0.34 * steel * frame * (1.0 - board);
	SPECULAR = mix(0.48, 0.19, solid);
	EMISSION = vec3(0.0);
	if (lamp_light.r > 0.0) {
		IRRADIANCE = vec4(v_street * 22.0, 0.05);
		// Black glass gives back the night sky, not the glow of the street under it: a dark room has to look dark.
		RADIANCE = vec4(vec3(0.020, 0.034, 0.054) * (1.0 - 0.75 * g.y), 1.0);
	}

	float lit = powered * v_on * smoothstep(0.095, 0.19, dot(v_lamp, vec3(0.27, 0.59, 0.14)));
	if (lit > 0.0 && shattered < 0.5 && v_room.w < 0.5) {
		// No two rooms alike: a third are open to the street, more sit behind drawn curtains, and in some the light
		// only comes through from the next room. None of them is cream.
		float habit = fract(v_room.x * 7.31 + v_room.y * 3.17);
		float cool = step(v_lamp.r, v_lamp.b);
		vec3 bulb = mix(mix(vec3(0.520, 0.282, 0.084), vec3(0.530, 0.334, 0.130), v_room.y), vec3(0.190, 0.248, 0.286), cool);
		float level = 0.62 + 0.38 * fract(v_room.y * 5.7 + v_room.x);
		float pool = 1.0 - 0.45 * smoothstep(0.06, 0.67, length(g - vec2(stile_x, 0.32)));
		float shine = 0.78 * mix(1.08, 0.82, g.y);
		if (interior > 0.5) {
			float x = mix(g.x, 1.0 - g.x, step(0.5, v_room.y));
			float fold = 0.5 + 0.5 * cos(34.0 * x + 0.9 * sin(g.y * 4.0));
			if (habit < 0.40) {
				float hem = 0.10 + 0.22 * v_room.y + 0.07 * g.y;
				float curtain = 1.0 - smoothstep(hem - 0.03, hem + 0.03 + fringe, x);
				float open = room_light((g - 0.5) * (v_pane.xy * (1.0 - 2.0 * border)) * vec2(1.0, -1.0), v_sight);
				shine = mix(0.72, mix(open, 0.34 + 0.22 * fold, curtain), fine);
				level = 0.80 + 0.20 * level;
			} else if (habit < 0.80) {
				shine = mix(0.62, (0.62 + 0.30 * fold) * pool, fine);
				bulb *= mix(vec3(0.96, 0.93, 0.82), vec3(0.70, 0.96, 0.78), step(0.66, habit) * (1.0 - cool));
			} else {
				float doorway = 1.0 - smoothstep(0.10, 0.17, abs(g.x - 0.32 - 0.3 * v_room.x));
				shine = mix(0.40, 0.26 + 0.46 * doorway * smoothstep(0.12, 0.30, g.y), fine);
			}
		}
		EMISSION = bulb * (shine * level * v_pane.w * lit * (1.0 - frame) * (1.0 - casing));
	}
}
