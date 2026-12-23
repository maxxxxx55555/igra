extends RefCounted
## Interactive world props with native triplanar PBR textures (zero bright untextured boxes).

const _Parts := preload("res://scripts/art/part_mesh.gd")
const _Profiles := preload("res://scripts/overhaul/ProceduralDetailMeshes.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")

const LOOK: Dictionary = {
	"secret": [Vector3(0.2, 0.15, 0.2), Color(0.20, 0.22, 0.23), Color(0.44, 0.48, 0.50), -1.0],
	"workbench": [Vector3(1.4, 1.0, 0.8), Color(0.24, 0.19, 0.14), Color(0.34, 0.35, 0.36), -1.0],
	"bed": [Vector3(2.0, 0.5, 1.0), Color(0.20, 0.16, 0.14), Color(0.34, 0.32, 0.28), -1.0],
	"switch": [Vector3(0.8, 1.6, 0.2), Color(0.14, 0.15, 0.16), Color(0.62, 0.46, 0.22), 0.0],
	"cable_box": [Vector3(0.6, 1.0, 0.4), Color(0.14, 0.15, 0.16), Color(0.56, 0.42, 0.23), -1.0],
	"generator": [Vector3(1.0, 1.2, 0.8), Color(0.16, 0.15, 0.14), Color(0.54, 0.26, 0.16), 0.0],
}

const SHARED_SURFACE_KINDS := ["workbench", "bed", "secret", "cable_box"]

static var _meshes: Dictionary = {}


static func _p(kind: StringName, size: Vector3, at: Vector3, rot: Vector3 = Vector3.ZERO, accent: bool = false) -> Array:
	return _Parts.part(kind, size, at, rot, 1 if accent else 0)


static func mesh_for(kind: String) -> ArrayMesh:
	if not _meshes.has(kind):
		_meshes[kind] = fabricate(_parts(kind))
	return _meshes[kind]


## Cast, rolled and bent sections share two surfaces, independent of how many
## parts an assembly contains. No scene nodes or textures are made per fastener.
static func fabricate(parts: Array, ground_level := 0.0) -> ArrayMesh:
	var strips: Array[SurfaceTool] = [SurfaceTool.new(), SurfaceTool.new()]
	var used := PackedByteArray([0, 0])
	var stock := {}
	for tool in strips:
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for piece: Array in parts:
		var size: Vector3 = piece[1]
		var kind: StringName = piece[0]
		var key := "%s:%s" % [kind, size]
		if not stock.has(key):
			stock[key] = _section(kind, size)
		var mesh := stock[key] as Mesh
		var rot: Vector3 = piece[3]
		var xf := Transform3D(Basis.from_euler(rot * (PI / 180.0)), piece[2])
		var slot: int = piece[4]
		var paint: Color = piece[5] if piece.size() > 5 else Color.WHITE
		append_surface_to_tool(strips[slot], mesh, 0, xf, paint, true, ground_level)
		used[slot] = 1
	var result := ArrayMesh.new()
	for i in strips.size():
		if used[i] == 1:
			strips[i].index()
			strips[i].commit(result)
	return result


static func _section(kind: StringName, size: Vector3) -> Mesh:
	# Small laths are square-sawn. Visible edges on cast and folded stock
	# receive a true bevel, not a third bright outline material.
	if kind != &"box" and kind != &"cyl":
		return _Parts._primitive(kind, size)
	if kind == &"box" and size[size.min_axis_index()] < 0.065:
		return _Parts._primitive(kind, size)
	var profile := _Profiles.new()
	profile._surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == &"box":
		profile._piece(Vector3.ZERO, size, Color.WHITE)
	else:
		var h := size.y * 0.5
		var lip := minf(h * 0.28, minf(size.x, size.z) * 0.11)
		profile._profile(Vector3.ZERO, Vector2.ONE, [Vector2(-h, size.z * 0.92),
			Vector2(-h + lip, size.z), Vector2(h - lip, size.x), Vector2(h, size.x * 0.91)], Color.WHITE)
	profile._surface.index()
	profile._surface.generate_tangents()
	return profile._surface.commit()


