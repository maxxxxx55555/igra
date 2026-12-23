// Only real incident light reveals the masonry until the street is powered.
shader_type spatial;

uniform vec3 glow = vec3(1.0);
uniform float gain : hint_range(0.0, 3.0) = 0.0;
uniform float detail : hint_range(0.0, 2.0) = 2.0;
// Owned by the architectural lot. The legacy palette decorator writes
// different keys and cannot replace this triplet a frame after district entry.
uniform sampler2D masonry_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D masonry_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D masonry_roughness : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float masonry_repeat = 0.34;
uniform float panel_joint : hint_range(0.0, 1.0) = 0.85;
uniform float limewash : hint_range(0.0, 1.0) = 0.28;
uniform float soot : hint_range(0.0, 1.0) = 0.18;
uniform vec3 rust = vec3(0.28, 0.16, 0.09);

uniform float wick_height : hint_range(0.8, 2.4) = 1.40;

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
	v_tex = vec2(u, mix(y, local.z, step(0.5, abs(NORMAL.y)))) * masonry_repeat;
}

void fragment() {
	vec3 base;
	float flake = 0.0;
	float run = 0.0;  // rain still running down the render under the sills and the roof
	float roof = v_face.x;
	float front = v_face.y;
	float seed = v_face.z;
	float face_w = v_span.x;
	float block_h = v_span.y;
	float u = v_course.x;
	float y = v_course.y;
	vec2 tuv = v_tex;
	vec3 grain = texture(masonry_albedo, tuv).rgb;
	float pore = dot(grain, vec3(0.25, 0.60, 0.15));
	float aa = fwidth(y) + fwidth(u) + 0.0001;
	float calm = 1.0 / (1.0 + aa * 14.0);
	vec2 joint = (fract(vec2((u - 2.3) / 4.4, (y - 1.3) / 2.6) + 0.5) - 0.5) * vec2(4.4, 2.6);
	float gap = min(abs(joint.x), abs(joint.y));
	float footprint = max(0.006, aa * 0.45);
	// A subpixel mortar line covers only a fraction of the sample.
	float seam = (1.0 - smoothstep(0.009, 0.031 + footprint, gap)) * panel_joint * min(1.0, 0.035 / footprint);
	float lip = panel_joint * (1.0 - seam) * (1.0 - smoothstep(0.035 + aa, 0.065 + aa, gap));
	float weathered = smoothstep(0.09, 0.40, pore);
	float keep = 1.0 + (0.068 * lip - mix(0.64, 0.50, weathered) * seam) * (1.0 - roof) * calm;
	// Derivatives must be evaluated before a non-uniform distance branch.
	// Medium loses subpixel relief over 18..26 m, High over 30..38 m.
	// Coat failure is broad enough to read from a street. The same sampled
	// albedo drives the mortar, exposed aggregate and grain of the patch.
	float lot = hash12(vec2(seed * 17.0, 5.9));
	float belt = smoothstep(0.45, 0.82, y / max(block_h, 1.0));
	float plaster = limewash * (0.58 + 0.40 * lot);
	vec3 render_coat = mix(vec3(0.62, 0.57, 0.46), vec3(0.42, 0.54, 0.49), lot);
	float peel = smoothstep(0.08, 0.36, pore + 0.075 * (lot - 0.5));
	base = mix(grain, render_coat * (0.45 + 1.25 * pore), plaster * peel * mix(0.85, 1.10, weathered));
	base *= (0.62 + 0.30 * lot) * (vec3(0.88) + 0.58 * v_tint);
	base *= 1.0 - soot * (0.18 + 0.46 * belt * (1.0 - roof));
	vec2 dx = dFdx(tuv);
	vec2 dy = dFdy(tuv);
	float limit = mix(26.0, 38.0, step(1.5, detail));
	float relief = step(0.5, detail) * (1.0 - smoothstep(limit - 8.0, limit, -VERTEX.z));
	if (relief > 0.0) {
		float col = floor((u - 1.2) / 2.2 + 0.5);
		float from_axis = u - (1.2 + col * 2.2);
		// Water drips off the two sill ends, not the middle of the glass.
		float drip_edge = abs(abs(from_axis) - 0.46);
		float win = ceil((y - 1.95) / 2.6);
		float fall = 1.95 + 2.6 * win - y;
		float exists = step(0.0, col) * step(1.2 + col * 2.2, face_w - 1.0) * step(0.0, win) * step(2.6 * (win + 1.0), block_h - 1.4);
		float reach = 0.7 + 1.5 * hash12(vec2(col, win) + seed * 91.0);
		float stain = front * exists * (1.0 - smoothstep(0.0, reach, fall)) * (1.0 - smoothstep(0.035, 0.21 + aa, drip_edge));
		float drip_coord = (u + 0.19 * seed) * 1.7;
		float drip_col = floor(drip_coord);
		float rivulet = 1.0 - smoothstep(0.035, 0.20 + aa, abs(fract(drip_coord) - 0.42));
		float drip = rivulet * (1.0 - roof) * step(0.58, hash12(vec2(drip_col, seed * 53.0))) * (1.0 - smoothstep(0.0, 1.2 + 1.6 * hash12(vec2(drip_col, 7.0)), block_h - y));
		float mottle = 1.0;
		if (detail > 1.5) {
			mottle = 0.65 + 0.35 * smoothstep(0.10, 0.56, pore);
			flake = smoothstep(0.58, 0.77, pore) * (1.0 - roof);
		}
		stain *= relief;
		drip *= relief;
		flake *= relief;
		run = max(drip, 0.70 * stain) * mottle;
		keep *= (1.0 - 0.50 * stain * mottle) * (1.0 - 0.32 * drip);
		base += vec3(0.036, 0.038, 0.035) * flake;
		base = mix(base, rust * (0.32 + 0.58 * pore), clamp(0.31 * drip + 0.21 * stain, 0.0, 0.47) * mottle);
	}
	// A narrow contact toe, then an irregular rising band of absorbed rain.
	float contact = smoothstep(0.025, 0.29, y);
	// Capillary rise follows the same masonry grain as the roughness map.
	// Use the building seed so neighbouring blocks do not share a tide mark.
	float rise = min(1.40, wick_height * (0.74 + 0.28 * seed - 0.24 * pore + 0.06 * seam * calm));
	float waterline = 1.0 - smoothstep(0.025, 0.095 + aa, abs(y - rise));
	float ground_damp = (1.0 - smoothstep(0.11, min(rise + 0.12, 1.40), y)) * (1.0 - roof);
	keep *= 1.0 - 0.11 * waterline * relief * (1.0 - roof) * calm;
	float kicked = smoothstep(0.055, 0.31 + aa, y + 0.055 * (pore - 0.5));
	float render_edge = (1.0 - smoothstep(0.02, 0.083 + aa, abs(y - (0.27 + 0.065 * (lot - 0.5))))) * front;
	keep *= mix(0.36, 1.0, kicked) * (1.0 - render_edge * 0.19 * calm);
	base *= 1.0 - 0.3276 * ground_damp;

	ALBEDO = clamp(base * keep, vec3(0.0), vec3(0.56));
	AO = clamp(mix(0.56, 1.0, contact) - 0.16 * seam * calm - 0.08 * ground_damp, 0.32, 1.0);
	// Absorbed street bounce stays below the windows, even at FULL.
	EMISSION = vec3(0.0);
	if (gain > 0.0) {
		float lamp = min(gain, 0.30) * (1.0 - smoothstep(1.0, 5.5, y)) * contact;
		float lift = 0.78 + 0.44 * pore;
		vec3 sodium_lift = vec3(0.315, 0.192, 0.061) * glow;
		EMISSION = sodium_lift * min(keep * lift * lamp, 0.18);
	}
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.63 * relief;
	ROUGHNESS = 0.94;
	if (relief > 0.0) {
		NORMAL_MAP = textureGrad(masonry_normal, tuv, dx, dy).rgb;
		vec2 slope = clamp(joint * 25.0, vec2(-1.0), vec2(1.0));
		slope *= 1.0 - smoothstep(vec2(0.018), vec2(0.058 + aa), abs(joint));
		NORMAL_MAP.xy = clamp(NORMAL_MAP.xy - 0.12 * slope * calm * panel_joint * (1.0 - roof), vec2(0.0), vec2(1.0));
		float r_tex = textureGrad(masonry_roughness, tuv, dx, dy).r;
		float dry = min(0.98, 0.69 + 0.31 * r_tex);
		float stone = mix(dry, 0.48 + 0.16 * r_tex, ground_damp);
		stone = clamp(stone + 0.13 * (pore - 0.5) + 0.09 * seam * calm, 0.42, 0.98);
		// A lamp or a torch finds the wet streaks on a wall before the wall.
		stone = mix(stone, 0.44, 0.70 * run);
		ROUGHNESS = mix(0.94, stone, relief * (1.0 - flake));
	}
	SPECULAR = mix(0.09, 0.24, max(ground_damp, run)) * (1.0 - flake) * relief;
}
