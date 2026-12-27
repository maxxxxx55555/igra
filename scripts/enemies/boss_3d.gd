class_name BossMonster
extends "res://scripts/enemies/base_monster.gd"

## S7.3 The Architect: P1 ranged+teleport, P2 invisible in dark + 3 shadows, P3 melee enrage + falling beams.

enum Phase { P1, P2, P3 }

const BALL_DAMAGE: float = 20.0
const BEAM_DAMAGE: float = 40.0  ## GDD.md:192 "балки 40 dmg" (the player-side 12/hit cap still applies)
const MAX_MINIONS: int = 3
const TELEPORT_INTERVAL: float = 6.0
const BEAM_INTERVAL: float = 4.0
## A beam falls the 11 m in 0.8 s, and a ring of ember marks the place it lands for all of that time.
const BEAM_FALL_SPEED: float = 14.0

var phase: Phase = Phase.P1
var _summon_timer: float = 0.0
var _teleport_timer: float = 0.0
var _beam_timer: float = 0.0
var _minions: Array[Node] = []
var _minion_seq: int = 0
var _hazards: Array[Area3D] = []
var _landing_ray := PhysicsRayQueryParameters3D.new()
var _encounter_ended: bool = false
var _music_started: bool = false
var _exposure := 0.0
var _exposed_left := 0.0
var _exposure_cooldown := 0.0
var _phase_rest := 0.0
var _ring_shader: Shader
var _strike_ms := -1
var _occluded_for := 0.0
var _cover_scan := 0.0
const PHASE_BREATH := 0.90
const ARCHITECT_VOICE := "res://assets/audio/sfx/architect_sting.ogg"
const BEAM_KNOCK := "res://assets/audio/sfx/interact/sfx_manhole_knock_metal.ogg"
const _PARTS := preload("res://scripts/art/part_mesh.gd")
const _PBR := preload("res://scripts/world/pbr_sets.gd")
const FLOOR_THUD := "res://assets/audio/sfx/step_clank.ogg"
var _phase_wave: MeshInstance3D
var _wave_tween: Tween
var _accent: AudioStreamPlayer3D
var _land: AudioStreamPlayer3D

# The Architect pins one marked lane, not the player. Even at low FPS the
# mark lasts a full real warning window; stepping out or behind cover wins.
const P2_FRACTION := 0.66
const P3_FRACTION := 0.33
const BRACE_SEC := 4.0
const LANE_WARN_MS := 900
const LANE_HALF := 0.85
var _brace_left := 0.0
var _brace_dir := Vector3.ZERO
var _brace_origin := Vector3.ZERO
var _brace_length := 0.0
var _lane_stamp := -1
var _planted_at := Vector3.INF
var _planted_sec := 0.0
var _brace_plate: MeshInstance3D
var _floor_lane: MeshInstance3D
var _melee_wait: Tween

func _init() -> void:
	monster_id = &"boss"
	add_to_group(&"architect")

func _enter_tree() -> void:
	super._enter_tree()
	EventBus.player_died.connect(_clear_hazards)
	EventBus.game_state_changed.connect(_on_game_state)
	# A fresh run clears the leftovers of the last one but the fight is on again:
	# ending the encounter here retired every boss the moment the game started.
	EventBus.game_started.connect(_clear_hazards)

func _ready() -> void:
	super._ready()
	attack_cooldown = 2.0
	light_flee = false
	# WAVE 6 P1: GDD §6.2 Architect vision=20m, no cone given (same table
	# formatting as Tvar/Rotter, which use 360 - same DEFAULT_CHOICE here).
	vision_range = 20.0
	vision_angle = 360.0
	add_to_group("boss")
	_telegraph.set("cue_range", 24.0)
	for kind: StringName in [&"beam", &"shutter"]:  # built now, not in the middle of the fight
		prop(kind)

func _on_game_state(state: int) -> void:
	# A revive keeps this boss and phase, never a queued hit from before death.
	if not GameManager.is_playing():
		_stop_accents()
	if state == GameManager.GameState.DEAD or state == GameManager.GameState.WIN:
		_clear_hazards()
		_reset_exposure()
		velocity = Vector3.ZERO
		attack_timer = maxf(attack_timer, 1.0)
		_phase_rest = PHASE_BREATH
		_beam_timer = 0.0
		_summon_timer = 0.0
		_occluded_for = 0.0

func _tick_ai(delta: float) -> void:
	# Set pursuit velocity only on frames which actually pursue. This also
	# stops P2 in light and P3 in reach, or a stunned boss without a target.
	velocity.x = 0.0
	velocity.z = 0.0
	if _encounter_ended or not _can_deal_damage() or _player_hiding:
		if _brace_left > 0.0:
			_drop_brace()
		return
	if not is_instance_valid(player_ref) or not player_ref.is_inside_tree() or player_ref.get_meta("inside_well", false):
		if _brace_left > 0.0:
			_drop_brace()
		return
	# The distance rescue in BaseMonster misses the case where both actors
	# are close but stranded on opposite sides of an impassable wall.
	_cover_scan -= delta
	if _cover_scan <= 0.0:
		_cover_scan = 0.25
		_occluded_for = 0.0 if _target_clear() else _occluded_for + _cover_scan
		if _occluded_for >= 2.5:
			_occluded_for = 0.0
			_telegraph.cancel_flash()
			_teleport_near_player()
			_phase_rest = PHASE_BREATH
	# Музыка босса — при первом контакте с игроком, а не при спавне.
	if not _music_started and player_ref != null and is_instance_valid(player_ref):
		_music_started = true
		var md := get_node_or_null("/root/MusicManager")
		if md != null and md.has_method("enter_boss"):
			md.enter_boss()
			_accent = _play_accent(_accent, ARCHITECT_VOICE, global_position, -3.0)
	var ratio: float = hp / max_hp
	# One phase per health band; a hit may never skip the middle encounter.
	if phase == Phase.P1 and ratio <= P2_FRACTION:
		_switch_to_p2()
	elif phase == Phase.P2 and ratio <= P3_FRACTION:
		_switch_to_p3()
	if _phase_rest > 0.0:
		_phase_rest = maxf(0.0, _phase_rest - delta)
		_look_at_smooth(player_ref.global_position - global_position)
		return
	if _tick_brace(delta):
		return
	_look_at_smooth(player_ref.global_position - global_position)
	if _tick_exposure(delta):
		return
	match phase:
		Phase.P1:
			_tick_p1(delta)
		Phase.P2:
			_tick_p2(delta)
		Phase.P3:
			_tick_p3(delta)

