shader_type spatial;

// The eye of a creature: a wet lens over a mirror. A beam that comes from beside the viewer runs into the eye, off the mirror behind it and
// straight back, which is why the eyes of an animal burn in a torch and are gone the moment it goes out. Everything here is an answer to a
// light: there is no term that gives any off, and the light of the sky is refused, so in a blackout an eye is as black as the head round it.
uniform vec3 mirror : source_color = vec3(0.78, 0.86, 0.62);
uniform float shine = 1.0;
// The street lamps, as the hide gets them (monster_sculpt.gdshader): zero while the district is dark.
uniform sampler2D lamp_map : filter_linear, repeat_disable, hint_default_black;
uniform vec4 lamp_rect = vec4(0.0, 0.0, 0.01, 0.01);
uniform vec3 lamp_light = vec3(0.0);

varying float away;
varying vec3 street;

void vertex() {
	away = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	street = vec3(0.0);
	if (lamp_light.r > 0.0) {
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		street = lamp_light * textureLod(lamp_map, (at.xz - lamp_rect.xy) * lamp_rect.zw, 0.0).a;
	}
}

void fragment() {
	ALBEDO = mirror * 0.05;
	ROUGHNESS = 0.2;
	SPECULAR = 0.5;
	// A lamp stands overhead: it does not go down the pupil and back, it lies as one wet point on the upper half of the lens.
	vec3 zenith = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	float point = pow(max(dot(normalize(NORMAL), normalize(VIEW + 0.7 * zenith)), 0.0), 22.0);
	IRRADIANCE = vec4(street * (90.0 * point), 1.0);
	RADIANCE = vec4(0.0, 0.0, 0.0, 1.0);
}

void light() {
	float face = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float back = max(dot(LIGHT, VIEW), 0.0);
	float wet = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	// The mirror is seen through the pupil: hot in the middle, sunk into the wet dark of the eye towards the lids.
	float pupil = smoothstep(0.58, 0.99, face);
	pupil *= pupil;
	// The mirror sends back a narrow cone, so what the square of the distance took on the way does not show in it as it does on a hide.
	float give = shine * (1.4 + 0.55 * clamp(away - 2.0, 0.0, 14.0));
	float glint = pow(back, 34.0) * pupil * give + pow(back, 6.0) * 0.10 * pupil;
	vec3 light = LIGHT_COLOR * ATTENUATION;
	// However near the torch, the eye keeps its colour: past full it gives no more, or all of them would be the same white hole.
	float full = dot(light, vec3(0.333)) * glint;
	DIFFUSE_LIGHT += light * clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	SPECULAR_LIGHT += mirror * mirror * (1.9 * full / (1.0 + full)) + light * (0.10 * pow(wet, 90.0));
}
