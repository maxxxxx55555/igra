// The lit air under a street lamp (scripts/world/lamp_details.gd, one MultiMesh a district). Only the far wall of the shell is
// drawn: one layer of fill instead of two, and no seam when the camera walks through it. It adds the light the mist sends to the
// eye: as long as the beam the eye looks through, hot under the shade, thin over the road, drifting. No texture, one pass.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_front, unshaded, fog_disabled, shadows_disabled;

// A night street is metered at eight (world_env_setup.gd, CAMERA_GAIN_BY_STAGE), before this layer is blended: a bright amber burns to
// white there and lies on the sky as a grey triangle. The colour is kept dark and the density carries the light.
uniform vec3 cone_color : source_color = vec3(0.345, 0.172, 0.052);
uniform float mesh_height = 1.0;
uniform float intensity : hint_range(0.0, 1.0) = 0.13;
// How tightly the beam gathers round its axis, and how fast it thins on the way down.
uniform float fresnel_power : hint_range(1.0, 5.0) = 2.5;
uniform float vertical_fade : hint_range(0.5, 4.0) = 1.9;
uniform bool weather_motion = false;

varying flat vec3 v_axis;
varying flat float v_gain;
varying flat vec3 v_heat;  // a lamp that has just struck lights its mist red
varying float v_along;
varying float v_mist;

void vertex() {
	v_along = clamp(0.5 - VERTEX.y / mesh_height, 0.0, 1.0);
	v_axis = normalize(MODELVIEW_MATRIX[1].xyz);
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	float d2 = dot(centre, centre);
	// A shell the camera stands in thins out before it can lie over the whole view; a far one hands over to the mist of the street.
	v_gain = smoothstep(4.0, 42.0, d2) * (1.0 - smoothstep(2500.0, 4624.0, d2)) * COLOR.a;
	v_heat = COLOR.rgb;
	if (d2 >= 4624.0 || COLOR.a < 0.004) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float drift = weather_motion ? TIME : 0.0;
		// Three slow swells of mist, worked out at the corners: a phone pays nothing for them in the fill.
		v_mist = 0.70 + 0.17 * sin(at.x * 1.7 + at.y * 1.1 + drift * 0.31)
				+ 0.15 * sin(at.z * 2.1 - at.y * 1.9 - drift * 0.43)
				+ 0.10 * sin((at.x + at.z) * 3.3 + at.y * 3.1 + drift * 0.67);
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	// Both measured across the beam, so a lamp seen from below keeps its shape.
	vec3 wall = NORMAL - v_axis * dot(NORMAL, v_axis);
	vec3 sight = VIEW - v_axis * dot(VIEW, v_axis);
	float mu = abs(dot(wall, sight)) / max(length(wall) * length(sight), 0.0001);
	float chord = mu * exp((mu * mu - 1.0) * (fresnel_power + 0.25)) * smoothstep(0.0, 0.44, mu);
	float shade = smoothstep(0.0, 0.045, v_along);
	float fall = 0.30 / (0.30 + v_along * vertical_fade) * (1.0 - smoothstep(0.42, 1.0, v_along));
	float near = smoothstep(0.8, 3.0, -VERTEX.z);
	float air = intensity * chord * shade * fall * v_mist * v_gain * near;
	// The heart of the beam is a shade paler than its skirt.
	ALBEDO = cone_color * v_heat * (1.0 + 0.7 * shade * chord * (1.0 - smoothstep(0.0, 0.30, v_along)));
	ALPHA = min(1.35 * air, 1.0);
}
