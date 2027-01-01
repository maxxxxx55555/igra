extends Node
## Sculpted monster rig (Reference #2 "ВРАГИ" dark horror aesthetic).
## A species with a file in assets/mesh/sculpt_*.res wears one modelled skin with elbows, knees and a jaw of its own;
## the procedural parts below it stay as hidden pivots for hitboxes, telegraphs, arachnophobia and the checks.

const _Looks := preload("res://scripts/enemies/monster_looks.gd")
const _Shapes := preload("res://scripts/art/monster_meshes.gd")
const _B10 := preload("res://scripts/art/b10_assets.gd")
const _SKIN := preload("res://assets/shaders/monster_sculpt.gdshader")
const _PORES := preload("res://assets/textures/pbr/detail_skin_cloth_normal.webp")
const _LampGround := preload("res://scripts/world/lamp_ground.gd")
const WINDUP: float = 0.4
const MIN_CUE_MS := 400
const STRIKE: float = 0.1
const RECOVER: float = 0.3
const COLLAPSE_SEC: float = 0.75

static var _rig_users := 0
const _EYE := preload("res://assets/shaders/monster_eye.gdshader")
static var _lenses: Dictionary = {}


## The eye of a species: it sends light back and gives off none (assets/shaders/monster_eye.gdshader).
static func eye_finish(id: StringName) -> ShaderMaterial:
	if not _lenses.has(id):
		var lens := ShaderMaterial.new()
		lens.shader = _EYE
		var eye: Array = _Looks.EYES.get(id, _Looks.EYES[&"rotter"])
		lens.set_shader_parameter(&"mirror", eye[0])
		lens.set_shader_parameter(&"shine", eye[1])
		_LampGround.shine_on(lens)
		_lenses[id] = lens
	return _lenses[id]


const FLINCH_OUT: float = 0.07
const FLINCH_BACK: float = 0.12
const HEAD_RATE: float = 6.0
const HEAD_CLAMP: float = 0.7

static var _meshes: Dictionary = {}
# Unpacked sculpts outlive the last rig: a wave that dies out and comes back must not pay for the unpacking twice.
static var _kits: Dictionary = {}
static var _wearers: Dictionary = {}
const KITS_KEPT := 6

var _species: StringName
var _shielding := 0.0
var _trace: MeshInstance3D
var _aim_point := Vector3.INF
var _trace_target: Node3D
var _trace_elapsed := 0.0
var _trace_start_ms := 0
var _trace_period := 0.0
var _trace_ray: PhysicsRayQueryParameters3D
var _look: Dictionary
var _g: Dictionary
# One surface per mirrored set. Keep the animation pivots, source meshes,
# per-monster material and local transforms, including the extra crawler legs.
var _arm_batch: MultiMesh
var _leg_batch: MultiMesh
var _far_rig: Skeleton3D
var _pose: MeshInstance3D
var _near_skin: Mesh
var _far_skin: Mesh
var _distant := false
var _jaw_angle := 0.0
var _phase_kick := 0.0
var _last_step_ms := -1000
var _step_clip: AudioStream
var _step_owner: AudioStreamPlayer3D
var _stance_index := -1
var _borrowed := false
var _mat: StandardMaterial3D
var _root: Node3D
var _torso: Node3D
var _head: MeshInstance3D
var _slump := 0.0
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _feet_y: float = -0.9
var _leg_len: float = 0.8
var _hip_y: float = 0.8
var _rest_h: float = 0.3
var _gait_phase: float = 0.0
var _moving: float = 0.0
var _clock: float = 0.0
var _seed: float = -1.0
var _head_yaw: float = 0.0
var _idle_head: float = 1.0  # 0 while it hunts: the face then stays on the player
var _cue_seen: int = -1
var _atk: float = -1.0
var _windup: float = WINDUP
var _flinch_t: float = -1.0
var _flinch_dir: Vector3 = Vector3.BACK
var _flinch_k: float = 0.0
## The shove of the body away from the blow, in metres (A5): 6 cm at the peak, back to 0.
var _flinch_push: float = 0.0
const FLINCH_PUSH_M: float = 0.06
var _fall_t: float = -1.0
var _fall_dir: float = 1.0
var _alt_synced: bool = false
var _held_cue: Node
var _held_windup: Tween
var _held_stamp := -1
var _held_impact := Callable()
var _hide: ShaderMaterial
var _neck := Vector3.ZERO
var _head_at := Vector3.ZERO
var _jaw_at := Vector3.ZERO
var _elbow_at: Array[Vector3] = []
var _knee_at: Array[Vector3] = []
var _elbow := PackedFloat32Array()
var _knee := PackedFloat32Array()
# Per leg: thigh, shin, reach from hip to sole, and which way the joint breaks (+1 forward like a knee, -1 like a hock).
var _reach: Array[Vector4] = []
var _stand_y := 0.0
var _heat := 0.0
var _heat_at := 0.0
var _rim_at := 0.0
var _wound := 0.0
var _live := false


