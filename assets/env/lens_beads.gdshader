// The existing lens mesh encodes phase, wetness threshold and row in RGB.
// Beads gather, release and slide; the cloth leaves a gently curved dry edge.
shader_type canvas_item;
render_mode unshaded;

uniform float strength = 0.0;
uniform float viewport_height = 720.0;
uniform float viewport_width = 1280.0;
uniform float wipe_active = 0.0;
uniform float wipe_progress = 0.0;

varying float v_visibility;

void vertex() {
	float seed = COLOR.r;
	float phase = fract(TIME * (0.042 + 0.026 * seed) + seed);
	float run = smoothstep(0.58, 0.97, phase);
	float y = COLOR.b + (0.025 * phase + 0.077 * run) * (0.62 + seed);
	float life = smoothstep(0.0, 0.13, phase) * (1.0 - smoothstep(0.90, 1.0, phase));
	float load = smoothstep(COLOR.g - 0.042, COLOR.g + 0.055, strength);
	float fade = load * life * smoothstep(0.30, 0.41, strength) * COLOR.a;
	float x = VERTEX.x / max(viewport_width, 1.0);
	float edge = mix(-0.20, 1.25, wipe_progress) + (y - 0.5) * (y - 0.5) * 0.28;
	float cloth = mix(1.0, smoothstep(edge - 0.095, edge, x), wipe_active);
	VERTEX.y += y * viewport_height;
	VERTEX.x += run * (seed - 0.5) * 3.0;
	v_visibility = fade * cloth;
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	uv.y = (uv.y - 0.22) * 1.40;
	uv.x *= 1.0 - 0.24 * uv.y;
	float r2 = dot(uv, uv);
	float bead = 1.0 - smoothstep(0.60, 1.0, r2);
	vec2 catchlight = uv + vec2(0.31, 0.49);
	float glint = 1.0 - smoothstep(0.0, 0.17, dot(catchlight, catchlight));
	float rim = smoothstep(0.22, 0.68, r2) * max(0.0, uv.y);
	vec3 tone = mix(vec3(0.035, 0.054, 0.068), vec3(0.68, 0.76, 0.81), glint + 0.54 * rim);
	COLOR = vec4(tone, v_visibility * bead * (0.07 + 0.18 * glint + 0.10 * rim));
}