func _tick_brace(delta: float) -> bool:
	if _brace_left > 0.0:
		_brace_left = maxf(0.0, _brace_left - delta)
		if _lane_stamp >= 0 and BRACE_SEC - _brace_left >= 0.9 and Time.get_ticks_msec() - _lane_stamp >= LANE_WARN_MS:
			_resolve_lane()
		if _brace_left <= 0.0:
			_drop_brace()
		return true
	if phase == Phase.P1 or hp > max_hp * P2_FRACTION or _phase_rest > 0.0 or not GameManager.is_playing():
		return false
	var at := player_ref.global_position
	var planar := Vector3(at.x, 0.0, at.z)
	if not _planted_at.is_finite() or planar.distance_squared_to(_planted_at) > 0.85 * 0.85:
		_planted_at = planar
		_planted_sec = 0.0
		return false
	_planted_sec += delta
	if _planted_sec < 0.85 or not _hazards.is_empty() or not _target_clear() or not _can_deal_damage():
		return false
	if is_instance_valid(_telegraph._attack_tween) and _telegraph._attack_tween.is_running():
		return false
	var heading := Vector3(at.x - global_position.x, 0.0, at.z - global_position.z)
	if heading.length_squared() < 0.04 or heading.length_squared() > 24.0 * 24.0:
		return false
	_brace_dir = heading.normalized()
	_brace_left = BRACE_SEC
	_brace_origin = global_position
	_brace_length = heading.length() + 1.2
	rotation.y = atan2(-_brace_dir.x, -_brace_dir.z)
	visible = true
	var support := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.15, at + Vector3.DOWN * 4.0, 1, [get_rid(), player_ref.get_rid()] if player_ref is CollisionObject3D else [get_rid()])
	var ground := get_world_3d().direct_space_state.intersect_ray(support)
	var height := (ground.position as Vector3).y if not ground.is_empty() else at.y - 0.85
	var mark := Color("#8c623f") if SettingsManager.get_setting("reduce_flash", false) else Color("#cb8855")
	_floor_lane = _brace_mesh("MarkedFault", Vector3(LANE_HALF * 2.0, 0.025, _brace_length), mark)
	_floor_lane.top_level = true
	_floor_lane.global_rotation = Vector3(0.0, rotation.y, 0.0)
	_floor_lane.global_position = Vector3(_brace_origin.x, height + 0.035, _brace_origin.z) + _brace_dir * (_brace_length * 0.5)
	_brace_plate = MeshInstance3D.new()
	_brace_plate.name = "ArchitectShutter"
	_brace_plate.mesh = prop(&"shutter")
	_brace_plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_brace_plate)
	_brace_plate.position = Vector3(0.0, 1.02, -0.52)
	# The lane and raised shutter are steady shapes, including Reduce Flash.
	_telegraph.warn(_resolve_lane)
	_lane_stamp = _telegraph.last_cue_msec
	return true

static var _props: Dictionary = {}

