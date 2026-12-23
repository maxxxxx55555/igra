// Canvas jacket sleeves and dark leather gloves for the two-handed gun view.
// The authored vertex colour picks the zone (warm = leather, green = cloth) and
// keeps its cuff, fold and seam values; UV runs around (x) and along (y) a limb.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/viewmodel_fill.gdshaderinc"

uniform sampler2D grime_map : filter_linear_mipmap, repeat_enable;
// UV2.x: supporting fingertips follow the pump fully, the elbow not at all.
uniform float support_travel = 0.0;

varying vec3 v_at;

void vertex() {
	v_at = VERTEX;
	VERTEX.z += UV2.x * support_travel;
}

void fragment() {
	float leather = step(0.004, COLOR.r - COLOR.g);
	float tone = dot(COLOR.rgb, vec3(0.3333));
	float soil = texture(grime_map, v_at.xz * 5.3 + v_at.y * 3.1).r;
	float patchy = held_noise(v_at.xz * 41.0 + v_at.yy * 37.0);
	vec3 n = NORMAL;
	vec3 base;
	float rough;
	float cavity = 1.0;
	if (leather > 0.5) {
		// Pebbled hide, creased across the knuckles and polished where it grips.
		vec2 grain_at = vec2(UV.x * 34.0, UV.y * 46.0);
		float grain = held_noise(grain_at) * 0.6 + held_noise(grain_at * 2.3 + 7.0) * 0.4;
		float bend = UV.y * 3.0 * TAU + 1.4 * sin(UV.x * TAU) + patchy * 2.2;
		float crease = smoothstep(0.80, 0.99, sin(bend));
		float seam = 1.0 - smoothstep(0.012, 0.030 + fwidth(UV.x), abs(UV.x - 0.5));
		float polish = smoothstep(0.52, 0.86, patchy) * (1.0 - crease);
		base = mix(vec3(0.046, 0.037, 0.031), vec3(0.078, 0.061, 0.049), smoothstep(0.075, 0.135, tone));
		base *= (0.70 + 0.55 * grain) * (0.78 + 0.40 * soil);
		base = mix(base, vec3(0.120, 0.096, 0.076), polish * 0.40);
		cavity = (1.0 - 0.62 * crease) * (1.0 - 0.50 * seam);
		rough = clamp(0.62 - 0.16 * polish + 0.14 * grain, 0.42, 0.82);
		n += TANGENT * ((held_noise(grain_at + vec2(0.35, 0.0)) - held_noise(grain_at - vec2(0.35, 0.0))) * 0.34)
				+ BINORMAL * (cos(bend) * 0.16 * smoothstep(0.55, 0.95, sin(bend)));
	} else {
		// Loose canvas: long folds around the arm, then a twill that fades out
		// before its threads fall below a pixel.
		float cuff = 1.0 - smoothstep(0.072, 0.080, tone);
		float slack = held_noise(vec2(UV.x * 5.0, UV.y * 6.0) + v_at.xz * 9.0 + 3.0);
		float fold_at = UV.y * 31.0 + 1.5 * sin(UV.x * TAU + 0.7) + 9.0 * slack;
		float fold = sin(fold_at);
		vec2 thread = vec2(UV.x * 74.0 + UV.y * 74.0, UV.x * 74.0 - UV.y * 74.0) * TAU;
		float seen = 1.0 - smoothstep(1.1, 2.6, max(fwidth(thread.x), fwidth(thread.y)));
		float twill = 0.5 + 0.5 * sin(thread.x) * (0.62 + 0.38 * sin(thread.y));
		float rib = 0.5 + 0.5 * sin(UV.x * TAU * 30.0);
		// Muted olive charcoal; the turned cuff is a darker rib knit.
		base = vec3(0.057, 0.060, 0.049) * (0.62 + 4.4 * tone);
		base *= mix(1.0, 0.70 + 0.60 * twill, seen * (1.0 - cuff));
		base *= mix(1.0, 0.62 + 0.55 * rib, cuff);
		base *= (0.66 + 0.55 * soil) * (0.80 + 0.32 * patchy);
		float seam = 1.0 - smoothstep(0.006, 0.016 + fwidth(UV.x), abs(UV.x - 0.29));
		float stitch = step(0.45, fract(UV.y * 34.0)) * (1.0 - smoothstep(0.003, 0.009 + fwidth(UV.x), abs(UV.x - 0.315)));
		base = mix(base, vec3(0.110, 0.106, 0.086), stitch * 0.5 * (1.0 - cuff));
		cavity = (0.70 + 0.30 * smoothstep(-0.95, 0.35, fold)) * (1.0 - 0.55 * seam);
		rough = 0.90;
		n += BINORMAL * (cos(fold_at) * mix(0.34, 0.10, cuff)) + TANGENT * (cos(UV.x * TAU * 30.0) * 0.30 * cuff);
	}
	n = normalize(n);
	NORMAL = n;
	ALBEDO = base * cavity;
	METALLIC = 0.0;
	ROUGHNESS = rough;
	SPECULAR = mix(0.10, 0.26, leather);
	// Cloth this dark sits in the toe of the film curve: lift the bounce only, so
	// a real lamp overhead never bleaches the sleeve.
	EMISSION = held_bounce(n, VIEW, base * mix(2.35, 2.05, leather), vec3(mix(0.012, 0.075, leather)), rough, cavity);
}
