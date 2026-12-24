// The overhead cables: lines one pixel wide. A line has no face, so it takes a light the way a hair does: it glints where it
// hangs square to the light and to the eye, and stays a black thread everywhere else. The direction of the cable rides in NORMAL.
shader_type spatial;
render_mode cull_disabled, shadows_disabled, specular_disabled;

uniform vec3 iron = vec3(0.043, 0.051, 0.063);
uniform float glint : hint_range(0.0, 2.0) = 0.42;

varying vec3 v_along;

void vertex() {
	v_along = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	ALBEDO = iron;
	ROUGHNESS = 1.0;
}

void light() {
	float slant = dot(normalize(v_along), normalize(LIGHT + VIEW));
	float square = max(1.0 - slant * slant, 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (0.25 + glint * 24.0 * pow(square, 48.0));
}