## What he tears out of the station: a length of concrete beam with its bars showing, and the ribbed steel shutter he holds up.
static func prop(kind: StringName) -> ArrayMesh:
	if _props.has(kind):
		return _props[kind]
	var mesh: ArrayMesh
	var skins: Array[String] = []
	if kind == &"beam":
		skins = ["wet_asphalt", "rusted_metal"]
		var parts: Array = [_PARTS.part(&"box", Vector3(0.62, 1.02, 0.50), Vector3(0.0, -0.20, 0.0), Vector3(3, 10, 5))]
		for lump: Array in [  # size, place, turn: the broken ends
				[0.34, 0.36, 0.44, 0.15, 0.38, -0.03, 24, -18, -21], [0.27, 0.42, 0.30, -0.18, 0.34, 0.08, -15, 33, 14], [0.22, 0.24, 0.24, 0.02, 0.52, 0.12, 41, 12, 37],
				[0.44, 0.30, 0.36, -0.14, -0.70, 0.05, -14, 28, 19], [0.30, 0.34, 0.40, 0.20, -0.62, -0.06, 12, -35, -26], [0.20, 0.20, 0.20, 0.34, -0.05, 0.12, 30, 40, 18],
				[0.18, 0.26, 0.20, -0.33, 0.02, -0.10, -22, 15, 40]]:
			parts.append(_PARTS.part(&"box", Vector3(lump[0], lump[1], lump[2]), Vector3(lump[3], lump[4], lump[5]), Vector3(lump[6], lump[7], lump[8])))
		for bar: Array in [[-0.20, 0.16, 12.0, -9.0], [0.04, -0.17, -19.0, 6.0], [0.22, 0.10, 8.0, -31.0], [0.17, -0.15, -33.0, -14.0], [-0.12, -0.04, 21.0, 27.0]]:
			parts.append(_PARTS.part(&"cyl", Vector3(0.011, 0.62, 0.013), Vector3(bar[0], 0.74, bar[1]), Vector3(bar[2], 0, bar[3]), 1))
		mesh = _PARTS.build(parts)
	else:
		skins = ["rusted_metal", "rusted_metal"]
		var parts: Array = [_PARTS.part(&"box", Vector3(1.38, 1.24, 0.02), Vector3(0.0, 0.0, 0.03), Vector3.ZERO, 1)]
		for i in 8:  # slats with a dark gap between them, one torn loose
			var torn := 7.0 if i == 5 else (-1.5 if i % 3 == 0 else 0.8)
			parts.append(_PARTS.part(&"box", Vector3(1.34, 0.118, 0.035), Vector3(0.0, -0.53 + 0.152 * i, -0.01), Vector3(-14, 0, torn)))
		for side: float in [-0.70, 0.70]:
			parts.append(_PARTS.part(&"box", Vector3(0.09, 1.30, 0.10), Vector3(side, 0.0, 0.0), Vector3(0, 0, side * 2.0)))
		for edge: float in [-0.62, 0.62]:
			parts.append(_PARTS.part(&"box", Vector3(1.48, 0.08, 0.10), Vector3(0.0, edge, -0.01), Vector3(0, 0, edge * 2.0)))
		parts.append(_PARTS.part(&"box", Vector3(1.60, 0.10, 0.05), Vector3(0.0, -0.10, -0.07), Vector3(0, 0, -2.5)))
		for hook: float in [-0.38, 0.38]:
			parts.append(_PARTS.part(&"cyl", Vector3(0.045, 0.14, 0.045), Vector3(hook, -0.10, -0.11), Vector3(90, 0, 0)))
		mesh = _PARTS.build(parts)
	for s in mesh.get_surface_count():
		var skin := _PBR.apply(StandardMaterial3D.new(), skins[s])
		skin.albedo_color = [Color(0.40, 0.41, 0.43), Color(0.30, 0.17, 0.11)][s] if kind == &"beam" else [Color(0.040, 0.046, 0.056), Color(0.006, 0.006, 0.007)][s]
		skin.uv1_scale = Vector3.ONE * (0.8 if kind == &"beam" else 0.9)
		mesh.surface_set_material(s, skin)
	_props[kind] = mesh
	return mesh

func _brace_mesh(label: String, size: Vector3, color: Color) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = color
	box.material = ink
	var part := MeshInstance3D.new()
	part.name = label
	part.mesh = box
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part

func _resolve_lane() -> void:
	# The shared warning opens the mark; its standard callback may arrive
	# early. The floor owns a longer 900 ms minimum on both clocks.
	if _lane_stamp < 0 or Time.get_ticks_msec() - _lane_stamp < LANE_WARN_MS or BRACE_SEC - _brace_left < 0.9:
		return
	var still_warned: bool = _telegraph.last_cue_msec == _lane_stamp
	_lane_stamp = -1
	if is_instance_valid(_floor_lane):
		_floor_lane.queue_free()
		_floor_lane = null
	if not still_warned or not _can_strike() or not player_ref.has_method(&"take_damage"):
		return
	var offset := player_ref.global_position - _brace_origin
	offset.y = 0.0
	var forward := offset.dot(_brace_dir)
	if forward < 0.0 or forward > _brace_length or absf(offset.cross(_brace_dir).y) > LANE_HALF:
		return
	_mark_contact(player_ref)
	player_ref.take_damage(BEAM_DAMAGE, global_position)
	EventBus.enemy_attack.emit(int(BEAM_DAMAGE))

func _drop_brace() -> void:
	for part: MeshInstance3D in [_floor_lane, _brace_plate]:
		if is_instance_valid(part):
			part.queue_free()
	_floor_lane = null
	_brace_plate = null
	_lane_stamp = -1
	_brace_left = 0.0
	_planted_at = Vector3.INF
	_planted_sec = 0.0

func stun(duration: float = 2.0) -> void:
	_drop_brace()
	super.stun(duration)

func _reset_exposure() -> void:
	if _rig != null:
		_rig.shield_eyes(false, 0.4)
	_exposure = 0.0
	_exposed_left = 0.0
	_exposure_cooldown = 0.0

func _tick_exposure(delta: float) -> bool:
	_exposure_cooldown = maxf(0.0, _exposure_cooldown - delta)
	if _exposed_left > 0.0:
		_exposed_left = maxf(0.0, _exposed_left - delta)
		_rig.shield_eyes(_exposed_left > 0.3, delta * 1.5)
		return true
	if _exposure_cooldown > 0.0:
		return false
	_exposure = maxf(0.0, _exposure + (delta if _is_in_light() else -2.0 * delta))
	if _exposure < 1.8:
		return false
	_exposure = 0.0
	_exposure_cooldown = 6.0
	_exposed_left = 1.15
	_rig.shield_eyes(true, 0.2)
	visible = true
	_telegraph.cancel_flash()
	_rig.flinch(player_ref.global_position)
	AtmosphereAudioRig.play_boss_telegraph(global_position)
	return true

func _tick_p1(delta: float) -> void:
	if _phase_rest > 0.0 or ai_state == State.STUN:
		return  # P2/P3 already stop here; P1 didn't, so the GDD's own
		# documented weakness (§6.2 "стробоскоп") never punished P1 at all —
		# the strobe stunned the model but the ranged spam kept firing anyway.
	_teleport_timer -= delta
	if attack_timer > 0.0:
		return
	if _teleport_timer <= 0.0:
		_teleport_timer = TELEPORT_INTERVAL
		_teleport_near_player()
		attack_timer = 0.55
		return
	if player_ref and is_instance_valid(player_ref):
		# GAME_AUDIT P1: fired instantly with zero visual/audio cue, often on
		# the same tick as a teleport-in - reuse the same MonsterTelegraph
		# warn() every other attack in the base class already goes through.
		if is_instance_valid(_telegraph):
			_telegraph.warn(_throw_energy_ball)
			_strike_ms = _telegraph.last_cue_msec
		var cd: float = attack_cooldown
		if _is_in_light():
			cd *= 1.5
		attack_timer = cd
	_change_state(State.ATTACK)

