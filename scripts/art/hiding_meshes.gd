extends RefCounted
## Hiding spot meshes with native triplanar PBR materials (eliminates flat bright untextured lockers/boxes).

const _Parts := preload("res://scripts/art/part_mesh.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _DUMPSTER_TEXTURE := "res://assets/textures/surfaces/dumpster_metal_512.webp"

const ACCENT: Dictionary = {
	"locker": Color(0.16, 0.18, 0.19), "dumpster": Color(0.10, 0.14, 0.12), "car": Color(0.06, 0.07, 0.08),
	"crate": Color(0.18, 0.14, 0.10), "bush": Color(0.22, 0.15, 0.08), "dark_corner": Color(0.09, 0.11, 0.12),
}

const PBR_BY_KIND: Dictionary = {
	"locker": "rusted_metal",
	"dumpster": "rusted_metal",
	"car": "rusted_metal",
	"crate": "plywood",
	"bush": "dead_grass",
	"dark_corner": "cracked_concrete",
}

static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}


static func _p(kind: StringName, size: Vector3, at: Vector3, rot: Vector3 = Vector3.ZERO, accent: bool = false) -> Array:
	return _Parts.part(kind, size, at, rot, 1 if accent else 0)


static func mesh_for(kind: String) -> ArrayMesh:
	if not _meshes.has(kind):
		_meshes[kind] = _Parts.build(_parts(kind))
	return _meshes[kind]


static func materials_for(kind: String, body: Color) -> Array[Material]:
	if not _materials.has(kind):
		var pair: Array[Material] = []
		var pbr_set: String = String(PBR_BY_KIND.get(kind, "rusted_metal"))
		var dark_body: Color = Color(minf(body.r, 0.16), minf(body.g, 0.17), minf(body.b, 0.18))
		var accent_col: Color = ACCENT.get(kind, Color(0.14, 0.15, 0.16))
		for colour: Color in [dark_body, accent_col]:
			var mat := StandardMaterial3D.new()
			mat = _PBR.apply(mat, "plywood" if kind == "bush" and pair.size() == 1 else pbr_set)
			mat.albedo_color = colour * 2.2 if mat.albedo_texture != null else colour
			mat.roughness = 0.84 if kind != "car" else 0.62
			mat.metallic = 0.35 if pbr_set == "rusted_metal" else 0.04
			pair.append(mat)
		if kind == "dumpster":
			var tex := load(_DUMPSTER_TEXTURE) as Texture2D
			if tex != null:
				var metal := pair[0] as StandardMaterial3D
				metal.albedo_texture = tex
				metal.albedo_color = Color(0.42, 0.46, 0.44)
				metal.metallic = 0.42
				metal.roughness = 0.68
		_materials[kind] = pair
	return _materials[kind]