static func dress(piece: MeshInstance3D, kind: String) -> StandardMaterial3D:
	var look: Array = LOOK[kind]
	var mesh := mesh_for(kind)
	var shared := kind in SHARED_SURFACE_KINDS
	var accent: StandardMaterial3D = null
	# Static props own their materials on the cached mesh. This keeps the
	# material RIDs alive if a district disappears before the render update.
	if shared:
		var pbr_set := "plywood" if kind in ["workbench", "bed"] else "rusted_metal"
		for surface in mesh.get_surface_count():
			if mesh.surface_get_material(surface) == null:
				mesh.surface_set_material(surface, _surface_material(look, surface, pbr_set, kind != "bed"))
		piece.mesh = mesh
		if mesh.get_surface_count() > 1:
			accent = mesh.surface_get_material(1) as StandardMaterial3D
	else:
		piece.mesh = mesh
		for surface in mesh.get_surface_count():
			var mat := _surface_material(look, surface, "rusted_metal")
			piece.set_surface_override_material(surface, mat)
			if surface == 1:
				accent = mat
		# Controllers set energy only. The switch even keeps a 0.2 floor at stage zero.
		piece.tree_entered.connect(_bind_power.bind(piece, accent, kind), CONNECT_ONE_SHOT if kind == "generator" else 0)
	if kind == "secret":
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.visibility_range_end = 34.0
	elif kind in ["workbench", "bed"]:
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.visibility_range_end = 22.0
	elif kind == "cable_box":
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.visibility_range_end = 48.0
	return accent


static func _bind_power(piece: MeshInstance3D, accent: StandardMaterial3D, kind: String) -> void:
	var controller := piece.get_parent()
	if kind == "generator" and controller.has_signal(&"generator_activated"):
		accent.emission_enabled = bool(controller.get("is_active"))
		controller.connect(&"generator_activated", accent.set.bind(&"emission_enabled", true))
		controller.connect(&"generator_deactivated", accent.set.bind(&"emission_enabled", false))
	elif kind == "switch" and "district_id" in controller:
		var district: StringName = controller.get("district_id")
		accent.emission_enabled = PowerGrid.get_stage(district) >= 1
		var refresh := func(id: StringName, stage: int) -> void:
			if id == district:
				accent.emission_enabled = stage >= 1
		EventBus.district_stage_changed.connect(refresh)
		piece.tree_exiting.connect(EventBus.district_stage_changed.disconnect.bind(refresh), CONNECT_ONE_SHOT)


