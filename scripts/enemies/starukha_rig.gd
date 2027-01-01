extends "res://scripts/enemies/monster_rig.gd"
## The old woman without legs (tools/blender/build_starukha_monster.py) on her own bones. She goes on her hands: a planted hand stays where it was
## put while the body is hauled over it, and the stumps and the hem of the cloak never leave the ground.

const _BODY := "res://assets/models/monsters/starukha.glb"
const _MAPS := "res://assets/textures/pbr/starukha_%s.webp"
# As in the script that sculpted her: eye balls x, y, z, the way they look, radius.
const _EYES: Array[PackedFloat32Array] = [[-0.0305, 0.6147, -0.4652, 0.0, -0.156, -0.988, 0.0132], [0.0305, 0.6147, -0.4652, 0.0, -0.156, -0.988, 0.0132]]
const _SIDES := {&"r": 1.0, &"l": -1.0}
# Share of the cycle a hand bears her, where it comes down, how high it swings. The right one does the work.
const _DUTY := {&"r": 0.50, &"l": 0.42}
const _FRONT := {&"r": -0.76, &"l": -0.68}
const _LIFT := {&"r": 0.17, &"l": 0.11}
const _BEAT := {&"r": 0.0, &"l": 0.42}
const _KNUCKLE := 0.082  # the height of a wrist over a planted hand

# Joints of the bound pose by name, in the space of the feet; all of them stand straight, so a pose is a turn about a point.
static var _joints: Dictionary = {}
static var _order: Array[StringName] = []

var lurking := false
## 0..1 through the warning that ends an ambush: the head comes up and over, in jerks.
var tell := 0.0

var _at: Dictionary = {}
var _lurk := 0.0
var _look_pitch := 0.0
var _hem_yaw := 0.0
var _last_yaw := INF


func _bind_skin(host: Node3D, id: StringName) -> void:
	var key := "sculpt:" + String(id)
	if not _meshes.has(key):
		_meshes[key] = _unpack()
	_near_skin = _meshes[key]
	_far_skin = _near_skin
	_hide = ShaderMaterial.new()
	_hide.shader = _SKIN
	_hide.set_shader_parameter(&"baked", true)
	for map: String in ["albedo", "normal", "orm"]:
		_hide.set_shader_parameter("skin_" + map, load(_MAPS % map))
	_LampGround.shine_on(_hide)
	_finish_hide(id)
	_far_rig = Skeleton3D.new()
	_far_rig.name = "SculptSkeleton"
	var skin := Skin.new()
	for i in _order.size():
		var rest := Transform3D(Basis.IDENTITY, _joints[_order[i]])
		_at[_order[i]] = rest
		_far_rig.add_bone(_order[i])
		_far_rig.set_bone_rest(i, rest)
		skin.add_bind(i, rest.affine_inverse())
	_sync_bones()
	_root.add_child(_far_rig)
	_wearers[id] = int(_wearers.get(id, 0)) + 1
	_wear(host, skin, _hide)
	sync_blackout_now()


## The imported mesh with what the hide shader reads: where a point stood before the bones moved it, and no vertex pigment.
static func _unpack() -> ArrayMesh:
	var scene := (load(_BODY) as PackedScene).instantiate()
	var source := scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var bones := scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_joints.clear()
	_order.clear()
	for i in source.skin.get_bind_count():
		var bone := source.skin.get_bind_bone(i)
		if bone < 0:
			bone = bones.find_bone(source.skin.get_bind_name(i))
		_order.append(StringName(bones.get_bone_name(bone)))
		_joints[_order[i]] = bones.get_bone_global_rest(bone).origin
	var arrays := source.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var rest := PackedFloat32Array()
	for p in points:
		rest.append_array([p.x, p.y, p.z])
	var bare := PackedColorArray()
	bare.resize(points.size())
	bare.fill(Color.WHITE)
	var stiff := PackedVector2Array()
	stiff.resize(points.size())
	arrays[Mesh.ARRAY_CUSTOM0] = rest
	arrays[Mesh.ARRAY_COLOR] = bare
	arrays[Mesh.ARRAY_TEX_UV2] = stiff
	arrays[Mesh.ARRAY_TANGENT] = null  # the shader finds its own frame
	scene.free()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


func eye_lenses() -> Mesh:
	var key := "lenses:" + String(_species)
	if not _meshes.has(key):
		_meshes[key] = _Shapes.lens_mesh(_EYES, Transform3D(Basis.IDENTITY, -_joints[&"head"]))
	return _meshes[key]