static func _parts(kind: String) -> Array:
	var out: Array = []
	match kind:
		"dumpster":
			out = [_p(&"box", Vector3(1.8, 0.8, 0.9), Vector3(0, 0.6, 0)), _p(&"box", Vector3(1.8, 0.2, 1.0), Vector3(0, 1.1, 0), Vector3.ZERO, true)]
			for x in [-0.75, 0.75]:
				out.append(_p(&"cyl", Vector3(0.11, 0.08, 0.11), Vector3(x, 0.11, 0.38), Vector3(0, 0, 90), true))
				out.append(_p(&"box", Vector3(0.1, 0.2, 0.1), Vector3(x, 0.1, -0.38)))
			for x in [-0.6, 0.0, 0.6]:
				out.append(_p(&"box", Vector3(0.07, 0.7, 0.03), Vector3(x, 0.6, 0.465), Vector3.ZERO, true))
		"car":
			out = [_p(&"box", Vector3(4.2, 0.55, 1.9), Vector3(0, 0.6, 0)), _p(&"box", Vector3(2.3, 0.5, 1.7), Vector3(-0.2, 1.125, 0)), _p(&"box", Vector3(2.0, 0.3, 1.76), Vector3(-0.2, 1.15, 0), Vector3.ZERO, true)]
			for x in [-1.35, 1.35]:
				for z in [-0.88, 0.88]:
					out.append(_p(&"cyl", Vector3(0.34, 0.24, 0.34), Vector3(x, 0.34, z), Vector3(90, 0, 0), true))
				out.append(_p(&"box", Vector3(0.1, 0.22, 1.9), Vector3(x * 1.52, 0.45, 0), Vector3.ZERO, true))
		"crate":
			out = [_p(&"box", Vector3(1.1, 1.1, 1.1), Vector3(0, 0.6, 0)), _p(&"box", Vector3(1.2, 0.08, 1.2), Vector3(0, 1.16, 0), Vector3.ZERO, true), _p(&"box", Vector3(1.2, 0.08, 1.2), Vector3(0, 0.04, 0), Vector3.ZERO, true),
				_p(&"box", Vector3(1.45, 0.1, 0.03), Vector3(0, 0.6, 0.585), Vector3(0, 0, 38), true)]
			for x in [-0.54, 0.54]:
				for z in [-0.54, 0.54]:
					out.append(_p(&"box", Vector3(0.12, 1.2, 0.12), Vector3(x, 0.6, z), Vector3.ZERO, true))
		"bush":
			# Broken packing slats hold a tangle of forked deadwood.
			for x in [-0.56, 0.56]:
				out.append(_p(&"box", Vector3(0.09, 0.82, 0.72), Vector3(x, 0.41, 0), Vector3.ZERO, true))
			for z in [-0.36, 0.36]:
				for i in 3:
					out.append(_p(&"box", Vector3(1.36 - i * 0.07, 0.16, 0.05), Vector3(0, 0.13 + 0.25 * i, z), Vector3(0, 0, i * 4 - 3), true))
			out.append(_p(&"box", Vector3(1.31, 0.09, 0.05), Vector3(0, 0.39, 0.41), Vector3(0, 0, 27), true))
			for i in 7:
				var lean := -31.0 + 10.0 * i
				var length := 0.95 + (i % 3) * 0.10
				var at := Vector3(0.39 - i * 0.13, length * cos(deg_to_rad(lean)) * 0.5, (i % 3 - 1) * 0.19)
				out.append(_p(&"box", Vector3(0.07, length, 0.06), at, Vector3(0, 0, lean)))
				for side: float in [-1.0, 1.0]:
					var fork := lean + 44.0 * side
					var stem := at + Vector3.UP.rotated(Vector3.BACK, deg_to_rad(lean)) * (0.21 + 0.08 * side)
					var tip := stem + Vector3.UP.rotated(Vector3.BACK, deg_to_rad(fork)) * 0.165
					out.append(_p(&"box", Vector3(0.033, 0.35, 0.032), tip, Vector3(0, 0, fork)))
		"dark_corner":
			out = [_p(&"box", Vector3(1.4, 2.1, 0.3), Vector3(0, 1.05, -0.1)), _p(&"box", Vector3(0.1, 2.2, 0.5), Vector3(-0.75, 1.1, 0), Vector3.ZERO, true), _p(&"box", Vector3(0.1, 2.2, 0.5), Vector3(0.75, 1.1, 0), Vector3.ZERO, true),
				_p(&"box", Vector3(1.6, 0.1, 0.5), Vector3(0, 2.15, 0), Vector3.ZERO, true)]
		_:
			out = [_p(&"box", Vector3(0.9, 1.9, 0.64), Vector3(0, 1.0, 0)), _p(&"box", Vector3(0.9, 0.05, 0.7), Vector3(0, 1.975, 0), Vector3.ZERO, true), _p(&"box", Vector3(0.8, 1.76, 0.05), Vector3(0, 0.98, 0.325), Vector3.ZERO, true),
				_p(&"box", Vector3(0.05, 0.22, 0.04), Vector3(0.3, 0.95, 0.33))]
			for i in 3:
				out.append(_p(&"box", Vector3(0.5, 0.035, 0.03), Vector3(0, 1.62 - 0.1 * i, 0.335)))
			for x in [-0.35, 0.35]:
				for z in [-0.2, 0.2]:
					out.append(_p(&"box", Vector3(0.1, 0.05, 0.1), Vector3(x, 0.025, z), Vector3.ZERO, true))
	return out