func _tick_p2(delta: float) -> void:
	if _phase_rest > 0.0 or ai_state == State.STUN:
		return
	if not _is_in_light():
		visible = attack_timer > 0.25
		_change_state(State.CHASE)
		if player_ref and is_instance_valid(player_ref):
			set_nav_target(player_ref.global_position)
			_move_to(chase_speed)
			if attack_timer <= 0.0 and global_position.distance_to(player_ref.global_position) <= attack_range:
				attack_timer = attack_cooldown * 0.5
				_telegraph.warn(_perform_melee)
				_strike_ms = _telegraph.last_cue_msec
				visible = true
	else:
		visible = true
		_change_state(State.ATTACK)
		_summon_timer += delta
		if _summon_timer >= 3.0:
			_summon_timer = 0.0
			_summon_minion()

func _tick_p3(delta: float) -> void:
	if _phase_rest > 0.0 or ai_state == State.STUN:
		return
	_beam_timer += delta
	# A falling column and a close swing never start on top of one another.
	var interval := lerpf(2.6, BEAM_INTERVAL, clampf(hp / (P3_FRACTION * max_hp), 0.0, 1.0))
	if _beam_timer >= interval and attack_timer <= 0.0:
		_beam_timer = 0.0
		_spawn_falling_beam()
		attack_timer = 1.15
		return
	if player_ref and is_instance_valid(player_ref):
		var dist := global_position.distance_to(player_ref.global_position)
		if dist > attack_range:
			set_nav_target(player_ref.global_position)
			_move_to(chase_speed * 1.3)
		elif attack_timer <= 0.0:
			attack_timer = attack_cooldown * 0.5  # a swing a second: the rate the old melee set for itself and this phase never read
			_telegraph.warn(_perform_melee)
			_strike_ms = _telegraph.last_cue_msec

func _encounter_scene() -> Node:
	if _encounter_ended or not is_inside_tree() or is_queued_for_deletion():
		return null
	var tree := get_tree()
	if tree == null or tree.current_scene == null or tree.current_scene.is_queued_for_deletion():
		return null
	return tree.current_scene

func _consume_strike(impact: Callable) -> bool:
	# A boss has other, non-attack cues. Only the windup started for
	# this phase may release a hit, and it may release exactly once.
	if _strike_ms < 0 or _phase_rest > 0.0 or not is_instance_valid(_telegraph) or not is_instance_valid(_rig):
		return false
	var windup: Tween = _telegraph._attack_tween
	if windup == null:
		return false
	if _telegraph.last_cue_msec != _strike_ms and (_telegraph.last_cue_msec >= 0 or not windup.is_running()):
		return false
	if not _Rig.warned(_strike_ms) and _rig.hold_strike(_telegraph, impact):
		return false
	_strike_ms = -1
	return true

func _throw_energy_ball() -> void:
	var scripted := _strike_ms < 0
	if not scripted and (phase != Phase.P1 or not _consume_strike(_throw_energy_ball)):
		return
	var scene := _encounter_scene()
	if scene == null or not _can_strike() or not is_instance_valid(_telegraph):
		return
	var charge_ms := -1
	if scripted:
		# A scripted volley has no preceding AI windup. Show the real orb
		# at the muzzle with a fresh cue; it cannot move or hit while charging.
		if has_attack_warning():
			return
		_telegraph.cue(_Rig.WINDUP)
		charge_ms = _telegraph.last_cue_msec
		if charge_ms < 0:
			return
		attack_timer = maxf(attack_timer, _phase_rest + 1.0)
	# Aim from the actual launch height, not a horizontal line above the
	# capsule. Keep this direction fixed after release so sidesteps work.
	var origin := global_position + Vector3.UP * 1.8
	var dir := origin.direction_to(player_ref.global_position + Vector3.UP * 0.15)
	if dir.length_squared() < 0.001:
		return
	var ball := EnergyBall.new(dir, BALL_DAMAGE, charge_ms)
	ball.add_to_group("boss_hazard")
	_hazards.append(ball)
	ball.tree_exiting.connect(_forget_hazard.bind(ball), CONNECT_ONE_SHOT)
	ball.source = self
	scene.add_child(ball)
	ball.global_position = origin

func _teleport_near_player() -> void:
	if not is_instance_valid(player_ref) or not player_ref.is_inside_tree() or _player_hiding:
		return
	if not is_inside_tree() or get_world_3d() == null:
		return
	var from := player_ref.global_position
	var space := get_world_3d().direct_space_state
	var cam := get_viewport().get_camera_3d()
	_sync_contact_exclusions()
	_landing_ray.from = from + Vector3.UP
	_landing_ray.collision_mask = collision_mask
	_landing_ray.exclude = _contact_excluded
	var target := Vector3.INF
	# Sample the whole street, not eight potentially duplicate directions.
	# Keep every landing inside the chase tether to avoid re-jumping.
	var start_angle := randf() * TAU
	for attempt in 12:
		var ang := start_angle + float(attempt) * TAU / 6.0
		var radius := randf_range(6.0, 9.5) if attempt < 6 else 4.5
		var spot := from + Vector3(cos(ang), 0.0, sin(ang)) * radius
		# Prefer a visible arrival. Retain a full-circle fallback in tight streets.
		if attempt < 4 and cam != null and not cam.is_position_in_frustum(spot + Vector3.UP):
			continue
		_landing_ray.to = spot + Vector3.UP
		if not DistrictArchitect11.interior_at(self, spot) and space.intersect_ray(_landing_ray).is_empty():
			target = _teleport_landing(spot)
			if target.is_finite():
				break
	if target == Vector3.INF:
		return
	global_position = target
	reset_physics_interpolation()
	_telegraph.cancel_flash()
	attack_timer = maxf(attack_timer, 0.55)
	velocity = Vector3.ZERO
	AudioManager.play_sound_3d(_HIT_SFX, global_position, -6.0)

