// Single opaque pass: the street and flashlight reflect in unpowered glass;
// only the occupied parts of a powered window supply their own light.
shader_type spatial;
render_mode depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float powered : hint_range(0.0, 1.0) = 0.0;
uniform float interior : hint_range(0.0, 1.0) = 1.0;

varying flat vec3 v_lamp;
varying flat vec4 v_room; // floorplan, casement, occupant tone, physical boarding
varying flat float v_tv;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec2 seed = MODEL_MATRIX[3].xz * 0.37 + MODEL_MATRIX[3].y * vec2(1.71, 0.53);
	v_lamp = COLOR.rgb;
	v_room = vec4(hash12(seed), hash12(seed + 17.31), INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g);
	// Only quiet TV rooms vary. No flashing or tier-dependent timers.
	v_tv = 1.0 + step(0.965, v_room.z) * 0.027 * sin(TIME * 1.37 + v_room.x * 21.0);
}

void fragment() {
	float aa = max(fwidth(UV.x), fwidth(UV.y));
	float fine = 1.0 - smoothstep(0.035, 0.16, aa);
	vec2 d = abs(UV - 0.5);
	float fringe = min(aa, 0.045);
	float steel = step(0.51, v_room.y);
	float stile_x = mix(0.43, 0.63, steel);
	float frame = smoothstep(0.445 - fringe, 0.465 + fringe, max(d.x, d.y));
	float upright = 1.0 - smoothstep(0.012, 0.027 + fringe, abs(UV.x - stile_x));
	float transom = 1.0 - smoothstep(0.012, 0.027 + fringe, abs(UV.y - mix(0.31, 0.24, v_room.x)));
	frame = max(frame, max(upright, transom) * fine);
	float shattered = 1.0 - step(0.075, v_room.z);
	float fracture = UV.y - (0.25 + 0.60 * UV.x + 0.10 * abs(UV.x * 4.0 - 2.4));
	float missing = shattered * smoothstep(-0.01, 0.04 + fringe, fracture);
	float crack = shattered * (1.0 - smoothstep(0.003, 0.023 + fringe, abs(fracture))) * fine;
	float bar = abs(fract((UV.y + 0.17 * (UV.x - 0.5)) * 2.8 + v_room.x) - 0.5);
	float board = v_room.w * (1.0 - smoothstep(0.19, 0.24 + fringe, bar));
	vec3 casing = mix(vec3(0.100, 0.068, 0.045), vec3(0.054, 0.066, 0.064), steel);
	float sill = smoothstep(0.0, 0.27, UV.y);
	vec3 glass = mix(vec3(0.013, 0.020, 0.025), vec3(0.007), missing) * mix(0.79, 1.0, sill);
	ALBEDO = mix(mix(glass, casing, frame) + vec3(0.055) * crack, vec3(0.121, 0.077, 0.041), board);
	float solid = max(board, max(missing, frame));
	ROUGHNESS = mix(0.20 + 0.12 * v_room.x, 0.83, solid);
	METALLIC = 0.34 * steel * frame * (1.0 - board);
	SPECULAR = mix(0.48, 0.19, solid);
	EMISSION = vec3(0.0);

	float lit = powered * smoothstep(0.095, 0.19, dot(v_lamp, vec3(0.27, 0.59, 0.14)));
	if (lit > 0.0 && shattered < 0.5 && v_room.w < 0.5) {
		float transmission = 0.78;
		float amber_cloth = 0.0;
		if (interior > 0.5) {
			float x = mix(UV.x, 1.0 - UV.x, step(0.5, v_room.y));
			float hem = 0.12 + 0.26 * v_room.y + 0.07 * UV.y;
			float curtain = 1.0 - smoothstep(hem - 0.03, hem + 0.03 + fringe, x);
			float fold = 0.5 + 0.5 * cos(31.4 * x + 0.6 * UV.y);
			amber_cloth = curtain * fine * (0.5 + 0.5 * fold);
			float slat = smoothstep(0.29, 0.64 + fringe, fract(UV.y * 7.0 + v_room.y));
			float blind = step(0.66, v_room.x) * (1.0 - smoothstep(0.34, 0.48, UV.y));
			float fabric = mix(1.0, 0.20 + 0.24 * fold, curtain) * mix(1.0, 0.50 + 0.32 * slat, blind);
			float pool = 1.0 - 0.45 * smoothstep(0.06, 0.67, length(UV - vec2(stile_x, 0.32)));
			transmission = mix(0.64, fabric * pool, fine);
		}
		// Bare forty-watt bulbs behind old curtains, no two rooms alike: some
		// are bright, most only smoulder, and none is cream.
		vec3 tungsten = vec3(0.98, 0.65, 0.35);
		vec3 shade = mix(tungsten * max(max(v_lamp.r, v_lamp.g), v_lamp.b), v_lamp, 0.59);
		shade *= mix(vec3(1.0), vec3(1.12, 0.79, 0.52), amber_cloth);
		float bulb = 0.25 + 0.31 * v_room.y * mix(0.62, 1.0, v_room.x);
		// The lamp hangs from the ceiling, so the light thins towards the sill.
		bulb *= mix(1.10, 0.80, UV.y);
		EMISSION = min(vec3(0.25, 0.177, 0.098), shade * (bulb * transmission * v_tv * lit * (1.0 - frame)));
	}
}
