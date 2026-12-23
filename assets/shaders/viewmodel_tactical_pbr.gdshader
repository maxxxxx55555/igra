// viewmodel_tactical_pbr.gdshader — GL Compatibility / mobile-safe single pass.
// Tactical machined gunmetal + tarnished brushed-brass flashlight viewmodel shader.
// Vertex COLOR.r selects zone:
//   0.00 = Anodized gunmetal barrel (#161a1e) with subtle diamond micro-knurl
//   0.35 = Machined cooling fins (#1d2228)
//   0.70 = Milled tarnished brushed-brass bezel (#7d6336, metallic 0.80, rough 0.56)
//   1.00 = Recessed parabolic reflector & warm tungsten core (#f0c46c)
// Vertex COLOR.g = radial/crevice factor (0 = core/recess, 1 = outer lip/flat).
// Vertex COLOR.b = 1 on the leather of the glove that holds the housing.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 barrel_color : source_color = vec3(0.086, 0.102, 0.118); // #161a1e
uniform vec3 fin_color : source_color = vec3(0.114, 0.133, 0.157);    // #1d2228
uniform vec3 brass_color : source_color = vec3(0.490, 0.388, 0.212);  // #7d6336
uniform vec3 brass_tarnish : source_color = vec3(0.150, 0.116, 0.066);
uniform vec3 tungsten_color : source_color = vec3(1.0, 0.886, 0.690); // #ffe2b0
uniform vec3 moon_rim_color : source_color = vec3(0.16, 0.24, 0.35);
uniform float district_fill : hint_range(0.0, 1.0) = 0.0;
uniform float beam_intensity : hint_range(0.0, 2.0) = 1.0;

varying vec2 v_edge;
// The zone and the glove mark are one value per face. Interpolated, an edge-on sliver
// can overshoot into the lamp zone and leave a burnt white pixel on the thumb.
varying flat vec2 v_mark;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_mark = COLOR.rb;
	v_edge = vec2(VERTEX.z, NORMAL.y * 0.65 - NORMAL.x * 0.35 + 0.25);
}