func _summon_minion() -> void:
	for i in range(_minions.size() - 1, -1, -1):
		if not is_instance_valid(_minions[i]) or _minions[i].is_queued_for_deletion():
			_minions.remove_at(i)
	if _minions.size() >= MAX_MINIONS:
		return
	_minion_seq += 1
	var mname := "BossMinion%d" % _minion_seq
	if not is_instance_valid(player_ref):
		return
	var pos := Vector3.INF
	var start_angle := randf() * TAU
	for attempt in 6:
		var angle := start_angle + float(attempt) * TAU / 6.0
		var candidate := global_position + Vector3(cos(angle), 0.0, sin(angle)) * 2.8
		if candidate.distance_squared_to(player_ref.global_position) < 3.0 * 3.0 or DistrictArchitect11.interior_at(self, candidate):
			continue
		pos = _teleport_landing(candidate)
		if pos.is_finite():
			break
	if not pos.is_finite():
		return
	var shadow := _spawn_minion_node(mname, pos)
	if shadow == null:
		return
	EventBus.enemy_spawned.emit(shadow)
	if _net_active:
		_spawn_minion_remote.rpc(mname, pos)

@rpc("authority", "reliable")
func _spawn_minion_remote(mname: String, pos: Vector3) -> void:
	if is_multiplayer_authority():
		return
	_spawn_minion_node(mname, pos)

func _spawn_minion_node(mname: String, pos: Vector3) -> Node:
	var shadow_scene := preload("res://scenes/enemies/shadow_3d.tscn")
	var scene := _encounter_scene()
	if scene == null:
		return null
	var shadow := shadow_scene.instantiate()
	shadow.name = mname
	shadow.position = pos
	scene.add_child(shadow)
	_minions.append(shadow)
	return shadow

func _spawn_falling_beam() -> void:
	var scene := _encounter_scene()
	if scene == null or not _can_deal_damage() or _player_hiding or not is_instance_valid(_telegraph):
		return
	if not is_instance_valid(player_ref) or not player_ref.is_inside_tree() or player_ref.is_queued_for_deletion():
		return
	# Streets, kerbs and walkable slabs do not all lie on world y=0.
	var center := player_ref.global_position
	var floor_y := center.y - 0.8
	_sync_contact_exclusions()
	var support := PhysicsRayQueryParameters3D.create(center + Vector3.UP * 0.15, center + Vector3.DOWN * 4.0, 1, _contact_excluded)
	var ground := get_world_3d().direct_space_state.intersect_ray(support)
	if not ground.is_empty():
		floor_y = float((ground.position as Vector3).y)
	# Let the original priority warning own the voice. Relocate this single
	# strike to the marked floor rather than playing two simultaneous cues.
	var prior_path: String = _telegraph.warn_sfx_path
	var children_before := get_child_count()
	_telegraph.warn_sfx_path = BEAM_KNOCK
	_telegraph.cue(0.8)
	_telegraph.warn_sfx_path = prior_path
	for i in range(children_before, get_child_count()):
		var warning := get_child(i) as AudioStreamPlayer3D
		if warning != null and warning.is_in_group(&"attack_warnings"):
			warning.top_level = true
			warning.global_position = Vector3(center.x, floor_y + 0.1, center.z)
	var beam := FallingBeam.new(BEAM_DAMAGE)
	beam.add_to_group("boss_hazard")
	_hazards.append(beam)
	beam.tree_exiting.connect(_forget_hazard.bind(beam), CONNECT_ONE_SHOT)
	beam.source = self
	beam.floor_y = floor_y
	scene.add_child(beam)
	beam.global_position = Vector3(center.x, floor_y + beam._fall_y, center.z)
	var ring := MeshInstance3D.new()
	ring.name = "BeamLandingRing"
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.02
	disc.radial_segments = 32
	disc.rings = 0
	disc.cap_bottom = false
	if _ring_shader == null:
		_ring_shader = Shader.new()
		_ring_shader.code = "shader_type spatial; render_mode unshaded; uniform vec4 ink : source_color; varying vec2 mark; void vertex(){mark=VERTEX.xz;} void fragment(){if(dot(mark,mark)<0.63){discard;} ALBEDO=ink.rgb;}"
	var glow := ShaderMaterial.new()
	glow.shader = _ring_shader
	glow.set_shader_parameter("ink", Color("#a85d44") if SettingsManager.get_setting("reduce_flash", false) else Color("#d88c58"))
	disc.material = glow
	ring.mesh = disc
	scene.add_child(ring)
	ring.global_position = Vector3(center.x, floor_y + 0.025, center.z)
	beam.tree_exited.connect(ring.queue_free)

func _perform_melee() -> void:
	if _strike_ms >= 0 and is_instance_valid(_telegraph) and _telegraph.last_cue_msec == _strike_ms:
		var left := 450 - (Time.get_ticks_msec() - _strike_ms)
		if left > 0:
			if is_instance_valid(_melee_wait):
				_melee_wait.kill()
			_melee_wait = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
			_melee_wait.tween_interval(maxf(0.016, float(left) / 1000.0))
			_melee_wait.tween_callback(_perform_melee)
			return
	if phase == Phase.P1 or not _consume_strike(_perform_melee):
		return
	if _encounter_scene() == null or not _can_strike():
		return
	if global_position.distance_to(player_ref.global_position) > attack_range + 0.5:
		return
	_mark_contact(player_ref)
	player_ref.take_damage(attack_damage, global_position)
	EventBus.enemy_attack.emit(attack_damage)

