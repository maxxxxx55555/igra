class_name BruteMonster
extends "res://scripts/enemies/base_monster.gd"

## GDD §6.2 Brute: WINDUP (telegraphed delay) -> SLAM (heavy melee hit) ->
## a committed lunge and recovery. Flashlight exposure does not damage it.

const WINDUP_TIME: float = 0.14
const SLAM_MULT: float = 1.4
const CHARGE_SPEED: float = 6.0

func _init() -> void:
	monster_id = &"brute"

func _ready() -> void:
	super._ready()
	stun_duration = 1.5
	flee_duration = 0.0
	light_damage_per_sec = 0.0
	vision_range = 6.0
	vision_angle = 180.0
	add_to_group("brutes")
	_set_cues({
		&"attack": {"file": "mon_brute_attack", "db": -4.0},
		&"hit": {"file": "mon_brute_hit", "db": -6.0},
		&"death": {"file": "mon_brute_death", "db": -2.0},
		&"step": {"file": "mon_brute_step", "db": -12.0},
	})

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
		_warn_lunge(CHARGE_SPEED, SLAM_MULT, WINDUP_TIME)
		return
	_move_to(chase_speed)
