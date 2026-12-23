class_name WatcherMonster
extends "res://scripts/enemies/base_monster.gd"

const SCREAM_RANGE: float = 15.0
const RAGE_SPEED_MULT: float = 1.25
var _gaze := Vector3.ZERO
var _held_in_beam := false
var _break_left := 0.0

func _init() -> void:
	monster_id = &"watcher"

func _ready() -> void:
	super._ready()
	stun_duration = 2.0
	flee_duration = 0.0
	vision_range = 12.0  # WAVE 6 P1: GDD §6.2, was unset (base_monster.gd default 10.0)
	vision_angle = 90.0
	peripheral_range = 4.0
	peripheral_angle = 45.0
	add_to_group("watchers")
	_telegraph.set("cue_range", SCREAM_RANGE)
	# S9.3: heavy breathing at 5 m, scream is a global cue.
	_set_cues({
		&"chase": {"file": "monster_watcher_breath", "db": -10.0},
		&"scream": {"file": "mon_watcher_scream", "db": -2.0},
		&"death": {"file": "mon_watcher_scream", "db": -6.0, "span": Vector2(0.80, 0.86)},
	})

func _handle_light_reaction(_delta: float) -> void:
	if not _is_in_flashlight:
		_held_in_beam = false
		return
	if _held_in_beam or ai_state in INTERRUPT_STATES:
		return
	# Keep the original two-second light stun; the silhouette turns to
	# face the lens before breaking sideways. No repeated stun per frame.
	_gaze = Vector3.ZERO
	_held_in_beam = true
	_break_left = 0.55
	stun(stun_duration)
	play_cue(&"chase", 4.0)
	_rage_active = true
	_rage_timer = 5.0


func _state_stun(delta: float) -> void:
	super._state_stun(delta)
	if _held_in_beam and is_instance_valid(player_ref):
		_look_at_smooth(player_ref.global_position - global_position)


func _state_chase(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	if _break_left > 0.0:
		_break_left -= delta
		var side := _beam_light.global_basis.x if is_instance_valid(_beam_light) else global_basis.x
		side.y = 0.0
		if side.dot(global_position - player_ref.global_position) < 0.0:
			side = -side
		_set_nav_target(global_position + side.normalized() * 3.0)
		_move_to(chase_speed * RAGE_SPEED_MULT, true)
		return
	_set_nav_target(_stalk_target())
	var dist := global_position.distance_to(player_ref.global_position)
	if dist <= attack_range and attack_timer <= 0.0:
		_change_state(State.ATTACK)
		return
	var spd: float = chase_speed
	if _rage_active:
		spd *= RAGE_SPEED_MULT
	_move_to(spd)

func _change_state(new_state: State) -> void:
	if ai_state == State.ATTACK and new_state != State.ATTACK:
		_gaze = Vector3.ZERO
		_telegraph.cancel_flash()
	super._change_state(new_state)

func _state_attack(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	var dist := global_position.distance_to(player_ref.global_position)
	_look_at_smooth(player_ref.global_position - global_position)
	if dist > attack_range or not _target_clear() or (not _gaze.is_zero_approx() and not _in_gaze()):
		_enter_investigate_at(_last_seen if _last_seen.is_finite() else global_position)
		return
	if attack_timer <= 0.0:
		_gaze = global_position.direction_to(player_ref.global_position)
		play_cue(&"chase", 0.5)
		_telegraph.warn(_release_alarm)
		attack_timer = attack_cooldown

func _in_gaze() -> bool:
	return _gaze.dot(global_position.direction_to(player_ref.global_position)) >= 0.94

func _release_alarm() -> void:
	if _rig.hold_strike(_telegraph, _release_alarm):
		return
	if _can_strike() and _in_gaze() and global_position.distance_to(player_ref.global_position) <= attack_range:
		_scream()
		_deal_damage()
	_gaze = Vector3.ZERO

func _scream() -> void:
	EventBus.noise_emitted.emit(Vector2(global_position.x, global_position.z), SCREAM_RANGE)
	play_cue(&"scream", 3.0)