static func _hash(v: Vector3) -> float:
	return fposmod(sin(v.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453, 1.0)


static func _mesh(spec: Array, form: Dictionary, head: bool, distant := false) -> Mesh:
	var key: String = str(spec.slice(0, 4)) + str(form) + str(head) + str(distant)
	if not _meshes.has(key):
		_meshes[key] = _Shapes.build(spec, form, head, distant)
	return _meshes[key]


func build(monster: Node3D, id: StringName) -> void:
	name = "MonsterRig"
	monster.add_child(self)
	_species = id
	_look = _Looks.look(id)
	_g = _Looks.gait(id)
	var cap := monster.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cap and cap.shape is CapsuleShape3D:
		_feet_y = -0.5 * (cap.shape as CapsuleShape3D).height
	_root = Node3D.new()
	_root.name = "VisualRoot"
	_root.position.y = _feet_y
	monster.add_child(_root)

	_mat = StandardMaterial3D.new()
	# The shell builder calls finish_rig before the near and far poses diverge.
	_mat.vertex_color_use_as_albedo = true
	_mat.uv1_triplanar = true

	var legs: Array = _look["legs"]
	var body: Array = _look["body"]
	_leg_len = float(legs[2])
	_hip_y = float(legs[4]) if int(legs[0]) > 0 else float(body[4])
	_rest_h = float(body[2]) if body[0] == "cyl" else float(body[3]) * 0.5
	_torso = Node3D.new()
	_torso.name = "Torso"
	_torso.position.y = _hip_y
	_root.add_child(_torso)
	_part("BodyMesh", body, _torso, -_hip_y, _mat).layers |= ShadowAndRestorationRig.WORLD_CASTER_LAYER | ShadowAndRestorationRig.LOCAL_RECEIVER_LAYER
	_head = _part("HeadMesh", _look["head"], _torso, -_hip_y, _mat, true)
	_legs = _limbs(legs, _root, 0.0, "Leg")
	_arms = _limbs(_look["arms"], _torso, -_hip_y, "Arm")
	_B10.add_creature_shell(_torso, id, _look, _mat, _hip_y)
	_fit_backplates(body)
	if _Shapes.has_sculpt(id):
		_bind_sculpt(monster, id)
	else:
		_bind_skin(monster, id)
	_step_clip = _load_step(id)
	if id == &"crawler":
		_alt(monster)


static func _kit(id: StringName) -> Dictionary:
	if not _kits.has(id):
		if _kits.size() >= KITS_KEPT:
			for old: StringName in _kits.keys():
				if int(_wearers.get(old, 0)) <= 0:
					_kits.erase(old)
		_kits[id] = _Shapes.sculpt(id)
	return _kits[id]


# The sculpt is modelled in the very pose the rig takes when it stands still. That pose is captured here as the bind, so
# at rest the body is exactly the sculpt and every gait, wind-up and blow only adds to it.
func _bind_sculpt(host: Node3D, id: StringName) -> void:
	var kit := _kit(id)
	if kit.is_empty():
		_bind_skin(host, id)
		return
	_wearers[id] = int(_wearers.get(id, 0)) + 1
	var at: PackedVector3Array = kit["pivots"]
	_elbow.resize(_arms.size())
	_knee.resize(_legs.size())
	_seed = 0.0
	_stance(0.0, 0.0, Vector2.ZERO, Vector3.ZERO)
	_seed = -1.0
	var torso := _torso.transform
	var into := torso.affine_inverse()
	_stand_y = torso.origin.y
	var joint := 2
	for i in _arms.size():
		_arms[i].position = into * at[joint]
		_arm_batch.set_instance_transform(i, _arms[i].transform.translated_local(Vector3.DOWN * float(_look["arms"][2]) * 0.5))
		joint += 1
	for i in _legs.size():
		_legs[i].position = Vector3(at[joint].x, _leg_len, at[joint].z)
		_leg_batch.set_instance_transform(i, _legs[i].transform.translated_local(Vector3.DOWN * _leg_len * 0.5))
		joint += 1
	_neck = into * at[1]
	_head.position = into * at[at.size() - 1]
	_head_at = _head.basis.inverse() * (_head.position - _neck)
	_jaw_at = (torso * _head.transform).affine_inverse() * at[joint]
	joint += 1
	for arm in _arms:
		_elbow_at.append((torso * arm.transform).affine_inverse() * at[joint])
		joint += 1
	for leg in _legs:
		_knee_at.append(leg.transform.affine_inverse() * at[joint])
		joint += 1
	for i in _legs.size():
		var hip := Vector2(-_legs[i].position.z, _legs[i].position.y)
		var knee := Vector2(-at[joint - _legs.size() + i].z, at[joint - _legs.size() + i].y)
		var sole := Vector2(-at[joint + i].z, at[joint + i].y)
		_reach.append(Vector4(hip.distance_to(knee), knee.distance_to(sole), hip.distance_to(sole), signf((sole - hip).cross(knee - hip))))
	_near_skin = kit["near"]
	_far_skin = kit.get("far", _near_skin)
	_hide = ShaderMaterial.new()
	_hide.shader = _SKIN
	_hide.set_shader_parameter(&"relief", kit["relief"])
	_hide.set_shader_parameter(&"relief_span", kit["span"])
	_LampGround.shine_on(_hide)
	_finish_hide(id)
	_far_rig = Skeleton3D.new()
	_far_rig.name = "SculptSkeleton"
	for i in joint:
		_far_rig.add_bone("Part%d" % i)
	_sync_bones()
	var skin := Skin.new()
	for i in joint:
		var pose := _far_rig.get_bone_pose(i)
		_far_rig.set_bone_rest(i, pose)
		skin.add_bind(i, pose.affine_inverse())
	_root.add_child(_far_rig)
	_wear(host, skin, _hide)
	sync_blackout_now()


func _finish_hide(id: StringName) -> void:
	_hide.set_shader_parameter(&"detail_normal", _PORES)
	for level: StringName in [&"warn", &"wound", &"ember", &"moon"]:
		_hide.set_shader_parameter(level, 0.0)
	var finish: Dictionary = _Looks.HIDES.get(id, {})
	for key: String in finish:
		if key != "ember" and key != "moon":
			_hide.set_shader_parameter(key, finish[key])


# One draw for all moving anatomy, one optional eye reflection. Source nodes
# retain the gameplay pivots (head tracking, aim, gait, cues, arachnophobia).
# Vertices are bound in their *standing* coordinates, not all at the origin.
func _bind_skin(host: Node3D, id: StringName) -> void:
	var body := _torso.get_node("BodyMesh") as MeshInstance3D
	var binds: Array[Transform3D] = [_torso.transform, _torso.transform * _head.transform]
	for arm in _arms:
		binds.append(_torso.transform * arm.transform.translated_local(Vector3.DOWN * float(_look["arms"][2]) * 0.5))
	for leg in _legs:
		binds.append(leg.transform.translated_local(Vector3.DOWN * _leg_len * 0.5))
	binds.append(binds[1])
	var near_key := "sculpt:" + String(id)
	var far_key := "patrol:" + String(id)
	if not _meshes.has(near_key):
		_meshes[near_key] = _bake_skin(body, binds, false)
		_meshes[far_key] = _bake_skin(body, binds, true)
	_near_skin = _meshes[near_key]
	_far_skin = _meshes[far_key]
	var graft_key := "graft:" + String(id)
	var path := "res://assets/models/monsters_glb/%s.glb" % id
	if ResourceLoader.exists(path, "PackedScene"):
		if not _meshes.has(graft_key):
			var packed := ResourceLoader.load(path, "PackedScene") as PackedScene
			var graft := _graft(packed, _near_skin.get_aabb(), binds)
			if graft != null:
				_meshes[graft_key] = graft
		if _meshes.has(graft_key):
			_near_skin = _meshes[graft_key]
			_borrowed = true
	_far_rig = Skeleton3D.new()
	_far_rig.name = "SculptSkeleton"
	_root.add_child(_far_rig)
	var skin := Skin.new()
	for i in binds.size():
		_far_rig.add_bone("Part%d" % i)
		_far_rig.set_bone_rest(i, binds[i])
		_far_rig.set_bone_pose(i, binds[i])
		skin.add_bind(i, binds[i].affine_inverse())
	_wear(host, skin, _mat)


func _wear(host: Node3D, skin: Skin, hide: Material) -> void:
	_pose = MeshInstance3D.new()
	_pose.name = "Sculpt"
	_pose.skeleton = NodePath("..")
	_pose.skin = skin
	_pose.mesh = _near_skin
	_pose.custom_aabb = _near_skin.get_aabb().merge(_far_skin.get_aabb()).grow(maxf(_leg_len, float(_look["arms"][2])) * 0.8)
	_pose.material_override = hide
	_pose.layers = (_torso.get_node("BodyMesh") as MeshInstance3D).layers
	_far_rig.add_child(_pose)
	_torso.hide()
	var legs := _root.get_node_or_null("LegMeshes") as MultiMeshInstance3D
	if legs != null:
		legs.hide()
	var telegraph := host.get_node_or_null("MonsterTelegraph")
	if telegraph != null:
		telegraph.set("_mesh_owner", _pose)


func _bake_skin(body: MeshInstance3D, binds: Array[Transform3D], far: bool) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var form: Dictionary = _look["form"]
	_append_part(tool, bones, weights, _mesh(_look["body"], form, false, far), 0, binds[0] * body.transform)
	var shell := _torso.get_node_or_null("ModeledShellLOD" if far else "ModeledShell") as MeshInstance3D
	if shell != null and shell.mesh != null:
		_append_part(tool, bones, weights, shell.mesh, 0, binds[0] * shell.transform)
	_append_part(tool, bones, weights, _mesh(_look["head"], form, true, far), 1, binds[1])
	var bone := 2
	for tag in ["arms", "legs"]:
		var limb: Array = _look[tag]
		if int(limb[0]) == 0:
			continue
		var spec := ["arm" if tag == "arms" else "leg", limb[1], limb[2], 0.0, -float(limb[2]) * 0.5, 0.0]
		var shape := _mesh(spec, form, false, far)
		for i in int(limb[0]):
			var hip_blend := float(limb[2]) if tag == "legs" and _species in [&"brute", &"tvar", &"boss"] else 0.0
			_append_part(tool, bones, weights, shape, bone, binds[bone], hip_blend)
			bone += 1
	if not far:
		# Use the cranial envelope, not the extra crown height, to place teeth.
		var bare := _mesh(_look["head"], form, true, true)
		_append_part(tool, bones, weights, _Shapes.mandible(bare.get_aabb(), form), bone, binds[bone])
	# Preserve the original vertex/bone order: derive an orthonormal tangent
	# frame per normal rather than re-indexing seams in an already bound skin.
	var arrays := tool.commit_to_arrays()
	_tangent_frame(arrays)
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Import the render surfaces only. Never attach GLB lights, collisions, cameras
# or emission materials. Fit the authored silhouette to the original foot
# plane; blend the two nearest gameplay joints so arbitrary node names work.
static func _graft(packed: PackedScene, target: AABB, binds: Array[Transform3D]) -> ArrayMesh:
	if packed == null:
		return null
	var source := packed.instantiate()
	if source == null:
		return null
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_gather_surfaces(source, Transform3D.IDENTITY, tool)
	source.free()
	var arrays := tool.commit_to_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] if arrays.size() == Mesh.ARRAY_MAX and arrays[Mesh.ARRAY_VERTEX] != null else PackedVector3Array()
	if vertices.size() < 3:
		return null
	var box := AABB(vertices[0], Vector3.ZERO)
	for v in vertices:
		box = box.expand(v)
	if box.size.y <= 0.0001:
		return null
	var ratio := target.size.y / box.size.y
	var offset := target.get_center() - box.get_center() * ratio
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(vertices.size() * 4)
	weights.resize(bones.size())
	for i in vertices.size():
		var v := vertices[i] * ratio + offset
		vertices[i] = v
		var first := INF
		var second := INF
		var a := 0
		var b := 0
		for j in binds.size() - 1:
			var d := v.distance_squared_to(binds[j].origin)
			if d < first:
				second = first
				b = a
				first = d
				a = j
			elif d < second:
				second = d
				b = j
		var w := clampf(first / maxf(first + second, 0.000001), 0.0, 0.5)
		bones[i * 4] = a
		bones[i * 4 + 1] = b
		weights[i * 4] = 1.0 - w
		weights[i * 4 + 1] = w
	arrays[Mesh.ARRAY_VERTEX] = vertices
	_tangent_frame(arrays)
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# StandardMaterial's local-space triplanar normal map needs a stable frame,
# including on imported triangle lists with missing or degenerate UVs.
static func _tangent_frame(arrays: Array) -> void:
	var ns: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ts := PackedFloat32Array()
	ts.resize(ns.size() * 4)
	for i in ns.size():
		var n := ns[i]
		var t := Vector3.UP.cross(n) if absf(n.y) < 0.96 else Vector3.RIGHT.cross(n)
		t = t.normalized()
		ts[i * 4] = t.x
		ts[i * 4 + 1] = t.y
		ts[i * 4 + 2] = t.z
		ts[i * 4 + 3] = 1.0
	arrays[Mesh.ARRAY_TANGENT] = ts


