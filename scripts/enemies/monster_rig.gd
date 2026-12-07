extends Node
## Sculpted wet-organic monster rig (Reference #2 "ВРАГИ" dark horror aesthetic).
## Dark charred flesh / tattered wet cloth hide (never pale origami!), smooth rim silhouette,
## subtle recessed glowing eyes, and full animation/hitbox/telegraph/arachnophobia parity.

const _Looks := preload("res://scripts/enemies/monster_looks.gd")
const _Shapes := preload("res://scripts/art/monster_meshes.gd")
const _B10 := preload("res://scripts/art/b10_assets.gd")
const WINDUP: float = 0.12
const STRIKE: float = 0.045
const RECOVER: float = 0.18
const COLLAPSE_SEC: float = 0.75

const _ORGANIC_ALBEDO := "res://assets/textures/pbr/organic_wet_albedo.webp"
const _ORGANIC_NORMAL := "res://assets/textures/pbr/organic_wet_normal.webp"
const _ORGANIC_ROUGH := "res://assets/textures/pbr/organic_wet_rough.webp"

static var _skins: Array[NoiseTexture2D] = []
static var _eye_mesh: SphereMesh = null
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


static func _get_eye_mesh() -> SphereMesh:
	if _eye_mesh == null:
		_eye_mesh = SphereMesh.new()
		_eye_mesh.radius = 0.028
		_eye_mesh.height = 0.052
		_eye_mesh.radial_segments = 8
		_eye_mesh.rings = 4
	return _eye_mesh


static func _get_eye_mat() -> StandardMaterial3D:
	if _eye_mat == null:
		_eye_mat = StandardMaterial3D.new()
		_eye_mat.albedo_color = Color(0.88, 0.72, 0.38)
		_eye_mat.emission_enabled = true
		_eye_mat.emission = Color(0.83, 0.64, 0.28)
		_eye_mat.emission_energy_multiplier = 2.6
		_eye_mat.roughness = 0.78
	return _eye_mat


const FLINCH_OUT: float = 0.045
const FLINCH_BACK: float = 0.18
const FLINCH_M: float = 0.08
const HEAD_RATE: float = 6.0
const HEAD_CLAMP: float = 0.7

static var _meshes: Dictionary = {}

var _look: Dictionary
var _g: Dictionary
var _mat: StandardMaterial3D
var _root: Node3D
var _torso: Node3D
var _head: MeshInstance3D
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
	if id == &"crawler":
		_alt(monster)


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
	for idx in offsets.size():
		var eye := MeshInstance3D.new()
		eye.name = "EyeGlint%d" % idx
		eye.mesh = _get_eye_mesh()
		eye.material_override = _get_eye_mat()
		eye.position = offsets[idx]
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head_mi.add_child(eye)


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
	var length: float = spec[2]
	for i in count:
		var pivot := Node3D.new()
		pivot.name = "%s%d" % [tag, i]
		var z: float = float(spec[5]) * (-1.0 if i < 2 else 1.0) if count == 4 else float(spec[5])
		pivot.position = Vector3((-1.0 if i % 2 == 0 else 1.0) * float(spec[3]), float(spec[4]) + dy, z)
		parent.add_child(pivot)
		var limb := _part("%sMesh" % tag, [tag.to_lower(), spec[1], length, 0.0, -length * 0.5, 0.0], pivot, 0.0, _mat)
		limb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	if dead:
		_lie_down(delta)
		return
	_clock += delta
	if cue_msec < 0:
		_atk = -1.0
		_cue_seen = -1
	elif cue_msec != _cue_seen:
		_cue_seen = cue_msec
		_atk = 0.0
		_windup = maxf(0.05, windup - STRIKE * 0.5)
	var strike: Vector2 = _attack(delta)
	_moving = move_toward(_moving, smoothstep(0.12, 0.6, speed), 6.0 * delta)
	var gait_step: float = speed / maxf(0.25, float(_g["s"])) * TAU
	_gait_phase = fposmod(_gait_phase + delta * gait_step * _moving, TAU)
	var bob: float = sin(_gait_phase * 2.0) * float(_g["bob"]) * _moving
	var breath: float = sin(_clock * 1.9 + _seed * TAU) * 0.014 * (1.0 - _moving * 0.5)
	_torso.position.y = _hip_y + bob + breath
	_torso.rotation.x = float(_g["pitch"]) * (0.4 + 0.6 * _moving) + strike.x * 0.35 + _flinch(delta)
	_torso.position.z = _flinch_push
	_torso.rotation.z = float(_g["list"]) + sin(_gait_phase) * float(_g["roll"]) * _moving
	var head_target: float = clampf(atan2(-heading.x, -heading.z), -HEAD_CLAMP, HEAD_CLAMP) if heading.is_finite() and Vector2(heading.x, heading.z).length_squared() > 0.01 else 0.0
	_head_yaw = move_toward(_head_yaw, head_target, delta * HEAD_RATE)
	if _head != null:
		_head.rotation.y = _head_yaw
		_head.rotation.x = -_torso.rotation.x * 0.5
	var kl: float = float(_g["kl"])
	var ka: float = float(_g["ka"])
	var asym: float = float(_g["asym"])
	var rest: float = float(_g["rest"])
	for i in _legs.size():
		var ph: float = _gait_phase + (PI if (i % 2 == 1) else 0.0) + (PI * 0.5 if i >= 2 else 0.0)
		var sw: float = sin(ph) * kl * 0.42 * _moving * (asym if (i % 2 == 1) else 1.0)
		_legs[i].rotation.x = sw
	for i in _arms.size():
		var ph: float = _gait_phase + (0.0 if (i % 2 == 1) else PI)
		var sw: float = rest + sin(ph) * ka * 0.45 * _moving + strike.y
		_arms[i].rotation.x = sw


func reset_posture() -> void:
	_fall_t = -1.0
	_flinch_t = -1.0
	_flinch_push = 0.0
	_atk = -1.0
	_cue_seen = -1
	_gait_phase = 0.0
	_moving = 0.0
	_head_yaw = 0.0
	_root.rotation.x = 0.0
	_root.position.y = _feet_y
	if _mat.emission_enabled:
		_mat.emission_energy_multiplier = 0.18


func flinch(from: Vector3 = Vector3.ZERO) -> void:
	if not is_instance_valid(_root) or not _root.is_inside_tree() or not from.is_finite():
		return
	_flinch_t = 0.0
	var away: Vector3 = _root.global_position - from if _root != null else Vector3.BACK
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
	return -_flinch_k * 0.35


func _attack(delta: float) -> Vector2:
	if _atk < 0.0:
		return Vector2.ZERO
	_atk += delta
	if _atk < _windup:
		var k: float = _atk / maxf(0.05, _windup)
		# The arm goes BACK while the cue is up (a negative pitch) and swings forward at
		# the hit: the signs were the other way round, so the telegraph reached forward and
		# the strike pulled the arm back, and the pose peaked at the start of the swing.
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
	_fall_t = minf(_fall_t + delta, COLLAPSE_SEC)
	var k: float = _fall_t / COLLAPSE_SEC
	var ease_k: float = k * k * (3.0 - 2.0 * k)
	_root.rotation.x = _fall_dir * (PI * 0.48) * ease_k
	_root.position.y = lerpf(_feet_y, _feet_y + 0.18, ease_k)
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
