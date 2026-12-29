class_name HorrorTensionDirector
extends Node

## Playtest-Driven High-Tension Horror Mechanics Director for Last Streetlight.
## Zero new media assets, zero extra HUD buttons (preserves 7/7 phone layouts & <= 45 MiB budget).
## Implements 3 risk-reward mechanics locked to canon palette (#0f1314, #060f13, #c9a24a, #d4a94e):
##   1. Flashlight Overdrive Pulse (double-tap existing Flashlight button -> staggers nearby stalkers,
##      burns 16/18/21 battery + 4.0s thermal dim cooldown).
##   2. Grid Surge Climax (repairing district fusebox triggers streetlamp flicker + frantic escape dash
##      toward the lit exit gate while keeping safe-zone sanctuary inviolable).
##   3. 11-District Escalating Tactical Mutators (distinct fog, cold, lamp flicker & stalker hearing).

signal overdrive_triggered(origin: Vector3, radius: float, duration_sec: float)
signal grid_surge_started(district_index: int, intensity: float)
signal district_mutator_applied(district_index: int, mutator: Dictionary)

const OVERDRIVE_BATTERY_COST: float = 18.0
const OVERDRIVE_COOLDOWN_SEC: float = 12.0
const OVERDRIVE_PULSE_SEC: float = 1.6
const OVERDRIVE_DIM_RECOVERY_SEC: float = 4.0
const OVERDRIVE_STUN_RADIUS_M: float = 9.5
const OVERDRIVE_STUN_SEC: float = 2.6
const DOUBLE_TAP_WINDOW_MSEC: int = 340
const MAX_SAFE_DT: float = 0.05
const DREAD_INTERVAL := 27.0
const _FIRST_LIGHT_RELIEF_SEC := 6.5
const _PATCHY_LIGHT_EXTRA_REST := 11.0
const DREAD_DIP_SEC := 0.65
const OPENING_BEAT_SEC := 12.0
const APPROACH_M := 18.0
const CLOSE_PATROL_M := 12.0
# Existing district foley, trimmed to a single transient. The substation
# shares Industrial's vent, not a second copy of the park's branch.
const RELAY_DETAILS := {
	&"suburbs": ["suburbs_porch_creak", Vector2(17.21, 1.80)],
	&"residential": ["residential_window_rattle", Vector2(8.93, 0.84)],
	&"park": ["park_branch_snap", Vector2(18.90, 0.72)],
	&"school": ["school_locker_slam", Vector2(5.89, 0.94)],
	&"hospital": ["hospital_gurney_wheels", Vector2(14.93, 1.10)],
	&"gas_station": ["gas_station_gravel_crunch", Vector2(13.99, 0.54)],
	&"police": ["police_radio_static", Vector2(19.90, 0.78)],
	&"warehouses": ["warehouses_chain_rattle", Vector2(23.90, 0.95)],
	&"industrial": ["industrial_steam_vent", Vector2(21.0, 1.08)],
	&"substation": ["industrial_vent_rattle", Vector2(18.15, 1.00)],
	&"power_station": ["power_station_cooling_fan", Vector2(16.53, 1.10)],
}
const PORCH_CREAK := 1
const WARNING_VOICES := &"monster_warning_voices"
const RELAY_RETRY_SEC := 6.0
const RELAY_MIN_M := 10.0
const RELAY_RANGE_M := 34.0
const PASS_MIN_M := 8.0
const PASS_MAX_M := 14.0
var _relay_seen := false
var _relay_left := 0.0
var _relay_point := Vector3.INF
var _relay_loud := false
var _responder: BaseMonster
var _patrol_goal := Vector3.INF
var _lane_origin := Vector3.INF
var _lane_time := 0.0
var _passing: BaseMonster
var _closest_pass := INF
var _release_left := 0.0
var _dip_source: BaseMonster
var _opening_elapsed := 0.0
var _approached := false
var _first_threat_done := false
var _idle_done := false
var _dread_voice: AudioStreamPlayer3D
var _dread_cooldown := 6.0
var _dread_scan := 0.0
var _dread_dip := 0.0
var _relief_left := 0.0
var _light_stage_seen := DistrictData.Stage.DARK

