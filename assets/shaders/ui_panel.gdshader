// All glass, edge work and grain share one mobile Compatibility canvas pass.
// Local coordinates also work on native Panel styleboxes, which do not promise quad UVs.
shader_type canvas_item;
render_mode unshaded;

uniform vec4 panel_color : source_color = vec4(0.063, 0.086, 0.118, 0.96);
uniform vec4 border_color : source_color = vec4(0.149, 0.192, 0.243, 1.0);
uniform vec4 brass : source_color = vec4(0.851, 0.608, 0.220, 1.0);
uniform vec2 rect_px = vec2(256.0, 128.0);
uniform float chamfer_px : hint_range(0.0, 32.0) = 5.0;
uniform float border_px : hint_range(0.0, 8.0) = 1.0;
uniform float grain_amount : hint_range(0.0, 0.12) = 0.024;
uniform float frame_inset : hint_range(0.0, 8.0) = 2.0;
uniform float bracket_strength : hint_range(0.0, 1.0) = 0.65;
uniform float header_warmth : hint_range(0.0, 1.0) = 0.70;

uniform float vignette = 0.0;
uniform float paper_fiber = 0.0;
uniform bool radar_glass = false;

varying vec2 local_px;
varying float item_alpha;

void vertex() {
    // The radar chart is printed through draw_set_transform on small windows, and
    // VERTEX is read before that scale: without it the bezel lands off the canvas.
    local_px = VERTEX * (radar_glass ? max(1.0, length(MODEL_MATRIX[0].xy)) : 1.0);
    item_alpha = COLOR.a;
}

float grain(vec2 p) {
    vec3 k = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    k += dot(k, k.yzx + 33.33);
    return fract((k.x + k.y) * k.z);
}

void fragment() {
    vec2 size_px = max(rect_px, vec2(1.0));
    vec2 uv = local_px / size_px;
    if (radar_glass) {
        // Same draw and texture as the surveyed terrain. Do not tint chart ink
        // outside the bezel or introduce a square quad on the HUD.
        vec2 disc = uv - vec2(0.5);
        float radius = length(disc);
        // Keep the entire coverage ramp inside the clipped HUD quad, even
        // at the four tangencies. Derivatives follow Android stretch scale.
        float edge_px = (0.5 - radius) * min(size_px.x, size_px.y);
        float aa = max(0.55, 0.72 * fwidth(edge_px));
        edge_px -= aa;
        float rim = 1.0 - smoothstep(0.8 - aa, 0.8 + aa, edge_px);
        float light = clamp(0.70 - disc.x * 0.43 - disc.y * 0.70, 0.28, 1.0);
        float glass_gain = mix(1.08, 0.88, uv.y) * (1.0 - 0.26 * smoothstep(0.25, 0.48, radius));
        vec3 ink = COLOR.rgb * glass_gain;
        float distance_px = abs(radius - 0.25) * min(size_px.x, size_px.y);
        float range_ring = 1.0 - smoothstep(0.0, 0.5 + aa, distance_px);
        float axis_px = min(abs(disc.x), abs(disc.y)) * min(size_px.x, size_px.y);
        float cross = (1.0 - smoothstep(0.0, 0.5 + aa, axis_px)) * smoothstep(0.08, 0.14, radius) * (1.0 - smoothstep(0.45, 0.49, radius));
        ink = mix(ink, brass.rgb, range_ring * 0.16 + cross * 0.08);
        // Smoked glass: the chart is ink on it, the street shows through, and the bezel is one bone-white hairline.
        float ink_on = smoothstep(0.10, 0.34, max(ink.r, max(ink.g, ink.b)));
        float body = mix(0.46, 1.0, ink_on);
        vec3 bone = vec3(0.80, 0.83, 0.85) * light;
        COLOR = vec4(mix(ink, bone, rim * 0.85), COLOR.a * mix(body, 0.62, rim) * smoothstep(-aa, aa, edge_px));
    } else {
        vec2 edge = min(local_px, size_px - local_px) - frame_inset;
        float depth = min(min(edge.x, edge.y), (edge.x + edge.y - chamfer_px) * 0.7071);
        // Normalized signed distance in device pixels keeps the bevel and
        // straight runs equally fine under a non-integer canvas transform.
        float px = max(length(vec2(dFdx(depth), dFdy(depth))), 0.0001);
        float distance_px = depth / px;
        float metal = smoothstep(-0.5, 0.5, distance_px);
        float glass = smoothstep(-0.5, 0.5, distance_px - border_px);
        float tooth = grain(floor(local_px));
        float slope = 1.0 - smoothstep(0.0, 1.0, uv.y);
        float sheen = 1.0 - smoothstep(0.0, 0.24, uv.y);
        float lamp = 1.0 - smoothstep(0.0, 0.54, abs(uv.x - 0.22));
        // Wet anodized steel micro-band catching the sodium lamp along the upper third.
        float wet_band = exp(-pow((uv.y - 0.10) * 6.5, 2.0)) * (0.4 + 0.6 * lamp);
        vec3 face = panel_color.rgb * (0.76 + 0.36 * slope);
        face += border_color.rgb * (0.14 * sheen * sheen + 0.05 * wet_band);
        face += brass.rgb * (0.042 * header_warmth * sheen * lamp);
        // Break long machining marks into shorter fibres on archive stock.
        vec2 pitch = mix(vec2(21.0, 1.0), vec2(4.0, 2.0), paper_fiber);
        float brush = grain(floor(local_px / pitch + vec2(tooth, 0.0)));
        float recess = 1.0 - smoothstep(0.0, 8.5, distance_px - border_px);
        vec2 corners = uv * 2.0 - 1.0;
        float falloff = smoothstep(0.32, 1.80, dot(corners, corners));
        face += (tooth * 0.56 + brush * 0.44 - 0.5) * grain_amount;
        face += brass.rgb * header_warmth * lamp * 0.095 * (1.0 - smoothstep(0.0, 32.0, edge.y));
        face *= (1.0 - 0.48 * recess) * (1.0 - 0.34 * falloff);
        // A single bevelled rim catches the light; crisp chamfered corners anchor the plate.
        float lip = 1.0 - smoothstep(0.0, 2.0, (local_px.y - frame_inset) / px);
        float tip = 1.0 - smoothstep(3.5, 14.5, max(edge.x, edge.y));
        float diag_cut = 1.0 - smoothstep(0.0, 2.2, abs((edge.x + edge.y - chamfer_px) * 0.7071) / px);
        float warmth = lip * (0.12 + 0.48 * lamp) * header_warmth + tip * bracket_strength + diag_cut * 0.25 * bracket_strength;
        vec3 wire = mix(border_color.rgb, brass.rgb, min(warmth, 1.0));
        wire *= 0.78 + 0.36 * brush;
        float opacity = mix(panel_color.a, 1.0, vignette * falloff);
        float shadow = (1.0 - metal) * smoothstep(-frame_inset - 1.5, 0.0, depth) * 0.46;
        vec3 surface = mix(wire, face, glass);
        COLOR = vec4(mix(panel_color.rgb * 0.20, surface, metal),
                     (shadow + metal * mix(border_color.a, opacity, glass)) * item_alpha);
    }
}
