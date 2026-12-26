// stencil_title.gdshader — GL Compatibility / mobile-safe, canvas item for a Label.
// The title card of the main menu (V2 of Session 27): the letters are cut across once, through the middle of the capitals, the way a stencil is cut to hold its islands, and the dark outline is cut with them, so the
// backdrop shows through the cut. The cut is measured in the label's own pixels from the middle of its rect, where the text block sits (vertical alignment centre). Two cuts and 3 px (launch 5) read as a strikethrough.
// Uniforms:
//   label_h : the height of the label's rect in px (the script keeps it).
//   cut_px  : the thickness of the cut in px.
shader_type canvas_item;

uniform float label_h = 120.0;
uniform float cut_px = 2.4;

varying vec2 v_local;

float chip_hash(vec2 p) {
	vec3 k = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	k += dot(k, k.yzx + 33.33);
	return fract((k.x + k.y) * k.z);
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	float y = v_local.y - label_h * 0.5;
	float dist = abs(y);
	// Subtle weathered paint-chip variation along the stencil slit, held static for zero flicker.
	float speck = chip_hash(floor(v_local * vec2(0.75, 1.0)));
	float chip = step(0.86, speck) * 0.65;
	float cut_mask = smoothstep(cut_px * 0.5 - 0.45 + chip, cut_px * 0.5 + 0.55 + chip, dist);
	// Crisp 1px top bevel highlight where painted steel catches the streetlamp above the cut.
	float upper_lip = (1.0 - smoothstep(0.0, 1.8, abs(y + cut_px * 0.5 + 1.0))) * step(0.0, cut_mask);
	float lower_wear = smoothstep(0.78, 0.96, v_local.y / max(label_h, 1.0)) * step(0.93, speck) * 0.22;
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.93, 0.72), upper_lip * 0.22);
	COLOR.a *= cut_mask * (1.0 - lower_wear);
}
