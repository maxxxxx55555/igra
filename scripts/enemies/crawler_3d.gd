class_name CrawlerMonster
extends "res://scripts/enemies/base_monster.gd"

const LEAP_SPEED: float = 8.0
const LEAP_WINDUP: float = 0.10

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

func _handle_light_reaction(_delta: float) -> void:
	if _is_in_flashlight and (ai_state == State.IDLE or ai_state == State.PATROL) and is_instance_valid(player_ref):
		_enter_investigate_at(player_ref.global_position)


func _state_patrol(_delta: float) -> void:
	if is_instance_valid(_nav_agent) and _nav_agent.is_navigation_finished():
		_idle_timer = randf_range(1.0, 3.0)
		_change_state(State.IDLE)
		return
	_move_to(_base_speed)
	_detect_ambient()


func _state_chase(_delta: float) -> void:
	if not is_instance_valid(player_ref) or _player_hiding:
		_change_state(State.PATROL)
		return
	_set_nav_target(player_ref.global_position)
	if attack_timer <= 0.0 and global_position.distance_to(player_ref.global_position) <= attack_range:
		_warn_lunge(LEAP_SPEED, 1.0, LEAP_WINDUP)
		return
	_move_to(chase_speed)


func _state_attack(_delta: float) -> void:
	if not _telegraph.is_pending():
		_change_state(State.CHASE if is_instance_valid(player_ref) and not _player_hiding else State.PATROL)


func _can_see_player() -> bool:
	if _vision_lost_timer > 0.0:
		return false
	return super._can_see_player()