## v10 N060: in the second phase a blow outside the beam did nothing and said nothing (the damage path returned before the sound); it says so now, at most once in BEAM_HINT_SEC.
const BEAM_HINT_SEC: float = 8.0
var _beam_hint_msec: int = -100000

func _hint_beam() -> void:
	var now: int = Time.get_ticks_msec()
	if now - _beam_hint_msec >= int(BEAM_HINT_SEC * 1000.0):
		_beam_hint_msec = now
		EventBus.toast_requested.emit(LocalizationManager.t("BOSS_HINT_BEAM"), "objective")

func _phase_break(next: Phase) -> void:
	# A single clean downbeat: no P1 projectiles in the blackout, no P2
	# minions obscuring the falling-beam markers. Leave the player a breath.
	_clear_hazards()
	_reset_exposure()
	velocity = Vector3.ZERO
	_occluded_for = 0.0
	if ai_state in [State.ATTACK, State.CHASE]:
		_change_state(State.IDLE)
	phase = next
	_phase_rest = PHASE_BREATH
	visible = true
	_summon_timer = 0.0
	_beam_timer = 0.0
	_teleport_timer = 0.0
	attack_timer = 0.0
	EventBus.boss_phase_changed.emit(int(next) + 1)
	if is_inside_tree():
		_rig.phase_recoil()
		_phase_ripple()
		# P2 stretches the resonant body; P3 cuts in on the metallic attack.
		var span := Vector2(0.14, 1.22) if next == Phase.P2 else Vector2(0.04, 0.76)
		var pitch := 0.78 if next == Phase.P2 else 1.18
		_accent = _play_accent(_accent, ARCHITECT_VOICE, global_position, -4.0, pitch, span)
		if next == Phase.P2:
			_hint_beam()
		else:
			EventBus.toast_requested.emit(LocalizationManager.t("BOSS_APPEARS") + " · III", "danger")


# The shared MusicManager owns phase-track crossfades via boss_phase_changed;
# the boss owns the short foreground accents, including their exact lifetime.
func _play_accent(voice: AudioStreamPlayer3D, path: String, point: Vector3, db: float, pitch := 1.0, span := Vector2.ZERO) -> AudioStreamPlayer3D:
	if not GameManager.is_playing() or not AudioManager.is_unlocked() or AudioManager.is_suspended() or _encounter_ended or is_queued_for_deletion():
		return voice
	var stream := load(path) as AudioStream if ResourceLoader.exists(path, "AudioStream") else null
	if stream == null:
		return voice
	if voice == null:
		voice = AudioStreamPlayer3D.new()
		voice.bus = &"Combat"
		voice.unit_size = 10.0
		voice.max_distance = 30.0
		voice.top_level = true
		add_child(voice)
	# An existing accent may replace itself. Under a full mix the shared
	# arbiter can yield a low-priority transient, never another attack tell.
	if not voice.playing and not AudioManager.has_voice_room() and not AudioManager.admit_warning(voice):
		return voice
	# Adjacent phase boundaries can arrive in one tick. They replace the same
	# authored voice; no additional mixer slot or concurrent onset is needed.
	if (span != Vector2.ZERO and voice.stream == stream) or AudioManager.admit_clip(stream, voice):
		voice.global_position = point
		voice.volume_db = db
		voice.pitch_scale = pitch
		voice.stream = stream
		if span == Vector2.ZERO:
			voice.play()
		else:
			AudioManager.play_foley_slice(voice, span)
	return voice


func _stop_accents() -> void:
	for voice: AudioStreamPlayer3D in [_accent, _land]:
		if is_instance_valid(voice):
			voice.stop()
	if is_inside_tree():
		for child in get_children():
			if child is AudioStreamPlayer3D and child.is_in_group(&"attack_warnings"):
				child.stop()
				child.queue_free()


func _phase_ripple() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.87
	ring.outer_radius = 1.0
	ring.rings = 28
	ring.ring_segments = 4
	var pigment := StandardMaterial3D.new()
	pigment.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pigment.albedo_color = Color("#a57452") if SettingsManager.get_setting("reduce_flash", false) else Color("#bd8559")
	_phase_wave = MeshInstance3D.new()
	_phase_wave.name = "PhaseShock"
	_phase_wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_phase_wave.material_override = pigment
	_phase_wave.mesh = ring
	_phase_wave.top_level = true
	add_child(_phase_wave)
	_phase_wave.global_position = global_position + Vector3.UP * (_rig._feet_y + 0.045)
	_phase_wave.scale = Vector3(0.65, 0.08, 0.65)
	_wave_tween = create_tween()
	if SettingsManager.get_setting("reduce_ui_motion", false):
		_phase_wave.scale = Vector3(1.55, 0.08, 1.55)
		_wave_tween.tween_interval(0.48)
	else:
		_wave_tween.tween_property(_phase_wave, "scale", Vector3(2.8, 0.08, 2.8), 0.48).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_wave_tween.tween_callback(_phase_wave.queue_free)


func _switch_to_p2() -> void:
	_phase_break(Phase.P2)


func _switch_to_p3() -> void:
	_phase_break(Phase.P3)