const DISTRICT_MUTATORS: Array[Dictionary] = [
	{"id": "d01_dusk", "key": "MUT_D01", "fog_mult": 0.90, "cold_mult": 0.85, "lamp_flicker": 0.08, "hearing_mult": 0.90, "speed_mult": 0.95},
	{"id": "d02_echo", "key": "MUT_D02", "fog_mult": 0.96, "cold_mult": 0.92, "lamp_flicker": 0.14, "hearing_mult": 1.08, "speed_mult": 0.98},
	{"id": "d03_flicker", "key": "MUT_D03", "fog_mult": 1.02, "cold_mult": 0.96, "lamp_flicker": 0.28, "hearing_mult": 1.05, "speed_mult": 1.00},
	{"id": "d04_coldsnap", "key": "MUT_D04", "fog_mult": 1.05, "cold_mult": 1.22, "lamp_flicker": 0.18, "hearing_mult": 1.06, "speed_mult": 1.02},
	{"id": "d05_blindfog", "key": "MUT_D05", "fog_mult": 1.26, "cold_mult": 1.05, "lamp_flicker": 0.22, "hearing_mult": 1.12, "speed_mult": 1.04},
	{"id": "d06_pack", "key": "MUT_D06", "fog_mult": 1.10, "cold_mult": 1.10, "lamp_flicker": 0.25, "hearing_mult": 1.20, "speed_mult": 1.08},
	{"id": "d07_brownout", "key": "MUT_D07", "fog_mult": 1.16, "cold_mult": 1.15, "lamp_flicker": 0.42, "hearing_mult": 1.16, "speed_mult": 1.09},
	{"id": "d08_freeze", "key": "MUT_D08", "fog_mult": 1.20, "cold_mult": 1.34, "lamp_flicker": 0.30, "hearing_mult": 1.18, "speed_mult": 1.11},
	{"id": "d09_cascade", "key": "MUT_D09", "fog_mult": 1.24, "cold_mult": 1.25, "lamp_flicker": 0.48, "hearing_mult": 1.24, "speed_mult": 1.14},
	{"id": "d10_blackout", "key": "MUT_D10", "fog_mult": 1.32, "cold_mult": 1.32, "lamp_flicker": 0.56, "hearing_mult": 1.28, "speed_mult": 1.16},
	{"id": "d11_finale", "key": "MUT_D11", "fog_mult": 1.35, "cold_mult": 1.38, "lamp_flicker": 0.62, "hearing_mult": 1.32, "speed_mult": 1.18},
]

const MUTATOR_FALLBACK_RU: Dictionary = {
	"MUT_D01": "СУМЕРКИ ОКРАИНЫ",
	"MUT_D02": "СЫРОЕ ЭХО",
	"MUT_D03": "МЕРЦАЮЩАЯ СЕТЬ",
	"MUT_D04": "РЕЗКИЙ МОРОЗ",
	"MUT_D05": "СЛЕПОЙ ТУМАН",
	"MUT_D06": "ОХОТНИЧЬЯ СТАЯ",
	"MUT_D07": "ВОЛНЫ ОТКЛЮЧЕНИЙ",
	"MUT_D08": "ЛЕДЯНОЙ ДОЖДЬ",
	"MUT_D09": "КАСКАДНЫЙ СБОЙ",
	"MUT_D10": "ПОЛНЫЙ БЛЭКАУТ",
	"MUT_D11": "ПОСЛЕДНИЙ ФОНАРЬ",
}

const MUTATOR_FALLBACK_EN: Dictionary = {
	"MUT_D01": "OUTSKIRTS DUSK",
	"MUT_D02": "WET ECHOES",
	"MUT_D03": "FLICKER GRID",
	"MUT_D04": "COLD SNAP",
	"MUT_D05": "BLIND FOG",
	"MUT_D06": "STALKER PACK",
	"MUT_D07": "BROWNOUT WAVES",
	"MUT_D08": "FREEZING RAIN",
	"MUT_D09": "SURGE CASCADE",
	"MUT_D10": "BLACKOUT GAUNTLET",
	"MUT_D11": "LAST STREETLIGHT",
}

var _district_index: int = 0
var _active_mutator: Dictionary = {}
var _overdrive_active_sec: float = 0.0
var _overdrive_dim_sec: float = 0.0
var _overdrive_cooldown_sec: float = 0.0
var _last_flashlight_tap_msec: int = -10000
var _grid_surge_active: bool = false
var _grid_surge_time: float = 0.0
var _surge_spent := false
var _flicker_phase: float = 0.0

var _cd_salt: int = 0x5A3C
var _cd_shadow_ms: int = 0


func _ready() -> void:
	process_physics_priority = 100 # Read this tick's AI states, including a silent windup.
	apply_district_mutator(0)
	Wave2Flow.relay_collected.connect(_on_relay_collected)
	EventBus.district_stage_changed.connect(_on_dread_light_changed)
	EventBus.game_state_changed.connect(_stop_dread.unbind(1))
	AudioManager.suspension_changed.connect(_stop_dread.unbind(1))
	if EventBus != null and EventBus.has_signal("game_started") and not EventBus.game_started.is_connected(reset_district_state):
		EventBus.game_started.connect(reset_district_state)


