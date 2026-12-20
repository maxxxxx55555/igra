shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, fog_disabled;

#include "res://assets/env/rain_film.gdshaderinc"

// Four patches per block, nine blocks. One lamp assignment per existing
// instance; no per-fragment lamp list or extra lighting pass.
uniform vec4 lamp_heads[36];
uniform float sodium_power : hint_range(0.0, 1.0) = 0.0;

uniform float film_density : hint_range(0.0, 1.0) = 0.38;

varying highp vec3 v_world;
varying flat vec4 v_lamp;

float bank_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(star_seed(cell).x, star_seed(cell + vec2(1.0, 0.0)).x, f.x),
		mix(star_seed(cell + vec2(0.0, 1.0)).x, star_seed(cell + vec2(1.0)).x, f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_lamp = lamp_heads[min(INSTANCE_ID, 35)];
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float footprint = max(fwidth(v_world.x), fwidth(v_world.z));
	float seep = bank_noise(v_world.xz * 2.45) - 0.5;
	p.x += 0.40 * seep + 0.23 * p.y;
	float runnel = max(abs(p.x) * 0.83, abs(p.y) * 1.14);
	float bank = mix(dot(p * vec2(0.88, 1.35), p), runnel * runnel, 0.46) + 0.47 * seep;
	float grain = bank_noise(v_world.zx * 8.3) - 0.5;
	bank += 0.14 * grain;
	float water = 1.0 - smoothstep(0.22, 0.53, bank);
	float damp = 1.0 - smoothstep(0.33, 0.76, bank);
	float wick = max(0.0, damp - water);
	// DistrictDressing centres its lanes on half-block boundaries (16 m
	// blocks, 6 m roads). Keep compressed tyre marks aligned across
	// adjacent patches even though each decal has a random rotation.
	vec2 to_road = abs(mod(v_world.xz, 16.0) - 8.0);
	float lane = min(to_road.x, to_road.y);
	float offset = abs(abs(lane - 1.5) - 0.74) + 0.04 * grain;
	float tyre = (1.0 - smoothstep(0.065, 0.15 + footprint, offset))
			* (1.0 - smoothstep(0.045, 0.14, footprint)) * wick;
	float meniscus = smoothstep(0.22, 0.36, bank) * water;
	float glint;
	NORMAL = film_normal(NORMAL, v_world.xz, water, footprint, TIME, mat3(VIEW_MATRIX), glint);
	// A second, weaker crest follows the same impacts. Fade the echo at
	// the meniscus and at distance; a still or dry surface pays no ring cost.
	float activity = rain_motion * water * (1.0 - smoothstep(0.014, 0.038, footprint));
	if (activity > 0.001) {
		vec2 echo = drop_slope(v_world.xz * 1.12, TIME * 0.94 - 0.135);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(echo.x, 0.0, echo.y)
				* (0.62 * activity * (1.0 - meniscus)));
	}
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = min(rim * rim * rim * rim, 0.55);
	// Shape the BRDF only. The lamp assignment must never synthesize
	// radiance when the physical bulb is off, culled or occluded.
	float trail = 0.0;
	if (sodium_power > 0.0 && v_lamp.w > 0.0) {
		vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		vec3 lamp = normalize(v_lamp.xyz - v_world);
		float across = lamp.x * reflected.z - lamp.z * reflected.x;
		trail = (1.0 - smoothstep(0.001, 0.044, across * across))
				* max(0.0, dot(lamp, reflected)) * sodium_power * v_lamp.w;
	}
	float slick = mix(0.36, 0.24, trail) + 0.075 * meniscus + 0.055 * fresnel + 0.014 * glint;
	ALBEDO = vec3(0.060, 0.065, 0.071) * (1.0 - 0.16 * wick + 0.12 * grain);
	EMISSION = vec3(0.0);
	ROUGHNESS = mix(0.76 + 0.10 * grain - 0.11 * tyre, slick, water);
	SPECULAR = mix(0.15 + 0.04 * tyre, 0.175 + 0.12 * trail, water);
	METALLIC = 0.0;
	vec2 border = max(vec2(0.0), 1.0 - abs(UV * 2.0 - 1.0));
	float edge_fade = smoothstep(0.0, 0.24, min(border.x, border.y));
	ALPHA = film_density * edge_fade * film_opacity(water, damp, fresnel * 0.48);
}
