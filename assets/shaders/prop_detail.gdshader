// prop_detail.gdshader: the planks, bark and plaster of scripts/world/pbr_sets.gd (`detailed`). What a StandardMaterial3D drew before, with the
// micro relief on top; a plane that does not face a texel is not read, so a box costs a third of the engine's triplanar fetches.
shader_type spatial;

global uniform bool mobile_fast;
#include "res://assets/shaders/micro_detail.gdshaderinc"

uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool packed = true;  // orm_tex holds occlusion, roughness and metal; otherwise one roughness map and two plain numbers
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float rough = 1.0;
uniform float metal = 0.0;
uniform sampler2D height_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float height_scale = 0.0;  // in tiles; bark alone
uniform float scale = 1.0;
uniform bool own_uv = false;  // the mesh is unwrapped; otherwise three planes in its own space
uniform float normal_scale = 1.0;
uniform float specular : hint_range(0.0, 1.0) = 0.0;
uniform float detail_tile = 12.0;
uniform float detail_depth = 0.5;
// The paper of a birch is drawn round the trunk, every other grain along it.
uniform bool detail_across = false;

varying vec3 v_at;
varying vec3 v_side;

void vertex() {
	v_at = VERTEX * scale * vec3(1.0, -1.0, 1.0);
	vec3 side = abs(NORMAL);
	v_side = side / dot(side, vec3(1.0));
	if (own_uv) {
		v_at = vec3(UV * scale, 0.0);
		v_side = vec3(0.0, 0.0, 1.0);
	} else {
		TANGENT = normalize(vec3(side.y + side.z, 0.0, -side.x));
		BINORMAL = normalize(vec3(0.0, side.x + side.z, -side.y));
	}
}

void lay(vec2 uv, float share, float eye_z, inout vec3 skin, inout vec2 tilt, inout vec3 orm, inout float polish) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (share < 0.02) {
		return;
	}
	skin += textureGrad(albedo_tex, uv, dx, dy).rgb * share;
	orm += (packed ? textureGrad(orm_tex, uv, dx, dy).rgb : vec3(1.0, textureGrad(rough_tex, uv, dx, dy).r * rough, metal)) * share;
	vec3 fine;
	if (detail_across) {
		fine = micro_detail(uv.yx * detail_tile, dx.yx * detail_tile, dy.yx * detail_tile, eye_z).yxz;
	} else {
		fine = micro_detail(uv * detail_tile, dx * detail_tile, dy * detail_tile, eye_z);
	}
	tilt += (textureGrad(normal_tex, uv, dx, dy).rg * 2.0 - 1.0 + fine.xy * detail_depth) * share;
	polish += fine.z * share;
}

void fragment() {
	vec2 uv = v_at.xy;
	if (height_scale > 0.0 && !mobile_fast) {
		// Four steps down the grain, as the engine's own deep parallax took them.
		vec3 eye = normalize(vec3(dot(VIEW, TANGENT), -dot(VIEW, BINORMAL), max(dot(VIEW, NORMAL), 0.30)));
		vec2 pace = eye.xy / eye.z * height_scale * 0.25;
		float level = 0.0;
		for (int i = 0; i < 4; i++) {
			if (level >= 1.0 - textureLod(height_tex, uv, 0.0).r) {
				break;
			}
			uv -= pace;
			level += 0.25;
		}
	}
	vec3 skin = vec3(0.0);
	vec3 orm = vec3(0.0);
	vec2 tilt = vec2(0.0);
	float polish = 0.0;
	lay(uv, v_side.z, VERTEX.z, skin, tilt, orm, polish);
	lay(v_at.xz, v_side.y, VERTEX.z, skin, tilt, orm, polish);
	lay(v_at.zy * vec2(-1.0, 1.0), v_side.x, VERTEX.z, skin, tilt, orm, polish);
	ALBEDO = skin * tint.rgb;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.45;
	ROUGHNESS = clamp(orm.g + polish, 0.05, 1.0);
	METALLIC = orm.b;
	SPECULAR = specular;
	NORMAL_MAP = vec3(clamp(tilt * 0.5 + 0.5, vec2(0.0), vec2(1.0)), 1.0);
	NORMAL_MAP_DEPTH = normal_scale;
}
