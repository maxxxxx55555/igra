// The night over the town, for GL Compatibility. One sky for every tier: a gradient, the far town and its clouds in the cover
// (the look of ProceduralSkyMaterial, number for number), then the moon, the stars and thin cirrus, which only the eye sees:
// the ambient cube never gets them, so no light falls from them on the street. No TIME in here: it would redraw that cube each frame.
shader_type sky;
render_mode use_debanding;

uniform vec4 sky_top_color : source_color = vec4(0.01, 0.02, 0.03, 1.0);
uniform vec4 sky_horizon_color : source_color = vec4(0.05, 0.07, 0.10, 1.0);
uniform vec4 ground_bottom_color : source_color = vec4(0.01, 0.02, 0.03, 1.0);
uniform vec4 ground_horizon_color : source_color = vec4(0.05, 0.07, 0.10, 1.0);
uniform vec4 sky_cover_modulate : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform sampler2D sky_cover : source_color, filter_linear, hint_default_black;
uniform float inv_sky_curve = 1.7647;
uniform float inv_ground_curve = 3.75;
uniform float sky_energy_multiplier = 1.0;
uniform float ground_energy_multiplier = 1.0;

uniform sampler2D moon_disc : source_color, filter_linear_mipmap, repeat_disable, hint_default_transparent;
uniform sampler2D wisps : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec3 moon_dir = vec3(-0.29, 0.53, -0.797);
/// The size of the disc: the sine of its half angle.
uniform float moon_radius = 0.026;
/// What the eye gets of the moon and of the stars, in units of a white that the camera of the stage does not clip.
uniform float moon_light = 0.0;
uniform float star_light = 0.0;
/// Rain clouds: 0 a clear night, 1 a closed sky with a dull glow where the moon stands.
uniform float overcast : hint_range(0.0, 1.0) = 0.0;

vec3 dice(vec2 at) {
	vec3 p = fract(vec3(at.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

/// One star in a cell of a grid on the faces of a cube, and never nearer to its edge than the star is wide.
vec3 stars(vec3 eye, float cells, float pixel, float seed) {
	vec3 size = abs(eye);
	vec2 at;
	float face;
	if (size.y >= size.x && size.y >= size.z) {
		at = eye.xz / size.y;
		face = 1.0;
	} else if (size.x >= size.z) {
		at = eye.zy / size.x;
		face = eye.x > 0.0 ? 2.0 : 3.0;
	} else {
		at = eye.xy / size.z;
		face = eye.z > 0.0 ? 4.0 : 5.0;
	}
	vec2 grid = (at + 1.0) * cells;
	vec2 cell = floor(grid);
	vec3 roll = dice(cell + vec2(face * 131.0 + seed, face * 57.0));
	vec3 more = dice(cell.yx + vec2(face * 17.0, seed + 211.0));
	// Far more faint ones than bright ones, as in the real sky.
	float flux = 0.045 * pow(max(roll.z, 0.006), -0.80) * step(more.x, 0.62);
	float width = max(pixel * cells * 0.62, 0.012) * (1.0 + 0.22 * min(flux, 1.2));
	vec2 off = (fract(grid) - 0.5 - (roll.xy - 0.5) * 0.76) / width;
	vec3 tint = mix(vec3(1.0, 0.83, 0.66), vec3(0.74, 0.86, 1.0), smoothstep(0.08, 0.72, more.y));
	return tint * min(flux, 1.6) * exp(-dot(off, off));
}

void sky() {
	vec3 eye = EYEDIR;
	float angle = acos(clamp(eye.y, -1.0, 1.0));
	float c = 1.0 - angle / (PI * 0.5);
	vec3 above = mix(sky_horizon_color.rgb, sky_top_color.rgb, clamp(1.0 - pow(max(1.0 - c, 0.0), inv_sky_curve), 0.0, 1.0));
	vec3 cover = texture(sky_cover, SKY_COORDS).rgb * sky_cover_modulate.rgb;
	above = (above + cover) * sky_energy_multiplier;
	if (!AT_CUBEMAP_PASS) {
		float pixel = max(length(dFdx(eye)), length(dFdy(eye)));
		vec2 lie = eye.xz / (max(eye.y, 0.0) + 0.22);
		float cirrus = texture(wisps, lie * 0.23 + vec2(0.13, 0.41)).r * smoothstep(0.02, 0.26, eye.y);
		float bank = clamp(dot(cover, vec3(3.4)), 0.0, 1.0);
		float open = 1.0 - overcast;

		vec3 gap = eye - moon_dir;
		float away = length(gap);
		// The light that the air scatters forward: a tight aureole and a wide, very weak one.
		float halo = 0.14 * exp(-away / 0.045) + 0.034 * exp(-away / 0.20);
		vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), moon_dir));
		vec2 disc = vec2(-dot(gap, side), dot(gap, cross(moon_dir, side))) / moon_radius;
		vec4 moon = vec4(0.0);
		if (dot(eye, moon_dir) > 0.9 && dot(disc, disc) < 1.09) {
			float level = log2(max(pixel / moon_radius * 128.0, 1.0));
			moon = textureLod(moon_disc, vec2(disc.x, -disc.y) * 0.4808 + 0.5, level);
		}
		float through = (1.0 - 0.55 * cirrus) * (1.0 - 0.80 * bank) * (1.0 - 0.94 * overcast);
		vec3 pale = vec3(0.90, 0.95, 1.0);
		vec3 seen = moon.rgb * moon.a * through;
		seen += pale * halo * mix(1.0, 0.55, overcast) * (1.0 + 1.5 * cirrus);
		seen += pale * cirrus * (0.0065 + 0.40 * halo) * open;
		above += seen * moon_light;

		if (star_light > 0.001 && open > 0.02) {
			vec3 field = stars(eye, 21.0, pixel, 3.0) + 0.55 * stars(eye.zxy, 47.0, pixel, 91.0);
			// Thicker air near the horizon, the glare of the moon and any cloud put the faint ones out.
			float air = smoothstep(0.035, 0.34, eye.y) * smoothstep(0.03, 0.42, away);
			above += field * air * (1.0 - moon.a) * (1.0 - 0.85 * cirrus) * (1.0 - bank) * open * open * star_light;
		}
	}
	c = (angle - PI * 0.5) / (PI * 0.5);
	vec3 below = mix(ground_horizon_color.rgb, ground_bottom_color.rgb, clamp(1.0 - pow(clamp(1.0 - c, 0.0, 1.0), inv_ground_curve), 0.0, 1.0));
	COLOR = mix(below * ground_energy_multiplier, above, step(0.0, eye.y));
}
