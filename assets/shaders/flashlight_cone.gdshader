// flashlight_cone.gdshader — GL Compatibility / mobile-safe, single pass, no texture.
// The light the damp air scatters back out of the beam. The mesh only says where to draw: every pixel solves how near its view ray
// passes to the axis of the beam and how far down it, so the shaft is a volume from any side, hot at the lens, thinning with the
// square of its width and gone before the end of the mesh.
// The hand mesh runs down -Z from its origin; the third-person CylinderMesh runs down -Y about its middle (cylinder_height > 0).
shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 beam_color : source_color = vec4(1.0, 0.886, 0.690, 1.0); // #ffe2b0
uniform float intensity : hint_range(0.0, 4.0) = 0.024;
uniform float cylinder_height = 0.0;
uniform float axial_pow : hint_range(0.25, 8.0) = 1.55;
uniform float edge_soft : hint_range(0.0, 1.0) = 0.88;
uniform float mist_motion : hint_range(0.0, 1.0) = 1.0;
uniform float flicker : hint_range(0.0, 0.5) = 0.025;
// Radius at the lens and at the far ring, and the length between them, in metres.
uniform vec3 beam_shape = vec3(0.024, 0.60, 3.25);

varying flat vec3 v_lens;
varying flat vec3 v_axis;
varying flat float v_strength;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float drift(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	bool tube = cylinder_height > 0.0;
	v_lens = (MODELVIEW_MATRIX * vec4(0.0, tube ? 0.5 * cylinder_height : 0.0, 0.0, 1.0)).xyz;
	v_axis = normalize((MODELVIEW_MATRIX * (tube ? vec4(0.0, -1.0, 0.0, 0.0) : vec4(0.0, 0.0, -1.0, 0.0))).xyz);
	v_strength = intensity * (1.0 + mist_motion * flicker * sin(TIME * 7.0) * sin(TIME * 4.3));
}

void fragment() {
	float span = cylinder_height > 0.0 ? cylinder_height : beam_shape.z;
	vec3 ray = normalize(VERTEX);
	// The nearest points of the view ray and of the axis.
	float along_both = dot(ray, v_axis);
	float skew = max(1.0 - along_both * along_both, 0.0009);
	float down = clamp((dot(v_axis, -v_lens) + along_both * dot(ray, v_lens)) / skew, 0.0, span);
	vec3 spot = v_lens + v_axis * down;
	float miss = length(spot - ray * max(dot(spot, ray), 0.0));
	float part = down / span;
	float wide = mix(beam_shape.x, beam_shape.y, part);
	// Radial: brightest on the axis, no rim. Lengthwise: the same light spread over a wider disc.
	float inside = clamp(1.0 - (miss * miss) / (wide * wide), 0.0, 1.0);
	inside = pow(inside, mix(1.2, 2.4, edge_soft));
	float thin = 0.070 / (wide + 0.035);
	float fade = pow(1.0 - part, axial_pow) * smoothstep(0.0, 0.03, part + 0.012);
	float depth = 1.0 / sqrt(skew + 0.02);
	// Damp air is not even: slow wisps cross the beam.
	float wisp = mix(1.0, 0.45 + 1.10 * drift(vec2(down * 7.0 - TIME * 0.22 * mist_motion, miss * 26.0 + 3.0 * down)), 0.8);
	ALBEDO = beam_color.rgb * vec3(1.0, 0.97, 0.91);
	float density = max(v_strength * inside * thin * fade * depth * wisp, 0.0);
	ALPHA = density / (1.0 + 3.0 * density);
}
