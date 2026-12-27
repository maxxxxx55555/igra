shader_type canvas_item;
render_mode unshaded;
// One tube of the status corner (hud_3d.gd, _StatPlate): smoked glass, what is left in it, and the pale trail of what was just lost.
// Everything is a distance in the units of the control, so the edges are as fine as the screen allows at every size of phone.

uniform vec2 px = vec2(175.0, 22.0);
uniform vec4 tube = vec4(27.0, 5.0, 142.0, 12.0);
uniform float level = 1.0;
uniform float trail = 1.0;
uniform vec3 ink : source_color = vec3(0.7, 0.08, 0.07);
uniform float flow = 1.0;  // 0 with Reduce UI Motion
uniform float beat = 1.0;

void fragment() {
	vec2 p = UV * px;
	float fine = max(fwidth(p.y), 0.001);
	float r = tube.w * 0.5;
	vec2 q = p - tube.xy - vec2(0.0, r);
	float run = clamp(q.x, r, tube.z - r);
	float d = length(vec2(q.x - run, q.y)) - r;
	float inside = clamp(0.5 - d / fine, 0.0, 1.0);
	float h = clamp(q.y / r * 0.5 + 0.5, 0.0, 1.0);

	// a soft dark breath behind the tube and its sign holds them over a lit road
	float back = exp(-pow(max(d, 0.0) / 5.0, 2.0));
	back = max(back, exp(-pow(max(length(p - vec2(tube.x * 0.5, px.y * 0.5)) - 7.0, 0.0) / 5.0, 2.0)));
	vec3 rgb = vec3(0.008, 0.010, 0.013);
	float a = back * 0.46;
	// the empty glass: darker at its top, a thread of light on its lower lip
	rgb = mix(rgb, mix(vec3(0.010, 0.011, 0.014), vec3(0.060, 0.066, 0.074), h), inside);
	a = max(a, inside * 0.80);
	float lip = clamp(1.0 - abs(d + fine * 0.5) / fine, 0.0, 1.0);
	rgb = mix(rgb, vec3(0.70, 0.68, 0.62), lip * mix(0.10, 0.42, h));

	float bore = clamp(0.5 - (d + min(1.4, r * 0.34)) / fine, 0.0, 1.0);
	float x = q.x + q.y * 0.30;  // what is in it stands a little aslant
	float fill = clamp(0.5 + (level * tube.z - x) / fine, 0.0, 1.0) * step(0.002, level);
	float lost = clamp(0.5 + (trail * tube.z - x) / fine, 0.0, 1.0) * (1.0 - fill);
	rgb = mix(rgb, mix(vec3(0.95, 0.90, 0.80), ink, 0.25), bore * lost * 0.72);

	float t = TIME * flow;
	float wave = 0.5 + 0.5 * sin(x * 0.17 - t * 1.5 + 1.8 * sin(x * 0.061 + t * 0.7));
	vec3 deep = ink * mix(vec3(0.16), vec3(0.50), wave * 0.45 + 0.2);
	vec3 body = mix(ink * (0.92 + 0.34 * wave), deep, smoothstep(0.30, 0.98, h));
	body += (0.30 + 0.70 * ink) * exp(-pow((h - 0.24) / 0.11, 2.0)) * (0.30 + 0.25 * wave);  // the lamp on the glass
	body += ink * exp(-pow((h - 0.94) / 0.10, 2.0)) * 0.45;  // light that came through
	float front = level * tube.z - x;
	body += (0.35 + 0.65 * ink) * exp(-pow(front / 2.6, 2.0)) * 0.55 * step(level, 0.995);
	rgb = mix(rgb, body * mix(0.72, 1.12, beat), bore * fill);
	a = max(a, bore * fill);

	// its glow on the night round it
	vec2 near = vec2(q.x - clamp(q.x, r, max(level * tube.z - r, r)), q.y);
	float halo = exp(-max(length(near) - r, 0.0) / 3.4) * (1.0 - inside) * 0.34 * beat * step(0.002, level);
	rgb = mix(rgb, ink * 1.1, halo / max(halo + a, 0.001));
	a = min(a + halo * 0.7, 1.0);
	COLOR = vec4(rgb, a * COLOR.a);
}
