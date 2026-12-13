// One panorama tap. Confine the cool airlight to the sky, never the
// ambient light on the street, and fade it out toward the zenith.
shader_type sky;

uniform sampler2D panorama : source_color, filter_linear, repeat_enable;

void sky() {
	float belt = 1.0 - smoothstep(0.08, 0.69, abs(EYEDIR.y - 0.05));
	vec3 stars = texture(panorama, SKY_COORDS).rgb;
	// A bright star can darken its entire compression block. Reconstruct
	// the upper haze gradient and admit only positive starlight over it.
	vec3 haze = mix(vec3(0.016, 0.031, 0.045), vec3(0.020, 0.056, 0.055),
		smoothstep(0.38, 0.50, SKY_COORDS.y));
	vec3 light = max(stars - haze, vec3(0.0));
	float core = smoothstep(0.014, 0.050, dot(light, vec3(0.333333)));
	vec3 sky = mix(haze + light * core, stars, smoothstep(0.50, 0.57, SKY_COORDS.y));
	COLOR = sky * 0.24 + vec3(0.010, 0.014, 0.022) * belt;
}
