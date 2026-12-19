// Only real incident light reveals the masonry until the street is powered.
shader_type spatial;

uniform vec3 glow = vec3(1.0);
uniform float gain : hint_range(0.0, 3.0) = 0.0;
uniform float detail : hint_range(0.0, 2.0) = 2.0;
uniform sampler2D facade_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D facade_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D facade_roughness : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float tex_scale = 0.34;
uniform float grain_gain = 1.15;
uniform vec3 rust = vec3(0.28, 0.16, 0.09);

uniform float wick_height : hint_range(0.8, 2.4) = 1.53;

varying vec2 v_course;
varying vec2 v_tex;
varying flat vec3 v_tint;
varying flat vec2 v_span;
varying flat vec3 v_face; // roof, front, building seed

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	// Box faces have split vertices. Their projection and per-instance
	// dimensions are constant over a triangle, including balcony reveals.
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 local = VERTEX * size;
	v_tint = COLOR.rgb * 0.96;
	vec2 span = mix(size.xy, INSTANCE_CUSTOM.xy, step(vec2(0.001), INSTANCE_CUSTOM.xy));
	v_span = span;
	float seed = INSTANCE_CUSTOM.w;
	if (seed <= 0.0) {
		seed = hash12(MODEL_MATRIX[3].xz);
	}
	v_face = vec3(step(0.5, NORMAL.y), step(0.5, NORMAL.z), seed);
	float u = mix(local.x + INSTANCE_CUSTOM.z, local.z, step(0.5, abs(NORMAL.x))) + 0.5 * span.x;
	float y = MODEL_MATRIX[3].y + local.y;
	v_course = vec2(u, y);
	v_tex = vec2(u, mix(y, local.z, step(0.5, abs(NORMAL.y)))) * tex_scale;
}

void fragment() {
	vec3 base = v_tint;
	float flake = 0.0;
	float roof = v_face.x;
	float front = v_face.y;
	float seed = v_face.z;
	float face_w = v_span.x;
	float block_h = v_span.y;
	float u = v_course.x;
	float y = v_course.y;
	vec2 tuv = v_tex;
	vec3 grain = texture(facade_tex, tuv).rgb;
	float pore = dot(grain, vec3(0.25, 0.60, 0.15));
	float aa = fwidth(y) + fwidth(u) + 0.0001;
	float calm = 1.0 / (1.0 + aa * 14.0);
	vec2 joint = (fract(vec2((u - 2.3) / 4.4, (y - 1.3) / 2.6) + 0.5) - 0.5) * vec2(4.4, 2.6);
	float gap = min(abs(joint.x), abs(joint.y));
	float seam = 1.0 - smoothstep(0.009 + aa, 0.034 + aa * 1.5, gap);
	float lip = (1.0 - seam) * (1.0 - smoothstep(0.035 + aa, 0.065 + aa, gap));
	float keep = 1.0 + (0.075 * lip - 0.55 * seam) * (1.0 - roof) * calm;
	// Derivatives must be evaluated before a non-uniform distance branch.
	// Medium loses subpixel relief over 18..26 m, High over 30..38 m.
	vec2 dx = dFdx(tuv);
	vec2 dy = dFdy(tuv);
	float limit = mix(26.0, 38.0, step(1.5, detail));
	float relief = step(0.5, detail) * (1.0 - smoothstep(limit - 8.0, limit, -VERTEX.z));
	if (relief > 0.0) {
		float col = floor((u - 1.2) / 2.2 + 0.5);
		float to_col = abs(u - (1.2 + col * 2.2));
		float win = ceil((y - 1.95) / 2.6);
		float fall = 1.95 + 2.6 * win - y;
		float exists = step(0.0, col) * step(1.2 + col * 2.2, face_w - 1.0) * step(0.0, win) * step(2.6 * (win + 1.0), block_h - 1.4);
		float reach = 0.7 + 1.5 * hash12(vec2(col, win) + seed * 91.0);
		float stain = front * exists * (1.0 - smoothstep(0.0, reach, fall)) * (1.0 - smoothstep(0.10, 0.34, to_col));
		float drip_col = floor(u * 1.7);
		float drip = (1.0 - roof) * step(0.58, hash12(vec2(drip_col, seed * 53.0))) * (1.0 - smoothstep(0.0, 1.2 + 1.6 * hash12(vec2(drip_col, 7.0)), block_h - y));
		float mottle = 1.0;
		if (detail > 1.5) {
			mottle = 0.65 + 0.35 * smoothstep(0.10, 0.56, pore);
			flake = smoothstep(0.58, 0.77, pore) * (1.0 - roof);
		}
		stain *= relief;
		drip *= relief;
		flake *= relief;
		keep *= (1.0 - 0.50 * stain * mottle) * (1.0 - 0.26 * drip);
		base += vec3(0.036, 0.038, 0.035) * flake;
		base += rust * drip * 0.09 * (0.5 + 0.5 * mottle);
	}
	// A narrow contact toe, then an irregular rising band of absorbed rain.
	float contact = smoothstep(0.025, 0.29, y);
	// Capillary rise follows the same masonry grain as the roughness map.
	// Use the building seed so neighbouring blocks do not share a tide mark.
	float rise = wick_height * (0.62 + 0.22 * seed - 0.33 * pore + 0.06 * seam * calm);
	float waterline = 1.0 - smoothstep(0.025, 0.095 + aa, abs(y - rise));
	float ground_damp = (1.0 - smoothstep(0.11, rise + 0.20, y)) * (1.0 - roof);
	keep *= 1.0 - 0.11 * waterline * relief * (1.0 - roof) * calm;
	keep *= mix(0.43, 1.0, contact);
	base *= grain * grain_gain;
	base *= 1.0 - 0.3276 * ground_damp;

	ALBEDO = min(base * keep, vec3(0.36));
	// Absorbed street bounce stays below the windows, even at FULL.
	EMISSION = vec3(0.0);
	if (gain > 0.0) {
		float lamp = min(gain, 0.30) * (1.0 - smoothstep(1.0, 5.5, y)) * contact;
		float lift = 0.78 + 0.44 * pore;
		vec3 sodium_lift = vec3(0.315, 0.192, 0.061) * glow;
		EMISSION = sodium_lift * keep * lift * lamp;
	}
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.63 * relief;
	ROUGHNESS = 0.94;
	if (relief > 0.0) {
		NORMAL_MAP = textureGrad(facade_nrm, tuv, dx, dy).rgb;
		vec2 slope = clamp(joint * 25.0, vec2(-1.0), vec2(1.0));
		slope *= 1.0 - smoothstep(vec2(0.018), vec2(0.058 + aa), abs(joint));
		NORMAL_MAP.xy = clamp(NORMAL_MAP.xy - 0.12 * slope * calm * (1.0 - roof), vec2(0.0), vec2(1.0));
		float r_tex = textureGrad(facade_roughness, tuv, dx, dy).r;
		float dry = min(0.98, 0.69 + 0.31 * r_tex);
		float stone = mix(dry, 0.48 + 0.16 * r_tex, ground_damp);
		stone = clamp(stone + 0.13 * (pore - 0.5) + 0.09 * seam * calm, 0.42, 0.98);
		ROUGHNESS = mix(0.94, stone, relief * (1.0 - flake));
	}
	SPECULAR = mix(0.09, 0.24, ground_damp) * (1.0 - flake) * relief;
}
