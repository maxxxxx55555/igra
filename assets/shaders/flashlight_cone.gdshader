// flashlight_cone.gdshader — GL Compatibility / mobile-safe, single pass, no texture.
// The light the damp air scatters back out of the beam. The mesh only says where to draw: every pixel adds up the haze along the part
// of its view ray that lies inside the beam, so the shaft is a volume from any side, also when you look along it, hot at the lens,
// thinning with the square of its width and gone before the end of the mesh.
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

// All of it in the space of the mesh: the hand draws its torch squeezed in depth, and the haze has to end where the mesh does.
const int STEPS = 6;

varying vec3 v_wall;
varying flat vec3 v_eye;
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
	v_wall = VERTEX;
	v_eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_strength = intensity * (1.0 + mist_motion * flicker * sin(TIME * 7.0) * sin(TIME * 4.3));
}

void fragment() {
	bool tube = cylinder_height > 0.0;
	float span = tube ? cylinder_height : beam_shape.z;
	float flare = (beam_shape.y - beam_shape.x) / span;
	// The mesh turned so that the lens is the origin and the beam runs down +z.
	vec3 eye = tube ? vec3(v_eye.x, v_eye.z, 0.5 * cylinder_height - v_eye.y) : vec3(v_eye.xy, -v_eye.z);
	vec3 wall = tube ? vec3(v_wall.x, v_wall.z, 0.5 * cylinder_height - v_wall.y) : vec3(v_wall.xy, -v_wall.z);
	vec3 ray = normalize(wall - eye);
	// How far the view ray runs inside the beam: from the wall it meets to the other wall or to the end.
	float r_wall = beam_shape.x + flare * wall.z;
	float a = dot(ray.xy, ray.xy) - flare * flare * ray.z * ray.z;
	float b = dot(wall.xy, ray.xy) - flare * r_wall * ray.z;
	float c = dot(wall.xy, wall.xy) - r_wall * r_wall;
	float dz = abs(ray.z) < 0.0001 ? 0.0001 : ray.z;
	float path = max(((dz > 0.0 ? span : 0.0) - wall.z) / dz, 0.0);
	if (a > 0.00001) {
		path = min(path, max((sqrt(max(b * b - a * c, 0.0)) - b) / a, 0.0));
	}
	// The haze along that run. Radial: brightest on the axis, no rim. Lengthwise: the same light spread over a wider disc.
	float sum = 0.0;
	vec3 heart = vec3(0.0);
	float soft = mix(1.2, 2.4, edge_soft);
	for (int i = 0; i < STEPS; i++) {
		vec3 at = wall + ray * path * (float(i) + 0.5) / float(STEPS);
		float part = clamp(at.z / span, 0.0, 1.0);
		float wide = beam_shape.x + flare * at.z;
		float inside = clamp(1.0 - dot(at.xy, at.xy) / (wide * wide), 0.0, 1.0);
		float haze = pow(inside, soft) * pow(1.0 - part, axial_pow) * smoothstep(0.0, 0.03, part + 0.012) / ((wide + 0.035) * wide);
		sum += haze;
		heart += at * haze;
	}
	heart /= max(sum, 0.0001);
	// Damp air is not even: slow wisps cross the beam.
	float wisp = mix(1.0, 0.45 + 1.10 * drift(vec2(heart.z * 3.0 + heart.y * 6.0 - TIME * 0.22 * mist_motion, heart.x * 9.0 + 2.0 * heart.z)), 0.6);
	ALBEDO = beam_color.rgb * vec3(1.0, 0.97, 0.91);
	float density = max(v_strength * 0.048 * sum * path / float(STEPS) * wisp, 0.0);
	ALPHA = density / (1.0 + 3.0 * density);
}
