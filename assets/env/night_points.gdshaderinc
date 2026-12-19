// Shared by the sky and its reflection. No cubemap, time jitter or seam.
uniform highp vec3 moon_direction = vec3(-0.29004953, 0.52991926, -0.79690454);

vec3 star_seed(vec2 cell) {
	highp vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}
