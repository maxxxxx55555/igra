class_name HunterMonster
extends "res://scripts/enemies/base_monster.gd"

const CHARGE_SPEED: float = 8.0
const CHARGE_WINDUP: float = 0.14
const RAGE_SPEED_MULT: float = 1.3
const RAGE_DURATION: float = 5.0

var _was_in_light: bool = false

func _init() -> void:
	monster_id = &"hunter"

func _ready() -> void:
	super._ready()
	stun_duration = 0.0
	flee_duration = 0.0
	vision_range = 10.0  # WAVE 6 P1: GDD §6.2, was unset (base_monster.gd defaults)
	vision_angle = 60.0
	add_to_group("hunters")
	# S9.3: roar before charge.
	_set_cues({&"roar": {"file": "mon_hunter_roar", "db": -3.0}})

func _handle_light_reaction(_delta: float) -> void:
	if _is_in_flashlight:
		_was_in_light = true
		_slow_active = true
	else:
		_slow_active = false
		if _was_in_light:
			_was_in_light = false
			_rage_active = true
			_rage_timer = RAGE_DURATION

func _state_attack(_delta: float) -> void:
	if not _telegraph.is_pending():
		_change_state(State.CHASE if is_instance_valid(player_ref) and not _player_hiding else State.PATROL)


func _state_chase(_delta: float) -> void:
	if not is_instance_valid(player_ref) or _player_hiding:
		_change_state(State.PATROL)
		return
	_set_nav_target(player_ref.global_position)
	var dist := global_position.distance_to(player_ref.global_position)
	if dist <= attack_range and attack_timer <= 0.0:
		play_cue(&"roar", 3.0)
		_warn_lunge(CHARGE_SPEED, 1.0, CHARGE_WINDUP)
		return
	var spd: float = chase_speed
	if _slow_active:
		spd *= 0.5
	if _status_node:
		spd *= _status_node.speed_multiplier()
	if _rage_active:
		spd *= RAGE_SPEED_MULT
	_move_to(spd)

func _reset_enemy_runtime() -> void:
	super._reset_enemy_runtime()
	_was_in_light = false