static func _surface_material(look: Array, surface: int, pbr_set: String, metal_trim: bool = true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	if surface == 0:
		mat = _PBR.apply(mat, pbr_set)
		var pigment: Color = look[1]
		var gain := 1.92 if mat.albedo_texture != null else 1.0
		mat.albedo_color = Color(pigment.r * gain, pigment.g * gain, pigment.b * gain)
		mat.metallic = 0.21 if pbr_set == "rusted_metal" else 0.0
	else:
		mat.albedo_color = look[2]
	mat.roughness = 1.0 if mat.roughness_texture != null else 0.82
	if surface == 1:
		if metal_trim:
			mat.metallic = 0.72
			mat.roughness = 0.24
			mat.metallic_specular = 0.85
		else:
			mat.metallic_specular = 0.14
		mat.emission_enabled = float(look[3]) > 0.0
		mat.emission = look[2]
		mat.emission_energy_multiplier = maxf(float(look[3]), 0.0)
	return mat


static func _parts(kind: String) -> Array:
	var out: Array = []
	match kind:
		"secret":
			# Seamed field tin. Its hinged lid lifts at the front; two
			# knuckles and the bright lip catch incident light only.
			out = [_p(&"box", Vector3(0.199, 0.050, 0.15), Vector3(0, 0.025, 0)),
				_p(&"box", Vector3(0.197, 0.023, 0.016), Vector3(0, 0.061, -0.066)),
				_p(&"box", Vector3(0.191, 0.029, 0.016), Vector3(0, 0.063, 0.067)),
				_p(&"box", Vector3(0.202, 0.012, 0.155), Vector3(0, 0.092, -0.006), Vector3(-18, 0, 0)),
				_p(&"box", Vector3(0.039, 0.024, 0.009), Vector3(0.012, 0.063, 0.079), Vector3.ZERO, true)]
			for side: float in [-1.0, 1.0]:
				out.append(_p(&"box", Vector3(0.014, 0.022, 0.13), Vector3(side * 0.091, 0.061, 0)))
				out.append(_p(&"cyl", Vector3(0.006, 0.027, 0.006), Vector3(side * 0.061, 0.070, -0.074), Vector3(0, 0, 90), true))
		"workbench":
			out = [_p(&"box", Vector3(1.4, 0.08, 0.8), Vector3(0, 0.96, 0)), _p(&"box", Vector3(1.2, 0.05, 0.6), Vector3(0, 0.25, 0)), _p(&"box", Vector3(1.3, 0.4, 0.03), Vector3(0, 0.75, -0.37)),
				_p(&"box", Vector3(0.16, 0.12, 0.14), Vector3(0.5, 1.06, 0.1), Vector3.ZERO, true), _p(&"cyl", Vector3(0.015, 0.3, 0.015), Vector3(-0.3, 1.01, 0.15), Vector3(0, 0, 90), true), _p(&"box", Vector3(0.07, 0.05, 0.05), Vector3(-0.42, 1.03, 0.15), Vector3.ZERO, true)]
			# The vise has two unequal jaws and a cross-slide, not a solid cube.
			for side: float in [-1.0, 1.0]:
				out.append(_p(&"box", Vector3(0.12, 0.063, 0.035), Vector3(0.50, 1.145, 0.10 + side * 0.085), Vector3.ZERO, true))
			out.append(_p(&"cyl", Vector3(0.019, 0.24, 0.019), Vector3(0.5, 1.03, 0.17), Vector3(90, 0, 0), true))
			for x in [-0.62, 0.62]:
				for z in [-0.32, 0.32]:
					out.append(_p(&"box", Vector3(0.08, 0.92, 0.08), Vector3(x, 0.46, z)))
		"bed":
			out = [_p(&"box", Vector3(2.0, 0.12, 1.0), Vector3(0, 0.2, 0)), _p(&"box", Vector3(0.06, 0.55, 1.0), Vector3(-0.97, 0.38, 0)), _p(&"box", Vector3(1.9, 0.14, 0.92), Vector3(0.0, 0.33, 0), Vector3.ZERO, true),
				_p(&"box", Vector3(0.45, 0.1, 0.6), Vector3(-0.7, 0.45, 0), Vector3.ZERO, true), _p(&"box", Vector3(1.0, 0.05, 0.95), Vector3(0.45, 0.42, 0))]
			# A turned-in blanket and iron end rail break the mattress silhouette.
			for seam in 3:
				out.append(_p(&"box", Vector3(0.031, 0.019, 0.89), Vector3(0.18 + seam * 0.064, 0.45, 0), Vector3(0, 1.0, 0)))
			for z: float in [-0.45, 0.45]:
				out.append(_p(&"cyl", Vector3(0.029, 0.39, 0.035), Vector3(0.94, 0.34, z)))
			out.append(_p(&"cyl", Vector3(0.029, 0.91, 0.029), Vector3(0.94, 0.53, 0), Vector3(90, 0, 0)))
			for x in [-0.93, 0.93]:
				for z in [-0.43, 0.43]:
					out.append(_p(&"box", Vector3(0.08, 0.14, 0.08), Vector3(x, 0.07, z)))
		"switch":
			out = [_p(&"box", Vector3(0.8, 0.1, 0.2), Vector3(0, 0.05, 0)), _p(&"box", Vector3(0.8, 1.45, 0.18), Vector3(0, 0.825, -0.01)), _p(&"box", Vector3(0.7, 1.2, 0.02), Vector3(0, 0.8, 0.09)),
				_p(&"box", Vector3(0.14, 0.2, 0.03), Vector3(0, 0.85, 0.115)), _p(&"cyl", Vector3(0.02, 0.3, 0.02), Vector3(0.0, 0.95, 0.16), Vector3(35, 0, 0)), _p(&"cyl", Vector3(0.035, 0.114, 0.042), Vector3(0.0, 1.08, 0.23), Vector3(0, 0, 90), true),
				_p(&"box", Vector3(0.5, 0.12, 0.012), Vector3(0, 1.15, 0.106), Vector3.ZERO, true)]
			for x in [-0.22, 0.0, 0.22]:
				out.append(_p(&"box", Vector3(0.07, 0.07, 0.03), Vector3(x, 1.4, 0.105), Vector3.ZERO, true))
			for i in 4:
				out.append(_p(&"box", Vector3(0.5, 0.025, 0.012), Vector3(0, 0.3 + 0.08 * i, 0.106)))
		"cable_box":
			out = [_p(&"box", Vector3(0.62, 0.05, 0.4), Vector3(0, 0.025, 0)), _p(&"box", Vector3(0.6, 0.9, 0.36), Vector3(0, 0.5, 0)), _p(&"box", Vector3(0.5, 0.75, 0.03), Vector3(0, 0.52, 0.195)),
				_p(&"box", Vector3(0.14, 0.2, 0.03), Vector3(0.2, 0.5, 0.215))]
			# Hinges on one side, an overhanging rain lip above the face.
			out.append(_p(&"box", Vector3(0.62, 0.038, 0.40), Vector3(0, 0.966, 0.017), Vector3(-3, 0, 0)))
			for y: float in [0.27, 0.73]:
				out.append(_p(&"cyl", Vector3(0.019, 0.102, 0.019), Vector3(-0.26, y, 0.198), Vector3.ZERO, true))
			for x in [-0.15, 0.15]:
				out.append(_p(&"cyl", Vector3(0.035, 0.3, 0.035), Vector3(x, 1.1, 0)))
			for x in [-0.15, 0.0, 0.15]:
				out.append(_p(&"box", Vector3(0.08, 0.1, 0.02), Vector3(x, 0.78, 0.212), Vector3.ZERO, true))
		"generator":
			out = [_p(&"box", Vector3(1.0, 0.1, 0.8), Vector3(0, 0.05, 0)), _p(&"box", Vector3(0.8, 0.55, 0.6), Vector3(-0.05, 0.4, 0)), _p(&"cyl", Vector3(0.2, 0.7, 0.2), Vector3(-0.05, 0.9, 0), Vector3(0, 0, 90)),
				_p(&"cyl", Vector3(0.04, 0.5, 0.04), Vector3(0.38, 1.0, -0.2)), _p(&"box", Vector3(0.34, 0.26, 0.04), Vector3(0.0, 0.45, 0.31), Vector3.ZERO, true)]
			# Isolation skids, rolled exhaust flange and alternator end bell.
			for z: float in [-0.30, 0.30]:
				out.append(_p(&"box", Vector3(1.06, 0.055, 0.09), Vector3(0, 0.033, z)))
			out.append(_p(&"cyl", Vector3(0.065, 0.034, 0.065), Vector3(0.38, 1.20, -0.20)))
			out.append(_p(&"cyl", Vector3(0.22, 0.058, 0.22), Vector3(-0.36, 0.90, 0), Vector3(0, 0, 90), true))
			for i in 5:
				out.append(_p(&"box", Vector3(0.03, 0.4, 0.62), Vector3(-0.4 + 0.1 * i, 0.4, 0)))
	return out


## Stable cache key for textures (distinguishes procedural RID-only textures from null).
static func tex_key(tex: Texture2D) -> String:
	if tex == null:
		return ""
	return tex.resource_path if not tex.resource_path.is_empty() else ("RID:%d" % tex.get_rid().get_id())


## Build a material grouping signature; set `include_albedo` false when caller bakes vertex tint.
static func std_material_signature(mat: Material, cast_shadow: int, layers: int, include_albedo: bool) -> Dictionary:
	if mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		if not sm.emission_enabled and sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not sm.uv1_world_triplanar:
			var m_q: float = sm.metallic if include_albedo else (roundf(sm.metallic * 2.0) * 0.5)
			var r_q: float = sm.roughness if include_albedo else (roundf(sm.roughness * 4.0) * 0.25)
			var u_q: float = sm.uv1_scale.x if include_albedo else roundf(sm.uv1_scale.x)
			var sig: String = "STD|%s|%s|%s|%.2f|%.2f|%s|%d|%d|%.2f|%d|%d" % [
				tex_key(sm.albedo_texture), tex_key(sm.normal_texture), tex_key(sm.roughness_texture),
				m_q, r_q, str(sm.uv1_triplanar), sm.cull_mode, sm.shading_mode,
				u_q, cast_shadow, layers
			]
			if include_albedo:
				sig += "|%.2f|%.2f|%.2f" % [sm.albedo_color.r, sm.albedo_color.g, sm.albedo_color.b]
			return {"key": sig, "bake_vcol": not include_albedo}
	var mat_id: String = str(mat.get_rid().get_id()) if mat != null else "null"
	return {"key": "%s|%d|%d" % [mat_id, cast_shadow, layers], "bake_vcol": false}


## Append one triangle surface from `mesh` into `st` with `xform` and optional vertex tint baked cleanly.
static func append_surface_to_tool(st: SurfaceTool, mesh: Mesh, surface_idx: int, xform: Transform3D, tint: Color, force_color: bool, ao_floor := -INF) -> void:
	if absf(xform.basis.determinant()) < 1e-6:
		return
	var arrays: Array = mesh.surface_get_arrays(surface_idx)
	if arrays.is_empty():
		return
	var v_raw: Variant = arrays[Mesh.ARRAY_VERTEX]
	if v_raw == null:
		return
	var verts: PackedVector3Array = v_raw
	if verts.is_empty():
		return
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var tans: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var has_norm: bool = norms.size() == verts.size()
	var has_uv: bool = uvs.size() == verts.size()
	var has_col: bool = cols.size() == verts.size()
	var has_tan: bool = tans.size() == verts.size() * 4
	var norm_basis := xform.basis.inverse().transposed()
	var flip_winding: bool = xform.basis.determinant() < 0.0
	var o1: int = 2 if flip_winding else 1
	var o2: int = 1 if flip_winding else 2
	var count: int = indices.size() if not indices.is_empty() else verts.size()
	var tri_count: int = count / 3
	for t in tri_count:
		for pass_i in 3:
			var o: int = 0 if pass_i == 0 else (o1 if pass_i == 1 else o2)
			var k: int = t * 3 + o
			var vi: int = indices[k] if not indices.is_empty() else k
			if has_norm:
				st.set_normal((norm_basis * norms[vi]).normalized())
			if has_tan:
				var tbase: int = vi * 4
				var tv := (xform.basis * Vector3(tans[tbase], tans[tbase + 1], tans[tbase + 2])).normalized()
				st.set_tangent(Plane(tv.x, tv.y, tv.z, tans[tbase + 3]))
			if has_uv:
				st.set_uv(uvs[vi])
			var at := xform * verts[vi]
			if has_col or force_color:
				var color := (cols[vi] if has_col else Color.WHITE) * tint
				if is_finite(ao_floor):
					var near_floor := smoothstep(0.0, 0.46, at.y - ao_floor)
					var occlusion := lerpf(0.66, 1.0, near_floor)
					if has_norm and (norm_basis * norms[vi]).normalized().y < -0.45:
						occlusion *= 0.84
					color = Color(color.r * occlusion, color.g * occlusion, color.b * occlusion, color.a)
				st.set_color(color)
			st.add_vertex(at)