func _exit_tree() -> void:
	if is_instance_valid(Wave2Flow) and Wave2Flow.relay_collected.is_connected(_on_relay_collected):
		Wave2Flow.relay_collected.disconnect(_on_relay_collected)
	if is_instance_valid(EventBus):
		if EventBus.district_stage_changed.is_connected(_on_dread_light_changed):
			EventBus.district_stage_changed.disconnect(_on_dread_light_changed)
		if EventBus.game_state_changed.is_connected(_stop_dread.unbind(1)):
			EventBus.game_state_changed.disconnect(_stop_dread.unbind(1))
	if is_instance_valid(AudioManager) and AudioManager.suspension_changed.is_connected(_stop_dread.unbind(1)):
		AudioManager.suspension_changed.disconnect(_stop_dread.unbind(1))
	if EventBus != null and EventBus.has_signal("game_started") and EventBus.game_started.is_connected(reset_district_state):
		EventBus.game_started.disconnect(reset_district_state)
	reset_district_state()


func _process(delta: float) -> void:
	var dt: float = 0.0 if (is_nan(delta) or is_inf(delta)) else clampf(delta, 0.0, MAX_SAFE_DT)
	_flicker_phase = fmod(_flicker_phase + dt * 6.5, TAU * 16.0)
	_dread_dip = maxf(0.0, _dread_dip - dt)

	if _overdrive_active_sec > 0.0:
		_overdrive_active_sec = maxf(0.0, _overdrive_active_sec - dt)
		if _overdrive_active_sec <= 0.0:
			_overdrive_dim_sec = OVERDRIVE_DIM_RECOVERY_SEC
	elif _overdrive_dim_sec > 0.0:
		_overdrive_dim_sec = maxf(0.0, _overdrive_dim_sec - dt)

	if _overdrive_cooldown_sec > 0.0:
		_verify_cooldown_integrity()
		_overdrive_cooldown_sec = maxf(0.0, _overdrive_cooldown_sec - dt)
		_store_cooldown_shadow(_overdrive_cooldown_sec)

	if _grid_surge_active:
		_grid_surge_time += dt
		if _grid_surge_time >= 8.0 + float(_district_index) * 0.8:
			_grid_surge_active = false


# The first live restoration buys a real pocket of quiet. Loading an
# already powered district does not replay the beat or fake an acquisition.
func _on_dread_light_changed(id: StringName, stage: int) -> void:
	if id != StringName(DistrictManager.current_district) or stage == _light_stage_seen:
		return
	var recovered := stage > _light_stage_seen and stage >= DistrictData.Stage.PARTIAL
	_light_stage_seen = stage as DistrictData.Stage
	if recovered and GameManager.is_playing():
		_stop_dread()
		_relief_left = _FIRST_LIGHT_RELIEF_SEC if stage == DistrictData.Stage.PARTIAL else 9.0
		_dread_cooldown = maxf(_dread_cooldown, _relief_left)


# Acquisition only. Restoring a checkpoint also emits relay_parts_changed.
# Wait until the end of the AI tick so a warning always owns the first voice.
func _on_relay_collected() -> void:
	if _relay_seen or Wave2Flow.parts_collected() != 1 or Wave2Flow.get_district_index() != _district_index:
		return
	if not GameManager.is_playing() or PowerGrid.get_stage(DistrictManager.current_district) != DistrictData.Stage.DARK:
		return
	var actor := GameManager.player as CharacterBody3D
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return
	# Sample before the pickup leaves the tree. Noise never tracks a retreat.
	_relay_point = actor.global_position
	for node in get_tree().get_nodes_in_group(&"interactable"):
		if node is Wave2Interactable and node.kind == &"relay" and node.district_index == _district_index and Wave2Flow.has_relay_part(node.part_id):
			_relay_point = node.global_position
			break
	var quiet: bool = (actor.has_method("is_sneaking") and actor.is_sneaking()) or InputService.is_stealth_toggled()
	_relay_loud = not quiet or actor.get("_last_motion_radius") == 8.0
	_relay_seen = true
	_relay_left = RELAY_RETRY_SEC
	_dread_scan = 0.0


