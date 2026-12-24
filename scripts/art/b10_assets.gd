extends RefCounted
## B10 asset wiring (2026-11-16): the reusable modeled meshes of
## scripts/tools/_gen_meshes_b10.gd, put into real gameplay nodes.
##
## Three consumers, all additive -- no existing node is renamed or removed:
##   * facade bays  -> CitySkyline "FacadeBays" / "FacadeBaysLOD" MultiMeshes
##   * creature     -> MonsterRig "ModeledShell" / "ModeledShellLOD" children
##   * hands        -> WeaponManager "FirstPersonHands" / "FirstPersonHandsLOD"
##
## Materials: the facade bays use passive masonry with world-space rain streaks.
## The creature shell shares the rig material; the hands are sculpted poses with
## their own relief (scripts/art/viewmodel_arms.gd).
## Collision comes from the world's existing GroundBody perimeter walls / the
## monster capsule, so no new physics bodies or navigation changes are
## introduced. LOD uses GeometryInstance3D visibility ranges with a margin,
## so the high-detail mesh is drawn close and the simplified mesh far away.

const FACADE := preload("res://assets/mesh/mesh_facade_bay.res")
const FACADE_LOD := preload("res://assets/mesh/mesh_facade_bay_lod.res")
const CREATURE := preload("res://assets/mesh/mesh_creature_shell.res")
const CREATURE_LOD := preload("res://assets/mesh/mesh_creature_shell_lod.res")
const HANDS := preload("res://assets/mesh/mesh_hand_viewmodel.res")
const HANDS_LOD := preload("res://assets/mesh/mesh_hand_viewmodel_lod.res")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const _ARMS := preload("res://scripts/art/viewmodel_arms.gd")
const _SODIUM_FACADE := preload("res://shaders/building_facade_sodium.gdshader")

const _COTTAGES := preload("res://scripts/world/house_row.gd")

## The two window openings of a bay, a step in front of their blind backs, and the size of their glass over the skyline's quad.
const BAY_GLASS: Array[Vector3] = [Vector3(-1.12, 2.77, 0.165), Vector3(1.12, 2.77, 0.165)]
const BAY_SASH := Vector3(0.80, 0.60, 1.0)
const FACADE_RANGE_M: float = 46.0
const FACADE_LOW_RANGE_M: float = 28.0
const CREATURE_RANGE_M: float = 26.0
const HANDS_RANGE_M: float = 2.0
const LOD_MARGIN_M: float = 4.0

static func _material(set_name: String, tint: Color, rough: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat = _PBR.apply(mat, set_name)
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = tint
	mat.roughness = rough
	mat.metallic = 0.0
	mat.uv1_triplanar = false   # the B10 meshes carry authored UVs
	return mat

static func facade_range(tier: int) -> float:
	return FACADE_LOW_RANGE_M if tier == 0 else FACADE_RANGE_M


static func _lod(node: GeometryInstance3D, near: float, far: bool) -> void:
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if far:
		node.visibility_range_begin = near
		node.visibility_range_begin_margin = minf(LOD_MARGIN_M, near * 0.1)
	else:
		node.visibility_range_end = near
		node.visibility_range_end_margin = minf(LOD_MARGIN_M, near * 0.1)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Add high/low masonry-bay MultiMeshes per facade direction. `fronts` and
## `widths` are the same arrays skyline.gd already builds for the sign bands.
static func add_facade_bays(sky: Node3D, district_id: StringName, fronts: Array, widths: Array) -> void:
	# A cottage keeps its own front: a panel bay hid every window it had (scripts/world/house_row.gd).
	if sky == null or fronts.is_empty() or district_id in _COTTAGES.DISTRICTS:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("b10_bays_" + String(district_id))
	var near_xf: Dictionary = {}
	for i in fronts.size():
		var frame: Transform3D = fronts[i]
		var direction := Vector3i(frame.basis.z.round())
		if not near_xf.has(direction):
			var transforms: Array[Transform3D] = []
			near_xf[direction] = transforms
		var group: Array[Transform3D] = near_xf[direction]
		var w: float = float(widths[i]) if i < widths.size() else 8.0
		for x: float in bay_axes(w):
			var bay := frame * Transform3D(Basis.IDENTITY, Vector3(x, 0.0, 0.34))
			# Small deterministic yaw/scale variation keeps the ring from tiling.
			bay = bay * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.008, 0.008)), Vector3.ZERO)
			group.append(bay)
	if near_xf.is_empty():
		return
	var mat := ShaderMaterial.new()
	mat.shader = _SODIUM_FACADE
	mat.set_shader_parameter("wall_tint", Color(0.252, 0.260, 0.272, 1.0))
	mat.set_shader_parameter("lit_ratio", 0.0)
	mat.set_shader_parameter("rain_streaks", 0.55)
	var near := facade_range(int(SettingsManager.get_setting("graphics_tier", 2)))
	var directions: Array = near_xf.keys()
	for i in directions.size():
		var group: Array[Transform3D] = near_xf[directions[i]]
		var hi := _multimesh("FacadeBays_%d" % i, FACADE, group, mat, sky)
		var lo := _multimesh("FacadeBaysLOD_%d" % i, FACADE_LOD, group, mat, sky)
		if hi != null:
			_lod(hi, near, false)
		if lo != null:
			_lod(lo, near, true)

