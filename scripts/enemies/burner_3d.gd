class_name BurnerMonster
extends "res://scripts/enemies/base_monster.gd"

## GDD §6.2 Burner: ranged spit that inflicts BURN (base _deal_damage already
## does instant-at-range damage + _inflict_statuses, no override needed).
## Light exposure triggers panic-flee (no HP drain, unlike shadow_3d.gd).

func _init() -> void:
	monster_id = &"burner"

func _ready() -> void:
	super._ready()
	stun_duration = 0.0
	flee_duration = 3.0
	vision_range = 8.0
	vision_angle = 90.0
	add_to_group("burners")
	_set_cues({
		&"attack": {"file": "mon_burner_attack", "db": -4.0},
		&"hit": {"file": "mon_burner_hit", "db": -6.0},
		&"death": {"file": "mon_burner_death", "db": -2.0},
		&"step": {"file": "mon_burner_step", "db": -12.0},
	})

func _handle_light_reaction(_delta: float) -> void:
	if not _is_in_flashlight:
		return
	if ai_state == State.FLEE or ai_state == State.DEAD:
		return
	_rig.close_trace()
	_rig.flinch(player_ref.global_position if is_instance_valid(player_ref) else Vector3.ZERO)
	_change_state(State.FLEE)
	_flee_timer = flee_duration


func _perform_attack() -> void:
	super._perform_attack()
	if is_instance_valid(_telegraph) and _telegraph.last_cue_msec >= 0:
		_rig.open_trace(player_ref, _telegraph.last_cue_windup)


func _deal_damage() -> void:
	if _rig.hold_strike(_telegraph, _deal_damage):
		return
	_rig.close_trace()
	super._deal_damage()
