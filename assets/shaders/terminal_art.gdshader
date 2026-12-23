// Grade the art in its existing TextureRect pass. Keep the lamp glass
// luminous, rolling into the same obsidian at the corners of either ending.
shader_type canvas_item;
render_mode unshaded;

uniform float dawn : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 radius = (UV - vec2(0.46, 0.50)) * vec2(1.3, 1.0);
	float vignette = smoothstep(0.075, 0.61, dot(radius, radius));
	vec2 sun = (UV - vec2(0.29, 0.39)) * vec2(0.92, 1.85);
	float air = max(0.0, 1.0 - dot(sun, sun));
	vec3 smoke = vec3(0.027, 0.039, 0.059);
	vec3 scene = mix(COLOR.rgb, smoke, 0.16 + 0.55 * vignette);
	vec3 sodium = vec3(0.27, 0.13, 0.034) * air * air;
	COLOR.rgb = scene + sodium * dawn * (1.0 - vignette);
}
