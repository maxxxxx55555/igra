// Only real incident light reveals the masonry until the street is powered.
shader_type spatial;

global uniform bool mobile_fast;

uniform vec3 glow = vec3(1.0);
uniform float gain : hint_range(0.0, 3.0) = 0.0;
uniform float detail : hint_range(0.0, 2.0) = 2.0;
// Owned by the architectural lot. The legacy palette decorator writes
// different keys and cannot replace this triplet a frame after district entry.
uniform sampler2D masonry_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D masonry_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D masonry_roughness : hint_default_white, filter_linear_mipmap, repeat_enable;
#include "res://assets/shaders/micro_detail.gdshaderinc"
uniform float masonry_repeat = 0.34;
uniform float panel_joint : hint_range(0.0, 1.0) = 0.85;
uniform float limewash : hint_range(0.0, 1.0) = 0.28;
uniform float soot : hint_range(0.0, 1.0) = 0.18;
uniform vec3 rust = vec3(0.28, 0.16, 0.09);
// A row of cottages (scripts/world/house_row.gd): a third of the houses are bare brick, a third limewashed, a third boarded.
uniform float cottage : hint_range(0.0, 1.0) = 0.0;
// W12: Per-district unmistakable architectural profile (0=suburbs..10=power_station).
uniform int arch_style = 0;

uniform float wick_height : hint_range(0.8, 2.4) = 1.40;
// The light the lamps lay on the street (scripts/world/lamp_ground.gd). A wall reads it a step out from its own foot.
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);

varying vec2 v_course;
varying vec2 v_tex;
varying flat vec3 v_tint;
varying flat vec2 v_span;
varying flat vec4 v_face; // roof, front, building seed, coat of the wall
varying flat float v_skin; // 0 wall, 1 raked wall, 2 roof sheet, 3 planks, 4 painted board, 5 chimney brick
varying vec2 v_foot;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float drift(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	// Box faces have split vertices. Their projection and per-instance
	// dimensions are constant over a triangle, including balcony reveals.
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 local = VERTEX * size;
	v_tint = COLOR.rgb * 0.96;
	vec2 span = mix(size.xy, INSTANCE_CUSTOM.xy, step(vec2(0.001), INSTANCE_CUSTOM.xy));
	float skin = floor(INSTANCE_CUSTOM.w);
	float seed = INSTANCE_CUSTOM.w - skin;
	if (seed <= 0.0) {
		seed = hash12(MODEL_MATRIX[3].xz);
	}
	v_skin = skin;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 facing = normalize((MODEL_MATRIX * vec4(NORMAL / max(size * size, vec3(0.0001)), 0.0)).xz + vec2(0.0001));
	float u = mix(local.x + INSTANCE_CUSTOM.z, local.z, step(0.5, abs(NORMAL.x))) + 0.5 * span.x;
	float y = MODEL_MATRIX[3].y + local.y;
	if (skin > 0.5) {
		// A tilted or a loose piece measures itself on the street, so that its courses stay level.
		u = dot(world.xz, vec2(facing.y, -facing.x));
		y = world.y;
	}
	float coat = 0.0;
	if (cottage > 0.5 && skin < 1.5) {
		float lot = hash12(vec2(seed * 17.0, 5.9));
		coat = step(0.30, lot) + step(0.64, lot);
	}
	v_course = vec2(u, y);
	v_tex = vec2(u, mix(y, local.z, step(0.5, abs(NORMAL.y)))) * masonry_repeat;
	if (coat > 1.5) {
		v_tex = vec2(u * 0.13, y * 2.1) * masonry_repeat;
	}
	if (skin > 2.5 && skin < 4.5) {
		v_tex = vec2(y * 0.13, u * 2.1) * masonry_repeat;
	}
	if (skin > 1.5 && skin < 2.5) {
		span = INSTANCE_CUSTOM.xx;
		v_course = mix(local.zx, local.xz, INSTANCE_CUSTOM.x);
		v_tex = v_course * masonry_repeat * 0.5;
	}
	v_span = span;
	v_face = vec4(step(0.5, NORMAL.y), step(0.5, NORMAL.z), seed, coat);
	v_foot = (world.xz + facing * 1.7 - lamp_rect.xy) * lamp_rect.zw;
}