func _investigate_relay(mob: BaseMonster) -> void:
	_responder = mob
	_patrol_goal = mob._nav_agent.target_position if is_instance_valid(mob._nav_agent) else Vector3.INF
	_lane_origin = mob._lane_return
	_lane_time = mob._patrol_left
	mob._enter_investigate_at(_relay_point)
	mob.velocity.x = 0.0
	mob.velocity.z = 0.0
	mob._stagger_left = maxf(mob._stagger_left, 0.32)
	mob._impact_hold = 1.65
	mob._investigate_timer = minf(mob._investigate_timer, 3.6)


func _resume_patrol() -> void:
	var mob := _responder
	if not is_instance_valid(mob) or not mob.is_inside_tree() or mob.is_queued_for_deletion() or mob._search_center != _relay_point:
		_responder = null
		return
	# Only restore the old lane on natural expiry. A fresh noise, sighting,
	# stun or combat transition takes precedence over the opening beat.
	if mob.ai_state == BaseMonster.State.INVESTIGATE:
		return
	_responder = null
	if mob.ai_state == BaseMonster.State.PATROL and _patrol_goal.is_finite():
		mob._lane_return = _lane_origin
		mob._patrol_left = _lane_time
		mob._set_nav_target(_patrol_goal)


# Reserve D1's first cue for a closing patrol. An unrelated patrol outside
# the player's path must not take the ordinary 27 s lockout first.
func _physics_process(delta: float) -> void:
	if not GameManager.is_playing() or get_tree().paused or AudioManager.is_suspended():
		_stop_dread()
		return
	if _responder != null:
		_resume_patrol()
	_dread_cooldown = maxf(0.0, _dread_cooldown - delta)
	_relay_left = maxf(0.0, _relay_left - delta)
	_release_left = maxf(0.0, _release_left - delta)
	_dread_scan -= delta
	_relief_left = maxf(0.0, _relief_left - delta)
	var stage := PowerGrid.get_stage(StringName(DistrictManager.current_district))
	var opening := stage == DistrictData.Stage.DARK and not _first_threat_done and DistrictManager.current_district == &"suburbs"
	if not opening and _dread_voice == null and _dread_scan > 0.0:
		return
	var actor := GameManager.player as CharacterBody3D
	if not is_instance_valid(actor) or not actor.is_inside_tree() or actor.is_queued_for_deletion() or not actor.get("gameplay_active"):
		_stop_dread()
		return
	if actor.get("_in_hiding") == true or actor.get_meta("inside_well", false) or stage >= DistrictData.Stage.STREETS:
		_relay_left = 0.0
		_stop_dread()
		return
	if _relief_left > 0.0 or LightGrid.is_lit(actor.global_position, 0.3):
		_stop_dread()
		return
	var loud: bool = actor.get("_last_motion_radius") == 8.0 or (actor.has_method("get_noise_level") and actor.get_noise_level() >= 0.7)
	if opening and _opening_elapsed < OPENING_BEAT_SEC:
		_opening_elapsed += delta * (2.0 if loud else 1.0)
		if _opening_elapsed >= OPENING_BEAT_SEC:
			_dread_scan = 0.0
	if _grid_surge_active or _overdrive_active_sec > 0.0 or _overdrive_dim_sec > 0.0:
		_stop_dread()
		return
	if _dread_voice != null and (not is_instance_valid(_dread_voice) or not _dread_voice.playing):
		_stop_dread()
	if _dread_voice == null and _dread_scan > 0.0:
		return
	if _warning_active():
		_dread_scan = 0.25
		_stop_dread()
		return
	if _dread_scan > 0.0:
		return
	_dread_scan = 0.125 if loud else 0.25
	if loud and stage == DistrictData.Stage.DARK:
		_dread_cooldown = maxf(0.0, _dread_cooldown - _dread_scan * 1.35)
	if _relay_left > 0.0:
		# Hearing also applies while a grounded patrol pauses or turns.
		var patrol := _nearest_patrol(actor, RELAY_MIN_M, RELAY_RANGE_M)
		if patrol != null:
			_relay_left = 0.0
			# A real, unobstructed beam can betray a quiet pull. Hearing
			# is a gameplay event, independent of the audio voice budget.
			if _relay_loud or (actor.get("flashlight_enabled") == true and patrol._seen_in_beam):
				_investigate_relay(patrol)
			if not _play_opening(patrol.global_position, true):
				return
			_first_threat_done = true
			# Leave the Combat bus untouched, including for off-camera attacks.
			var ducker := AudioManager.get_node_or_null("Ducker")
			if ducker != null:
				ducker.duck(-2.5, 0.35)
			_start_dip(patrol)
		return
	if _check_pass(actor, loud) or (not opening and _dread_cooldown > 0.0):
		return
	var mob := _dread_source(actor, opening)
	if mob != null:
		if opening:
			if not _play_opening(mob.global_position, true):
				return
			_first_threat_done = true
		else:
			var voice := AtmosphereAudioRig._dread_voice
			if not is_instance_valid(voice) or voice.playing:
				return
			AtmosphereAudioRig.play_dark_dread_cue(mob.global_position)
			if not _watch_dread(voice):
				return
		_start_dip(mob)
	elif opening and _opening_elapsed >= OPENING_BEAT_SEC and not _approached and not _idle_done and Wave2Flow.parts_collected() == 0:
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			_idle_done = _play_opening(camera.global_position - camera.global_basis.z * 7.0, false)