func _stance(delta: float, _step: float, strike: Vector2, heading: Vector3) -> void:
	var host := get_parent() as BaseMonster
	if tell > 0.0:
		_atk = -1.0  # the cue that announces her is not a blow
		strike = Vector2.ZERO
	_lurk = move_toward(_lurk, 1.0 if lurking and tell <= 0.0 else 0.0, delta * (1.1 if lurking and tell <= 0.0 else 4.5))
	var dazed := host != null and (host._stagger_left > 0.0 or host.ai_state == BaseMonster.State.STUN)
	_slump = move_toward(_slump, 1.0 if dazed else 0.0, 5.0 * delta)
	if host != null and is_instance_valid(host.player_ref) and host.player_ref.is_inside_tree():
		heading = host.player_ref.global_position - host.global_position
	var coil := clampf(-strike.x / 0.55, 0.0, 1.0)
	var blow := clampf(strike.x / 0.85, 0.0, 1.0)
	var breath := sin(_clock * 1.5 + _seed * TAU)
	var hands := {}
	for side: StringName in _SIDES:
		hands[side] = _hand(side)
	var near: Vector3 = hands[&"r"]
	var far: Vector3 = hands[&"l"]
	# She falls onto the hand that bears her and throws the other shoulder forward.
	var bank := (near.y - far.y) * 0.62
	var twist := clampf((far.z - near.z) * 0.55, -0.34, 0.34) * _moving
	var haul := sin(_gait_phase * 2.0 - 0.6) * _moving
	var pitch := _flinch(delta) - 0.13 * _lurk - 0.30 * _slump + 0.20 * coil - 0.24 * blow + 0.05 * haul + 0.10 * smoothstep(0.0, 0.5, tell)
	_turn(&"pelvis", &"root", Basis.from_euler(Vector3(0.0, -0.5 * twist, -0.4 * bank)))
	_at[&"pelvis"].origin += Vector3(_flinch_dir.x * _flinch_push, 0.016 * absf(haul) - 0.02 * _slump, _flinch_dir.z * _flinch_push - 0.03 * haul)
	_turn(&"spine", &"pelvis", Basis.from_euler(Vector3(0.55 * pitch + 0.008 * breath, 0.7 * twist, 0.5 * bank)))
	_turn(&"chest", &"spine", Basis.from_euler(Vector3(0.45 * pitch + 0.014 * breath, 0.8 * twist - 0.30 * coil + 0.26 * blow, 0.6 * bank + 0.12 * coil)))
	_face(delta, heading, coil)
	# The stumps hitch along under her, one after the other.
	for side: StringName in _SIDES:
		var hitch := sin(_gait_phase + (PI if side == &"r" else 0.0))
		_turn(StringName("stump_" + side), &"root", Basis(Vector3.UP, 0.10 * hitch * _moving))
		_at[StringName("stump_" + side)].origin.z += -0.035 * hitch * _moving
	var yaw := _root.global_rotation.y
	if _last_yaw != INF:
		_hem_yaw = clampf(_hem_yaw - wrapf(yaw - _last_yaw, -PI, PI), -0.55, 0.55) * exp(-3.5 * delta)
	_last_yaw = yaw
	_turn(&"hem", &"root", Basis(Vector3.UP, _hem_yaw - 0.06 * haul))
	_at[&"hem"].origin.z += 0.035 * _moving
	# The right hand goes up over her head and comes down with the nails first.
	var claw := 0.0
	if coil > 0.0 or blow > 0.0:
		near = near.lerp(Vector3(0.30, 0.86, -0.30), smoothstep(0.0, 1.0, coil)).lerp(Vector3(-0.02, 0.36, -0.84), blow)
		claw = 1.15 * coil - 0.55 * blow
	_arm(&"r", near, claw - 0.5 * near.y * _moving * (1.0 - coil))
	_arm(&"l", far, -0.5 * (far.y - _KNUCKLE) * _moving)


## Where a wrist is now: bearing her, it is fixed to the ground and slides back under her; then it reaches for the next hold.
func _hand(side: StringName) -> Vector3:
	var at: Vector3 = _joints[StringName("hand_" + side)]
	at += Vector3(_SIDES[side] * 0.035, 0.0, 0.07) * _lurk
	var u := fposmod(_gait_phase / TAU + float(_BEAT[side]), 1.0)
	var duty: float = _DUTY[side]
	var front: float = _FRONT[side]
	var run := duty * float(_g["s"])
	if u < duty:
		return at.lerp(Vector3(at.x, _KNUCKLE, front + run * u / duty), _moving)
	var k := (u - duty) / (1.0 - duty)
	var go := k * k * (3.0 - 2.0 * k)
	return at.lerp(Vector3(at.x + _SIDES[side] * 0.05 * sin(PI * k), _KNUCKLE + float(_LIFT[side]) * sin(PI * k), front + run * (1.0 - go)), _moving)


