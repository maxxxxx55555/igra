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
	float lift = 1.0;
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
	float to_floor = abs(fract((y - 1.3) / 2.6 + 0.5) - 0.5) * 2.6;
	float to_upright = abs(fract((u - 2.3) / 4.4 + 0.5) - 0.5) * 4.4;
	float seam = 1.0 - smoothstep(0.012 + aa, 0.05 + aa * 1.5, min(to_floor, to_upright));
	float keep = 1.0 - 0.44 * seam * (1.0 - roof) * calm;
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
		lift = 1.0 - 0.15 * relief + 0.35 * flake;
	}
	// A narrow contact toe, then an irregular rising band of absorbed rain.
	float contact = smoothstep(0.025, 0.29, y);
	float ground_damp = 1.0 - smoothstep(0.13, wick_height * (1.0 - 0.42 * pore), y);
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
	NORMAL_MAP_DEPTH = 0.63 * relief;
	ROUGHNESS = 0.94;
	if (relief > 0.0) {
		NORMAL_MAP = textureGrad(facade_nrm, tuv, dx, dy).rgb;
		float r_tex = textureGrad(facade_roughness, tuv, dx, dy).r;
		float dry = min(0.98, 0.69 + 0.31 * r_tex);
		float stone = mix(dry, 0.66, ground_damp);
		ROUGHNESS = mix(0.94, stone, relief * (1.0 - flake));
	}
	SPECULAR = mix(0.09, 0.15, ground_damp) * (1.0 - flake) * relief;
}