static func _gather_surfaces(node: Node, parent_xf: Transform3D, tool: SurfaceTool) -> void:
	var xf := parent_xf
	if node is Node3D:
		if not node.visible:
			return
		xf *= node.transform
	var mi := node as MeshInstance3D
	if mi != null and mi.mesh != null:
		for surface in mi.mesh.get_surface_count():
			if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			# GLB surfaces may mix colour, skin and texture attributes. Write
			# a consistent format before the procedural rig takes ownership.
			var a := mi.mesh.surface_get_arrays(surface)
			var pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ix := PackedInt32Array()
			if a[Mesh.ARRAY_INDEX] != null:
				ix = a[Mesh.ARRAY_INDEX]
			else:
				for i in pos.size():
					ix.append(i)
			var normal_xf := xf.basis.inverse().transposed()
			var mirrored := xf.basis.determinant() < 0.0
			for i in range(0, ix.size() - 2, 3):
				var face := (pos[ix[i + 2]] - pos[ix[i]]).cross(pos[ix[i + 1]] - pos[ix[i]]).normalized()
				for k in 3:
					var j: int = ix[i + (3 - k if mirrored and k != 0 else k)]
					var n: Vector3 = a[Mesh.ARRAY_NORMAL][j] if a[Mesh.ARRAY_NORMAL] != null else face
					tool.set_normal((normal_xf * n).normalized())
					tool.set_color(a[Mesh.ARRAY_COLOR][j] if a[Mesh.ARRAY_COLOR] != null else Color.WHITE)
					tool.set_uv(a[Mesh.ARRAY_TEX_UV][j] if a[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO)
					tool.add_vertex(xf * pos[j])
	for child in node.get_children():
		_gather_surfaces(child, xf, tool)


static func _append_part(tool: SurfaceTool, bones: PackedInt32Array, weights: PackedFloat32Array, mesh: Mesh, index: int, xf: Transform3D, hip_blend := 0.0) -> void:
	tool.append_from(mesh, 0, xf)
	var base := bones.size()
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var count := vertices.size()
	bones.resize(base + 4 * count)
	weights.resize(base + 4 * count)
	for i in range(base, bones.size(), 4):
		bones[i] = index
		weights[i] = 1.0
		if hip_blend > 0.0:
			# Anchor only the proximal thigh to the torso; the knee and
			# sole still follow the original leg bone exactly.
			var w := smoothstep(0.24 * hip_blend, 0.55 * hip_blend, vertices[(i - base) >> 2].y)
			weights[i] = 1.0 - w
			bones[i + 1] = 0
			weights[i + 1] = w


func set_patrol_lod(background: bool, distance_sq: float) -> bool:
	if _far_rig == null:
		return false
	var cutoff := 15.0 if _distant else 17.0
	var far := background and distance_sq > cutoff * cutoff and _flinch_t < 0.0
	if far == _distant:
		return false
	_distant = far
	_pose.mesh = _far_skin if far else _near_skin
	return true


## The modeled shell includes a rigid second skull. Reuse its plates and
## ridged spine on the back; the moving, forward skull must own the face.
func _fit_backplates(body: Array) -> void:
	var barrel: bool = body[0] == "cyl"
	var h := float(body[3] if barrel else body[2])
	var depth := float(body[1]) * 1.4 if barrel else float(body[3])
	var armor := _species in [&"destroyer", &"brute"]
	for label: String in ["ModeledShell", "ModeledShellLOD"]:
		var shell := _torso.get_node_or_null(NodePath(label)) as MeshInstance3D
		if shell == null:
			continue
		shell.scale *= Vector3(0.77 if armor else 0.64, 0.58, 0.52)
		shell.position = Vector3(0.0, float(body[4]) - _hip_y + h * 0.06, float(body[5]) + depth * 0.32)


func eye_lenses() -> Mesh:
	var form: Dictionary = _look["form"]
	if _borrowed or (_hide == null and form.has("faceless")):
		return null
	var key := "lenses:" + String(_species)
	if _hide != null and not _meshes.has(key):
		_meshes[key] = _Shapes.lens_mesh(_kit(_species)["eyes"], (_torso.transform * _head.transform).affine_inverse())
	if not _meshes.has(key):
		_meshes[key] = _Shapes.ocular_surface(_head.mesh, form.has("eye"))
	return _meshes[key]


static func _batch(parent: Node3D, tag: String, mesh: Mesh, mat: Material, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var group := MultiMeshInstance3D.new()
	group.name = tag
	group.multimesh = mm
	group.material_override = mat
	group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(group)
	return mm


func _part(part_name: String, spec: Array, parent: Node3D, dy: float, mat: Material, head: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = _mesh(spec, _look.get("form", {}), head)
	mi.material_override = mat
	mi.position = Vector3(0.0, float(spec[4]) + dy, float(spec[5]))
	parent.add_child(mi)
	return mi


func _limbs(spec: Array, parent: Node3D, dy: float, tag: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var count: int = spec[0]
	if count == 0:
		return out
	var length: float = spec[2]
	var mesh := _mesh([tag.to_lower(), spec[1], length, 0.0, -length * 0.5, 0.0], _look.get("form", {}), false)
	var batch := _batch(parent, tag + "Meshes", mesh, _mat, count)
	if tag == "Arm":
		_arm_batch = batch
	else:
		_leg_batch = batch
	for i in count:
		var pivot := Node3D.new()
		pivot.name = "%s%d" % [tag, i]
		var z: float = float(spec[5]) * (-1.0 if i < 2 else 1.0) if count == 4 else float(spec[5])
		pivot.position = Vector3((-1.0 if i % 2 == 0 else 1.0) * float(spec[3]), float(spec[4]) + dy, z)
		parent.add_child(pivot)
		batch.set_instance_transform(i, pivot.transform.translated_local(Vector3.DOWN * length * 0.5))
		out.append(pivot)
	return out


func _alt(monster: Node3D) -> void:
	var blob := MeshInstance3D.new()
	blob.name = "AltMesh"
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.26
	mesh.height = 0.7
	blob.mesh = mesh
	blob.material_override = _mat
	blob.rotation.x = PI * 0.5
	blob.position.y = _feet_y + 0.28
	blob.visible = false
	monster.add_child(blob)


func update(delta: float, dead: bool, speed: float, heading: Vector3, cue_msec: int, windup: float = WINDUP) -> void:
	if not is_instance_valid(_root) or not _root.is_inside_tree():
		return
	if _seed < 0.0:
		_seed = _hash(_root.global_position)
	if not _alt_synced:
		_alt_synced = true
		_sync_alt()
	if _trace != null and _trace.visible:
		if dead or cue_msec < 0:
			close_trace()
		else:
			_aim(delta)
	if dead:
		if is_instance_valid(_step_owner) and _step_owner.playing:
			_step_owner.stop()
		_lie_down(delta)
		_sync_bones()
		return
	_clock += delta
	if cue_msec < 0:
		_atk = -1.0
		_cue_seen = -1
	elif cue_msec != _cue_seen:
		_cue_seen = cue_msec
		_atk = 0.0
		_windup = maxf(WINDUP, windup - STRIKE)
	var strike: Vector2 = _attack(delta)
	_moving = move_toward(_moving, smoothstep(0.12, 0.6, speed), 6.0 * delta)
	var previous := _gait_phase
	var gait_step: float = speed / maxf(0.25, float(_g["s"])) * TAU
	_gait_phase = fposmod(_gait_phase + delta * gait_step * _moving, TAU)
	# Warp each stride without changing its distance or skipping footfalls.
	var beat := sin(_gait_phase * 2.0)
	var step := _gait_phase + beat * float(_g["hold"]) * 0.65
	step += sin(_gait_phase) * float(_g["jit"])
	_stride_sound(previous, step)
	_stance(delta, step, strike, heading)
	if _hide != null:
		_react(delta)
	_sync_bones()


# Everything the body does this tick, from the clock, the stride and the strike. Also called once with all of them at
# zero while a sculpt is being bound.
func _stance(delta: float, step: float, strike: Vector2, heading: Vector3) -> void:
	var bob: float = sin(step * 2.0) * float(_g["bob"]) * _moving
	var breath: float = sin(_clock * 1.9 + _seed * TAU) * 0.014 * (1.0 - _moving * 0.5)
	# The ribcage settles over the planted foot before the other side unloads.
	var planted := pow(absf(sin(step)), 7.0) * _moving
	var load_dip := minf(0.085, _hip_y * 0.064) * planted
	var inhale := breath * (0.8 if _species == &"shadow" else 1.0)
	_torso.scale = Vector3(1.0 + inhale, 1.0 - inhale * 0.25, 1.0 + inhale * 1.45)
	_torso.position.y = _hip_y + bob + breath - load_dip
	_torso.rotation.x = float(_g["pitch"]) * (0.4 + 0.6 * _moving) + strike.x * 0.35 + _flinch(delta)
	_torso.position.x = _flinch_dir.x * _flinch_push
	_torso.position.z = _flinch_dir.z * _flinch_push
	_torso.rotation.z = float(_g["list"]) + sin(_gait_phase) * float(_g["roll"]) * _moving
	var host := get_parent() as BaseMonster
	var recovering := host != null and (host._stagger_left > 0.0 or host.ai_state == BaseMonster.State.STUN)
	_slump = move_toward(_slump, 1.0 if recovering else 0.0, 5.0 * delta)
	_torso.position.y -= _hip_y * 0.16 * _slump
	_torso.rotation.x -= 0.32 * _slump
	var hunts := host != null and host.ai_state in BaseMonster.COMBAT_STATES and is_instance_valid(host.player_ref) and host.player_ref.is_inside_tree()
	if hunts:
		heading = host.player_ref.global_position - host.global_position
	_idle_head = move_toward(_idle_head, 0.0 if hunts else 1.0, 4.0 * delta)
	heading = _root.global_basis.inverse() * heading
	var head_target: float = clampf(atan2(-heading.x, -heading.z), -HEAD_CLAMP, HEAD_CLAMP) if heading.is_finite() and Vector2(heading.x, heading.z).length_squared() > 0.01 else 0.0
	_head_yaw = move_toward(_head_yaw, head_target, delta * HEAD_RATE)
	if _head != null:
		_head.rotation.y = _head_yaw
		_head.rotation.x = -_torso.rotation.x * 0.5
	# Compress only the visual rig. The capsule, foot plane and damage
	# window stay put, including during a longer blind-side warning.
	var coil := clampf(-strike.x / 0.55, 0.0, 1.0)
	var brace := 0.0
	var sway := sin(step) * _moving
	# Slow breath plus one narrow involuntary jaw tic, never camera motion.
	var tic := pow(maxf(0.0, sin(_clock * 2.76 + _seed * TAU)), 18.0)
	_jaw_angle = -0.09 - 0.065 * sin(_clock * 1.9 + _seed * TAU) - 0.12 * tic - 0.21 * coil
	_head.rotation.x += 0.035 * tic + inhale * 1.8
	_head.rotation.z = -0.24 * _head_yaw
	_torso.rotation.z -= _flinch_dir.x * _flinch_k * 0.38
	_torso.rotation.x -= 0.19 * coil
	_torso.rotation.z += 0.10 * coil
	_torso.position.y -= minf(0.12, _hip_y * 0.11) * coil
	_torso.position.z += 0.11 * coil * coil
	_torso.rotation.y = 0.0
	match _species:
		&"hound", &"crawler":
			coil = coil * coil if _species == &"hound" else smoothstep(0.0, 1.0, coil)
			_torso.position.y -= _hip_y * coil * (0.38 if _species == &"hound" else 0.42)
			_torso.position.z += coil * 0.13
			_torso.rotation.x += coil * 0.17
		&"hunter":
			_torso.rotation.x -= 0.27 + 0.16 * _moving
			_torso.position.y -= 0.17 * coil
			_torso.rotation.y = 0.16 * sway
			_head.rotation.x += 0.18 + 0.24 * coil
		&"shadow":
			_torso.rotation.z += 0.18 * sin(_clock * 2.3 + _seed) - 0.35 * coil
			_head.rotation.z -= 0.32
			brace = 0.36 + 0.23 * sway
		&"watcher":
			_head.rotation.z += 0.38 * (1.0 - coil)
			_head.rotation.x += 0.42 * coil
			_torso.position.y += 0.09 * coil
			brace = 2.6 * coil
		&"sharpshooter":
			_torso.rotation.y = -0.32
			_head.rotation.y += 0.32
			_head.rotation.z += 0.28 * coil
			_torso.position.y -= 0.12 * coil
		&"boss":
			_torso.rotation.y = 0.22 * sway - 0.42 * coil
			_torso.position.y += 0.16 * coil
			brace = 0.3 + 3.3 * coil + 1.45 * _shielding
			_torso.rotation.x -= 0.48 * _shielding
			_torso.position.y -= 0.22 * _shielding
		&"rotter":
			_torso.rotation.y = 0.48 * _shielding
			_torso.rotation.z += 0.14 * _shielding + sin(_gait_phase) * 0.08 * _moving
			_head.rotation.y += 0.85 * _shielding
			brace = 1.56 * _shielding
		&"burner":
			_head.rotation.y -= 0.62 * _flinch_k
			_torso.rotation.z -= 0.26 * _flinch_k
			_torso.rotation.x -= 0.24 + 0.12 * sway
			_head.rotation.x += 0.5 * coil
			brace = 1.28 * _flinch_k + 1.9 * coil
		&"brute", &"destroyer":
			# Plates catch the blow sideways, then settle under their own weight.
			var twist := 0.34 if _species == &"brute" else -0.48
			_torso.rotation.y = twist * (_flinch_k - coil)
			_torso.position.y -= 0.12 * _flinch_k
			_torso.rotation.z += twist * 0.5 * _flinch_k
			brace = 0.78 * _flinch_k
			if _species == &"brute":
				_torso.rotation.x -= 0.22
				brace += 3.6 * coil
			else:
				_torso.rotation.z += 0.11 * sway
				brace += 1.6 * coil
	brace += _dread(step, coil, planted)
	var kl: float = float(_g["kl"])
	var ka: float = float(_g["ka"])
	var asym: float = float(_g["asym"])
	var rest: float = float(_g["rest"])
	for i in _legs.size():
		var ph: float = step + (PI if (i % 2 == 1) else 0.0) + (PI * 0.5 if i >= 2 else 0.0)
		var sw: float = sin(ph) * kl * 0.42 * _moving * (asym if (i % 2 == 1) else 1.0)
		if _species == &"hound" or _species == &"crawler":
			sw += coil * (0.68 if i < 2 else -0.68)
		_pose_limb(_legs[i], _leg_batch, i, sw, _leg_len)
		if i < _knee.size():
			# The foot that travels forward is the one in the air; the planted knee gives a little under the weight.
			var lift := maxf(0.0, cos(ph))
			_knee[i] = -_reach_side(i) * _moving * (0.92 * minf(kl, 1.3) * lift * sqrt(lift) + 0.10 * planted)
	for i in _arms.size():
		var ph: float = step + (0.0 if (i % 2 == 1) else PI)
		var sw: float = rest + sin(ph) * ka * 0.45 * _moving + strike.y
		if _species == &"sharpshooter":
			sw = (1.22 if i == 0 else 0.85) + 0.3 * coil
		elif _species == &"destroyer" and i == 1:
			sw += 1.1 * coil
		if i == 0 or _species != &"rotter":
			sw += brace
		_pose_limb(_arms[i], _arm_batch, i, sw, float(_look["arms"][2]))
		if i < _elbow.size() and _species != &"sharpshooter":
			_elbow[i] = 0.95 * coil + 0.30 * minf(ka, 1.0) * _moving * (0.5 + 0.5 * sin(ph)) - 0.22 * clampf(strike.y, 0.0, 1.0) + 0.24 * _flinch_k
	if _phase_kick > 0.0:
		_phase_kick = maxf(0.0, _phase_kick - delta / 0.72)
		var recoil := sin((1.0 - _phase_kick) * PI) * _phase_kick
		_torso.rotation.x -= recoil * 0.66
		_torso.rotation.z += recoil * 0.21
		_torso.position.y -= recoil * 0.23


# A pose that is held and then gone: it stays put for `every` seconds and is somewhere else a tenth of a second later, the way nothing that
# lives moves. From -1 to 1, and 0 until the first change.
func _snap(every: float, salt: float) -> float:
	var t := _clock / every
	var beat := floorf(t)
	var to := 2.0 * fposmod(sin(beat * 127.1 + (_seed + salt) * 311.7) * 43758.5453, 1.0) - 1.0
	var from := 2.0 * fposmod(sin((beat - 1.0) * 127.1 + (_seed + salt) * 311.7) * 43758.5453, 1.0) - 1.0
	return lerpf(from if beat > 1.0 else 0.0, to if beat > 0.0 else 0.0, smoothstep(0.0, 0.10, (t - beat) * every))


# What is wrong with the way each of them moves. Every term is zero for a body at rest at the start of its clock, which is the pose the skin is
# bound in. Returns how much farther the arms go up.
func _dread(step: float, coil: float, planted: float) -> float:
	var lift := 0.0
	var calm := 1.0 - coil
	match _species:
		&"watcher":  # The head goes over like a bird's, and stays there.
			_head.rotation.z += 0.46 * _snap(1.7, 0.1) * calm
			_head.rotation.y += 0.38 * _snap(2.3, 0.7) * calm * _idle_head
		&"shadow":  # It leaves out the part of the movement between two poses.
			_head.rotation.z += 0.34 * _snap(0.9, 0.2) * calm
			_torso.rotation.y += 0.24 * _snap(1.3, 0.5) * calm
			lift = 0.30 * _snap(1.1, 0.9) * calm
		&"rotter":  # A neck that no longer holds the head up.
			_head.rotation.z += (0.20 * sin(step - 0.7) * _moving + 0.16 * _snap(2.6, 0.3)) * calm
			_torso.rotation.y += 0.10 * sin(step) * _moving
		&"crawler":  # Down on its elbows and winding; when it stops, it listens.
			_torso.position.y -= _hip_y * 0.12 * _moving
			_torso.rotation.y += 0.17 * sin(step) * _moving
			_torso.rotation.z += 0.09 * sin(step * 2.0) * _moving
			_head.rotation.z += 0.50 * _snap(0.8, 0.4) * calm * (1.0 - 0.6 * _moving)
		&"hound":  # The back opens and shuts over the stride, the head stays low and level.
			var gallop := sin(step + 0.6) * _moving
			_torso.rotation.x += 0.13 * gallop
			_torso.position.y -= _hip_y * (0.07 * _moving - 0.05 * gallop)
			_head.rotation.x -= 0.16 * gallop + 0.12 * _moving
			_head.rotation.z += 0.22 * _snap(1.9, 0.6) * calm * (1.0 - _moving)
		&"hunter":
			_head.rotation.z += 0.26 * _snap(1.4, 0.8) * calm
			_torso.position.y -= _hip_y * 0.05 * _moving
		&"brute":  # The weight lands first, and the head comes after it.
			_torso.position.y -= _hip_y * 0.05 * planted
			_torso.rotation.z += 0.07 * sin(step) * _moving
			_head.rotation.z -= 0.17 * sin(step - 0.9) * _moving
		&"tvar":
			_torso.position.y -= _hip_y * 0.06 * planted
			_torso.rotation.z += 0.09 * sin(step) * _moving
			_torso.rotation.y += 0.10 * sin(step) * _moving
			# It rears before it falls on you.
			_torso.rotation.x -= 0.24 * coil
			_torso.position.y += _hip_y * 0.10 * coil
			lift = 2.2 * coil
		&"destroyer":
			_torso.position.y -= _hip_y * 0.04 * planted
			_head.rotation.y += 0.30 * _snap(3.1, 0.2) * calm
		&"boss":  # It looks at you as at a drawing that is not finished: slowly, head on one side.
			_head.rotation.z += 0.24 * sin(_clock * 0.43) * calm
			_head.rotation.y += 0.16 * _snap(4.2, 0.5) * calm
			_torso.rotation.z += 0.03 * sin(_clock * 0.61) * calm
	# A blow held back shakes in the shoulders, more the nearer it is.
	var shake := coil * coil * 0.017
	_torso.rotation.z += shake * sin(_clock * 67.0)
	_head.rotation.y += 1.6 * shake * sin(_clock * 53.0)
	return lift


func phase_recoil() -> void:
	_phase_kick = 1.0


func _sync_bones() -> void:
	var torso := _torso.transform
	if _hide != null:
		_sync_sculpt(torso)
		return
	_far_rig.set_bone_pose(0, torso)
	_far_rig.set_bone_pose(1, torso * _head.transform)
	for i in _arms.size():
		var wrist := _arms[i].transform.translated_local(Vector3.DOWN * float(_look["arms"][2]) * 0.5)
		_far_rig.set_bone_pose(2 + i, torso * wrist)
	for i in _legs.size():
		var ankle := _legs[i].transform.translated_local(Vector3.DOWN * _leg_len * 0.5)
		_far_rig.set_bone_pose(2 + _arms.size() + i, ankle)
	var jaw := torso * _head.transform * Transform3D(Basis(Vector3.RIGHT, _jaw_angle), Vector3.ZERO)
	_far_rig.set_bone_pose(2 + _arms.size() + _legs.size(), jaw)


# Joints turn about their own sockets. When the hips sink the legs fold under them, so the soles never leave the ground.
func _sync_sculpt(torso: Transform3D) -> void:
	_head.position = _neck + _head.basis * _head_at
	var head := torso * _head.transform
	_far_rig.set_bone_pose(0, torso)
	_far_rig.set_bone_pose(1, head)
	var arms := _arms.size()
	var legs := _legs.size()
	var jaw := 2 + arms + legs
	_far_rig.set_bone_pose(jaw, head * Transform3D(Basis(Vector3.RIGHT, _jaw_angle), _jaw_at))
	for i in arms:
		var arm := torso * _arms[i].transform
		_far_rig.set_bone_pose(2 + i, arm)
		_far_rig.set_bone_pose(jaw + 1 + i, arm * Transform3D(Basis(Vector3.RIGHT, _elbow[i]), _elbow_at[i]))
	var sink := _stand_y - torso.origin.y
	for i in legs:
		var r := _reach[i]
		var gap := clampf(r.z - sink, absf(r.x - r.y) + 0.04, r.x + r.y - 0.002)
		var fold := acos(clampf((r.x * r.x + gap * gap - r.y * r.y) / (2.0 * r.x * gap), -1.0, 1.0)) - acos(clampf((r.x * r.x + r.z * r.z - r.y * r.y) / (2.0 * r.x * r.z), -1.0, 1.0))
		var bend := acos(clampf((r.x * r.x + r.y * r.y - r.z * r.z) / (2.0 * r.x * r.y), -1.0, 1.0)) - acos(clampf((r.x * r.x + r.y * r.y - gap * gap) / (2.0 * r.x * r.y), -1.0, 1.0))
		var leg := _legs[i].transform
		leg.origin.y -= sink
		leg.basis = leg.basis * Basis(Vector3.RIGHT, fold * r.w)
		_far_rig.set_bone_pose(2 + arms + i, leg)
		_far_rig.set_bone_pose(jaw + 1 + arms + i, leg * Transform3D(Basis(Vector3.RIGHT, _knee[i] - bend * r.w), _knee_at[i]))


func _reach_side(leg: int) -> float:
	return _reach[leg].w if leg < _reach.size() else 1.0


# What the skin shows of what happens to the body. The two terms that give off light stay at zero until the street has
# power or a beam is on this body: in a blackout nothing on a monster is brighter than the night.
func _react(delta: float) -> void:
	var host := get_parent() as BaseMonster
	# VIS-P1-04: Never cache stale powered state across blackout transitions.
	_live = PowerGrid.get_stage(StringName(DistrictManager.current_district)) > 0
	var in_beam := false
	if host != null and host._seen_in_beam:
		in_beam = not is_instance_valid(host._beam_light) or (host._beam_light.is_visible_in_tree() and host._beam_light.light_energy > 0.1)
	var lit := _live or in_beam
	var finish: Dictionary = _Looks.HIDES.get(_species, {})
	if finish.has("ember"):
		var stirred := host != null and host.ai_state in BaseMonster.COMBAT_STATES
		if not lit:
			_heat = 0.0
		else:
			var want := float(finish["ember"]) * (1.0 if stirred else 0.38)
			_heat = move_toward(_heat, want, delta * float(finish["ember"]) * 2.5)
		if not is_equal_approx(_heat, _heat_at):
			_heat_at = _heat
			_hide.set_shader_parameter(&"ember", _heat)
	if finish.has("moon"):
		var rim := float(finish["moon"]) if lit else 0.0
		if not is_equal_approx(rim, _rim_at):
			_rim_at = rim
			_hide.set_shader_parameter(&"moon", rim)
	if _wound > 0.0:
		# Fresh for a moment, then it dries into the hide.
		_wound = maxf(0.0, _wound - delta * (1.6 if _wound > 0.62 else 0.11))
		_hide.set_shader_parameter(&"wound", _wound)


func sync_blackout_now(force_no_beam: bool = false) -> void:
	if _hide == null:
		return
	var host := get_parent() as BaseMonster
	_live = PowerGrid.get_stage(StringName(DistrictManager.current_district)) > 0
	var in_beam := false
	if not force_no_beam and host != null:
		var beam_ok := is_instance_valid(host._beam_light) and host._beam_light.is_visible_in_tree() and host._beam_light.light_energy > 0.1
		in_beam = host._seen_in_beam and beam_ok
	if not (_live or in_beam):
		_heat = 0.0
		_heat_at = 0.0
		_rim_at = 0.0
		_hide.set_shader_parameter(&"ember", 0.0)
		_hide.set_shader_parameter(&"moon", 0.0)
		_hide.set_shader_parameter(&"lamp_light", Vector3.ZERO)
		if host != null:
			host._seen_in_beam = false
			host._set_eye_glint(false)


static func _load_step(id: StringName) -> AudioStream:
	var clip := "mon_%s_step" % id
	match id:
		&"crawler", &"hunter":
			clip = "monster_crawler_scrape"
		&"shadow", &"watcher":
			clip = "monster_shadow_click"
		&"sharpshooter":
			clip = "mon_sniper_step"
		&"destroyer", &"boss":
			clip = "mon_brute_step"
	var path := "res://assets/audio/sfx/%s.ogg" % clip
	return ResourceLoader.load(path, "AudioStream") as AudioStream if ResourceLoader.exists(path, "AudioStream") else null


func _stride_sound(previous: float, step: float) -> void:
	if _step_clip == null or _moving < 0.48 or previous == _gait_phase:
		_stance_index = -1
		return
	# |sin(step)| peaks once per half cycle. Gate on entry into the loaded
	# side, rather than a free-running footstep timer.
	var stance := posmod(floori((step + PI * 0.5) / PI), 2)
	if _stance_index == stance:
		return
	var first := _stance_index < 0
	_stance_index = stance
	var now := Time.get_ticks_msec()
	if first or now - _last_step_ms < 450 or not GameManager.is_playing() or not AudioManager.is_unlocked() or not AudioManager.has_voice_room(2):
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or _root.global_position.distance_squared_to(camera.global_position) > 484.0:
		return
	var foot := _legs[stance] if _legs.size() >= 2 else _root
	var source := foot.global_transform * (Vector3.DOWN * _leg_len) if foot != _root else foot.global_position
	if _step_owner == null:
		_step_owner = AudioStreamPlayer3D.new()
		_step_owner.name = "StanceFoley"
		_step_owner.bus = &"Environment"
		_step_owner.max_distance = 22.0
		_step_owner.unit_size = 4.0
		_step_owner.volume_db = -16.0
		_root.add_child(_step_owner)
		EventBus.game_state_changed.connect(_on_foley_state)
	if not AudioManager.admit_clip(_step_clip, _step_owner):
		return
	_step_owner.global_position = source
	_step_owner.stream = _step_clip
	_step_owner.play()
	_last_step_ms = now


func _on_foley_state(_state: int) -> void:
	if is_instance_valid(_step_owner) and not GameManager.is_playing():
		_step_owner.stop()


static func _pose_limb(pivot: Node3D, batch: MultiMesh, index: int, angle: float, length: float) -> void:
	if is_equal_approx(pivot.rotation.x, angle):
		return
	pivot.rotation.x = angle
	batch.set_instance_transform(index, pivot.transform.translated_local(Vector3.DOWN * length * 0.5))


func flinch(from: Vector3 = Vector3.ZERO) -> void:
	if not is_instance_valid(_root) or not _root.is_inside_tree() or not from.is_finite():
		return
	_flinch_t = 0.0
	var away := _root.global_position - from
	away.y = 0.0
	_flinch_dir = (_root.global_transform.basis.inverse() * away).normalized() if (_root != null and from != Vector3.ZERO and away.length_squared() > 0.0001) else Vector3.BACK
	if _hide != null:
		var host := get_parent() as BaseMonster
		var mark := _root.global_position + Vector3.UP * (_stand_y + 0.42) - away.normalized() * 0.16
		if host != null and host._shot_point.is_finite():
			mark = host._shot_point
		_wound = 1.0
		_hide.set_shader_parameter(&"wound_at", _root.to_local(mark))
		_hide.set_shader_parameter(&"wound", _wound)


func _flinch(delta: float) -> float:
	if _flinch_t < 0.0:
		_flinch_push = 0.0
		return 0.0
	_flinch_t += delta
	if _flinch_t < FLINCH_OUT:
		_flinch_k = _flinch_t / FLINCH_OUT
		_flinch_push = FLINCH_PUSH_M * _flinch_k
	elif _flinch_t < FLINCH_OUT + FLINCH_BACK:
		_flinch_k = 1.0 - (_flinch_t - FLINCH_OUT) / FLINCH_BACK
		_flinch_push = FLINCH_PUSH_M * _flinch_k
	else:
		_flinch_t = -1.0
		_flinch_k = 0.0
		_flinch_push = 0.0
	return _flinch_k * _flinch_dir.z * 0.44


func _attack(delta: float) -> Vector2:
	if _atk < 0.0:
		return Vector2.ZERO
	_atk += delta
	if _atk < _windup:
		var k: float = _atk / maxf(0.05, _windup)
		# The arm goes BACK while the cue is up (a negative pitch) and swings forward at
		# the hit: the signs were the other way round, so the telegraph reached forward and
		# the strike pulled the arm back, and the pose peaked at the start of the swing.
		k = 1.0 - (1.0 - k) * (1.0 - k)
		return Vector2(-0.55 * k, -1.35 * k)
	if _atk < _windup + STRIKE:
		var k: float = (_atk - _windup) / STRIKE
		return Vector2(lerpf(-0.55, 0.85, k), lerpf(-1.35, 1.05, k))
	if _atk < _windup + STRIKE + RECOVER:
		var k: float = (_atk - _windup - STRIKE) / RECOVER
		return Vector2(lerpf(0.85, 0.0, k), lerpf(1.05, 0.0, k))
	_atk = -1.0
	return Vector2.ZERO


func _lie_down(delta: float) -> void:
	if _fall_t < 0.0:
		_fall_t = 0.0
		_fall_dir = 1.0 if _seed > 0.5 else -1.0
		if _flinch_t >= 0.0 and absf(_flinch_dir.z) > 0.1:
			_fall_dir = signf(_flinch_dir.z)
	_fall_t = minf(_fall_t + delta, COLLAPSE_SEC)
	var k: float = _fall_t / COLLAPSE_SEC
	var ease_k: float = k * k * (3.0 - 2.0 * k)
	var buckle := sin(PI * ease_k)
	# Fold the knees first, then let the shoulders hit and settle.
	for i in _legs.size():
		_pose_limb(_legs[i], _leg_batch, i, -_fall_dir * buckle * 0.82, _leg_len)
	# What was held up falls slack; the rifle comes down along the body instead of standing on the chest.
	var slack := 0.0 if _hide == null else (1.3 if _species == &"sharpshooter" else 0.4) * ease_k
	for i in _arms.size():
		var reach := (0.55 if i % 2 == 0 else 0.85) * buckle
		_pose_limb(_arms[i], _arm_batch, i, _fall_dir * reach - slack, float(_look["arms"][2]))
	_root.rotation.z = -0.24 * buckle * _flinch_dir.x
	_head.rotation.x = -0.52 * buckle
	_root.rotation.x = _fall_dir * (PI * 0.48) * ease_k
	var rest := 0.18
	if _hide != null:
		var box := _near_skin.get_aabb()
		rest = clampf(0.8 * (box.end.z if _fall_dir < 0.0 else -box.position.z), 0.12, 0.34)
	if _legs.size() > 2:
		# A four-legged body goes over on its side; pitched like the others it ended up sitting on its tail.
		_root.rotation.x = 0.0
		_root.rotation.z = _fall_dir * (PI * 0.46) * ease_k
		rest = 0.16
	_root.position.y = lerpf(_feet_y, _feet_y + rest, ease_k) - 0.12 * buckle
	for i in _knee.size():
		_knee[i] = -_reach_side(i) * (0.95 * buckle + 0.18 * ease_k)
	for i in _elbow.size():
		_elbow[i] = 0.7 * buckle
	if _heat > 0.0:
		_heat = minf(_heat, float((_Looks.HIDES.get(_species, {}) as Dictionary).get("ember", 0.0)) * (1.0 - k))
		_hide.set_shader_parameter(&"ember", _heat)
	if _mat.emission_enabled:
		_mat.emission_energy_multiplier = 0.18 * (1.0 - k)


func _sync_alt() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var alt := parent.get_node_or_null("AltMesh") as Node3D
	if alt == null:
		return
	var on: bool = bool(SettingsManager.get_setting("arachnophobia", false))
	_root.visible = not on
	alt.visible = on


# After a slow frame several physics ticks can run back-to-back. A
# completed physics tween alone is not proof of 400 ms of warning.
static func warned(cue_ms: int) -> bool:
	return cue_ms >= 0 and Time.get_ticks_msec() - cue_ms >= MIN_CUE_MS


func _ready() -> void:
	set_physics_process(false)


func _enter_tree() -> void:
	_rig_users += 1


func _exit_tree() -> void:
	if EventBus.game_state_changed.is_connected(_on_foley_state):
		EventBus.game_state_changed.disconnect(_on_foley_state)
	if is_instance_valid(_step_owner):
		_step_owner.stop()
	_step_owner = null
	cancel_strike()
	close_trace()
	_rig_users -= 1
	if _hide != null:
		_wearers[_species] = int(_wearers.get(_species, 1)) - 1
	if _rig_users == 0:
		_meshes.clear()
		_lenses.clear()


func cancel_strike() -> void:
	set_physics_process(false)
	_held_cue = null
	_held_windup = null
	_held_stamp = -1
	_held_impact = Callable()


func hold_strike(cue: Node, impact: Callable) -> bool:
	# A single pending impact per rig. No chained timers: fast catch-up
	# ticks may advance the simulation but cannot advance this clock.
	cancel_strike()
	if not is_inside_tree() or is_queued_for_deletion() or not impact.is_valid():
		return true
	if not is_instance_valid(cue) or not cue.is_inside_tree() or cue.is_queued_for_deletion() or cue.last_cue_msec < 0:
		return true
	if warned(cue.last_cue_msec):
		return false
	_held_cue = cue
	_held_stamp = cue.last_cue_msec
	_held_windup = cue._attack_tween
	_held_impact = impact
	set_physics_process(true)
	return true


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_held_cue) or not _held_cue.is_inside_tree() or _held_cue.is_queued_for_deletion() or is_queued_for_deletion():
		cancel_strike()
		return
	# Identity matters even when cancel and re-arm share a millisecond.
	if _held_cue.last_cue_msec != _held_stamp or _held_cue._attack_tween != _held_windup or not _held_impact.is_valid():
		cancel_strike()
		return
	if warned(_held_stamp):
		var impact := _held_impact
		cancel_strike()
		# The attack callback repeats its own range, cover and state checks.
		impact.call()


func shield_eyes(lit: bool, delta: float) -> void:
	_shielding = move_toward(_shielding, 1.0 if lit else 0.0, delta * (5.0 if lit else 2.5))


# A single depth-tested silhouette per ranged actor. The sight is steady;
# the ember flies the rising arc once, during (not after) the real cue.
func open_trace(target: Node3D, duration: float) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree() or not is_inside_tree():
		return
	var ember := _species == &"burner"
	if _trace == null:
		var shaft := CylinderMesh.new()
		shaft.radial_segments = 6
		shaft.rings = 0
		shaft.height = 1.0
		shaft.top_radius = 0.066 if ember else 0.013
		shaft.bottom_radius = 0.007 if ember else 0.013
		_trace = MeshInstance3D.new()
		_trace.name = "EmberTail" if ember else "SightLine"
		_trace.mesh = shaft
		_trace.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tint := StandardMaterial3D.new()
		tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_trace.material_override = tint
		_root.add_child(_trace)
		_trace_ray = PhysicsRayQueryParameters3D.new()
		_trace_ray.collision_mask = 1
	var exclude: Array[RID] = [(get_parent() as CharacterBody3D).get_rid()]
	if target is CollisionObject3D:
		exclude.append((target as CollisionObject3D).get_rid())
	_trace_ray.exclude = exclude
	var reduced := bool(SettingsManager.get_setting("reduce_flash", false))
	var mat := _trace.material_override as StandardMaterial3D
	mat.albedo_color = Color("#b37043") if reduced else Color("#ffae4d")
	if not ember:
		mat.albedo_color = Color("#b54932") if reduced else Color("#f54b30")
	_aim_point = target.global_position
	_trace_target = target
	_trace_elapsed = 0.0
	_trace_start_ms = Time.get_ticks_msec()
	_trace_period = maxf(0.4, duration)
	_trace.show()
	_aim(0.0)


func on_mark(target: Node3D, radius: float) -> bool:
	return is_instance_valid(target) and target == _trace_target and target.is_inside_tree() and target.global_position.distance_squared_to(_aim_point) <= radius * radius

func close_trace() -> void:
	_trace_target = null
	if is_instance_valid(_trace):
		_trace.hide()


func _aim(delta: float) -> void:
	_trace_elapsed += delta
	var shown := minf(_trace_elapsed, (Time.get_ticks_msec() - _trace_start_ms) * 0.001)
	if not is_instance_valid(_trace_target) or not _trace_target.is_inside_tree() or _trace_target.is_queued_for_deletion():
		close_trace()
		return
	var start := _head.global_position
	# Freeze the endpoint before impact so a lateral dodge beats the tell.
	if shown < _trace_period * 0.42 and _species == &"sharpshooter":
		_aim_point = _trace_target.global_position
	shown = minf(shown, _trace_period)
	var end := _aim_point + Vector3.UP * 0.15
	_trace_ray.from = start
	_trace_ray.to = end
	var hit := _root.get_world_3d().direct_space_state.intersect_ray(_trace_ray)
	if not hit.is_empty():
		end = hit.position
	if _species == &"burner":
		var t := lerpf(0.07, 1.0, shown / _trace_period)
		var tail := maxf(t - 0.15, 0.0)
		var tip := start.lerp(end, t) + Vector3.UP * (0.36 * sin(PI * t))
		start = start.lerp(end, tail) + Vector3.UP * (0.36 * sin(PI * tail))
		end = tip
	var line := end - start
	if line.length_squared() < 0.0001:
		close_trace()
		return
	var axis := Basis(Quaternion(Vector3.UP, line.normalized()))
	axis.y *= line.length()
	_trace.global_transform = Transform3D(axis, (start + end) * 0.5)


# Apply once at impact, never on winding up. The normal prop hook owns
# sound, sleep and physics; nothing persists after a district is unloaded.
func tremor(radius: float, strength: float) -> void:
	if not is_inside_tree():
		return
	var scene := get_tree().current_scene
	var camera := get_viewport().get_camera_3d()
	var shake := scene.get_node_or_null("ScreenShake") if scene != null else null
	var source := _root.global_position
	if shake != null and camera != null and shake.has_method(&"add_trauma"):
		var distance := camera.global_position.distance_to(source)
		if distance < radius * 2.0:
			if shake.has_method(&"setup"):
				shake.setup(camera)
			shake.add_trauma(strength * (1.0 - distance / (radius * 2.0)))
	var ray := PhysicsRayQueryParameters3D.new()
	ray.from = source + Vector3.UP * 0.38
	ray.collision_mask = 1
	for node in get_tree().get_nodes_in_group(&"physics_props"):
		var prop := node as RigidBody3D
		if prop == null or prop.is_queued_for_deletion() or prop.get_world_3d() != _root.get_world_3d() or not prop.has_method(&"strike"):
			continue
		var offset := prop.global_position - source
		var distance := offset.length()
		if distance >= radius:
			continue
		ray.to = prop.global_position
		ray.exclude = [prop.get_rid(), (get_parent() as CharacterBody3D).get_rid()]
		if not _root.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var impulse := Vector3(offset.x, 0.0, offset.z).normalized() + Vector3.UP * 0.28
		prop.strike(impulse * (strength * 72.0 * (1.0 - distance / radius)), prop.global_position - Vector3.UP * 0.12)
