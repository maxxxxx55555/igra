class_name ShadowMonster
extends "res://scripts/enemies/base_monster.gd"

const CHASE_SPEED: float = 4.0
const PATROL_SPEED: float = 1.5
const TELEPORT_RANGE: float = 6.0
const TELEPORT_COOLDOWN: float = 3.0

var _teleport_cooldown: float = 0.0
var _flank_sign := 1.0
var _break_left := 0.0
var _break_side := Vector3.ZERO

## The Shadow kept the base id, so its kill counted for no quest, achievement or bestiary entry.
func _init() -> void:
	monster_id = &"shadow"

func _ready() -> void:
	detect_range = 15.0
	max_hp = 30.0
	super._ready()
	_base_speed = PATROL_SPEED
	attack_damage = 15.0 * SettingsManager.difficulty_scale("monster_damage") * NewGamePlus.get_enemy_damage_multiplier()
	attack_range = 1.5
	attack_cooldown = 1.5
	light_damage_per_sec = 0.0
	vision_range = 0.0
	vision_angle = 0.0
	peripheral_range = 15.0
	peripheral_angle = 180.0
	chase_speed = CHASE_SPEED
	stun_duration = 0.0
	flee_duration = 5.0
	add_to_group("shadow")
	# S9.3: Shadow has no footsteps; teleport is an electric snap.
	_set_cues({&"teleport": {"file": "monster_shadow_click", "db": -4.0}})

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_teleport_cooldown = maxf(0.0, _teleport_cooldown - delta)

func _handle_light_reaction(delta: float) -> void:
	if not _is_in_flashlight:
		return
	if is_instance_valid(player_ref) and player_ref.has_method(&"is_beam_focused") and player_ref.is_beam_focused():
		_teleport_cooldown = TELEPORT_COOLDOWN
		_flee_timer = flee_duration
	hp -= 10.0 * delta

	if hp <= 0.0:
		_die()
		return
	if ai_state not in INTERRUPT_STATES:
		# A short recoil at right angles to the cone before breaking away.
		_rig.flinch(player_ref.global_position if is_instance_valid(player_ref) else Vector3.ZERO)
		_break_left = 0.42
		_break_side = _beam_light.global_basis.x if is_instance_valid(_beam_light) else basis.x
		_break_side.y = 0.0
		if is_inside_tree() and is_instance_valid(player_ref) and player_ref.is_inside_tree() and _break_side.dot(global_position - player_ref.global_position) < 0.0:
			_break_side = -_break_side
		play_cue(&"teleport", 2.0)
		_change_state(State.FLEE)
		_flee_timer = flee_duration

func _change_state(new_state: State) -> void:
	# Show the stalking approach before the first snap flank the player.
	if new_state == State.CHASE and ai_state in SEARCH_STATES:
		_teleport_cooldown = maxf(_teleport_cooldown, 1.4)
	super._change_state(new_state)


func _state_chase(delta: float) -> void:
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	if _teleport_cooldown <= 0.0 and global_position.distance_to(player_ref.global_position) > 4.5 and _can_strike():
		_blink_to_flank()
		_teleport_cooldown = TELEPORT_COOLDOWN
	_set_nav_target(_stalk_target())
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
		_telegraph.cancel_flash()
		_change_state(State.CHASE)
		return
	if attack_timer <= 0.0:
		_perform_attack()
		attack_timer = attack_cooldown

func _state_flee(delta: float) -> void:
	if _flee_timer <= 0.0:
		_flee_timer = 0.0
		if _last_seen.is_finite():
			_enter_investigate_at(_last_seen)
		else:
			_change_state(State.PATROL)
		return
	if not player_ref or not is_instance_valid(player_ref):
		_change_state(State.PATROL)
		return
	var flee_dir := (global_position - player_ref.global_position).normalized()
	if _break_left > 0.0:
		_break_left -= delta
		_set_nav_target(global_position + _break_side * 3.5 + flee_dir)
		_move_to(chase_speed * 1.35, true)
		return
	_set_nav_target(global_position + flee_dir * 15.0)
	_move_to(_base_speed * 2.0)

func _blink_to_flank() -> void:
	if not player_ref or not is_instance_valid(player_ref):
		return
	var side := player_ref.global_basis.x.slide(Vector3.UP).normalized()
	if is_instance_valid(_beam_light):
		side = _beam_light.global_basis.x.slide(Vector3.UP).normalized()
	var flank := player_ref.global_position + side * (3.5 * _flank_sign)
	_flank_sign = -_flank_sign
	if DistrictArchitect11.interior_at(self, flank):
		return
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, flank + Vector3.UP, 1, [get_rid(), player_ref.get_rid()])
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return
	var landing := _teleport_landing(flank)
	if not landing.is_finite() or landing.distance_to(player_ref.global_position) < 3.0:
		return
	global_position = landing
	reset_physics_interpolation()
	attack_timer = maxf(attack_timer, 0.85)
	velocity = Vector3.ZERO
	play_cue(&"teleport", 0.5)

func take_damage(amount: float, _src_pos: Vector3 = Vector3.ZERO, type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BULLET) -> void:
	super.take_damage(amount, _src_pos, type)
	if ai_state != State.DEAD or is_queued_for_deletion():
		return
	# The pool releases a defeated Shadow immediately. Leave only its
	# non-colliding silhouette to fold into the street, owned by this district.
	var silhouette := get_node_or_null("VisualRoot") as Node3D
	var district := get_parent() as Node3D
	if is_instance_valid(district) and is_instance_valid(silhouette) and is_visible_in_tree():
		_set_eye_glint(false)
		silhouette.reparent(district, true)
		var fall := silhouette.create_tween()
		fall.set_parallel(true)
		fall.tween_property(silhouette, "position", silhouette.position + district.global_basis.inverse() * _recoil * 0.08, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		fall.tween_property(silhouette, "scale:y", 0.06, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		fall.chain().tween_callback(silhouette.queue_free)
	queue_free()