## Where the bays stand along a front of `w` metres.
static func bay_axes(w: float) -> PackedFloat32Array:
	var count: int = maxi(1, int(w / 3.8))
	var axes := PackedFloat32Array()
	for k in count:
		axes.append(-w * 0.5 + (float(k) + 0.5) * (w / float(count)))
	return axes

static func _multimesh(node_name: String, mesh: Mesh, xf: Array[Transform3D], mat: Material, parent: Node3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.material_override = mat
	parent.add_child(node)
	return node

static var _shoulder_cache: Dictionary = {}

## Keep the authored shoulder slab, not the shell's second static head and
## hands. The rig bakes this little armor patch into the animated skin.
static func _shoulder_patch(source: Mesh) -> ArrayMesh:
	var cached := _shoulder_cache.get(source.resource_path) as WeakRef
	if cached != null and cached.get_ref() != null:
		return cached.get_ref() as ArrayMesh
	var arrays := source.surface_get_arrays(0)
	var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tris: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if tris.is_empty():
		for i in pts.size():
			tris.append(i)
	var src_norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var src_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var src_color: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size(), 3):
		var a := pts[tris[i]]
		var b := pts[tris[i + 1]]
		var c := pts[tris[i + 2]]
		if minf(a.y, minf(b.y, c.y)) < 0.17 or maxf(a.y, maxf(b.y, c.y)) > 0.43 or maxf(a.z, maxf(b.z, c.z)) > 0.04:
			continue
		for j in 3:
			var v := tris[i + j]
			st.set_normal(src_norms[v])
			st.set_uv(src_uv[v])
			st.set_color(src_color[v])
			st.add_vertex(pts[v])
	st.index()
	var result := st.commit()
	_shoulder_cache[source.resource_path] = weakref(result)
	return result


const SHELL_IDS: Array[StringName] = [&"rotter", &"hunter", &"brute", &"burner", &"sharpshooter", &"tvar", &"destroyer"]

static func add_creature_shell(torso: Node3D, id: StringName, look: Dictionary, mat: StandardMaterial3D, hip_y: float) -> void:
	if torso == null:
		return
	# This hook runs on all twelve rigs, before the optional shell and LOD.
	MonsterOrganicMaterialPass.finish_rig(torso, id, mat)
	if not SHELL_IDS.has(id):
		return
	var body: Array = look["body"]
	var head: Array = look["head"]
	var bh: float = float(body[3]) if body[0] == "cyl" else float(body[2])
	var bw: float = float(body[1]) * 2.0 if body[0] == "box" else maxf(float(body[1]), float(body[2])) * 2.0
	var by: float = float(body[4])
	var hy: float = float(head[4])
	var hz: float = float(head[5])
	var hr: float = float(head[1]) if head[0] == "sph" else float(head[2]) * 0.5
	var bottom: float = by - bh * 0.5
	var sy: float = (hy - bottom) / 0.98
	var sx: float = clampf(bw / 0.68 * 0.85, 0.8, 2.2)
	var sz: float = sx * 0.9
	var at := Vector3(0.0, bottom - hip_y + 0.52 * sy + hr * 0.10, hz * 0.5 - 0.02 * sz)
	var hi := MeshInstance3D.new()
	hi.name = "ModeledShell"
	hi.mesh = _shoulder_patch(CREATURE)
	hi.material_override = mat
	hi.position = at
	hi.scale = Vector3(sx, sy, sz)
	hi.rotation.y = PI
	torso.add_child(hi)
	var lo := MeshInstance3D.new()
	lo.name = "ModeledShellLOD"
	lo.mesh = _shoulder_patch(CREATURE_LOD)
	lo.material_override = mat
	lo.position = at
	lo.scale = Vector3(sx, sy, sz)
	lo.rotation.y = PI
	torso.add_child(lo)
	_lod(hi, CREATURE_RANGE_M, false)
	_lod(lo, CREATURE_RANGE_M, true)

## First-person hands, parented to the weapon (not to WeaponModel, whose two
## children the closeout gate counts). They inherit the viewmodel motion and
## the holster visibility for free, and share the grip frame of the model they
## were closed on. Both hands are one draw; the light stand-in keeps the same
## material. Returns that material: the manager moves the supporting hand by it.
static func add_hands(weapon: Node3D, grip_offset: Vector3, id: StringName) -> ShaderMaterial:
	if weapon == null:
		return null
	var mat := _ARMS.material(HANDS, id)
	for far: bool in [false, true]:
		var hands := MeshInstance3D.new()
		hands.name = "FirstPersonHandsLOD" if far else "FirstPersonHands"
		hands.mesh = _ARMS.kit(HANDS, id).get("mesh") if not far else _ARMS.kit(HANDS_LOD, StringName("light_" + id)).get("mesh")
		hands.position = grip_offset
		hands.material_override = mat
		hands.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hands.extra_cull_margin = 0.5  # the shader carries the supporting hand out of the box of the mesh
		weapon.add_child(hands)
		_lod(hands, HANDS_RANGE_M, far)
	return mat
