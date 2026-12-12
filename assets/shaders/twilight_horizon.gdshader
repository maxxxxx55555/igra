// One panorama tap. Confine the cool airlight to the sky, never the
// ambient light on the street, and fade it out toward the zenith.
shader_type sky;

uniform sampler2D panorama : source_color, filter_linear, repeat_enable;

void sky() {
	float belt = 1.0 - smoothstep(0.08, 0.69, abs(EYEDIR.y - 0.05));
	vec3 stars = texture(panorama, SKY_COORDS).rgb;
	COLOR = stars * 0.24 + vec3(0.010, 0.014, 0.022) * belt;
}
