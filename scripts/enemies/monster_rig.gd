extends Node
## Sculpted wet-organic monster rig (Reference #2 "ВРАГИ" dark horror aesthetic).
## Dark charred flesh / tattered wet cloth hide (never pale origami!), smooth rim silhouette,
## subtle recessed glowing eyes, and full animation/hitbox/telegraph/arachnophobia parity.

const _Looks := preload("res://scripts/enemies/monster_looks.gd")
const _Shapes := preload("res://scripts/art/monster_meshes.gd")
const _B10 := preload("res://scripts/art/b10_assets.gd")
const WINDUP: float = 0.4
const MIN_CUE_MS := 400
const STRIKE: float = 0.1
const RECOVER: float = 0.3
const COLLAPSE_SEC: float = 0.75

const _ORGANIC_ALBEDO := "res://assets/textures/pbr/organic_wet_albedo.webp"
const _ORGANIC_NORMAL := "res://assets/textures/pbr/organic_wet_normal.webp"
const _ORGANIC_ROUGH := "res://assets/textures/pbr/organic_wet_rough.webp"

static var _skins: Array[NoiseTexture2D] = []
static var _eye_mesh: CapsuleMesh = null
static var _eye_mat: StandardMaterial3D = null


## Procedural fallback for missing organic albedo and normal textures.
static func _skin(index: int) -> NoiseTexture2D:
	if _skins.is_empty():
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.frequency = 0.032
		noise.fractal_octaves = 4
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.04, 0.045, 0.055))
		ramp.set_color(1, Color(0.15, 0.155, 0.165))
		for as_normal: bool in [false, true]:
			var tex := NoiseTexture2D.new()
			tex.width = 256
			tex.height = 256
			tex.seamless = true
			tex.as_normal_map = as_normal
			tex.bump_strength = 5.5
			tex.color_ramp = null if as_normal else ramp
			tex.noise = noise
			_skins.append(tex)
	return _skins[index]


static func _get_eye_mesh() -> CapsuleMesh:
	if _eye_mesh == null:
		_eye_mesh = CapsuleMesh.new()
		_eye_mesh.radius = 0.028
		_eye_mesh.height = 0.056
		_eye_mesh.radial_segments = 8
		_eye_mesh.rings = 4
	return _eye_mesh


static func _get_eye_mat() -> StandardMaterial3D:
	if _eye_mat == null:
		_eye_mat = StandardMaterial3D.new()
		_eye_mat.albedo_color = Color(0.88, 0.72, 0.38)
		_eye_mat.emission_enabled = true
		_eye_mat.emission = Color(0.83, 0.64, 0.28)
		_eye_mat.emission_energy_multiplier = 0.12
		_eye_mat.roughness = 0.78
	return _eye_mat


const FLINCH_OUT: float = 0.07
const FLINCH_BACK: float = 0.12
const FLINCH_M: float = 0.08
const HEAD_RATE: float = 6.0
const HEAD_CLAMP: float = 0.7

static var _meshes: Dictionary = {}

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
var _far_legs: MultiMeshInstance3D
var _mat: StandardMaterial3D
var _root: Node3D
var _torso: Node3D
var _head: MeshInstance3D
var _eyes: MultiMeshInstance3D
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


