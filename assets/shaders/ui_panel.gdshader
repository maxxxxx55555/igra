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

uniform bool radar_glass = false;

varying vec2 local_px;
varying float item_alpha;

void vertex() {
    local_px = VERTEX;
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
        float rim = 1.0 - smoothstep(1.35 - aa, 1.35 + aa, edge_px);
        float light = clamp(0.70 - disc.x * 0.43 - disc.y * 0.70, 0.28, 1.0);
        float glass_gain = mix(1.08, 0.88, uv.y) * (1.0 - 0.26 * smoothstep(0.25, 0.48, radius));
        vec3 ink = COLOR.rgb * glass_gain;
        float distance_px = abs(radius - 0.25) * min(size_px.x, size_px.y);
        float range_ring = 1.0 - smoothstep(0.0, 0.5 + aa, distance_px);
        ink = mix(ink, brass.rgb, range_ring * 0.14);
        COLOR = vec4(mix(ink, brass.rgb * light, rim * 0.90), COLOR.a * smoothstep(-aa, aa, edge_px));
    } else {
        vec2 edge = min(local_px, size_px - local_px) - frame_inset;
        float depth = min(min(edge.x, edge.y), (edge.x + edge.y - chamfer_px) * 0.7071);
        float aa = max(fwidth(depth) * 0.65, 0.4);
        float metal = smoothstep(-aa, aa, depth);
        float glass = smoothstep(border_px - aa, border_px + aa, depth);
        vec2 title = (uv - vec2(0.16, 0.035)) * vec2(1.9, 4.3);
        float lamp = max(1.0 - dot(title, title), 0.0);
        vec2 lens = (uv - vec2(0.46, 0.38)) * vec2(1.27, 1.09);
        float corners = smoothstep(0.16, 0.80, dot(lens, lens));
        vec3 face = mix(panel_color.rgb * 1.22 + vec3(0.016, 0.010, 0.002),
                        panel_color.rgb * 0.65, smoothstep(0.0, 1.0, uv.y));
        face *= 1.0 - 0.24 * corners;
        face += brass.rgb * (0.061 * header_warmth * lamp * lamp);
        float tooth = grain(floor(local_px));
        face += (tooth - 0.5) * grain_amount * 0.32;
        // One restrained brushed top lip, with a darker recessed line beneath it.
        float top = local_px.y - frame_inset - border_px;
        float glint = 1.0 - smoothstep(0.25, 1.1, abs(top - 1.0));
        // Light breaks to the left of centre, as on the menu window.
        float lamp_x = 1.0 - smoothstep(0.01, 0.42, abs(uv.x - 0.26));
        float brushed = grain(floor(local_px * vec2(0.075, 1.0)));
        vec3 wire = mix(brass.rgb, vec3(0.949, 0.788, 0.467), lamp_x);
        float filament = glint * (0.10 + 0.09 * tooth + 0.13 * brushed + 0.27 * lamp_x);
        face = mix(face, wire, filament * (0.32 + 0.68 * header_warmth));
        face *= 1.0 - 0.18 * (1.0 - smoothstep(0.3, 1.45, abs(depth - border_px - 2.0)));
        vec2 slot = edge - 4.0;
        float arms = min(max(abs(slot.y), slot.x - 14.0), max(abs(slot.x), slot.y - 14.0));
        float limit = smoothstep(-1.2, 0.3, min(slot.x, slot.y));
        float bracket = limit * (1.0 - smoothstep(0.35, 1.45, arms));
        float patina = 0.63 + 0.23 * (1.0 - uv.y) + 0.14 * tooth;
        face = mix(face, brass.rgb * patina, bracket * bracket_strength);
        float shadow = (1.0 - metal) * smoothstep(-frame_inset - 1.0, 0.0, depth) * 0.40;
        vec3 surface = mix(border_color.rgb, face, glass);
        COLOR = vec4(mix(vec3(0.017, 0.021, 0.025), surface, metal),
                     (shadow + metal * mix(border_color.a, panel_color.a, glass)) * item_alpha);
    }
}
