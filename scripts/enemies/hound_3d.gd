class_name HoundMonster
extends "res://scripts/enemies/base_monster.gd"

## GDD §6.2 Hound: fast swarm chaser, short light-stun; calls allies when it first spots the player (base_monster.gd PACK_CALLERS).

var _pack_refresh := 0.0
var _flank := Vector3.ZERO

func _init() -> void:
	monster_id = &"hound"

func _ready() -> void:
	super._ready()
	stun_duration = 1.0
	flee_duration = 0.0
	vision_range = 14.0
	vision_angle = 120.0
	add_to_group("hounds")
	_set_cues({
		&"attack": {"file": "mon_hound_attack", "db": -4.0},
		&"hit": {"file": "mon_hound_hit", "db": -6.0},
		&"death": {"file": "mon_hound_death", "db": -2.0},
		&"step": {"file": "mon_hound_step", "db": -12.0},
	})

func _handle_light_reaction(_delta: float) -> void:
	if not _is_in_flashlight:
		return
	if ai_state == State.STUN or ai_state == State.DEAD:
		return
	stun(stun_duration)


func _state_chase(delta: float) -> void:
	_pack_refresh -= delta
	if _pack_refresh <= 0.0:
		_pack_refresh = 0.36
		_flank = _pack_lane()
	super._state_chase(delta)


# All pursuers use the same lateral axis and stable group order. Two
# split to either side, three leave the middle runner on direct pursuit.
func _pack_lane() -> Vector3:
	if not is_instance_valid(player_ref) or not player_ref.is_inside_tree():
		return Vector3.ZERO
	var rank := 0
	var count := 0
	for node in get_tree().get_nodes_in_group(&"hounds"):
		var peer := node as BaseMonster
		if peer == null or peer.get_world_3d() != get_world_3d() or peer.ai_state != State.CHASE or peer.player_ref != player_ref or peer.is_queued_for_deletion():
			continue
		if peer == self:
			rank = count
		count += 1
	if count < 2:
		return Vector3.ZERO
	var lateral := player_ref.global_basis.x
	lateral.y = 0.0
	var lane := lateral.normalized() * lerpf(-2.25, 2.25, float(rank) / float(count - 1))
	if lane.is_zero_approx():
		return Vector3.ZERO
	var goal := player_ref.global_position + lane
	_sync_contact_exclusions()
	_contact_ray.from = player_ref.global_position
	_contact_ray.to = goal
	if not get_world_3d().direct_space_state.intersect_ray(_contact_ray).is_empty():
		return Vector3.ZERO
	return lane


func _set_nav_target(pos: Vector3) -> void:
	if ai_state == State.CHASE and not _flank.is_zero_approx():
		# Close the jaws before melee range, never orbit the side target.
		var weight := smoothstep(attack_range + 0.75, attack_range + 4.0, pos.distance_to(global_position))
		pos += _flank * weight
	super._set_nav_target(pos)


func _deal_damage() -> void:
	if _rig.hold_strike(_telegraph, _deal_damage):
		return
	super._deal_damage()