static func _hash(v: Vector3) -> float:
	return fposmod(sin(v.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453, 1.0)


static func _mesh(spec: Array, form: Dictionary, head: bool) -> Mesh:
	var key: String = str(spec.slice(0, 4)) + str(form) + str(head)
	if not _meshes.has(key):
		_meshes[key] = _Shapes.build(spec, form, head)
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
	var base_tint: Color = _look.get("tint", Color(0.08, 0.09, 0.10)) as Color
	# Deep wet nocturnal charcoal-flesh / tattered dark cloth (never turns chalky white!)
	_mat.albedo_color = Color(clampf(base_tint.r * 2.2 + 0.06, 0.08, 0.28), clampf(base_tint.g * 2.2 + 0.06, 0.08, 0.28), clampf(base_tint.b * 2.2 + 0.07, 0.08, 0.28))
	_mat.vertex_color_use_as_albedo = true
	_mat.roughness = 0.78
	_mat.metallic = 0.0
	_mat.metallic_specular = 0.14
	_mat.albedo_texture = load(_ORGANIC_ALBEDO) as Texture2D if ResourceLoader.exists(_ORGANIC_ALBEDO) else _skin(0)
	_mat.normal_enabled = true
	_mat.normal_texture = load(_ORGANIC_NORMAL) as Texture2D if ResourceLoader.exists(_ORGANIC_NORMAL) else _skin(1)
	_mat.normal_scale = 0.85
	if ResourceLoader.exists(_ORGANIC_ROUGH):
		_mat.roughness_texture = load(_ORGANIC_ROUGH) as Texture2D
		_mat.roughness = 1.0
	_mat.uv1_triplanar = true
	_mat.uv1_scale = Vector3.ONE * 2.1
	_mat.rim_enabled = true
	_mat.rim = 0.24
	_mat.rim_tint = 0.30
	_mat.emission_enabled = false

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
	_attach_eyes(_head, _look["head"], _look.get("form", {}))
	_legs = _limbs(legs, _root, 0.0, "Leg")
	_arms = _limbs(_look["arms"], _torso, -_hip_y, "Arm")
	_B10.add_creature_shell(_torso, id, _look, _mat, _hip_y)
	if int(SettingsManager.get_setting("graphics_tier", 2)) <= 2 and id != &"boss":
		_build_distant_pose(id)
	if id == &"crawler":
		_alt(monster)


## Mobile-tier background patrols: bind each rigid piece to one pose bone so the
## original animated silhouette and PBR maps share a single draw. The interactive
## rig remains authoritative for proximity, light, reactions and telegraphs.
func _build_distant_pose(id: StringName) -> void:
	var key := "patrol:" + String(id)
	if not _meshes.has(key):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		var body := _torso.get_node("BodyMesh") as MeshInstance3D
		var shell := _torso.get_node_or_null("ModeledShellLOD") as MeshInstance3D
		_append_part(tool, bones, weights, body.mesh, 0, body.transform)
		if shell != null:
			_append_part(tool, bones, weights, shell.mesh, 0, shell.transform)
		_append_part(tool, bones, weights, _head.mesh, 1, Transform3D.IDENTITY)
		for i in _arms.size():
			_append_part(tool, bones, weights, _arm_batch.mesh, 2 + i, Transform3D.IDENTITY)
		for i in _legs.size():
			_append_part(tool, bones, weights, _leg_batch.mesh, 2 + _arms.size() + i, Transform3D.IDENTITY)
		var arrays := tool.commit_to_arrays()
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		var merged := ArrayMesh.new()
		merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_meshes[key] = merged
	_far_legs = _root.get_node_or_null("LegMeshes") as MultiMeshInstance3D
	_far_rig = Skeleton3D.new()
	_far_rig.name = "PatrolLOD"
	_far_rig.visible = false
	_root.add_child(_far_rig)
	var skin := Skin.new()
	for i in 2 + _arms.size() + _legs.size():
		_far_rig.add_bone("Part%d" % i)
		skin.add_bind(i, Transform3D.IDENTITY)
	var pose := MeshInstance3D.new()
	pose.mesh = _meshes[key]
	# The raw arrays overlap at the bind origin. Bound the posed head,
	# shoulders and hips plus a full limb swing, including the gait bob.
	var envelope := pose.mesh.get_aabb().merge(_head.transform * _head.mesh.get_aabb())
	envelope.position += _torso.position
	for arm in _arms:
		envelope = envelope.expand(_torso.position + arm.position)
	for leg in _legs:
		envelope = envelope.expand(leg.position)
	pose.custom_aabb = envelope.grow(maxf(_leg_len, float(_look["arms"][2])) + 0.25)
	pose.material_override = _mat
	pose.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pose.skeleton = NodePath("..")
	pose.skin = skin
	_far_rig.add_child(pose)


static func _append_part(tool: SurfaceTool, bones: PackedInt32Array, weights: PackedFloat32Array, mesh: Mesh, index: int, xf: Transform3D) -> void:
	tool.append_from(mesh, 0, xf)
	var base := bones.size()
	var count: int = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	bones.resize(base + 4 * count)
	weights.resize(base + 4 * count)
	for i in range(base, bones.size(), 4):
		bones[i] = index
		weights[i] = 1.0


func set_patrol_lod(background: bool, distance_sq: float) -> bool:
	if _far_rig == null:
		return false
	var cutoff := 15.0 if _far_rig.visible else 17.0
	var far := background and distance_sq > cutoff * cutoff and _flinch_t < 0.0
	if far == _far_rig.visible:
		return false
	_far_rig.visible = far
	_torso.visible = not far
	if _far_legs != null:
		_far_legs.visible = not far
	return true


func _attach_eyes(head_mi: MeshInstance3D, head_spec: Array, form: Dictionary) -> void:
	if head_mi == null or form.has("faceless"):
		return
	var r: float = float(head_spec[1]) if String(head_spec[0]) == "sph" else float(head_spec[1]) * 0.5
	var z_front: float = -r * 0.88 if String(head_spec[0]) == "sph" else -float(head_spec[3]) * 0.48
	var y_eye: float = r * 0.14
	var offsets: Array[Vector3] = []
	if form.has("eye"):
		offsets.append(Vector3(0.0, y_eye, z_front))
	else:
		offsets.append(Vector3(-r * 0.34, y_eye, z_front))
		offsets.append(Vector3(r * 0.34, y_eye, z_front))
	var eyes := _batch(head_mi, "EyeGlints", _get_eye_mesh(), _get_eye_mat(), offsets.size())
	_eyes = head_mi.get_node("EyeGlints") as MultiMeshInstance3D
	_eyes.hide()
	for idx in offsets.size():
		eyes.set_instance_transform(idx, Transform3D(Basis.IDENTITY, offsets[idx]))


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
		if _eyes != null:
			_eyes.hide()
		_lie_down(delta)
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
	var gait_step: float = speed / maxf(0.25, float(_g["s"])) * TAU
	_gait_phase = fposmod(_gait_phase + delta * gait_step * _moving, TAU)
	# Warp each stride without changing its distance or skipping footfalls.
	var beat := sin(_gait_phase * 2.0)
	var step := _gait_phase + beat * float(_g["hold"]) * 0.65
	step += sin(_gait_phase) * float(_g["jit"])
	var bob: float = sin(step * 2.0) * float(_g["bob"]) * _moving
	var breath: float = sin(_clock * 1.9 + _seed * TAU) * 0.014 * (1.0 - _moving * 0.5)
	_torso.position.y = _hip_y + bob + breath
	_torso.rotation.x = float(_g["pitch"]) * (0.4 + 0.6 * _moving) + strike.x * 0.35 + _flinch(delta)
	_torso.position.x = _flinch_dir.x * _flinch_push
	_torso.position.z = _flinch_dir.z * _flinch_push
	_torso.rotation.z = float(_g["list"]) + sin(_gait_phase) * float(_g["roll"]) * _moving
	var host := get_parent() as BaseMonster
	if _eyes != null:
		# BaseMonster already supplies the separate in-beam reflection.
		var camera := get_viewport().get_camera_3d()
		var facing := false
		if camera != null and host != null and not host._seen_in_beam and _torso.visible:
			facing = -_head.global_basis.z.dot(_head.global_position.direction_to(camera.global_position)) > 0.72
		_eyes.visible = facing
	var recovering := host != null and (host._stagger_left > 0.0 or host.ai_state == BaseMonster.State.STUN)
	_slump = move_toward(_slump, 1.0 if recovering else 0.0, 5.0 * delta)
	_torso.position.y -= _hip_y * 0.16 * _slump
	_torso.rotation.x -= 0.32 * _slump
	if host != null and host.ai_state in BaseMonster.COMBAT_STATES and is_instance_valid(host.player_ref) and host.player_ref.is_inside_tree():
		heading = host.player_ref.global_position - host.global_position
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
	_head.rotation.z = -0.24 * _head_yaw
	_torso.rotation.z -= _flinch_dir.x * _flinch_k * 0.38
	_torso.position.z += 0.09 * coil * coil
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
	if _far_rig != null and _far_rig.visible:
		var torso := _torso.transform
		_far_rig.set_bone_pose(0, torso)
		_far_rig.set_bone_pose(1, torso * _head.transform)
		for i in _arms.size():
			var wrist := _arms[i].transform.translated_local(Vector3.DOWN * float(_look["arms"][2]) * 0.5)
			_far_rig.set_bone_pose(2 + i, torso * wrist)
		for i in _legs.size():
			var ankle := _legs[i].transform.translated_local(Vector3.DOWN * _leg_len * 0.5)
			_far_rig.set_bone_pose(2 + _arms.size() + i, ankle)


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
	for i in _arms.size():
		var reach := (0.55 if i % 2 == 0 else 0.85) * buckle
		_pose_limb(_arms[i], _arm_batch, i, _fall_dir * reach, float(_look["arms"][2]))
	_root.rotation.z = -0.24 * buckle * _flinch_dir.x
	_head.rotation.x = -0.52 * buckle
	_root.rotation.x = _fall_dir * (PI * 0.48) * ease_k
	_root.position.y = lerpf(_feet_y, _feet_y + 0.18, ease_k) - 0.12 * buckle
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


func _exit_tree() -> void:
	cancel_strike()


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
	if _trace != null:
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
