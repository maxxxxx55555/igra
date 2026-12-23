class_name CrawlerMonster
extends "res://scripts/enemies/base_monster.gd"

const LEAP_SPEED: float = 8.0
const LEAP_WINDUP: float = 0.65
var _launch := Vector3.ZERO

var _leap_windup: float = 0.0
var _leaping: bool = false
var _sweep := KinematicCollision3D.new()
var _settling := false
var _vision_lost_timer: float = 0.0

func _init() -> void:
	monster_id = &"crawler"

func _ready() -> void:
	super._ready()
	attack_cooldown = 2.0
	vision_angle = 120.0
	peripheral_range = 2.0
	peripheral_angle = 60.0
	chase_speed = LEAP_SPEED * 0.6
	light_flee = false
	vision_range = 6.0  # WAVE 6 P1: GDD §6.2, was unset (base_monster.gd default 10.0)
	add_to_group("crawlers")
	# S9.3: scraping on asphalt, audible at 10 m.
	_set_cues({
		&"chase": {"file": "monster_crawler_scrape", "db": -8.0},
		&"investigate": {"file": "monster_crawler_scrape", "db": -12.0},
	})

func _tick_ai(delta: float) -> void:
	if _leaping and (ai_state != State.CHASE or _telegraph.last_cue_msec < 0 or not _can_strike()):
		_abort_leap()
		return
	if _settling:
		if not is_on_floor():
			velocity.y += get_gravity().y * delta
			return
		_settling = false
		_stagger_left = maxf(_stagger_left, 0.65)
		return
	if ai_state == State.STUN or ai_state == State.DEAD:
		return
	if _leaping:
		_tick_leap(delta)
		return
	match ai_state:
		# no handler here left a crawler's last velocity running for good (toward the world origin once a search ended)
		State.IDLE, State.INVESTIGATE:
			super._tick_ai(delta)
		State.PATROL:
			if _patrol_arrived():
				_idle_timer = randf_range(1.0, 3.0)
				_change_state(State.IDLE)
				velocity = Vector3.ZERO
				return
			_move_to(_base_speed)
			_detect_ambient()

		State.CHASE:
			if not player_ref or not is_instance_valid(player_ref):
				_change_state(State.PATROL)
				return
			set_nav_target(player_ref.global_position)
			var dist := global_position.distance_to(player_ref.global_position)
			if dist <= 3.9 and attack_timer <= 0.0 and _can_strike():
				_launch = (player_ref.global_position - global_position).slide(Vector3.UP).limit_length(3.9)
				_leap_windup = LEAP_WINDUP
				_leaping = true
				velocity = Vector3.ZERO
				_telegraph.cue(LEAP_WINDUP)
				return
			_move_to(chase_speed)

		State.FLEE:
			if _flee_timer > 0.0:
				var flee_dir := Vector3.ZERO
				if player_ref and is_instance_valid(player_ref):
					flee_dir = (global_position - player_ref.global_position).normalized()
				else:
					flee_dir = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
				set_nav_target(global_position + flee_dir * 12.0)
				_move_to(_base_speed * 1.5)

func _tick_leap(delta: float) -> void:
	if _leap_windup > 0.0:
		_look_at_smooth(_launch)
		if _leap_windup <= delta and not _Rig.warned(_telegraph.last_cue_msec):
			return
		_leap_windup -= delta
		if _leap_windup <= 0.0:
			_leaping = true
			_perform_leap()
			_check_sweep(delta)
		return
	# BaseMonster performs the only move_and_slide at the end of each
	# tick. Test the previous step's landing rather than moving twice.
	velocity.y -= 9.8 * delta
	if not is_on_floor():
		_check_sweep(delta)
	else:
		velocity = Vector3.ZERO
		_leaping = false
		attack_timer = attack_cooldown
		if player_ref and is_instance_valid(player_ref):
			var dist := global_position.distance_to(player_ref.global_position)
			if dist <= attack_range and _can_strike():
				player_ref.take_damage(attack_damage, global_position)
				_inflict_statuses(player_ref)
				EventBus.enemy_attack.emit(attack_damage)
			else:
				_stagger_left = 0.82

		_change_state(State.CHASE)

func _perform_leap() -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_leaping = false
		_change_state(State.PATROL)
		return
	velocity = (_launch / 0.49).limit_length(LEAP_SPEED)
	velocity.y = 2.4

func _can_see_player() -> bool:
	if _vision_lost_timer > 0.0:
		return false
	return super._can_see_player()


# LOS is only a centre ray. Sweep the actual capsule before the single
# base move so a projecting jamb, awning or corner can stop the pounce.
func _check_sweep(delta: float) -> void:
	if not test_move(global_transform, velocity * delta, _sweep, safe_margin, false, 4):
		return
	for i in _sweep.get_collision_count():
		if _sweep.get_collider(i) != player_ref and _sweep.get_normal(i).y < cos(floor_max_angle):
			_abort_leap()
			return


func _abort_leap() -> void:
	_leaping = false
	_leap_windup = 0.0
	_telegraph.cancel_flash()
	velocity = Vector3(0.0, minf(velocity.y, 0.0), 0.0)
	attack_timer = attack_cooldown
	_settling = not is_on_floor()
	if not _settling:
		_stagger_left = maxf(_stagger_left, 0.65)
