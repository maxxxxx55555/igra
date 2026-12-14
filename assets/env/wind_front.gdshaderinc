// A common down-street pressure wave. Fast grass leads the stiffer
// crown; per-instance rotation must not rotate the wind with the mesh.
uniform bool weather_motion = false;
const vec2 WIND_AXIS = vec2(0.8, 0.6);

float gust_front(float metres, float seconds) {
	float front = sin(0.79 * seconds - 0.23 * metres);
	return smoothstep(-0.48, 0.91, front);
}

vec2 local_push(mat4 model, float distance_m) {
	vec2 x = model[0].xz;
	vec2 z = model[2].xz;
	return vec2(dot(WIND_AXIS, x), dot(WIND_AXIS, z)) * distance_m / max(vec2(dot(x, x), dot(z, z)), vec2(0.0001));
}
