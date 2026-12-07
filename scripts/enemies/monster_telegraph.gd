class_name MonsterTelegraph
extends Node
## MonsterTelegraph - a child node of any enemy.
## Plays the warning posture, tint and sound before the committed impact.
## base_monster.gd wires it as _telegraph.warn(_deal_damage); tools/qa_sim/telegraph_audit.py holds every hit to it.

const WARN_DURATION: float = 0.12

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

var _impact: Callable
var _warning_left: float = 0.0
var _tint_left: float = 0.0
var _cue_frame: int = -1
var _active_mat: StandardMaterial3D
var _previous_mat: Material
var _audio: AudioStreamPlayer3D


func _ready() -> void:
	set_physics_process(false)
	_audio = AudioStreamPlayer3D.new()
	_audio.stream = load(warn_sfx_path) as AudioStream
	_audio.bus = &"Combat"
	_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	add_child(_audio)

func warn(attack_callback: Callable, windup: float = WARN_DURATION) -> void:
	if not is_inside_tree() or not attack_callback.is_valid():
		return
	cancel_flash()
	cue(windup)
	_impact = attack_callback
	_warning_left = last_cue_windup
	set_physics_process(true)


func is_pending() -> bool:
	return _impact.is_valid()


func _physics_process(delta: float) -> void:
	if _cue_frame == Engine.get_physics_frames():
		return
	delta = AntiTunnelCollisionGuard.safe_delta(delta)
	_tint_left = maxf(0.0, _tint_left - delta)
	if _tint_left <= 0.0 and _active_mat != null:
		_restore_flash()
	if _warning_left > 0.0:
		_warning_left = maxf(0.0, _warning_left - delta)
		if _warning_left <= 0.00001:
			var attack: Callable = _impact
			_impact = Callable()
			if attack.is_valid():
				attack.call()
	if _tint_left <= 0.0 and not _impact.is_valid():
		set_physics_process(false)


## The sight and the sound of an attack that is about to land, without the attack: the windups of the Crawler, the Hunter and the Brute call it, and warn() is a cue and a callback.
func cue(windup: float = WARN_DURATION) -> void:
	if not is_inside_tree() or get_parent() == null:
		return
	last_cue_msec = Time.get_ticks_msec()
	_cue_frame = Engine.get_physics_frames()
	last_cue_windup = clampf(windup, 0.08, 2.0) if is_finite(windup) else WARN_DURATION
	if _mesh_owner == null or not is_instance_valid(_mesh_owner):
		_mesh_owner = _find_mesh(get_parent())
	_flash()
	_play_warn_sfx()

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
func _flash() -> void:
	if not is_instance_valid(_mesh_owner) or _active_mat != null:
		return
	var mat := _mesh_owner.material_override
	if not (mat is StandardMaterial3D):
		return
	_previous_mat = mat
	if _mesh_owner.has_meta(&"hit_flash_orig"):
		_previous_mat = _mesh_owner.get_meta(&"hit_flash_orig") as Material
		_mesh_owner.remove_meta(&"hit_flash_orig")
	_active_mat = _previous_mat.duplicate() as StandardMaterial3D
	_mesh_owner.material_override = _active_mat
	_active_mat.albedo_color = _active_mat.albedo_color.lerp(flash_color, 0.12)
	_active_mat.emission_enabled = true
	_active_mat.emission = flash_color
	_active_mat.emission_energy_multiplier = 0.055
	_tint_left = last_cue_windup
	set_physics_process(true)

func is_flashing(mesh: MeshInstance3D) -> bool:
	return _active_mat != null and mesh == _mesh_owner and mesh.material_override == _active_mat

func _restore_flash() -> void:
	if is_instance_valid(_mesh_owner) and is_flashing(_mesh_owner):
		_mesh_owner.material_override = _previous_mat
	_active_mat = null
	_previous_mat = null

func cancel_flash() -> void:
	_warning_left = 0.0
	_tint_left = 0.0
	_impact = Callable()
	set_physics_process(false)
	if is_instance_valid(_audio):
		_audio.stop()
	_restore_flash()
	last_cue_msec = -1

func _exit_tree() -> void:
	cancel_flash()

func _play_warn_sfx() -> void:
	if is_instance_valid(_audio) and _audio.stream != null:
		_audio.max_distance = cue_range
		_audio.play()
