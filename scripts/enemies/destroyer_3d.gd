class_name DestroyerMonster
extends "res://scripts/enemies/base_monster.gd"

const MONSTER_SPEC := preload("res://data/monsters/monster_destroyer.tres")
const LAMP_RANGE: float = 10.0
const LAMP_WINDUP: float = 0.12
const LAMP_RECOVERY: float = 0.22
const LAMP_COOLDOWN: float = 14.0
const LAMP_SCAN_INTERVAL: float = 0.25
const LAMP_NOISE_RADIUS: float = 15.0
const LAMP_IMPACT_SFX := preload("res://assets/audio/sfx/sfx_hit.ogg")

var _lamp: Node3D
var _lamp_cooldown: float = 0.0
var _lamp_scan_left: float = 0.0
var _lamp_return_state: State = State.PATROL

var _combo_step: int = 0
var _combo_timer: float = 0.0

func _init() -> void:
	monster_id = &"destroyer"

func _ready() -> void:
	super._ready()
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
	delta = AntiTunnelCollisionGuard.safe_delta(delta)
	_combo_timer = maxf(0.0, _combo_timer - delta)
	if _combo_timer <= 0.0:
		_combo_step = 0
	_lamp_cooldown = maxf(0.0, _lamp_cooldown - delta)
	_lamp_scan_left -= delta
	super._physics_process(delta)

func _tick_ai(delta: float) -> void:
	if ai_state == State.SHATTER_LAMP:
		if not _telegraph.is_pending():
			var next: State = _lamp_return_state
			if next == State.CHASE and (not is_instance_valid(player_ref) or _player_hiding):
				next = State.PATROL
			_change_state(next)
		return
	if MONSTER_SPEC.can_break_lights and (ai_state == State.PATROL or ai_state == State.CHASE) and _lamp_cooldown <= 0.0 \
			and _lamp_scan_left <= 0.0 and _can_deal_damage():
		_lamp_scan_left = LAMP_SCAN_INTERVAL
		var candidate: Node3D = _nearest_lit_lamp()
		if is_instance_valid(candidate):
			_lamp_return_state = ai_state
			_lamp = candidate
			_change_state(State.SHATTER_LAMP)
			velocity.x = 0.0
			velocity.z = 0.0
			_look_at_smooth(candidate.global_position - global_position)
			_telegraph.warn(_impact_lamp, LAMP_WINDUP)
			return
	super._tick_ai(delta)

func _nearest_lit_lamp() -> Node3D:
	var nearest: Node3D = null
	var reach_squared: float = LAMP_RANGE * LAMP_RANGE
	for node: Node in get_tree().get_nodes_in_group(&"streetlights"):
		var candidate: Node3D = node as Node3D
		if not _can_shatter(candidate):
			continue
		var distance_squared: float = global_position.distance_squared_to(candidate.global_position)
		if distance_squared <= reach_squared and _has_lamp_clearance(candidate):
			nearest = candidate
			reach_squared = distance_squared
	return nearest

func _can_shatter(candidate: Node3D) -> bool:
	if not is_instance_valid(candidate) or candidate.is_queued_for_deletion() \
			or not candidate.is_inside_tree() or not candidate.global_position.is_finite():
		return false
	if not candidate.has_method(&"shatter_lamp") and not candidate.has_method(&"force_lit") \
			and not candidate.has_method(&"set_restoration_preview"):
		return false
	if candidate.has_method(&"is_lit"):
		return bool(candidate.call(&"is_lit"))
	return candidate.has_method(&"is_powered") and bool(candidate.call(&"is_powered"))

func _has_lamp_clearance(target: Node3D) -> bool:
	_strike_ray.from = global_position + Vector3.UP * 0.8
	_strike_ray.to = target.global_position + Vector3.UP * 1.2
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(_strike_ray)
	var collider: Node = hit.get("collider") as Node
	return hit.is_empty() or (is_instance_valid(collider) and (collider == target or target.is_ancestor_of(collider)))

func _impact_lamp() -> void:
	if ai_state != State.SHATTER_LAMP or not _can_deal_damage():
		return
	_begin_recovery(LAMP_RECOVERY)
	_lamp_cooldown = LAMP_COOLDOWN
	var target: Node3D = _lamp
	_lamp = null
	if not _can_shatter(target) or global_position.distance_squared_to(target.global_position) > LAMP_RANGE * LAMP_RANGE \
			or not _has_lamp_clearance(target):
		return
	var at: Vector3 = target.global_position
	var fixture: Node3D = target.get_node_or_null("SpotLight") as Node3D
	var spark_at: Vector3 = fixture.global_position if is_instance_valid(fixture) else at + Vector3.UP
	if target.has_method(&"shatter_lamp"):
		target.call(&"shatter_lamp", global_position)
	elif target.has_method(&"force_lit"):
		target.call(&"force_lit", false)
	else:
		# Current lamps expose the restoration API. It also updates LightGrid.
		if &"force_on" in target:
			target.set(&"force_on", false)
		target.call(&"set_restoration_preview", -1, false)
	EventBus.noise_emitted.emit(Vector2(at.x, at.z), LAMP_NOISE_RADIUS)
	AudioManager.play_sound_3d(LAMP_IMPACT_SFX, spark_at, -5.0)
	if not bool(SettingsManager.get_setting("reduce_flash", false)) \
			and not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		_spawn_vfx(_VFX_HIT, spark_at, (global_position - at).normalized())

func _interrupt_attack() -> void:
	super._interrupt_attack()
	_lamp = null
	_combo_step = 0
	_combo_timer = 0.0

func _state_chase(_delta: float) -> void:
	if not is_instance_valid(player_ref) or _player_hiding:
		_change_state(State.PATROL)
		return
	_set_nav_target(player_ref.global_position)
	var dist := global_position.distance_to(player_ref.global_position)
	if dist <= attack_range and attack_timer <= 0.0:
		_change_state(State.ATTACK)
		return
	_move_to(chase_speed)

func _state_attack(_delta: float) -> void:
	if _telegraph.is_pending():
		return
	if not is_instance_valid(player_ref) or _player_hiding:
		_change_state(State.PATROL)
		return
	var dist := global_position.distance_to(player_ref.global_position)
	if dist > attack_range:
		_change_state(State.CHASE)
		return
	if attack_timer <= 0.0:
		_telegraph.warn(_perform_combo_attack)
		attack_timer = attack_cooldown

func _perform_combo_attack() -> void:
	if ai_state != State.ATTACK:
		return
	_begin_recovery()
	var next_step: int = mini(_combo_step + 1, 3)
	if not is_finite(attack_damage) or attack_damage <= 0.0:
		return
	var dmg: float = clampf(clampf(attack_damage, 0.0, MAX_MELEE_DAMAGE) * (0.7 + float(next_step) * 0.3), 0.0, MAX_MELEE_DAMAGE)
	if _strike_player(dmg, attack_range + 0.5):
		_combo_step = next_step
		_combo_timer = 2.0

func _reset_enemy_runtime() -> void:
	super._reset_enemy_runtime()
	_lamp_cooldown = 0.0
	_lamp_scan_left = 0.0

func take_damage(amount: float, src_pos: Vector3 = Vector3.ZERO, type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BULLET) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	var was_exposed: bool = _combo_step >= 3 and _combo_timer > 0.0
	var previous_hp: float = hp
	super.take_damage(amount, src_pos, type)
	if ai_state != State.DEAD and hp < previous_hp and was_exposed:
		stun(stun_duration)