func take_damage(amount: float, src_pos: Vector3 = Vector3.ZERO, type: EnemyRosterData.DamageType = EnemyRosterData.DamageType.BULLET) -> void:
	# The controlled game test damages the boss while the tree is paused.
	if _encounter_ended or not is_inside_tree() or GameManager.is_dead() or GameManager.is_win() or not is_finite(amount) or amount <= 0.0:
		return
	if _net_active and not is_multiplayer_authority():
		_request_damage.rpc_id(1, amount, int(type))
		return
	_ensure_hp()
	if ai_state == State.DEAD:
		return
	if phase == Phase.P2 and not _is_in_light() and _exposed_left <= 0.0:
		_hint_beam()
		return
	var mult: float = 1.0
	if roster_entry.has("resistances"):
		var res: Dictionary = roster_entry["resistances"]
		mult = float(res.get(int(type), 1.0))
	if _brace_left > 0.0:
		if type == EnemyRosterData.DamageType.ELECTRIC and _is_in_light():
			_drop_brace()
		elif type == EnemyRosterData.DamageType.BULLET:
			var origin := src_pos
			if origin.is_zero_approx() and is_instance_valid(player_ref):
				origin = player_ref.global_position
			var incoming := Vector3(origin.x - global_position.x, 0.0, origin.z - global_position.z)
			if _brace_dir.dot(incoming.normalized()) > 0.35:
				mult *= 0.05
	if type == EnemyRosterData.DamageType.ELECTRIC and _is_in_light() and _exposure_cooldown <= 0.0:
		_exposure += 0.22
	if type == EnemyRosterData.DamageType.BULLET and _exposed_left > 0.0:
		mult *= 1.5
	var final_dmg: float = amount * mult * (1.0 - armor)
	# Resolve a crossing immediately. Even a single overkill hit cannot
	# bypass the blackout puzzle or kill before the final phase is announced.
	var boundary := 0.0
	if phase == Phase.P1:
		boundary = max_hp * P2_FRACTION
	elif phase == Phase.P2:
		boundary = max_hp * P3_FRACTION
	var before := hp
	hp = maxf(minf(hp, boundary), hp - final_dmg)
	_hit_feedback(before - hp, src_pos, type)
	if hp <= boundary:
		match phase:
			Phase.P1:
				_switch_to_p2()
			Phase.P2:
				_switch_to_p3()
			Phase.P3:
				_trigger_death()

## Смерть босса — конец игры, но экран победы здесь больше не грузится
## сценой напрямую: это выбрасывало игрока из мира мимо GameManager, и
## концовка (EndingsManager по документам и секретам) не считалась вовсе.
## Теперь босс только сообщает о смерти, а финал ведёт FinaleDirector:
## boss_defeated -> trigger_win() -> состояние WIN -> экран победы UIManager.
## What the Architect threw and summoned does not outlive him.
func _forget_hazard(hazard: Area3D) -> void:
	_hazards.erase(hazard)

func _clear_hazards() -> void:
	_drop_brace()
	if is_instance_valid(_melee_wait):
		_melee_wait.kill()
	_melee_wait = null
	_stop_accents()
	if is_instance_valid(_wave_tween):
		_wave_tween.kill()
	_wave_tween = null
	if is_instance_valid(_phase_wave):
		_phase_wave.queue_free()
	_phase_wave = null
	_strike_ms = -1
	if is_instance_valid(_rig):
		_rig.cancel_strike()
	if is_instance_valid(_telegraph):
		_telegraph.cancel_flash()
	for hazard in _hazards:
		if is_instance_valid(hazard):
			hazard.queue_free()
	_hazards.clear()
	# A hazard may be spawned by a path this boss does not track (minion throw, scripted
	# volley); the group is the contract that nothing he threw outlives him.
	if is_inside_tree():
		for hazard in get_tree().get_nodes_in_group("boss_hazard"):
			if not ("source" in hazard) or hazard.source == self:
				hazard.queue_free()
	for minion in _minions:
		if is_instance_valid(minion):
			if minion is BaseMonster:
				minion.set_physics_process(false)
				if is_instance_valid(minion._telegraph):
					minion._telegraph.cancel_flash()
				if is_instance_valid(minion._rig):
					minion._rig.cancel_strike()
			minion.queue_free()

	_minions.clear()

func _exit_tree() -> void:
	super._exit_tree()
	if EventBus.game_state_changed.is_connected(_on_game_state):
		EventBus.game_state_changed.disconnect(_on_game_state)
	if EventBus.game_started.is_connected(_clear_hazards):
		EventBus.game_started.disconnect(_clear_hazards)
	if EventBus.player_died.is_connected(_clear_hazards):
		EventBus.player_died.disconnect(_clear_hazards)
	_clear_hazards()

func _trigger_death() -> void:
	if _encounter_ended:
		return
	_encounter_ended = true
	_clear_hazards()
	EventBus.boss_defeated.emit()
	super._trigger_death()

