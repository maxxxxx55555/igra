// A string of small glass bulbs: one draw for a span, no light of its own.
// The mains ripple passes along the string (em_ripple.gdshaderinc).
shader_type spatial;
render_mode unshaded;

#include "res://assets/shaders/em_ripple.gdshaderinc"

uniform vec4 glass : source_color = vec4(1.0, 0.58, 0.20, 1.0);
uniform float energy : hint_range(0.0, 3.0) = 1.1;
uniform float sway : hint_range(0.0, 0.2) = 0.045; // 0 with Reduce Motion

varying vec3 hangs;

void vertex() {
	hangs = MODEL_MATRIX[3].xyz;
	VERTEX.x += sway * sin(TIME * 1.1 + hangs.x * 0.7 + hangs.z * 0.4);
}

void fragment() {
	ALBEDO = glass.rgb * energy * em_gain(hangs);
}