## The head hangs while she lies in wait and only creeps after whoever passes. The warning: it comes up and lies over on one shoulder.
func _face(delta: float, heading: Vector3, coil: float) -> void:
	var to := _root.global_basis.inverse() * heading
	var flat := Vector2(to.x, to.z).length()
	var yaw := clampf(atan2(-to.x, -to.z), -0.95, 0.95) if to.is_finite() and flat > 0.05 else 0.0
	var lift := clampf(atan2(0.95, flat), 0.05, 0.60) if flat > 0.05 else 0.0
	_head_yaw = move_toward(_head_yaw, yaw, delta * (0.55 if _lurk > 0.3 else HEAD_RATE))
	_look_pitch = move_toward(_look_pitch, lerpf(lift, -0.42, _lurk), delta * (1.0 if _lurk > 0.3 else 5.0))
	var jerk := tell * 5.0
	var cocked := (floorf(jerk) + smoothstep(0.0, 0.28, fposmod(jerk, 1.0))) / 5.0
	var tic := _snap(2.9, 0.4) * (1.0 - _lurk) * (1.0 - cocked)
	var roll := 0.07 + 0.62 * cocked + 0.16 * tic + 0.10 * coil
	var gaze := Basis.from_euler(Vector3(_look_pitch + 0.06 * tic - 0.35 * _slump, _head_yaw + 0.10 * tic, roll))
	var chest: Transform3D = _at[&"chest"]
	_turn(&"neck", &"chest", chest.basis.inverse() * chest.basis.slerp(gaze, 0.45))
	var neck: Transform3D = _at[&"neck"]
	_turn(&"head", &"neck", neck.basis.inverse() * gaze)


## A child bone turned about its own joint on the bone that carries it.
func _turn(bone: StringName, parent: StringName, by: Basis) -> void:
	var held: Transform3D = _at[parent]
	_at[bone] = Transform3D(held.basis * by, held * ((_joints[bone] as Vector3) - (_joints[parent] as Vector3)))


## Two bones to a wrist; the elbow keeps the side it was sculpted on.
func _arm(side: StringName, wrist: Vector3, claw: float) -> void:
	var names: Array[StringName] = [StringName("shoulder_" + side), StringName("elbow_" + side), StringName("hand_" + side)]
	var s0: Vector3 = _joints[names[0]]
	var e0: Vector3 = _joints[names[1]]
	var w0: Vector3 = _joints[names[2]]
	var upper := s0.distance_to(e0)
	var fore := e0.distance_to(w0)
	var chest: Transform3D = _at[&"chest"]
	var from := chest * (s0 - (_joints[&"chest"] as Vector3))
	var to := wrist - from
	var span := clampf(to.length(), absf(upper - fore) + 0.03, upper + fore - 0.004)
	to = to.normalized()
	var out := chest.basis * (e0 - s0).slide((w0 - s0).normalized())
	out = out.slide(to).normalized()
	var along := (upper * upper + span * span - fore * fore) / (2.0 * span)
	var elbow := from + to * along + out * sqrt(maxf(0.0, upper * upper - along * along))
	wrist = from + to * span
	var pole := (e0 - s0).slide((w0 - s0).normalized()).normalized()
	_at[names[0]] = Transform3D(_frame(elbow - from, out) * _frame(e0 - s0, pole).inverse(), from)
	_at[names[1]] = Transform3D(_frame(wrist - elbow, out) * _frame(w0 - e0, pole).inverse(), elbow)
	_at[names[2]] = Transform3D(Basis(Vector3.RIGHT, claw), wrist)


static func _frame(along: Vector3, side: Vector3) -> Basis:
	var y := along.normalized()
	var x := side.slide(y).normalized()
	return Basis(x, y, x.cross(y))


func _sync_bones() -> void:
	if _at.is_empty():
		return
	for i in _order.size():
		_far_rig.set_bone_pose(i, _at[_order[i]])
	# Aim, the weak spot and the eyes follow the pivots of the plain rig.
	_torso.transform = _at[&"chest"]
	_head.transform = _torso.transform.affine_inverse() * (_at[&"head"] as Transform3D)


## She goes down on her face and the arms run out to the sides.
func _lie_down(delta: float) -> void:
	if _fall_t < 0.0:
		_fall_t = 0.0
		_fall_dir = 1.0 if _seed > 0.5 else -1.0
	_fall_t = minf(_fall_t + delta, COLLAPSE_SEC)
	var k := _fall_t / COLLAPSE_SEC
	k = k * k * (3.0 - 2.0 * k)
	_turn(&"pelvis", &"root", Basis(Vector3.BACK, 0.10 * _fall_dir * k))
	_at[&"pelvis"].origin.y -= 0.05 * k
	_turn(&"spine", &"pelvis", Basis.from_euler(Vector3(-0.60 * k, 0.0, 0.14 * _fall_dir * k)))
	_turn(&"chest", &"spine", Basis.from_euler(Vector3(-0.02 * k, 0.12 * _fall_dir * k, 0.10 * _fall_dir * k)))
	_turn(&"neck", &"chest", Basis.from_euler(Vector3(0.78 * k, 0.35 * _fall_dir * k, 0.0)))
	_turn(&"head", &"neck", Basis.from_euler(Vector3(-0.22 * k, 0.55 * _fall_dir * k, 0.30 * _fall_dir * k)))
	for side: StringName in _SIDES:
		var at: Vector3 = _joints[StringName("hand_" + side)]
		_arm(side, at.lerp(Vector3(_SIDES[side] * 0.52, _KNUCKLE, -0.52 if side == &"r" else -0.26), k), 0.0)
