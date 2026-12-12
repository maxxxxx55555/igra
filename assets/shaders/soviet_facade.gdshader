// soviet_facade.gdshader — GL Compatibility / mobile-safe, single pass (V12 Balanced Night Readability).
// Keeps rich weathered brick/plaster readable under moonlight in DARK stage (no pitch-black voids, no pale cardboard).
shader_type spatial;

uniform vec3 glow = vec3(1.0);
uniform float gain : hint_range(0.0, 3.0) = 0.4;
uniform float detail : hint_range(0.0, 2.0) = 2.0;
uniform sampler2D facade_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D facade_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D facade_roughness : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float tex_scale = 0.34;
uniform float grain_gain = 1.15;
uniform vec3 rust = vec3(0.28, 0.16, 0.09);

varying vec3 v_pos;
varying vec3 v_size;
varying vec3 v_normal;
varying vec3 v_tint;
varying vec3 v_block;
varying float v_seed;
varying float v_y;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_pos = VERTEX * v_size;
	v_normal = NORMAL;
	v_tint = COLOR.rgb;
	v_block = INSTANCE_CUSTOM.xyz;
	v_seed = INSTANCE_CUSTOM.w;
	if (v_seed <= 0.0) {
		v_seed = hash12(MODEL_MATRIX[3].xz);
	}
	v_y = MODEL_MATRIX[3].y + v_pos.y;
}

void fragment() {
	vec3 base = v_tint * 0.96;
	float keep = 1.0;
	float lift = 1.0;
	float flake = 0.0;
	float side_face = step(0.5, abs(v_normal.x));
	float face_w = mix(v_size.x, v_block.x, step(0.001, v_block.x));
	float block_h = mix(v_size.y, v_block.y, step(0.001, v_block.y));
	float u = mix(v_pos.x + v_block.z, v_pos.z, side_face) + 0.5 * face_w;
	float y = v_y;
	// A continuous course across all pieces of a block, including the
	// roof plane. Reuse the albedo for breakup rather than a second noise field.
	vec2 tuv = vec2(u, mix(y, v_pos.z, step(0.5, abs(v_normal.y)))) * tex_scale;
	vec3 grain = texture(facade_tex, tuv).rgb;
	float pore = dot(grain, vec3(0.25, 0.60, 0.15));
	{
		float roof = step(0.5, v_normal.y);
		float aa = fwidth(y) + fwidth(u) + 0.0001;
		float calm = 1.0 / (1.0 + aa * 14.0);
		float to_floor = abs(fract((y - 1.3) / 2.6 + 0.5) - 0.5) * 2.6;
		float to_upright = abs(fract((u - 2.3) / 4.4 + 0.5) - 0.5) * 4.4;
		float seam = max(1.0 - smoothstep(0.012 + aa, 0.05 + aa * 1.5, to_floor), 1.0 - smoothstep(0.012 + aa, 0.05 + aa * 1.5, to_upright));
		seam *= (1.0 - roof) * calm;
		keep = 1.0 - 0.44 * seam;
	}
	if (detail > 0.5) {
		float roof = step(0.5, v_normal.y);
		float front = step(0.5, v_normal.z);
		float col = floor((u - 1.2) / 2.2 + 0.5);
		float to_col = abs(u - (1.2 + col * 2.2));
		float win = ceil((y - 1.95) / 2.6);
		float fall = 1.95 + 2.6 * win - y;
		float exists = step(0.0, col) * step(1.2 + col * 2.2, face_w - 1.0) * step(0.0, win) * step(2.6 * (win + 1.0), block_h - 1.4);
		float reach = 0.7 + 1.5 * hash12(vec2(col, win) + v_seed * 91.0);
		float stain = front * exists * (1.0 - smoothstep(0.0, reach, fall)) * (1.0 - smoothstep(0.10, 0.34, to_col));
		float drip_col = floor(u * 1.7);
		float drip = (1.0 - roof) * step(0.58, hash12(vec2(drip_col, v_seed * 53.0))) * (1.0 - smoothstep(0.0, 1.2 + 1.6 * hash12(vec2(drip_col, 7.0)), block_h - y));
		float mottle = 1.0;
		if (detail > 1.5) {
			mottle = 0.65 + 0.35 * smoothstep(0.10, 0.56, pore);
			flake = smoothstep(0.58, 0.77, pore) * (1.0 - roof);
		}
		keep *= (1.0 - 0.50 * stain * mottle) * (1.0 - 0.26 * drip);
		base += vec3(0.036, 0.038, 0.035) * flake;
		base += rust * drip * 0.09 * (0.5 + 0.5 * mottle);
		lift = 0.85 + 0.35 * flake;
	}
	// A narrow contact toe, then an irregular rising band of absorbed rain.
	float contact = smoothstep(0.025, 0.29, y);
	float ground_damp = 1.0 - smoothstep(0.13, 1.53 - 0.64 * pore, y);
	keep *= mix(0.43, 1.0, contact);
	float lower_warm = (1.0 - smoothstep(1.0, 5.5, y)) * smoothstep(0.0, 0.6, y);
	base *= grain * grain_gain;
	base *= 1.0 - 0.3276 * ground_damp;

	// Deep twilight street floor so alleys stay tense without flashlight, while upper rooflines stay subtly silhouetted against dusk mist.
	float roof_silhouette = smoothstep(3.5, 13.5, y);
	// Reuse the rain skirt and contact mask. The toe stays grounded and
	// the upper floors retain exactly the existing silhouette function.
	float glancing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float street_trace = 0.24 + 0.68 * roof_silhouette + 0.19 * ground_damp * contact * glancing * glancing;
	vec3 slate = mix(vec3(0.013, 0.019, 0.031), vec3(0.032, 0.045, 0.068), grain);
	vec3 moon_floor = slate * mix(vec3(1.0), clamp(glow, vec3(0.84), vec3(1.14)), 0.28);
	vec3 sodium_lift = vec3(0.851, 0.608, 0.220) * lower_warm * clamp(gain - 0.08, 0.0, 0.30) * 0.36;
	ALBEDO = min(base * keep, vec3(0.36));
	EMISSION = (moon_floor * street_trace + sodium_lift) * keep * lift;
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.85;
	ROUGHNESS = 0.94;
	if (detail > 0.5) {
		NORMAL_MAP = texture(facade_nrm, tuv).rgb;
		float r_tex = texture(facade_roughness, tuv).r;
		float dry = min(0.98, 0.69 + 0.31 * r_tex);
		ROUGHNESS = mix(mix(dry, 0.63, ground_damp), 0.98, flake);
	}
	SPECULAR = mix(0.10, 0.16, ground_damp) * (1.0 - flake) * step(0.5, detail);
}