void fragment() {
	float zone = v_mark.x;
	float hide = step(0.5, v_mark.y);
	float detail_g = clamp(COLOR.g, 0.0, 1.0);

	// Edge samples extrapolate past the face; a normal longer than one blows up in pow().
	vec3 N = normalize(NORMAL + vec3(0.0, 0.0, 1e-5));
	vec3 V = normalize(VIEW);
	float ndotv = clamp(dot(N, V), 0.0, 1.0);
	float grazing = 1.0 - ndotv;
	float fresnel = grazing * grazing * grazing;

	// Fine bead-blasted texture + lathe radial brush rings along UV.y (never lengthwise stripes)
	vec2 uv_span = fwidth(UV);
	float bead_span = max(260.0 * uv_span.x, 220.0 * uv_span.y);
	float bead = (hash12(floor(UV * vec2(260.0, 220.0))) - 0.5) * (1.0 - smoothstep(0.35, 1.0, bead_span));
	float lathe_ring = 0.5;
	if (zone >= 0.20 && zone < 0.85) {
		lathe_ring += sin(UV.y * 420.0 + bead * 0.9) * 0.5 * (1.0 - smoothstep(1.0, 3.14159, 420.0 * uv_span.y));
	}
	// Fade fine crosshatching once both ridges project into one pixel.
	vec2 pitch = UV * vec2(36.0, 28.0);
	float footprint = max(fwidth(pitch.x), fwidth(pitch.y));

	// Directional moonlight key + warm sodium bounce lobes in view space for crisp metal specularity
	vec3 L_moon = normalize(vec3(-0.42, 0.84, 0.34));
	vec3 H_moon = normalize(L_moon + V);
	float ndotl_moon = clamp(dot(N, L_moon), 0.0, 1.0);
	vec3 L_bounce = normalize(vec3(-0.20, -0.55, 0.80));
	vec3 H_bounce = normalize(L_bounce + V);

	vec3 albedo = barrel_color;
	float metallic = 0.68;
	float roughness = 0.48;
	float spec = 0.55;
	float spec_exp = 24.0;
	vec3 emission = vec3(0.0);

	if (hide > 0.5) {
		// Dark hide, pebbled, with a crease where the thumb bends.
		float pebble = mix(hash12(floor(UV * vec2(190.0, 150.0))), 0.5, smoothstep(0.35, 1.0, max(190.0 * uv_span.x, 150.0 * uv_span.y)));
		float crease = smoothstep(0.86, 0.99, sin(UV.y * 96.0 + 1.6 * sin(UV.x * 21.0)));
		albedo = mix(vec3(0.054, 0.043, 0.034), vec3(0.088, 0.070, 0.056), pebble) * (1.0 - 0.6 * crease) * (barrel_color.g / 0.102);
		metallic = 0.0;
		roughness = 0.88;
		spec = 0.10;
		spec_exp = 14.0;
	} else if (zone < 0.20) {
		// Zone 0: Bead-blasted anodized gunmetal barrel (#161a1e) with subtle diamond micro-knurl
		vec2 lines = abs(fract(vec2(pitch.x + pitch.y, pitch.x - pitch.y)) - 0.5);
		float cut = smoothstep(0.08, 0.42, min(lines.x, lines.y));
		float diamond = mix(cut, 0.45, smoothstep(0.25, 0.75, footprint));
		float knurl_band = smoothstep(0.08, 0.16, UV.y) * (1.0 - smoothstep(0.84, 0.94, UV.y));
		float k = mix(1.0, 0.72 + 0.36 * diamond, knurl_band);
		albedo = barrel_color * k * (0.94 + 0.10 * bead);
		metallic = mix(0.60, 0.74, diamond * knurl_band);
		roughness = clamp(mix(0.40, 0.54, (1.0 - diamond) * knurl_band) + bead * 0.04, 0.26, 0.68);
		spec = 0.39;
		spec_exp = 32.0;
	} else if (zone < 0.52) {
		// Zone 1: Machined cooling fins with recessed dark anodized troughs
		float groove_ao = mix(0.32, 1.15, detail_g);
		albedo = fin_color * groove_ao * (0.95 + 0.06 * lathe_ring);
		metallic = 0.78;
		roughness = clamp(mix(0.50, 0.32, detail_g) + bead * 0.03, 0.24, 0.64);
		spec = 0.47;
		spec_exp = 38.0;
	} else if (zone < 0.85) {
		// Zone 2: Milled tarnished brushed-brass bezel (#7d6336, metallic 0.80, rough 0.56)
		float ring_patina = 0.45 + 0.55 * detail_g;
		vec3 brushed = mix(brass_tarnish, brass_color, ring_patina);
		albedo = brushed * (0.94 + 0.08 * lathe_ring + 0.03 * bead);
		metallic = 0.80;
		roughness = clamp(0.56 + (1.0 - detail_g) * 0.14 + (lathe_ring - 0.5) * 0.06, 0.48, 0.74);
		spec = 0.56;
		spec_exp = 26.0;
		// The bulb spills over the rolled lip and dies away along the collar.
		float lip = 1.0 - smoothstep(-0.1425, -0.1235, v_edge.x);
		float inside = 1.0 - smoothstep(0.10, 0.60, detail_g);
		emission += tungsten_color * vec3(1.0, 0.70, 0.38) * lip * lip * mix(0.030, 0.20, inside) * beam_intensity;
	} else {
		// Zone 3: Deeply recessed parabolic reflector & warm tungsten glow core
		float is_core = 1.0 - smoothstep(0.14, 0.32, detail_g);
		// The reflector rolls into a tarnished seat; its outer land should not
		// read as a white wire when viewed tangent to the lens.
		float seat = smoothstep(0.65, 0.99, detail_g);
		vec3 refl_col = mix(vec3(0.54, 0.46, 0.32), brass_color, seat);
		albedo = mix(refl_col, tungsten_color, is_core);
		metallic = mix(0.95, 0.15, is_core);
		roughness = mix(0.21 + 0.22 * seat, 0.24, is_core);
		spec = mix(0.65, 0.31, seat);
		spec_exp = 48.0;
		float dish_bounce = (1.0 - detail_g * 0.72) * mix(0.82, 0.41, seat);
		emission += tungsten_color * mix(dish_bounce, 1.85, is_core) * beam_intensity;
	}

	float spec_moon = pow(max(dot(N, H_moon), 0.0), spec_exp);
	float spec_warm = pow(max(dot(N, H_bounce), 0.0), spec_exp * 0.85);
	float top_crescent = clamp(v_edge.y, 0.0, 1.0);

	// Authored highlights supplement a powered district or active lamp. The
	// standard PBR response to real lights remains independent of this fill.
	vec3 base_ambient = albedo * (0.26 + 0.52 * ndotl_moon) * (0.55 + 0.45 * detail_g);
	vec3 metallic_spec = mix(moon_rim_color, brass_color * 0.85, step(0.52, zone) * step(zone, 0.85)) * spec_moon * mix(0.36, 0.58, metallic);
	// The turned steel keeps a dim roll of light; only the brass takes the warm one.
	vec3 warm_bounce_spec = tungsten_color * spec_warm * beam_intensity * mix(0.014, 0.075, step(0.50, zone)) * (1.0 - hide);
	vec3 rim_edge = moon_rim_color * fresnel * top_crescent * 0.34;

	ALBEDO = albedo;
	METALLIC = metallic;
	ROUGHNESS = roughness;
	SPECULAR = spec;
	float has_fill = max(district_fill, step(0.0001, beam_intensity));
	EMISSION = emission + warm_bounce_spec + (base_ambient + metallic_spec + rim_edge) * has_fill;
}
