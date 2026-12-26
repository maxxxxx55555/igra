// damage_vignette.gdshader — GL Compatibility / mobile-safe, single pass.
// Ember-red heartbeat vignette when the player is hurt. Pulses at 60 bpm,
// on its peak at the hit: the script drives `strength` 0..1 and `age` together.
// Uniforms:
//   strength     : float — current damage feedback 0..1 (drive from code)
//   age          : float — seconds since the hit; the beat is a cosine of it
//   pulse_bpm    : float — heartbeat rate (60.0)
//   tint         : vec4 source_color — blood ember (#b4452f)
//   edge_width   : float — vignette thickness 0.05..0.5 (0.30)
// Usage: CanvasLayer -> TextureRect(full, transparent)/ColorRect with material;
//        $Rect.material.set_shader_parameter("strength", clamp(hp_deficit, 0, 1))
shader_type canvas_item;

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float age : hint_range(0.0, 4.0) = 0.0;
uniform float pulse_bpm : hint_range(20.0, 180.0) = 60.0;
uniform vec4 tint : source_color = vec4(0.706, 0.271, 0.184, 1.0);
uniform float edge_width : hint_range(0.05, 0.5) = 0.30;

void fragment() {
    vec2 c = SCREEN_UV - 0.5;
    vec2 ec = c * vec2(1.0, 1.12);
    float d = length(ec) * 1.4142;
    // Organic radial edge wobble breaks up synthetic circular vignette banding.
    float ang = atan(c.y, c.x);
    float wobble = 0.045 * sin(ang * 5.0 + 1.1) * cos(ang * 3.0 - 0.7);
    float mask = smoothstep(1.0 - edge_width + wobble, 1.04, d);
    // Double-beat lub-dub pulse driven strictly by `age` (never TIME): peaks at 0 on hit.
    float phase = fract(age * pulse_bpm / 60.0);
    float beat = clamp(0.46 + 0.54 * max(exp(-pow(min(phase, 1.0 - phase) * 5.8, 2.0)), 0.58 * exp(-pow((phase - 0.28) * 7.2, 2.0))) * step(0.0, age), 0.0, 1.0);
    vec3 col = mix(tint.rgb, tint.rgb * 0.42, smoothstep(0.5, 1.0, mask) * 0.55);
    float a = mask * (0.64 + 0.36 * mask) * strength * beat;
    COLOR = vec4(col, a);
}