void fragment() {
	vec3 base;
	float flake = 0.0;
	float run = 0.0;  // rain still running down the render under the sills and the roof
	float roof = v_face.x;
	float front = v_face.y;
	float seed = v_face.z;
	float coat = v_face.w;
	float face_w = v_span.x;
	float block_h = v_span.y;
	float u = v_course.x;
	float y = v_course.y;
	vec2 tuv = v_tex;
	// Cycle 54 Technique #2: 4 bounded wall-tangent height-parallax reads on High/Ultra, fading 18..26 m (0 extra reads on mobile_fast).
	// Compute screen-space derivatives unconditionally for GLES 3.2 portability.
	vec3 p_dp1 = dFdx(VERTEX);
	vec3 p_dp2 = dFdy(VERTEX);
	vec2 p_duv1 = dFdx(v_tex);
	vec2 p_duv2 = dFdy(v_tex);
	// A wall of cast slabs: every slab wears a cut of the scan of its own, and the seam between two hides the change. No tile comes round again.
	bool own_cut = !mobile_fast && detail > 0.5 && panel_joint > 0.3 && v_skin < 0.5 && coat < 0.5 && roof < 0.5;
	if (own_cut) {
		vec2 slab = floor(vec2((u - 2.3) / 4.4, (y - 1.3) / 2.6) + 0.5);
		tuv += vec2(hash12(slab + seed * 61.0), hash12(slab.yx + seed * 23.0 + 5.0));
	}
	if (!mobile_fast && detail > 1.5 && v_skin < 1.5) {
		float fade_p = 1.0 - smoothstep(18.0, 26.0, -VERTEX.z);
		if (fade_p > 0.01) {
			vec3 nrm = normalize(NORMAL);
			vec3 dp2p = cross(p_dp2, nrm);
			vec3 dp1p = cross(nrm, p_dp1);
			vec3 tan_v = dp2p * p_duv1.x + dp1p * p_duv2.x;
			vec3 bit_v = dp2p * p_duv1.y + dp1p * p_duv2.y;
			float inv_max = inversesqrt(max(max(dot(tan_v, tan_v), dot(bit_v, bit_v)), 1e-8));
			vec3 vdir = normalize(VIEW);
			vec2 view_ts = vec2(dot(vdir, tan_v * inv_max), dot(vdir, bit_v * inv_max));
			vec2 step_uv = clamp(view_ts / max(abs(dot(vdir, nrm)), 0.35), vec2(-1.0), vec2(1.0)) * (0.018 * fade_p / 4.0);
			float layer_h = 0.0;
			vec2 cur_uv = tuv;
			float cur_h = 1.0 - dot(textureLod(masonry_albedo, cur_uv, 0.5).rgb, vec3(0.25, 0.60, 0.15));
			for (int s = 0; s < 3; s++) {
				if (layer_h < cur_h) {
					cur_uv -= step_uv;
					cur_h = 1.0 - dot(textureLod(masonry_albedo, cur_uv, 0.5).rgb, vec3(0.25, 0.60, 0.15));
					layer_h += 0.33;
				}
			}
			tuv = cur_uv;
		}
	}
	// Far away the courses of a wall are finer than the eye: they melt into its tone and do not draw a net over the block.
	float melt = 2.4 * smoothstep(12.0, 42.0, -VERTEX.z);
	vec3 grain;
	if (own_cut) {
		grain = textureGrad(masonry_albedo, tuv, p_duv1 * exp2(melt), p_duv2 * exp2(melt)).rgb;
	} else {
		grain = texture(masonry_albedo, tuv, melt).rgb;
	}
	float pore = dot(grain, vec3(0.25, 0.60, 0.15));
	float aa = fwidth(y) + fwidth(u) + 0.0001;
	float calm = 1.0 / (1.0 + aa * 14.0);
	float lot = hash12(vec2(seed * 17.0, 5.9));
	float contact = 1.0;
	float ground_damp = 0.0;
	float seam = 0.0;
	float keep = 1.0;
	float relief = 0.0;
	vec2 joint = vec2(1.0);
	vec2 dx = own_cut ? p_duv1 : dFdx(tuv);
	vec2 dy = own_cut ? p_duv2 : dFdy(tuv);
	float moist = 0.0;  // where rain has soaked into the wall, and where it left its salts when it dried
	float salt = 0.0;
	float limit = mix(26.0, 38.0, step(1.5, detail));
	float near = mobile_fast ? 0.0 : step(0.5, detail) * (1.0 - smoothstep(limit - 8.0, limit, -VERTEX.z));
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = 0.94;
	SPECULAR = 0.09;
	bool joinery = v_skin > 1.5 && v_skin < 4.5;
	if (joinery) {
		float mottle = 0.62 + 0.90 * pore;
		if (v_skin < 2.5) {
			// Roofing: corrugated asbestos on most houses, sheet iron or tarred felt on the rest. The sheets lie in courses, each
			// a shade of its own, and the moon finds them before it finds anything else in the street.
			float cloth = hash12(vec2(seed * 43.0, 2.3));
			vec2 sheet = vec2(u / 0.98 + 0.5, y / 1.18 + 0.5);
			float each = hash12(floor(sheet) + seed * 91.0);
			float edge = min(fract(sheet.y), 1.0 - fract(sheet.y)) * 1.18;
			float lap = 1.0 - smoothstep(0.012, 0.050 + aa, edge);
			float moss = smoothstep(0.52, 0.86, drift(v_course * 0.9 + seed * 37.0));
			float wave = cos(u * (cloth < 0.62 ? 39.27 : 10.13));
			float crest = 1.0 / (1.0 + aa * (cloth < 0.62 ? 34.0 : 9.0));
			vec3 slate = vec3(0.262, 0.272, 0.274);
			vec3 iron = mix(vec3(0.245, 0.128, 0.092), vec3(0.150, 0.205, 0.192), step(0.5, fract(cloth * 9.7)));
			vec3 felt = vec3(0.150, 0.158, 0.165);
			base = cloth < 0.62 ? slate : (cloth < 0.86 ? iron : felt);
			base *= (0.80 + 0.36 * each) * mottle * (1.0 - 0.42 * lap * calm) * (1.0 + 0.17 * wave * crest);
			base = mix(base, vec3(0.115, 0.135, 0.082) * mottle, 0.55 * moss * step(cloth, 0.86));
			vec2 tilt = mix(vec2(0.0, 1.0), vec2(1.0, 0.0), v_span.x) * sin(u * (cloth < 0.62 ? 39.27 : 10.13)) * 0.19 * crest * roof;
			NORMAL_MAP = vec3(0.5 + tilt, 1.0);
			ROUGHNESS = mix(0.62, 0.46, step(0.62, cloth) * step(cloth, 0.86)) + 0.20 * moss;
			SPECULAR = 0.25 - 0.12 * moss;
		} else if (v_skin < 3.5) {
			// Boards that have stood a dozen winters: grey, or the last of a coat of green or ochre paint.
			float board = u / 0.150;
			float each = hash12(vec2(floor(board), seed * 91.0));
			float slit = min(fract(board), 1.0 - fract(board)) * 0.150;
			float crack = (1.0 - smoothstep(0.003, 0.011 + aa, slit)) * min(1.0, 0.03 / aa);
			vec3 raw = vec3(0.272, 0.262, 0.246);
			vec3 paint = lot < 0.55 ? vec3(0.168, 0.232, 0.212) : vec3(0.300, 0.246, 0.156);
			base = mix(raw, paint, step(0.45, fract(lot * 7.3)) * smoothstep(0.62, 0.20, pore + 0.30 * each - 0.10));
			base *= (0.68 + 0.52 * each) * mottle * (1.0 - 0.72 * crack);
			contact = smoothstep(0.0, 0.34, y);
			keep = mix(0.45, 1.0, contact);
			ROUGHNESS = 0.86;
			SPECULAR = 0.16;
		} else {
			// Painted timber: bargeboards, fascias, balcony posts. The one pale line a house has.
			base = mix(vec3(0.372, 0.384, 0.370), vec3(0.205, 0.190, 0.168), smoothstep(0.36, 0.60, pore + 0.12 * lot));
			base *= 0.78 + 0.42 * pore;
			ROUGHNESS = 0.74;
			SPECULAR = 0.22;
		}
		ALBEDO = clamp(base * keep, vec3(0.0), vec3(0.50));
		AO = mix(0.55, 1.0, contact);
	} else {
		joint = (fract(vec2((u - 2.3) / 4.4, (y - 1.3) / 2.6) + 0.5) - 0.5) * vec2(4.4, 2.6);
		float gap = min(abs(joint.x), abs(joint.y));
		float footprint = max(0.006, aa * 0.45);
		// A subpixel mortar line covers only a fraction of the sample.
		seam = (1.0 - smoothstep(0.009, 0.031 + footprint, gap)) * panel_joint * min(1.0, 0.035 / footprint) * step(coat, 0.5);
		float lip = panel_joint * (1.0 - seam) * (1.0 - smoothstep(0.035 + aa, 0.065 + aa, gap)) * step(coat, 0.5);
		float weathered = smoothstep(0.09, 0.40, pore);
		keep = 1.0 + (0.068 * lip - mix(0.64, 0.50, weathered) * seam) * (1.0 - roof) * calm;
		// Derivatives must be evaluated before a non-uniform distance branch.
		// Medium loses subpixel relief over 18..26 m, High over 30..38 m.
		// Coat failure is broad enough to read from a street. The same sampled
		// albedo drives the mortar, exposed aggregate and grain of the patch.
		float belt = smoothstep(0.45, 0.82, y / max(block_h, 1.0));
		float plaster = limewash * (0.58 + 0.40 * lot);
		vec3 render_coat = mix(vec3(0.62, 0.57, 0.46), vec3(0.42, 0.54, 0.49), lot);
		float peel = smoothstep(0.08, 0.36, pore + 0.075 * (lot - 0.5));
		base = mix(grain, render_coat * (0.45 + 1.25 * pore), plaster * peel * mix(0.85, 1.10, weathered));
		base *= (0.72 + 0.24 * lot) * (vec3(0.92) + 0.48 * v_tint);
		// W12: Unmistakable district architectural trim, plinths, fascia stripes & shutter bays.
		if (v_skin < 0.5 && roof < 0.5) {
			if (arch_style == 3) {
				// D4 School: cream limestone plinth & institutional horizontal cornice bands.
				float plinth = 1.0 - smoothstep(1.05, 1.18 + aa, y);
				float belt_s = 1.0 - smoothstep(0.14, 0.24 + aa, abs(mod(y + 0.1, 3.0) - 0.1));
				base = mix(base, vec3(0.50, 0.47, 0.39) * (0.85 + 0.25 * pore), clamp(plinth * 0.72 + belt_s * 0.55, 0.0, 0.85));
			} else if (arch_style == 4) {
				// D5 Hospital: crisp clinical pale mint-white ceramic band + dark clean base.
				float h_plinth = 1.0 - smoothstep(0.95, 1.10 + aa, y);
				float h_band = (1.0 - smoothstep(0.18, 0.28 + aa, abs(y - 2.6))) * 0.55;
				base = mix(base * 1.18, vec3(0.30, 0.36, 0.36), h_plinth * 0.55);
				base = mix(base, vec3(0.56, 0.62, 0.60), h_band);
			} else if (arch_style == 5) {
				// D6 Gas Station: Soviet blue/amber service fascia stripe near roofline.
				float fascia = smoothstep(block_h - 1.9, block_h - 1.6, y) * (1.0 - smoothstep(block_h - 0.35, block_h - 0.15, y));
				float stripe_pos = clamp((y - (block_h - 1.75)) / 1.35, 0.0, 1.0);
				vec3 gas_col = stripe_pos > 0.52 ? vec3(0.68, 0.44, 0.14) : vec3(0.16, 0.30, 0.50);
				base = mix(base, gas_col * (0.78 + 0.32 * pore), fascia * 0.82);
			} else if (arch_style == 6) {
				// D7 Police: heavy dark slate plinth + muted precinct blue mid-band.
				float p_plinth = 1.0 - smoothstep(1.35, 1.48 + aa, y);
				float p_band = 1.0 - smoothstep(0.14, 0.24 + aa, abs(y - 3.1));
				base = mix(base, vec3(0.14, 0.16, 0.20), p_plinth * 0.65);
				base = mix(base, vec3(0.17, 0.26, 0.44), p_band * 0.62);
			} else if (arch_style == 7) {
				// D8 Warehouses: reinforced concrete lower plinth + wide steel roll-up loading shutter bays.
				float w_plinth = 1.0 - smoothstep(0.85, 0.98 + aa, y);
				base = mix(base, vec3(0.28, 0.29, 0.27) * (0.85 + 0.22 * pore), w_plinth * 0.78);
				float bay_u = fract(u / 5.4);
				float shutter = step(0.18, bay_u) * step(bay_u, 0.82) * step(y, 3.6) * step(0.15, y);
				float slats = 0.68 + 0.32 * smoothstep(0.2, 0.8, sin(y * 28.0) * 0.5 + 0.5);
				base = mix(base, vec3(0.26, 0.28, 0.30) * slats, shutter * 0.78);
			} else if (arch_style == 8) {
				// D9 Industrial: heavy soot grime plinth + rusted steel structural horizontal girders.
				float i_plinth = 1.0 - smoothstep(1.5, 1.8 + aa, y);
				float girder = 1.0 - smoothstep(0.10, 0.18 + aa, abs(mod(y, 4.0) - 3.4));
				base = mix(base, vec3(0.12, 0.10, 0.09), i_plinth * 0.65);
				base = mix(base, vec3(0.32, 0.17, 0.10), girder * 0.65);
			} else if (arch_style == 9) {
				// D10 Substation: unmistakable yellow/black high-voltage hazard chevron base stripe.
				float h_zone = step(0.22, y) * step(y, 0.78);
				float chevron = step(0.5, fract((u + y) * 1.4));
				vec3 hv_col = mix(vec3(0.10, 0.10, 0.10), vec3(0.62, 0.48, 0.11), chevron);
				base = mix(base, hv_col * (0.80 + 0.25 * pore), h_zone * 0.82);
			} else if (arch_style == 10) {
				// D11 Power Station: monumental brutalist dark vertical steel ribs + upper turbine band.
				float rib = 1.0 - smoothstep(0.16, 0.26 + aa, abs(fract(u / 4.2) - 0.5) * 4.2);
				float t_band = step(block_h - 2.4, y) * step(y, block_h - 1.5);
				base = mix(base, vec3(0.16, 0.18, 0.20), rib * 0.55);
				base = mix(base, vec3(0.46, 0.34, 0.14), t_band * 0.45);
			}
		}
		if (coat > 1.5) {
			// Lapped boards, painted once: sea green, ochre or never. Each board throws a line of shade on the next.
			float course = y / 0.165;
			float each = hash12(vec2(floor(course), floor(u / 2.7 + seed * 5.0 + 0.5 * floor(course)) + seed * 71.0));
			float under = smoothstep(0.0, 0.22 + aa * 4.0, fract(course));
			float pick = fract(lot * 23.7);
			vec3 paint = pick < 0.40 ? vec3(0.176, 0.240, 0.232) : (pick < 0.68 ? vec3(0.292, 0.250, 0.176) : vec3(0.232, 0.224, 0.212));
			base = mix(paint, vec3(0.222, 0.212, 0.196), smoothstep(0.30, 0.56, pore + 0.18 * each));
			base *= (0.76 + 0.34 * each) * (0.70 + 0.75 * pore) * mix(1.0, mix(0.50, 1.05, under), calm);
		} else if (coat > 0.5) {
			// Limewash over brick; it has fallen where the wall is wet, at the foot and under the eaves.
			vec2 at = vec2(u, y) * 0.62 + seed * 29.0;
			float loss = 0.62 * drift(at) + 0.38 * drift(at * vec2(2.7, 3.4) + 7.0) + 0.30 * smoothstep(1.2, 0.2, y) - 0.06;
			float bare = smoothstep(0.63, 0.70 + aa, loss + 0.22 * (pore - 0.3));
			vec3 wash = mix(vec3(0.352, 0.366, 0.352), vec3(0.316, 0.286, 0.222), step(0.55, fract(lot * 13.1)));
			base = mix(wash * (0.78 + 0.46 * pore) * (0.72 + 0.40 * drift(at * 0.8 + 3.0)), base, bare);
		}
		// Forty years of stove smoke under the eaves of a cottage.
		base *= 1.0 - 0.34 * cottage * (1.0 - roof) * smoothstep(1.5, 0.0, abs(block_h - y - 0.1)) * step(v_skin, 0.5);
		base *= 1.0 - soot * (0.18 + 0.46 * belt * (1.0 - roof));
		float pale = 0.0;
		if (!mobile_fast && detail > 0.5 && panel_joint > 0.3 && v_skin < 0.5 && roof < 0.5) {
			// Cast slabs read across a yard: soot under the joints, rain drawn long from the parapet, rust from the lifting loops.
			float rain = 0.55 * drift(vec2(u * 0.9 + seed * 37.0, y * 0.07));
			rain += 0.45 * mix(drift(vec2(u * 3.1 + seed * 11.0, y * 0.16)), 0.5, smoothstep(0.22, 0.65, aa));
			rain = smoothstep(0.46, 0.78, rain + 0.20 * smoothstep(9.0, 0.0, block_h - y));
			float fall = mod(1.3 - y, 2.6);
			float thin = min(1.0, 0.24 / aa);
			float ledge = max(thin * (1.0 - smoothstep(0.04, 0.10 + aa, abs(joint.y))), 0.45 - 0.45 * fall);
			float dice = hash12(floor(vec2((u - 2.3) / 2.2, (1.3 - y) / 2.6)) + seed * 71.0);
			float rusty = thin * step(0.42, dice) * (1.0 - smoothstep(0.0, 0.02 + 1.9 * dice, fall));
			rusty *= 1.0 - smoothstep(0.04, 0.10 + 0.5 * aa, abs(abs(joint.x) - 0.32));
			pale = 0.22 * (1.0 - rain);
			base *= (1.0 - 0.30 * rain) * (1.0 - 0.34 * ledge) * mix(0.86, 1.0, smoothstep(0.8, 3.8, y));
			base = mix(base, rust * (0.40 + 0.70 * pore), 0.62 * rusty);
		}
		if (!mobile_fast && detail > 0.5 && v_skin < 1.5 && roof < 0.5) {
			// Weather wider than any tile of the scan: clouds of damp a room across, torn by smaller ones, drawn down from the parapet and up from
			// the ground. Where such a patch dries, lime blooms on its rim.
			vec2 spot = vec2(u + seed * 113.0, y);
			float cloud = drift(spot * vec2(0.21, 0.29));
			float torn = drift(spot * vec2(0.92, 0.57) + 9.0);
			float field = 0.60 * cloud + 0.40 * torn + 0.16 * (0.5 - pore) + 0.12 * smoothstep(2.4, 0.3, y) + 0.10 * smoothstep(1.6, 0.0, block_h - y);
			moist = smoothstep(0.52, 0.72, field);
			salt = (1.0 - smoothstep(0.0, 0.075 + 0.5 * aa, abs(field - 0.50))) * smoothstep(0.30, 0.62, drift(spot * 3.7 + 3.0) + 0.30 * (pore - 0.4));
			salt *= (0.35 + 0.65 * smoothstep(3.4, 1.2, y)) * step(coat, 1.5) * (1.0 - cottage * 0.5);
			base *= mix(vec3(1.06, 1.04, 1.0), vec3(0.70, 0.74, 0.77), moist);
			base = mix(base, vec3(0.43, 0.44, 0.42) * (0.55 + 0.75 * pore), 0.42 * salt);
		}
		// The upper floors of a block stand in the night, not in the street: its windows have to outshine its walls.
		base *= mix(1.0, 0.52 + pale, smoothstep(3.6, 15.0, y) * (1.0 - cottage));
		relief = near;
		if (relief > 0.0) {
			// The windows of a cottage stand 0.85 m lower than those of a block.
			float row_y = y + 0.85 * cottage;
			float col = floor((u - 1.2) / 2.2 + 0.5);
			float from_axis = u - (1.2 + col * 2.2);
			// Water drips off the two sill ends, not the middle of the glass.
			float drip_edge = abs(abs(from_axis) - 0.46);
			float win = ceil((row_y - 1.95) / 2.6);
			float fall = 1.95 + 2.6 * win - row_y;
			float exists = step(v_skin, 0.5) * step(0.0, col) * step(1.2 + col * 2.2, face_w - 1.0) * step(0.0, win) * step(2.6 * (win + 1.0), block_h - 1.4 + 0.85 * cottage);
			float reach = 0.7 + 1.5 * hash12(vec2(col, win) + seed * 91.0);
			float stain = front * exists * (1.0 - smoothstep(0.0, reach, fall)) * (1.0 - smoothstep(0.035, 0.21 + aa, drip_edge));
			float drip_coord = (u + 0.19 * seed) * 1.7;
			float drip_col = floor(drip_coord);
			float rivulet = 1.0 - smoothstep(0.02, 0.17 + aa, abs(fract(drip_coord) - 0.42 - 0.05 * sin(y * 5.0)) * (1.0 + 0.8 * clamp(block_h - y, 0.0, 2.0)));
			float drip = step(v_skin, 0.5) * rivulet * (1.0 - roof) * step(0.58, hash12(vec2(drip_col, seed * 53.0))) * (1.0 - smoothstep(0.0, 1.2 + 1.6 * hash12(vec2(drip_col, 7.0)), block_h - y));
			float mottle = 1.0;
			if (detail > 1.5) {
				mottle = 0.65 + 0.35 * smoothstep(0.10, 0.56, pore);
				flake = smoothstep(0.58, 0.77, pore) * (1.0 - roof) * step(coat, 0.5);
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
		contact = smoothstep(0.025, 0.29, y);
		// Capillary rise follows the same masonry grain as the roughness map.
		// Use the building seed so neighbouring blocks do not share a tide mark.
		float rise = min(1.40, wick_height * (0.74 + 0.28 * seed - 0.24 * pore + 0.06 * seam * calm));
		float waterline = 1.0 - smoothstep(0.025, 0.095 + aa, abs(y - rise));
		ground_damp = (1.0 - smoothstep(0.11, min(rise + 0.12, 1.40), y)) * (1.0 - roof);
		keep *= 1.0 - 0.11 * waterline * relief * (1.0 - roof) * calm;
		float kicked = smoothstep(0.055, 0.31 + aa, y + 0.055 * (pore - 0.5));
		float render_edge = (1.0 - smoothstep(0.02, 0.083 + aa, abs(y - (0.27 + 0.065 * (lot - 0.5))))) * front;
		keep *= mix(0.36, 1.0, kicked) * (1.0 - render_edge * 0.19 * calm);
		base *= 1.0 - 0.42 * ground_damp;

		ALBEDO = clamp(base * keep, vec3(0.0), vec3(0.50));
		if (mobile_fast || detail < 0.5) {
			// No relief and no weather here to hold the torch back: an arm away pale plaster burnt out to cream.
			ALBEDO *= mix(0.66, 1.0, smoothstep(0.5, 3.2, -VERTEX.z));
		}
		AO = clamp(mix(0.56, 1.0, contact) - 0.16 * seam * calm - 0.08 * ground_damp, 0.32, 1.0);
		if (relief > 0.0) {
			NORMAL_MAP_DEPTH = 0.63 * relief;
			float r_tex = 0.75;
			if (coat < 1.5) {
				NORMAL_MAP = textureGrad(masonry_normal, tuv, dx, dy).rgb;
				r_tex = textureGrad(masonry_roughness, tuv, dx, dy).r;
			} else {
				NORMAL_MAP = vec3(0.5, 0.5 + 0.30 * (0.5 - fract(y / 0.165)) * calm, 1.0);
			}
			vec2 slope = clamp(joint * 25.0, vec2(-1.0), vec2(1.0));
			slope *= 1.0 - smoothstep(vec2(0.018), vec2(0.058 + aa), abs(joint));
			vec3 sand = micro_detail(tuv * 12.0, dx * 12.0, dy * 12.0, -6.0 + (VERTEX.z + 8.0) * (8.0 / 7.0));
			NORMAL_MAP.xy = clamp(NORMAL_MAP.xy + 0.60 * sand.xy - 0.12 * slope * calm * panel_joint * (1.0 - roof) * step(coat, 0.5), vec2(0.0), vec2(1.0));
			float dry = min(0.98, 0.69 + 0.31 * r_tex);
			float stone = mix(dry, 0.40 + 0.18 * r_tex, ground_damp);
			stone = clamp(stone + 0.13 * (pore - 0.5) + 0.09 * seam * calm, 0.36, 0.98);
			// A lamp or a torch finds the wet streaks on a wall before the wall.
			stone = mix(stone, 0.36, 0.70 * run);
			stone = mix(mix(stone, 0.50, 0.55 * moist), 0.95, 0.7 * salt);
			ROUGHNESS = clamp(mix(0.94, stone, relief * (1.0 - flake)) + sand.z, 0.30, 1.0);
		}
		SPECULAR = mix(0.09, 0.32, max(max(ground_damp, run), 0.45 * moist)) * (1.0 - flake) * relief;
	}
	// The lamp that stands before a wall lays a scallop on it, brightest at the height of a man and gone under the eaves.
	// It is light, not glow: the masonry shows in it and an unlit wall takes none.
	EMISSION = vec3(0.0);
	if (gain > 0.0) {
		float level = joinery && v_skin < 2.5 ? 4.0 : y;
		vec2 spill = texture(lamp_map, v_foot).ra;  // the heat of the arc, the light it lays
		float heart = spill.y;
		float climb = level - 1.9;
		float scallop = heart * mix(1.0, heart, spill.x) * (1.0 - roof) * contact / (1.0 + 0.16 * climb * climb);
		IRRADIANCE = vec4(lamp_light * mix(vec3(1.70, 0.46, 0.21), vec3(1.0), spill.x) * mix(vec3(1.0), glow, 0.4) * (scallop * (0.9 + 1.6 * gain) * 20.0), 0.05);
		// What the street throws back is spent by the third floor: a tall block fades into the night above its lamps.
		AO *= mix(1.0, 0.36, smoothstep(3.5, 17.0, level) * (1.0 - cottage));
	}
}