func _is_patrolling(mob: BaseMonster) -> bool:
	return is_instance_valid(mob) and mob.is_inside_tree() and not mob.is_queued_for_deletion() \
		and mob.is_visible_in_tree() and mob.is_physics_processing() and mob.is_on_floor() and not mob.ambush_airborne \
		and not mob.is_in_group(&"boss") and mob.ai_state == BaseMonster.State.PATROL


func _nearest_patrol(actor: CharacterBody3D, minimum: float, maximum: float) -> BaseMonster:
	var nearest: BaseMonster
	var best := maximum * maximum
	for candidate in get_tree().get_nodes_in_group(&"monsters"):
		var mob := candidate as BaseMonster
		if not _is_patrolling(mob) or not mob.can_process() or mob._notice_left > 0.0 or mob._player_hiding:
			continue
		var offset := mob.global_position - actor.global_position
		var d2 := offset.length_squared()
		if absf(offset.y) <= 2.0 and d2 >= minimum * minimum and d2 <= best:
			nearest = mob
			best = d2
	return nearest


# A release is earned by one identified patrol approaching and then
# receding. Walking away from a stationary actor or a despawn never counts.
func _check_pass(actor: CharacterBody3D, loud: bool) -> bool:
	if loud or _release_left > 0.0 or MusicManager.is_in_combat() \
			or (actor.get("flashlight_enabled") != false and not (actor.has_method("is_sneaking") and actor.is_sneaking())):
		_passing = null
		return false
	if not is_instance_valid(_passing) or not _is_patrolling(_passing):
		_passing = _nearest_patrol(actor, PASS_MIN_M, PASS_MAX_M)
		_closest_pass = INF
		if _passing == null:
			return false
	var offset := _passing.global_position - actor.global_position
	var distance := offset.length()
	var motion := _passing.velocity.dot(offset)
	if distance < PASS_MIN_M or distance > PASS_MAX_M or absf(offset.y) > 2.0:
		_passing = null
	elif motion < -0.1:
		_closest_pass = minf(_closest_pass, distance)
	elif motion > 0.1 and distance > _closest_pass + 0.4 and _dread_voice == null:
		_passing = null
		# One close, centred exhale, not a phantom creature or a HUD reveal.
		if not AudioManager.has_voice_room():
			return false
		var voice := AudioStreamPlayer3D.new()
		voice.stream = AudioManager.BREATH_SFX
		voice.bus = &"Environment"
		voice.panning_strength = 0.0
		voice.volume_db = -21.0
		voice.max_db = voice.volume_db
		add_child(voice)
		voice.global_position = actor.global_position
		AudioManager.play_foley_slice(voice, Vector2(0.42, 1.48))
		if _watch_dread(voice):
			_release_left = DREAD_INTERVAL
			_first_threat_done = true
			return true
	return false


