extends Node
## MonsterTelegraph - a child node of any enemy.
## Call telegraph.warn(callback): a flash and a sound 0.4 s before the hit.
## base_monster.gd wires it as _telegraph.warn(_deal_damage); tools/qa_sim/telegraph_audit.py holds every hit to it.

# Leave a physics frame of headroom: the tween is credited its first
# step even when the cue starts at the end of that frame.
const WARN_DURATION: float = 0.46
const BLIND_SIDE_SEC := 0.65
const RANGED_SEC := 0.58

## The ember of the style guide (danger only), not a neon red.
@export var flash_color: Color = Color("#b4452f")
@export var warn_sfx_path: String = "res://assets/audio/sfx/sfx_enemy_warn.ogg"
## How far the warning sound carries: a sniper's shot is announced from its own range, not from 12 m.
@export var cue_range: float = 12.0
## When the last cue began (Time.get_ticks_msec), so a check can tell the cue from the hit that follows it.
var last_cue_msec: int = -1
## How long the windup that cue opened lasts (s): the body winds up for as long (monster_rig.gd), so the arm comes down when the hit lands (v10 N033: the Hunter and the Brute hit 1.0 s after the cue, the arm was back at rest at 0.8 s).
var last_cue_windup: float = WARN_DURATION

## GAME_AUDIT/arena design audit P8: _mesh_owner used to be resolved once in
## _ready() by scanning only direct children - too early (base_monster.gd
## adds this node before _build_visual() creates any mesh) and too shallow
## (base monsters nest it at VisualRoot/BodyMesh, not a direct child), so
## _mesh_owner stayed null forever and the warning was invisible. Resolved
## lazily at warn() time instead, once visuals are guaranteed to exist.
var _mesh_owner: MeshInstance3D = null

var _attack_tween: Tween
var _active_mat: Material
var _previous_mat: Material

func warn(attack_callback: Callable) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not attack_callback.is_valid():
		return
	cancel_flash()
	var delay := RANGED_SEC if cue_range > 12.0 else WARN_DURATION
	# Off-camera and unseen attackers give the player another quarter second to turn or duck.
	if _unseen():
		delay = maxf(delay, BLIND_SIDE_SEC)
	cue(delay)
	_attack_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_attack_tween.tween_interval(delay)
	_attack_tween.tween_callback(attack_callback)

## The sight and the sound of an attack that is about to land, without the attack: the windups of the Crawler, the Hunter and the Brute call it, and warn() is a cue and a callback.
## A strike the player cannot see also gets a short tap in the hand and a faint mark at the edge of the screen, so it survives a
## loud mix or a muted phone. `strike` is false for a monster that has only noticed the player.
func cue(windup: float = WARN_DURATION, strike: bool = true) -> void:
	if not is_inside_tree() or get_parent() == null:
		return
	if strike and _unseen():
		if is_instance_valid(GameManager.player) and GameManager.player.has_method(&"_pulse"):
			GameManager.player.call(&"_pulse", 22)
		EventBus.ambush_warned.emit((get_parent() as Node3D).global_position, windup)
	last_cue_msec = Time.get_ticks_msec()
	last_cue_windup = windup
	if _mesh_owner == null or not is_instance_valid(_mesh_owner):
		_mesh_owner = get_parent().get_node_or_null("VisualRoot/Torso/BodyMesh") as MeshInstance3D
		if _mesh_owner == null:
			_mesh_owner = _find_mesh(get_parent())
	_flash()
	_play_warn_sfx()

## Behind the camera, invisible, behind a wall or in a dark that shows nothing of it.
func _unseen() -> bool:
	var host := get_parent() as Node3D
	var cam := get_viewport().get_camera_3d()
	if host == null or cam == null:
		return false
	return not host.is_visible_in_tree() or not cam.is_position_in_frustum(host.global_position + Vector3.UP) \
		or (host.has_method(&"is_perceptible") and not host.call(&"is_perceptible"))

func _find_mesh(n: Node) -> MeshInstance3D:
	for child in n.get_children():
		if child is MeshInstance3D:
			return child
		var found := _find_mesh(child)
		if found:
			return found
	return null

## Was tweening MeshInstance3D.modulate - a CanvasItem (2D) property that
## doesn't exist on a 3D mesh, so the tween silently did nothing. One
## steady, non-strobing highlight on the mesh's own material for the full
## warning window instead of the old 4-segment flash (also GAMEFEEL_SPEC's
## reduce_flash intent: a shape/material cue, not a strobe).
var _flash_tween: Tween

func _flash() -> void:
	if _mesh_owner == null or (_flash_tween != null and _flash_tween.is_running()):
		return
	var mat := _mesh_owner.material_override
	var skin := mat as ShaderMaterial
	if skin != null:
		# A sculpted hide flushes in its own shader: pigment only, so an unlit body in a blackout still shows nothing.
		skin.set_shader_parameter(&"warn", 0.0)
		_active_mat = skin
		_previous_mat = skin
		_flash_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		var level := 0.45 if bool(SettingsManager.get_setting("reduce_flash", false)) else 1.0
		_flash_tween.tween_property(skin, "shader_parameter/warn", level, 0.12)
		_flash_tween.tween_interval(maxf(0.01, maxf(WARN_DURATION, last_cue_windup) - 0.12))
		_flash_tween.tween_callback(_restore_flash)
		return
	if not (mat is StandardMaterial3D):
		return
	_previous_mat = mat
	if _mesh_owner.has_meta(&"hit_flash_orig"):
		_previous_mat = _mesh_owner.get_meta(&"hit_flash_orig") as Material
		_mesh_owner.remove_meta(&"hit_flash_orig")
	var hot := _previous_mat.duplicate() as StandardMaterial3D
	_active_mat = hot
	_mesh_owner.material_override = hot
	# Sunless streets stay black. Only a surface already catching light
	# takes on the hot pigment, with no emissive flash or flashing loop.
	hot.emission_enabled = false
	var calm := bool(SettingsManager.get_setting("reduce_flash", false))
	hot.albedo_color = hot.albedo_color.lerp(flash_color, 0.17 if calm else 0.42)
	hot.roughness = 0.67
	_flash_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_flash_tween.tween_interval(maxf(WARN_DURATION, last_cue_windup))
	_flash_tween.tween_callback(_restore_flash)

func is_flashing(mesh: MeshInstance3D) -> bool:
	return _active_mat != null and mesh == _mesh_owner and mesh.material_override == _active_mat

func _restore_flash() -> void:
	if _active_mat is ShaderMaterial:
		(_active_mat as ShaderMaterial).set_shader_parameter(&"warn", 0.0)
	elif is_instance_valid(_mesh_owner) and is_flashing(_mesh_owner):
		_mesh_owner.material_override = _previous_mat
	_active_mat = null
	_previous_mat = null

func cancel_flash() -> void:
	if _attack_tween != null:
		_attack_tween.kill()
	if _flash_tween != null:
		_flash_tween.kill()
	_restore_flash()
	last_cue_msec = -1

func _exit_tree() -> void:
	cancel_flash()

func _play_warn_sfx() -> void:
	var host := get_parent()
	if host == null or not host.is_inside_tree():
		return
	var sfx: AudioStream = load(warn_sfx_path)
	if sfx == null or not AudioManager.admit_warning(host):
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = sfx
	player.bus = &"Combat"
	player.max_distance = cue_range
	# A higher, more carrying call for an attacker beyond melee range.
	player.pitch_scale = 1.14 if cue_range > 12.0 else 0.94
	player.unit_size = 13.0 if cue_range > 12.0 else 8.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	player.add_to_group(&"attack_warnings")
	host.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
