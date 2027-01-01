// The small relief a surface shows at arm's length: pores, sand, grain and grit baked by tools/blender/bake_micro_details.py. One fetch on
// High inside fourteen metres, none at all where `mobile_fast` is set. The shader that includes this declares that global itself.
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;

const float DETAIL_LEAN = 0.12;  // mean square lean of every tile, as baked

// xy: the lean to add to that of the large relief (UDN). z: roughness, +-0.08 about the surface's own, steep grain dull and flat grain polished.
vec3 micro_detail(vec2 uv, vec2 dx, vec2 dy, float eye_z) {
	float near = mobile_fast ? 0.0 : 1.0 - smoothstep(6.0, 14.0, -eye_z);
	if (near <= 0.0) {
		return vec3(0.0);
	}
	vec2 tilt = textureGrad(detail_normal, uv, dx, dy).rg * 2.0 - 1.0;
	// Once a grain is smaller than a pixel its mean is flat, which says nothing about its polish.
	float sharp = 1.0 - smoothstep(0.004, 0.030, max(length(dx), length(dy)));
	return vec3(tilt, 0.08 * sharp * clamp(dot(tilt, tilt) / DETAIL_LEAN - 1.0, -1.0, 1.0)) * near;
}