func _dread_source(actor: CharacterBody3D, opening: bool) -> BaseMonster:
	var beam := actor.get_node_or_null("ModelPivot/FlashlightPivot/Flashlight") as SpotLight3D
	var nearest: BaseMonster
	var best := APPROACH_M * APPROACH_M if opening else 484.0
	for candidate in get_tree().get_nodes_in_group(&"monsters"):
		var mob := candidate as BaseMonster
		if not is_instance_valid(mob) or mob.is_queued_for_deletion() or not mob.is_visible_in_tree() or not mob.is_physics_processing() or mob.is_in_group(&"boss"):
			continue
		var offset := mob.global_position - actor.global_position
		var distance_sq := offset.length_squared()
		if opening and distance_sq <= CLOSE_PATROL_M * CLOSE_PATROL_M and mob.ai_state != BaseMonster.State.DEAD:
			_approached = true
		if mob.ai_state not in [BaseMonster.State.PATROL, BaseMonster.State.INVESTIGATE, BaseMonster.State.CHASE]:
			continue
		if distance_sq > best:
			continue
		if opening:
			# Relative movement catches the player sneaking up on a patrol,
			# not just the patrol walking straight towards a still player.
			var flat := Vector3(offset.x, 0.0, offset.z)
			if mob.ai_state != BaseMonster.State.CHASE:
				if (actor.velocity - mob.velocity).dot(flat) <= 0.0:
					continue
				if actor.velocity.dot(flat) <= 0.0 and distance_sq > CLOSE_PATROL_M * CLOSE_PATROL_M:
					continue
			_approached = true
		elif distance_sq < 100.0 or (mob.ai_state == BaseMonster.State.PATROL and mob.velocity.dot(offset) >= 0.0):
			continue
		if is_instance_valid(beam) and beam.is_visible_in_tree() and beam.light_energy > 0.1:
			var relative := mob.global_position + Vector3.UP - beam.global_position
			if -beam.global_basis.z.dot(relative.normalized()) >= cos(deg_to_rad(beam.spot_angle)):
				continue
		elif -actor.global_basis.z.dot(offset.normalized()) > 0.0:
			continue
		if not LightGrid.is_lit(mob.global_position, 0.3):
			nearest = mob
			best = distance_sq
	return nearest


func _warning_active() -> bool:
	# A cancelled flash can leave a short warning tail until its player exits.
	if get_tree().has_group(WARNING_VOICES):
		return true
	for candidate in get_tree().get_nodes_in_group(&"monsters"):
		if candidate is BaseMonster and candidate.has_attack_warning():
			return true
	return false


# Anchor local foley at a real patrol; the softer idle creak stays in D1.
# A fresh emitter owns each fade; a cancelled fade cannot stop a later cue.
func _play_opening(at: Vector3, threat: bool) -> bool:
	_stop_dread() # A true approach can take the slot occupied by the idle creak.
	if not AudioManager.has_voice_room() or not at.is_finite():
		return false
	var stream: AudioStream = AtmosphereAudioRig.DREAD_CUES[PORCH_CREAK]
	var slice: Vector2 = AtmosphereAudioRig.DREAD_SLICES[PORCH_CREAK]
	if threat:
		var detail: Array = RELAY_DETAILS.get(StringName(DistrictManager.current_district), [])
		if detail.is_empty():
			return false
		var path := AudioManager.DETAIL_DIR + String(detail[0]) + ".ogg"
		if not ResourceLoader.exists(path):
			return false
		stream = load(path) as AudioStream
		slice = detail[1]
		if stream == null:
			return false
	var voice := AudioStreamPlayer3D.new()
	voice.stream = stream
	voice.bus = &"Environment"
	voice.unit_size = 16.0 if threat else 6.0
	voice.max_distance = 48.0 if threat else 36.0
	voice.volume_db = -9.0 if threat else -16.0
	voice.max_db = voice.volume_db
	add_child(voice)
	voice.global_position = at
	AudioManager.play_foley_slice(voice, slice)
	return _watch_dread(voice)


func _watch_dread(voice: AudioStreamPlayer3D) -> bool:
	# Do not occupy the last slot that an attack could need this tick.
	_dread_voice = voice
	if not voice.playing or not AudioManager.has_voice_room():
		_stop_dread()
		return false
	var stage := PowerGrid.get_stage(StringName(DistrictManager.current_district))
	var repeat_rest := lerpf(DREAD_INTERVAL, 20.0, float(_district_index) / 10.0)
	_dread_cooldown = repeat_rest + (_PATCHY_LIGHT_EXTRA_REST if stage == DistrictData.Stage.PARTIAL else 0.0)
	return true


# MonsterTelegraph attaches its warning voice BEFORE calling play(). Yield
# synchronously, including when a different monster warns later in this tick.
func on_monster_child_entered(node: Node) -> void:
	if node is AudioStreamPlayer3D and node.bus == &"Combat":
		node.add_to_group(WARNING_VOICES)
		var actor := GameManager.player as Node3D
		if is_instance_valid(actor) and actor.is_inside_tree() and actor.global_position.distance_squared_to(node.global_position) <= APPROACH_M * APPROACH_M:
			_approached = true
		_stop_dread()


func _stop_dread() -> void:
	_passing = null
	_dip_source = null
	_dread_dip = 0.0
	if _dread_voice == null:
		return
	if is_instance_valid(_dread_voice):
		_dread_voice.stop()
		if _dread_voice.get_parent() == self:
			_dread_voice.queue_free()
	_dread_voice = null


