// grain_overlay.gdshader — GL Compatibility / mobile-safe, single pass.
// Fullscreen animated film grain + vignette for the permanent-night mood.
// Uniforms:
//   grain_amount : float — noise amplitude, 0.03 by default: the final image holds without it (the recovery brief)
//   grain_scale  : float — pixel size of grain cells (1.0)
//   vignette     : float — corner darkening strength (0.35)
//   vignette_soft: float — falloff width 0..1 (0.45)
// Usage: CanvasLayer -> ColorRect (full rect, mouse_filter ignore)
//        with this ShaderMaterial; reads screen below automatically.
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear; // read 1:1 at SCREEN_UV: no coarser level is ever used
uniform float grain_amount : hint_range(0.0, 0.025) = 0.018;
uniform float grain_scale : hint_range(0.5, 4.0) = 1.0;
uniform float vignette : hint_range(0.0, 1.0) = 0.15;
uniform float vignette_soft : hint_range(0.05, 1.0) = 0.56;

// The cell hash used to repeat every 10 px (the fractions of its two multipliers were .1 and .7): a visible mosaic, not grain.
float hash(vec2 p) {
    vec3 p3 = fract(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
    vec3 col = texture(screen_tex, SCREEN_UV).rgb;
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    vec2 gp = floor(FRAGCOORD.xy * grain_scale);
    float g = hash(gp + TIME * vec2(61.7, 37.3)) - 0.5;
    float mid_weight = smoothstep(0.05, 0.22, luma) * (1.0 - smoothstep(0.72, 0.95, luma));
    float amp = min(grain_amount, 0.025);
    col += g * amp * (0.15 + 0.85 * mid_weight);
    vec2 c = SCREEN_UV - 0.5;
    float v = smoothstep(0.32, 0.32 + vignette_soft, length(c));
    col *= 1.0 - vignette * v;
    COLOR = vec4(col, 1.0);
}
