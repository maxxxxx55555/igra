// LampDetails' additive sodium cone with the same near/mid response.
// Beyond 48 m reject the entire instance before transparent rasterization.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

uniform vec3 cone_color : source_color = vec3(0.831, 0.663, 0.306);
uniform float intensity : hint_range(0.0, 0.45) = 0.13;
uniform float fresnel_power : hint_range(1.0, 5.0) = 2.5;
uniform float vertical_fade : hint_range(0.5, 4.0) = 1.9;

varying flat float v_distance_gain;

void vertex() {
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	float d2 = dot(centre, centre);
	v_distance_gain = 1.0 - smoothstep(1444.0, 2304.0, d2);
	if (d2 >= 2304.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	float top_soft = smoothstep(0.0, 0.14, UV.y);
	float bot_fade = pow(clamp(1.0 - UV.y, 0.0, 1.0), vertical_fade);
	float edge = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), fresnel_power);
	float density = clamp(top_soft * bot_fade * edge, 0.0, 1.0);
	ALBEDO = cone_color * density * intensity;
	ALPHA = density * v_distance_gain;
}
