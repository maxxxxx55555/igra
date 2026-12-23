class_name DestroyerMonster
extends "res://scripts/enemies/base_monster.gd"

var _combo_step: int = 0
var _combo_timer: float = 0.0

func _init() -> void:
	monster_id = &"destroyer"

func _ready() -> void:
	super._ready()
	light_damage_per_sec = 0.0
	stun_duration = 2.0
	flee_duration = 0.0
	vision_range = 5.0  # WAVE 6 P1: GDD §6.2, was unset (base_monster.gd defaults)
	vision_angle = 180.0
	add_to_group("destroyers")
	# S9.3: machinery hum, audible at 12 m.
	_set_cues({
		&"chase": {"file": "monster_destroyer_hum", "db": -6.0},
		&"investigate": {"file": "monster_destroyer_hum", "db": -10.0},
	})


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _combo_timer > 0.0:
		_combo_timer -= delta
	else:
		_combo_step = 0

func _state_chase(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	_set_nav_target(player_ref.global_position)
	var dist := global_position.distance_to(player_ref.global_position)
	if dist <= attack_range and attack_timer <= 0.0:
		_change_state(State.ATTACK)
		return
	_move_to(chase_speed)

func _state_attack(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	var dist := global_position.distance_to(player_ref.global_position)
	if dist > attack_range:
		_change_state(State.CHASE)
		return
	if attack_timer <= 0.0:
		_look_at_smooth(player_ref.global_position - global_position)
		play_cue(&"chase", 0.6)
		_telegraph.warn(_perform_combo_attack)
		attack_timer = attack_cooldown

func _perform_combo_attack() -> void:
	if _rig.hold_strike(_telegraph, _perform_combo_attack):
		return
	if not _can_strike() or global_position.distance_to(player_ref.global_position) > attack_range:
		_combo_step = 0
		_stagger_left = maxf(_stagger_left, 0.95)
		return
	_combo_step = mini(_combo_step + 1, 3)
	_combo_timer = attack_cooldown + 0.5
	_rig.tremor(3.5 + 0.5 * _combo_step, 0.25 + 0.11 * _combo_step)
	var dmg: float = attack_damage * (0.7 + float(_combo_step) * 0.3)
	player_ref.take_damage(dmg, global_position)
	_inflict_statuses(player_ref)
	EventBus.enemy_attack.emit(dmg)
	if _combo_step == 3:
		attack_timer = maxf(attack_timer, 2.2)
		_stagger_left = 1.35
	else:
		_stagger_left = 0.38

func take_damage(amount: float, _src_pos: Vector3 = Vector3.ZERO, type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BULLET) -> void:
	super.take_damage(amount, _src_pos, type)
	if _combo_step >= 3 and _combo_timer > 0.0:
		stun(stun_duration)

	_combo_step = 0
	_combo_timer = 0.0
