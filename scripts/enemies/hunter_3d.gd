class_name HunterMonster
extends "res://scripts/enemies/base_monster.gd"

const CHARGE_SPEED: float = 8.0
const CHARGE_WINDUP: float = 1.0
const RAGE_SPEED_MULT: float = 1.3

var _charge_dir := Vector3.ZERO
var _run_left := 0.0
var _charging: bool = false
var _charge_windup: float = 0.0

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
	_set_cues({
		&"roar": {"file": "mon_hunter_roar", "db": -3.0},
		&"growl": {"file": "mon_hunter_roar", "db": -10.0},
		&"death": {"file": "mon_hunter_roar", "db": -6.0, "span": Vector2(0.39, 0.88)},
	})

func _tick_ai(delta: float) -> void:
	if _charging:
		if ai_state != State.CHASE or _telegraph.last_cue_msec < 0 or not _can_strike():
			_telegraph.cancel_flash()
			_finish_charge(false)
			return
		_tick_charge(delta)
		return
	super._tick_ai(delta)

func _handle_light_reaction(delta: float) -> void:
	_press_beam(delta)


func _state_chase(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	_set_nav_target(player_ref.global_position)
	var dist := global_position.distance_to(player_ref.global_position)
	if dist <= 5.5 and attack_timer <= 0.0 and _can_strike():
		_charge_dir = (player_ref.global_position - global_position).slide(Vector3.UP).normalized()
		velocity = Vector3.ZERO
		_run_left = 0.95
		_charge_windup = CHARGE_WINDUP
		_charging = true
		play_cue(&"roar", 1.0)
		_telegraph.cue(CHARGE_WINDUP)
		return
	var spd: float = chase_speed
	if _slow_active:
		spd *= lerpf(0.5, 0.72, _beam_pressure)
	if _status_node:
		spd *= _status_node.speed_multiplier()
	if _rage_active:
		spd *= RAGE_SPEED_MULT
	_move_to(spd)

func _tick_charge(delta: float) -> void:
	if _charge_windup > 0.0:
		_look_at_smooth(_charge_dir)
		if _charge_windup <= delta and not _Rig.warned(_telegraph.last_cue_msec):
			return
		_charge_windup -= delta
		return
	var offset := player_ref.global_position - global_position
	if offset.length() <= attack_range and offset.dot(_charge_dir) >= 0.0 and absf(offset.cross(_charge_dir).y) < 0.85:
		player_ref.take_damage(attack_damage, global_position)
		_inflict_statuses(player_ref)
		EventBus.enemy_attack.emit(attack_damage)
		_finish_charge(true)
		return
	_run_left -= delta
	if _run_left <= 0.0 or is_on_wall():
		_finish_charge(false)
		return
	var pace := minf(CHARGE_SPEED, 2.0 + (0.95 - _run_left) * 20.0)
	velocity = _charge_dir * pace
	velocity.y = get_gravity().y * delta

func _finish_charge(connected: bool) -> void:
	_charging = false
	velocity = Vector3.ZERO
	attack_timer = attack_cooldown
	if ai_state not in INTERRUPT_STATES:
		_stagger_left = maxf(_stagger_left, 0.32 if connected else 1.05)