class EnergyBall:
	extends Area3D

	const _EMBER := """shader_type spatial;
render_mode unshaded;
uniform float heat = 1.0;
varying vec3 at;
float hash(vec3 p) {
	p = fract(p * 0.3183 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float lump(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
void vertex() {
	at = VERTEX;
	VERTEX *= 0.72 + 0.42 * lump(VERTEX * 9.0 + 4.0);
}
void fragment() {
	float grain = lump(at * 34.0);
	float crack = smoothstep(0.10, 0.0, abs(lump(at * 8.0 + 7.0) - 0.5 + 0.10 * (grain - 0.5)));
	float hot = crack * smoothstep(0.30, 0.75, lump(at * 5.0 - vec3(0.0, TIME * 0.5, 0.0)));
	vec3 coal = vec3(0.020, 0.013, 0.011) * (0.5 + grain) * (0.4 + 0.6 * clamp(NORMAL.y * 0.5 + 0.5, 0.0, 1.0));
	ALBEDO = coal + mix(vec3(0.16, 0.028, 0.010), vec3(0.62, 0.27, 0.085), hot) * hot * heat + vec3(0.05, 0.010, 0.004) * crack * heat;
}"""
	static var _ember: Shader

	var source: BaseMonster
	var _charge_ms := -1
	var _dir: Vector3
	var _speed: float = 14.0
	var _damage: float = 20.0
	var _life: float = 5.0
	var _travel_ray := PhysicsRayQueryParameters3D.new()

	func _ready() -> void:
		_travel_ray.collision_mask = 1
		_travel_ray.hit_from_inside = true
		if is_instance_valid(source):
			_travel_ray.exclude = [source.get_rid()]

	func _init(direction: Vector3, dmg: float, charge_ms := -1) -> void:
		_charge_ms = charge_ms
		monitoring = charge_ms < 0
		_dir = direction
		_damage = dmg
		collision_layer = 0
		collision_mask = 1
		var col := CollisionShape3D.new()
		var shape := SphereShape3D.new()
		shape.radius = 0.35
		col.shape = shape
		add_child(col)
		var mesh := MeshInstance3D.new()
		var sphere := CapsuleMesh.new()
		sphere.radius = 0.35
		sphere.height = 0.7
		mesh.mesh = sphere
		# A charred lump with ember (#b4452f) in its cracks. As one plain emission it clipped to a white disc over the boss's face.
		if _ember == null:
			_ember = Shader.new()
			_ember.code = _EMBER
		var mat := ShaderMaterial.new()
		mat.shader = _ember
		mat.set_shader_parameter(&"heat", 0.55 if SettingsManager.get_setting("reduce_flash", false) else 1.0)
		mesh.material_override = mat
		add_child(mesh)
		body_entered.connect(_on_body_entered)

	func _physics_process(delta: float) -> void:
		if is_queued_for_deletion() or not is_instance_valid(source) or not source.is_inside_tree():
			queue_free()
			return
		if _charge_ms >= 0:
			if not is_instance_valid(source._telegraph) or source._telegraph.last_cue_msec != _charge_ms or not source._can_strike():
				queue_free()
				return
			if float(source.get("_phase_rest")) > 0.0 or not _Rig.warned(_charge_ms):
				return
			_charge_ms = -1
			monitoring = true
		_life -= delta
		if _life <= 0.0:
			queue_free()
			return
		var next := global_position + _dir * _speed * delta
		_travel_ray.from = global_position
		_travel_ray.to = next
		var hit := get_world_3d().direct_space_state.intersect_ray(_travel_ray)
		if not hit.is_empty():
			# Use the first swept contact, not a later Area overlap that can
			# miss a fast crossing or arrive on the far side of a wall.
			if is_instance_valid(hit.collider) and hit.collider.is_in_group("player"):
				_on_body_entered(hit.collider)
			queue_free()
			return
		global_position = next
		if not _dir.is_zero_approx():
			look_at(global_position + _dir, Vector3.FORWARD if absf(_dir.normalized().y) > 0.99 else Vector3.UP)

	func _on_body_entered(body: Node) -> void:
		if _charge_ms >= 0 or body == source:
			return
		if not body.is_in_group("player"):
			queue_free()
			return
		if not is_queued_for_deletion() and is_instance_valid(source) and source._can_deal_damage() and not source._player_hiding and body.has_method("take_damage") and BaseMonster._contact_open(body):
			BaseMonster._mark_contact(body)
			body.take_damage(_damage)
			EventBus.enemy_attack.emit(_damage)
		queue_free()

class FallingBeam:
	extends Area3D

	var source: BaseMonster

	var _warning_ms := Time.get_ticks_msec()
	var floor_y := 0.0
	var _fall_y: float = 12.0
	var _hit: bool = false
	var _damage: float = 25.0
	var _sink: float = 0.0
	var _shape := BoxShape3D.new()

	func _init(dmg: float) -> void:
		_damage = dmg
		collision_layer = 0
		collision_mask = 1
		var col := CollisionShape3D.new()
		_shape.size = Vector3.ONE
		col.shape = _shape
		add_child(col)
		var mesh := MeshInstance3D.new()
		mesh.mesh = BossMonster.prop(&"beam")
		add_child(mesh)
		position.y = _fall_y

	func _physics_process(delta: float) -> void:
		if _hit:
			_sink += delta
			if _sink > 0.6:
				queue_free()
			return
		_fall_y -= BossMonster.BEAM_FALL_SPEED * delta
		global_position.y = floor_y + maxf(0.8, _fall_y)
		if _fall_y > 0.8 or Time.get_ticks_msec() - _warning_ms < 800:
			return
		_hit = true
		if is_queued_for_deletion() or not is_instance_valid(source) or not source._can_deal_damage() or source._player_hiding:
			return
		var boss := source as BossMonster
		if boss != null:
			boss._land = boss._play_accent(boss._land, FLOOR_THUD, Vector3(global_position.x, floor_y, global_position.z), -3.5, 0.84)
		# Area overlaps describe the preceding physics tick. Resolve against
		# the landing pose, even after a long frame, and respect solid cover.
		var space := get_world_3d().direct_space_state
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = _shape
		query.transform = global_transform
		query.collision_mask = collision_mask
		for hit in space.intersect_shape(query):
			var body := hit.collider as PhysicsBody3D
			if body == null or not body.is_in_group("player") or not body.has_method("take_damage"):
				continue
			var ray := PhysicsRayQueryParameters3D.create(global_position, body.global_position, 1, [body.get_rid()])
			ray.hit_from_inside = true
			if space.intersect_ray(ray).is_empty() and BaseMonster._contact_open(body):
				BaseMonster._mark_contact(body)
				body.take_damage(_damage)
				EventBus.enemy_attack.emit(_damage)
