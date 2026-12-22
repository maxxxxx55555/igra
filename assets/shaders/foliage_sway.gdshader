// Bending from the anchored trunk to the tips of the forked bare mesh.
shader_type spatial;

uniform vec4 leaf_color : source_color = vec4(0.15, 0.45, 0.18, 1.0);
uniform float roughness : hint_range(0.5, 1.0) = 0.9;
uniform float sway_strength : hint_range(0.0, 0.5) = 0.08;
uniform float sway_top : hint_range(0.1, 5.0) = 1.2;
uniform float wind_speed : hint_range(0.0, 6.0) = 1.6;
uniform float gust_strength : hint_range(0.0, 0.5) = 0.05;

#include "res://assets/env/wind_front.gdshaderinc"

void vertex() {
	if (weather_motion && sway_strength > 0.0) {
		float metres = dot(MODEL_MATRIX[3].xz, WIND_AXIS);
		float front = gust_front(metres, TIME - 0.31);
		float breath = sin(TIME * wind_speed - metres * 0.31);
		// The existing bare mesh joins the trunk at local y = -0.9.
		float height = clamp((VERTEX.y + 0.90) / (sway_top + 1.1), 0.0, 1.0);
		float push = sway_strength * (0.24 + 0.32 * front) * breath + front * gust_strength;
		VERTEX.xz += local_push(MODEL_MATRIX, push * height * height);
	}
}

void fragment() {
	ALBEDO = leaf_color.rgb;
	ROUGHNESS = roughness;
	SPECULAR = 0.09;  // the trunk's bark value; the default 0.5 outshines this dark albedo
}
