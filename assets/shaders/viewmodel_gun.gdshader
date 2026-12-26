// Worn service weapon, single pass. Two materials share it: blued steel and
// oiled walnut (or bakelite). The mesh carries planar metres in UV, the distance
// to the nearest machined edge in UV2, and in COLOR: r shade, g rubber, b grooves.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/viewmodel_fill.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_map : filter_linear_mipmap, repeat_enable;
uniform vec3 pigment : source_color = vec3(0.09, 0.10, 0.12);
uniform vec3 worn : source_color = vec3(0.45, 0.45, 0.44);
uniform float map_mean = 0.10;
uniform vec2 map_scale = vec2(1.0);
uniform vec2 map_offset = vec2(0.0);
uniform float wood : hint_range(0.0, 1.0) = 0.0;
// Grooves per metre across a grip or the slide handle.
uniform float ribs = 0.0;
// The flanks of the rifle magazine are stamped: the ribs and the lip of the floor plate are drawn here and cost no triangle.
uniform float stamped = 0.0;
// The magazine, drawn with an alpha of zero, travels with the hand that changes it.
uniform mat4 magazine = mat4(1.0);

varying flat float loose;
// +1 on the right flank of a part, -1 on the left one.
varying flat float flank;

// The press work of one flank, 0 in the sheet and 1 on a crest: `down` in metres from the receiver, `back` 0 at the front edge and 1 at
// the rear one. Four round ribs across the front, one long rib down the spine, and the rolled lip of the floor plate under its seam.
float press(float down, float back) {
	float rung = 0.5 - 0.5 * cos((down - 0.0300) * (TAU / 0.0185));
	float across = smoothstep(0.15, 0.85, rung) * smoothstep(0.03, 0.16, back) * smoothstep(0.70, 0.57, back) * step(0.0300, down) * step(down, 0.1040);
	float spine = smoothstep(0.17, 0.04, abs(back - 0.84)) * smoothstep(0.1080, 0.1020, down);
	return max(max(across, spine), smoothstep(0.1085, 0.1125, down));
}

void vertex() {
	loose = step(COLOR.a, 0.5);
	flank = NORMAL.x < 0.0 ? -1.0 : 1.0;
	if (COLOR.a < 0.5) {
		VERTEX = (magazine * vec4(VERTEX, 1.0)).xyz;
		NORMAL = mat3(magazine) * NORMAL;
		TANGENT = mat3(magazine) * TANGENT;
	}
}