func _notification(what: int) -> void:
	if what in [NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_stop_dread()


func _start_dip(mob: BaseMonster) -> void:
	if not bool(SettingsManager.get_setting("reduce_flash", false)) and mob.is_perceptible():
		_dip_source = mob
		_dread_dip = DREAD_DIP_SEC


func _dread_multiplier() -> float:
	if _dread_dip <= 0.0 or bool(SettingsManager.get_setting("reduce_flash", false)):
		return 1.0
	if not is_instance_valid(_dip_source) or not _dip_source.is_perceptible():
		return 1.0
	return 1.0 - 0.075 * sin(PI * _dread_dip / DREAD_DIP_SEC)


func reset_district_state() -> void:
	_stop_dread()
	_dread_scan = 0.0
	_dread_cooldown = 6.0
	_relief_left = 0.0
	_relay_seen = false
	_relay_left = 0.0
	_responder = null
	_relay_point = Vector3.INF
	_relay_loud = false
	_release_left = 0.0
	_closest_pass = INF
	_opening_elapsed = 0.0
	_approached = false
	_first_threat_done = false
	_idle_done = false
	_overdrive_active_sec = 0.0
	_overdrive_dim_sec = 0.0
	_overdrive_cooldown_sec = 0.0
	_store_cooldown_shadow(0.0)
	_grid_surge_active = false
	_surge_spent = false
	_grid_surge_time = 0.0


func apply_district_mutator(district_index: int) -> Dictionary:
	reset_district_state()
	_district_index = clampi(district_index, 0, DISTRICT_MUTATORS.size() - 1)
	_light_stage_seen = PowerGrid.get_stage(DistrictSceneFactory.DISTRICTS[_district_index]) as DistrictData.Stage
	_active_mutator = DISTRICT_MUTATORS[_district_index].duplicate()
	district_mutator_applied.emit(_district_index, _active_mutator.duplicate())
	return _active_mutator.duplicate()


func get_active_mutator() -> Dictionary:
	if _active_mutator.is_empty():
		return apply_district_mutator(_district_index)
	return _active_mutator.duplicate()


func get_mutator_display_name() -> String:
	return get_mutator_display_name_for(_district_index)


## Pure lookup: lets the transition card name the NEXT district's mutator
## before the live mutator itself is applied on district entry.
func get_mutator_display_name_for(district_index: int) -> String:
	var idx: int = clampi(district_index, 0, DISTRICT_MUTATORS.size() - 1)
	var key: String = str(DISTRICT_MUTATORS[idx].get("key", "MUT_D01"))
	var tr_val: String = TranslationServer.translate(key)
	if not tr_val.is_empty() and tr_val != key:
		return tr_val
	var is_ru: bool = TranslationServer.get_locale().to_lower().begins_with("ru")
	return str(MUTATOR_FALLBACK_RU.get(key, key)) if is_ru else str(MUTATOR_FALLBACK_EN.get(key, key))


func register_flashlight_tap(player_pos: Vector3, current_battery: float) -> Dictionary:
	var now: int = Time.get_ticks_msec()
	var is_double: bool = (now - _last_flashlight_tap_msec) <= DOUBLE_TAP_WINDOW_MSEC
	_last_flashlight_tap_msec = now
	if not is_double:
		return {"triggered": false, "battery_cost": 0.0}
	return trigger_flashlight_overdrive(player_pos, current_battery)


func trigger_flashlight_overdrive(player_pos: Vector3, current_battery: float) -> Dictionary:
	_verify_cooldown_integrity()
	var bat: float = 0.0 if (is_nan(current_battery) or is_inf(current_battery)) else clampf(current_battery, 0.0, 100.0)
	var cost := SettingsManager.difficulty_scale("overdrive_cost")
	if _overdrive_cooldown_sec > 0.05 or bat < cost + 2.0:
		return {"triggered": false, "battery_cost": 0.0, "cooldown_left": _overdrive_cooldown_sec}

	_stop_dread()
	_overdrive_active_sec = OVERDRIVE_PULSE_SEC
	_overdrive_dim_sec = 0.0
	_overdrive_cooldown_sec = OVERDRIVE_COOLDOWN_SEC
	_store_cooldown_shadow(_overdrive_cooldown_sec)

	overdrive_triggered.emit(player_pos, OVERDRIVE_STUN_RADIUS_M, OVERDRIVE_STUN_SEC)
	_stagger_nearby_enemies(player_pos)
	return {
		"triggered": true,
		"battery_cost": cost,
		"stun_radius": OVERDRIVE_STUN_RADIUS_M,
		"stun_sec": OVERDRIVE_STUN_SEC,
	}


func trigger_grid_surge_climax(district_index: int) -> void:
	if _surge_spent or district_index != _district_index:
		return
	_surge_spent = true
	_grid_surge_active = true
	_grid_surge_time = 0.0
	var intensity: float = clampf(0.55 + float(clampi(district_index, 0, 10)) * 0.045, 0.55, 1.0)
	grid_surge_started.emit(clampi(district_index, 0, 10), intensity)
	# The cabinet rings once, not the player retreating from it. The shared
	# hearing field chooses nearby responders without spawning new enemies.
	if GameManager.is_playing() and not get_tree().paused:
		get_tree().call_group(&"horror_director", &"dead_air")
		for node: Node in get_tree().get_nodes_in_group(&"substation"):
			var box := node as Wave2Interactable
			if box != null and box.district_index == district_index and box.kind == &"fusebox" and not box.is_queued_for_deletion():
				var at := box.global_position
				if not get_tree().has_group(WARNING_VOICES):
					AudioManager.play_sound_3d(AudioManager.LIGHT_DISRUPTED_SFX, at, -7.0, &"Environment")
				EventBus.noise_emitted.emit(Vector2(at.x, at.z), lerpf(17.0, 32.0, float(district_index) / 10.0))
				break


func is_grid_surge_active() -> bool:
	return _grid_surge_active


func get_flashlight_beam_multiplier() -> float:
	if _overdrive_active_sec > 0.0:
		return 2.15
	if _overdrive_dim_sec > 0.0:
		var t: float = 1.0 - (_overdrive_dim_sec / OVERDRIVE_DIM_RECOVERY_SEC)
		return clampf(lerpf(0.45, 1.0, t), 0.45, 1.0)
	return _dread_multiplier()


func get_streetlamp_flicker_multiplier() -> float:
	if bool(SettingsManager.get_setting("reduce_flash", false)):
		return 1.0
	var base_flicker: float = float(_active_mutator.get("lamp_flicker", 0.1))
	var surge_boost: float = 0.25 + 0.018 * _district_index if _grid_surge_active else 0.0
	var amp: float = clampf(base_flicker + surge_boost, 0.05, 0.72)
	var wave: float = 0.5 + 0.5 * sin(_flicker_phase + 0.5 * sin(_flicker_phase * 2.3))
	return clampf(1.0 - amp * 0.52 * (1.0 - wave), 0.42, 1.0) * _dread_multiplier()


func get_enemy_speed_multiplier() -> float:
	var base_spd: float = float(_active_mutator.get("speed_mult", 1.0))
	return base_spd * 1.12 * (1.14 if _grid_surge_active else 1.0) * NewGamePlus.get_enemy_speed_multiplier() * MetaLoop.mult("enemy_speed")


func get_enemy_hearing_multiplier() -> float:
	var base_hear: float = float(_active_mutator.get("hearing_mult", 1.0))
	var stage := PowerGrid.get_stage(StringName(DistrictManager.current_district))
	var echo := 0.009 if stage == DistrictData.Stage.DARK else 0.004 if stage == DistrictData.Stage.PARTIAL else 0.0
	return base_hear * (1.0 + _district_index * echo) * 1.12 * (1.20 if _grid_surge_active else 1.0)


func _stagger_nearby_enemies(origin: Vector3) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for group_name in ["enemies", "mobs", "stalkers"]:
		for node in tree.get_nodes_in_group(group_name):
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			var n3: Node3D = node as Node3D
			var dist: float = n3.global_position.distance_to(origin)
			if dist <= OVERDRIVE_STUN_RADIUS_M:
				if n3.has_method("apply_light_stagger"):
					n3.call("apply_light_stagger", OVERDRIVE_STUN_SEC, origin)
				elif n3.has_method("stun"):
					n3.call("stun", OVERDRIVE_STUN_SEC)
				elif n3.has_method("retreat_from_light"):
					n3.call("retreat_from_light", origin, OVERDRIVE_STUN_SEC)


func _store_cooldown_shadow(val: float) -> void:
	var ms: int = int(roundf(clampf(val, 0.0, OVERDRIVE_COOLDOWN_SEC) * 1000.0))
	_cd_shadow_ms = ms ^ _cd_salt


func _verify_cooldown_integrity() -> void:
	var expected_ms: int = _cd_shadow_ms ^ _cd_salt
	var actual_ms: int = int(roundf(_overdrive_cooldown_sec * 1000.0))
	if abs(expected_ms - actual_ms) > 150:
		_overdrive_cooldown_sec = OVERDRIVE_COOLDOWN_SEC
		_store_cooldown_shadow(_overdrive_cooldown_sec)