void fragment() {
	// Mesh UVs carry 4 and 6 repeats per metre.
	vec2 metres = (UV - vec2(0.23, 0.47)) / vec2(4.0, 6.0);
	vec2 at = metres * map_scale + map_offset;
	vec2 bump_at = at;
	if (wood > 0.5) {
		// Stay inside one board of either scan: mirror before its joints.
		vec2 fold = abs(fract(at * 0.5) * 2.0 - 1.0);
		at = vec2(0.395 + 0.46 * fold.x, 0.200 + 0.098 * fold.y);
		bump_at = vec2(0.207 + 0.086 * fold.y, at.x);
	}
	vec3 scan = texture(albedo_map, at).rgb;
	float lum = clamp(dot(scan, vec3(0.2126, 0.7152, 0.0722)) / map_mean, 0.25, 2.2);
	float pores = texture(rough_map, bump_at).r;
	float grime = held_noise(metres * vec2(46.0, 70.0));
	float nick = held_noise(metres * vec2(310.0, 480.0));

	// Handling rubs the finish off the edges first, in broken patches.
	float edge = min(UV2.x, UV2.y);
	float reach = mix(0.0003, 0.0030, grime * grime * grime) * (0.35 + 1.1 * nick);
	// A holster takes the finish off a few stretches of an edge and leaves the rest of it blue: a gun is not drawn in outline.
	float stretch = smoothstep(0.38, 0.72, held_noise(metres * vec2(17.0, 24.0) + 5.3));
	float rubbed = (1.0 - smoothstep(reach * 0.35, reach + fwidth(edge), edge)) * smoothstep(0.42, 0.86, nick * 0.55 + grime * 0.6) * mix(0.22, 1.0, stretch);

	vec3 base;
	vec3 gloss;
	float rough;
	float metal;
	if (wood > 0.5) {
		// Oil collects between fibres; long hand contact polishes the ridges.
		float fibre = held_noise(metres * vec2(30.0, 430.0));
		// Growth rings run the length of the stock and wander with the grain.
		float ring = held_noise(metres * vec2(9.0, 120.0) + vec2(0.0, 2.2 * grime));
		float vein = smoothstep(0.30, 0.62, ring) * 0.62 + fibre * 0.38;
		base = pigment * mix(0.34, 1.42, clamp(lum * 0.42 + vein * 0.72 - 0.16, 0.0, 1.0)) * mix(0.58, 1.10, grime);
		base = mix(base, worn, rubbed * 0.36);
		rough = clamp(0.38 + 0.20 * (1.0 - grime) + 0.10 * fibre + 0.10 * rubbed, 0.30, 0.84);
		gloss = vec3(0.085, 0.080, 0.074);
		metal = 0.0;
	} else {
		// A magazine is phosphated sheet that lives in a pouch: no polish to lose and hardly a speck of rust.
		float rust = clamp((scan.r - scan.b * 1.35) * 9.0, 0.0, 1.0) * mix(1.0, 0.25, loose);
		float brush = held_noise(metres * vec2(38.0, 460.0));
		base = pigment * mix(0.60, 1.30, clamp(lum * 0.5, 0.0, 1.0)) * (0.88 + 0.22 * brush);
		// The oxide left in the pores is brown, never a painted orange.
		base = mix(base, vec3(0.034, 0.017, 0.010), rust * 0.42 * (1.0 - rubbed));
		base = mix(base, worn, rubbed * 0.50);
		// Wiped with oil: blue steel is dark where it faces the player and bright where it turns into the light.
		rough = clamp(0.28 + 0.24 * pores + 0.08 * brush + 0.24 * rust - 0.08 * rubbed, 0.24, 0.82);
		gloss = mix(pigment * 3.1 + vec3(0.040, 0.044, 0.050), worn, rubbed * 0.7) * (1.0 - 0.7 * rust);
		metal = 0.55 * (1.0 - rust);
		base *= mix(1.0, 0.62, loose);
		gloss *= mix(1.0, 0.70, loose);
		rough = mix(rough, max(rough, 0.52), loose);
	}
	float steel = 1.0 - step(0.5, wood);
	float relief = wood > 0.5 ? 0.55 : 0.75;
	vec3 bump = texture(normal_map, bump_at).rgb;
	bump.xy = wood > 0.5 ? bump.yx : bump.xy;
	if (COLOR.b > 0.5) {
		// Moulded horizontal grooves; filtered out before they alias.
		float turn = metres.x * ribs * TAU;
		float seen = 1.0 - smoothstep(0.9, 2.4, fwidth(turn));
		float groove = smoothstep(-0.2, 0.9, sin(turn));
		base *= mix(1.0, mix(0.50, 1.12, groove), seen);
		bump.x = clamp(bump.x + 0.34 * cos(turn) * seen, 0.0, 1.0);
		// Cut across the grain, wood keeps little of its polish.
		gloss *= 0.55;
		rough = min(rough + 0.12, 0.86);
	}
	if (COLOR.g > 0.5) {
		base = vec3(0.027, 0.027, 0.028) * (0.75 + 0.5 * grime) * (0.80 + 0.4 * nick);
		rough = 0.86;
		gloss = vec3(0.022);
		metal = 0.0;
		steel = 0.0;
		relief = 0.35;
	}
	base *= COLOR.r;
	gloss *= COLOR.r;
	vec3 tilt = bump * 2.0 - 1.0;
	vec3 n = normalize(NORMAL + (TANGENT * tilt.x + BINORMAL * tilt.y) * relief);
	// The wide sides alone: a chamfer has no width in UV2, the front and the back are narrower.
	float carved = 1.0;
	float wide = UV2.x + UV2.y;
	if (stamped * loose > 0.5 && wide > 0.0255) {
		float down = metres.x;
		float back = flank > 0.0 ? UV2.x / wide : UV2.y / wide;
		float seen = 1.0 - smoothstep(0.0050, 0.0090, fwidth(down));
		float crest = press(down, back);
		// Height 0.6 mm: a steeper wall would catch the lamp as a bright wire. BINORMAL runs with UV2.x.
		vec2 rise = vec2(press(down + 0.0005, back) - press(down - 0.0005, back), (press(down, back + 0.015) - press(down, back - 0.015)) / (0.03 * wide) * 0.001 * flank);
		vec3 cut = normalize(n - (TANGENT * rise.x + BINORMAL * rise.y) * (0.60 * seen));
		// The sheet lies in the shade of its ribs and a crest is rubbed by the pouch. The roll-off below would level both, so it comes after.
		carved = max(1.0 + seen * (1.5 * (dot(cut, vec3(-0.462, 0.770, 0.440)) - dot(n, vec3(-0.462, 0.770, 0.440))) + mix(-0.50, 0.55, crest)), 0.12);
		n = cut;
	}
	// Rain lies on oiled steel and on varnish as a film in patches, and in a patch stand a few beads of one to four millimetres; a phone too
	// coarse for them draws the film alone.
	float drench = smoothstep(0.36, 0.66, held_noise(metres * vec2(19.0, 27.0) + 1.7)) * (1.0 - COLOR.g) * (1.0 - 0.7 * loose);
	rough = mix(rough, max(rough * 0.62, 0.22), 0.75 * drench * min(lamp_near.w, 1.0) * (1.0 - flash));
	vec2 yard = metres * 118.0;
	vec2 cell = floor(yard);
	float pick = held_hash(cell + 3.7);
	vec2 bead = fract(yard) - 0.5 - 0.44 * (vec2(held_hash(cell + 11.1), held_hash(cell + 23.9)) - 0.5);
	bead /= mix(0.07, 0.27, fract(pick * 7.3) * fract(pick * 7.3));
	float drop = drench * step(0.58, pick) * (1.0 - smoothstep(0.70, 1.05, length(bead))) * (1.0 - smoothstep(0.22, 0.50, max(fwidth(yard.x), fwidth(yard.y)))) * COLOR.r;
	NORMAL = n;
	// A flat receiver takes a lamp overhead on its whole side at once: steel gives back less of it than wood does.
	ALBEDO = base * (1.0 - 0.6 * metal);
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = 0.34 * COLOR.r;
	IRRADIANCE = HELD_SKY;
	RADIANCE = HELD_SKY;
	vec3 near = held_bounce(n, VIEW, base * mix(1.0, 2.1, COLOR.g), gloss, rough, mix(0.35, 1.0, COLOR.r));
	// The key and a lamp can stand in one line, and their sum leaves the toe of the film curve: rolled off, blue steel stays blue steel.
	// On the brightest street the flat cheek of a receiver or a magazine faces a lamp whole: blued steel takes in most of that.
	near *= mix(1.0, mix(0.78, 0.40, loose), steel * min(lamp_near.w, 1.0));
	float glare = dot(near, vec3(0.30, 0.59, 0.11));
	// Parkerised and oiled: the film curve makes paint of any hue that the cool sky leaves on steel.
	near = mix(vec3(glare) * vec3(0.985, 1.0, 1.015), near, mix(1.0 - 0.7 * metal, 0.14, steel));
	near = mix(near, glare * vec3(0.90, 0.98, 1.08), 0.65 * loose * steel);
	// Edges rubbed bare still flash. The roll-off belongs to the whole of the steel, rust included: a brown patch that kept the wide
	// range of wood stood on the brightest street as pale as its plaster.
	EMISSION = near * mix(1.0, 2.8, metal) / (1.0 + glare * mix(6.0, 52.0, 0.55 * steel * (1.0 + 0.45 * loose) * (1.0 - 0.8 * rubbed))) * carved;
	// A bead is dark where it lets the steel through and holds the lamp in one point.
	EMISSION = mix(EMISSION, EMISSION * 0.60 + (0.24 - 0.20 * flash) * held_drop(normalize(n + 1.3 * (TANGENT * bead.x + BINORMAL * bead.y)), VIEW), drop * min(3.0 * lamp_near.w, 1.0));
	if (flash > 0.0) {
		// The burning powder draws the machined edges of the gun and whatever turns away from the eye, most near the muzzle.
		float crisp = 1.0 - smoothstep(0.0006, 0.0016 + 1.2 * fwidth(edge), edge);
		float away = 1.0 - clamp(dot(n, VIEW), 0.0, 1.0);
		EMISSION += vec3(1.0, 0.70, 0.40) * (flash * COLOR.r * (0.085 * crisp + 0.30 * away * away * away) * max(n.y, 0.0) * smoothstep(0.25, 0.95, -VERTEX.z));
	}
}
