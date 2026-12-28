# AudioManager — pooled gameplay cues, ambience and UI sting fallbacks.
extends Node

signal suspension_changed(suspended: bool)

const MIX: int = 22050
const POOL: int = 4
## Distance low-pass of every positional sound: past the unit size the highs fall away (engine defaults: 5000 Hz, -24 dB).
const ATTEN_CUTOFF_HZ: float = 2400.0
const ATTEN_FILTER_DB: float = -14.0
## Positional one-shots share POOL_3D players instead of building one per sound.
const POOL_3D: int = 12
const WORLD_SFX_BUSES: Array[StringName] = [&"SFX", &"Footsteps", &"Combat", &"Environment"]
const CLIP_INTERVAL_MS := 60
const UI_CLIP_INTERVAL_MS := 45
const DISTRICT_STING := preload("res://assets/audio/craft/sfx_district_restored_sting.ogg")
## Reverb by place (A2): the buses that sound in the world share a room that grows with the walls round the head. The tier gate keeps
## Low dry; the four sides and the sky are sensed from the head height every REVERB_SENSE_SEC; REVERB_MASK is the world layer.
const REVERB_BUSES: Array[StringName] = [&"Footsteps", &"Combat", &"Environment"]
const REVERB_MIN_TIER: int = 1
const REVERB_SENSE_SEC: float = 0.25
const REVERB_HEAD_M: float = 1.6
const REVERB_RAY_M: float = 12.0
const REVERB_MASK: int = 1
const REVERB_DIRECTIONS: Array[Vector3] = [Vector3.UP, Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
const REVERB_WET_OPEN: float = 0.04
const REVERB_WET_CLOSED: float = 0.30
const REVERB_ROOM_OPEN: float = 0.35
const REVERB_ROOM_CLOSED: float = 0.70
const REVERB_FADE_SEC: float = 0.6
## Reverb zones (reverb_zone.gd): inside one, its preset replaces what the rays sense.
const ZONE_PRESETS: Dictionary = {
	&"room": {"wet": 0.28, "room_size": 0.45, "damping": 0.6},
	&"tunnel": {"wet": 0.45, "room_size": 0.95, "damping": 0.3},
	&"outdoors": {"wet": 0.04, "room_size": 0.35, "damping": 0.5},
}
## The wet street answers a shot: the far recording of the same gun, a moment after the last round of a burst. Silent under a roof.
const SHOT_ECHO: Dictionary[String, AudioStream] = {
	"pistol_fire": preload("res://assets/audio/sfx/weapons/pistol_distant.ogg"),
	"rifle_fire": preload("res://assets/audio/sfx/weapons/rifle_distant.ogg"),
	"shotgun_fire": preload("res://assets/audio/sfx/weapons/shotgun_distant.ogg"),
}
const SHOT_ECHO_SEC: float = 0.13
const SHOT_ECHO_DB: float = -14.0
const WIND_DB := -28.0
const PRESENCE_DB: Dictionary[StringName, float] = {
	# SFX itself stays free of effects: the buses that feed it carry the whole cut.
	&"UI": -2.25, &"Environment": -2.25, &"Footsteps": -1.25, &"Combat": -1.25, &"Ambient": -1.5,
}
const _DUCKER := preload("res://scripts/systems/audio_ducker.gd")

const IMPACT_INTERVAL_MS := 160
const IMPACT_LIMIT := 3
const DETAIL_DIR := "res://assets/audio/ambience/district_details/"
# Low-energy contact first, hard strike second.
const IMPACT_SOUNDS := {
	&"metal": [preload(DETAIL_DIR + "warehouses_metal_creak.ogg"), preload("res://assets/audio/sfx/step_clank.ogg")],
	&"wood": [preload(DETAIL_DIR + "school_desk_scrape.ogg"), preload("res://assets/audio/sfx/interact/item_drop.ogg")],
	&"debris": [preload(DETAIL_DIR + "gas_station_gravel_crunch.ogg"), preload("res://assets/audio/sfx/step_concrete.ogg")],
	&"puddle": [preload("res://assets/audio/sfx/step_puddle.ogg")],
}
# Start just before each transient in the 30-second district recordings.
const IMPACT_SLICES := {
	&"metal": Vector2(20.91, 0.98),
	&"wood": Vector2(9.26, 0.44),
	&"debris": Vector2(13.99, 0.54),
}
var _impact_ready_ms: Dictionary[StringName, int] = {}
var _impacts: Array[AudioStreamPlayer3D] = []
var _foley_rng := RandomNumberGenerator.new()
var _wind: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _action: AudioStreamPlayer
var _heartbeat: AudioStreamPlayer
var _breath: AudioStreamPlayer
var _echo: AudioStreamPlayer
var _echo_timer: Timer
var _last_shot_pitch := 0.0
var _pool: Array[AudioStreamPlayer] = []
var _envelopes: Dictionary[AudioStreamPlayer3D, Tween] = {}
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _emitters: Array[Node] = []
var _voice_limit: int = 24 if OS.has_feature("mobile") else 48
var _spatial_limit: int = spatial_voice_limit(OS.has_feature("mobile"))
var _recent_clips: Dictionary[String, Dictionary] = {}
var _reverbs: Array[AudioEffectReverb] = []
var _reverb_tween: Tween
var _enclosure: float = 0.0
var _zone: StringName = &""
var _rain_fade: Tween
var _rain_base_db := -40.0
var weather_trim_db := 0.0
var weather_duck_db := 0.0
var _sheltered := false
var _environment_reverb: AudioEffectReverb
var _storm := false
var _unlocked := false
var _app_paused := false
var _focus_lost := false
var _resume_fade: Tween
var _limiter: AudioEffectHardLimiter
var _normal_gain := 0.0
var _low_hp: bool = false
var _bg_muted: bool = false
var _pre_bg_master_mute: bool = false

static func spatial_voice_limit(mobile: bool) -> int:
	return 6 if mobile else POOL_3D

func _track_emitter(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		_emitters.append(node)

func _forget_emitter(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		_emitters.erase(node)
		if node is AudioStreamPlayer3D:
			_cancel_envelope(node)

## Count existing music, ambience and UI when admitting a new transient.
func is_unlocked() -> bool:
	return _unlocked

func is_suspended() -> bool:
	return _bg_muted

func has_voice_room(reserve: int = 0) -> bool:
	if _bg_muted:
		return false
	var limit := _voice_limit - maxi(reserve, 0)
	if _emitters.size() < limit:
		return true
	var active := 0
	for emitter in _emitters:
		if emitter.playing:
			active += 1
			if active >= limit:
				return false
	return true

func _is_pooled_voice(voice: Node) -> bool:
	if voice is AudioStreamPlayer3D:
		return voice in _pool_3d or _envelopes.has(voice)
	return voice is AudioStreamPlayer and voice in _pool

func _is_music_child(voice: Node) -> bool:
	var p := voice.get_parent()
	while p != null:
		if p == MusicManager:
			return true
		p = p.get_parent()
	return false

# A tell may displace a transient, never another attacker's tell. Prefer
# pooled foley over combat and leave persistent music and loops until last.
func admit_warning(host: Node) -> bool:
	if not _unlocked or _bg_muted:
		return false
	var now := Time.get_ticks_msec()
	if now - int(host.get_meta(&"last_warning_ms", -1000)) < 100:
		return false
	while not has_voice_room():
		var victim: Node = null
		var best_rank := 5
		for voice in _emitters:
			if not voice.playing or voice.is_in_group(&"attack_warnings"):
				continue
			var pooled := _is_pooled_voice(voice)
			var rank := 0 if pooled else 2
			if voice in [_wind, _rain, _action, _heartbeat, _breath] or _is_music_child(voice):
				rank = 4
			elif voice.bus in [&"Music", &"Combat", &"Ambient"]:
				rank += 1
			if rank < best_rank or (rank == best_rank and voice.volume_db < victim.volume_db):
				best_rank = rank
				victim = voice
		if victim == null:
			return false
		if victim is AudioStreamPlayer3D and _is_pooled_voice(victim):
			_release_voice(victim)
		elif victim.has_meta(&"tls_ephemeral"):
			# AUD-P1-06: Dispose evicted non-pooled UI players explicitly (stop() does not emit finished).
			victim.stop()
			victim.queue_free()
		else:
			victim.stop()
			if victim is AudioStreamPlayer and victim in _pool:
				victim.stream = null
	host.set_meta(&"last_warning_ms", now)
	$Ducker.duck_warning()
	return true

## AUD-P1-07: Enforce hard global voice cap before starting persistent beds/stems.
func ensure_voice_slot() -> bool:
	if _bg_muted:
		return false
	if has_voice_room():
		return true
	var victim: Node = null
	var best_rank := 4
	for voice in _emitters:
		if not voice.playing or voice.is_in_group(&"attack_warnings") or voice in [_wind, _rain, _action, _heartbeat, _breath] or _is_music_child(voice):
			continue
		var rank := 0 if _is_pooled_voice(voice) else (1 if voice.has_meta(&"tls_ephemeral") else 2)
		if rank < best_rank or (rank == best_rank and voice.volume_db < victim.volume_db):
			best_rank = rank
			victim = voice
	if victim == null:
		return false
	if victim is AudioStreamPlayer3D and _is_pooled_voice(victim):
		_release_voice(victim)
	elif victim.has_meta(&"tls_ephemeral"):
		victim.stop()
		victim.queue_free()
	else:
		victim.stop()
		if victim is AudioStreamPlayer and victim in _pool:
			victim.stream = null
	return true

## The player's own shot opens a small, quick gap in the score. A monster's warning and a sting go deeper and win over it.
func duck_for_shot() -> void:
	$Ducker.duck(-3.0, 0.14, 0.02)

## One voice for all guns: every round restarts the wait, so automatic fire gets one tail at its end instead of a pile of them.
func echo_shot(fire: AudioStream) -> void:
	if fire == null or not _unlocked or _bg_muted or _sheltered:
		return
	var path: String = fire.get_meta(&"clip_path", fire.resource_path)
	var tail: AudioStream = SHOT_ECHO.get(path.get_file().get_basename())
	if tail != null:
		_echo_timer.set_meta(&"tail", tail)
		_echo_timer.start()

func _play_echo() -> void:
	if not _unlocked or _bg_muted or _sheltered or not (_echo.playing or has_voice_room(2)):
		return
	_echo.stream = _echo_timer.get_meta(&"tail")
	_echo.volume_db = SHOT_ECHO_DB + detail_gain_db()
	_echo.pitch_scale = _foley_rng.randf_range(0.95, 1.05)
	_echo.play()

func _ready() -> void:
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for emitter in get_tree().root.find_children("*", kind, true, false):
			_track_emitter(emitter)
	get_tree().node_added.connect(_track_emitter)
	get_tree().node_removed.connect(_forget_emitter)
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The layout includes an unused legacy spelling alongside Ambient.
	var legacy_bus := AudioServer.get_bus_index(&"Ambience")
	if legacy_bus >= 0 and AudioServer.get_bus_index(&"Ambient") >= 0:
		AudioServer.remove_bus(legacy_bus)
	_rain = _make_player(&"Environment")
	_action = _make_player(&"Combat")
	_action.name = "ActionLayer"
	for i in POOL:
		var voice := _make_player()
		voice.finished.connect(func() -> void:
			if not voice.playing:
				voice.stream = null)
		_pool.append(voice)
	_echo = _make_player(&"Combat")
	_echo.name = "ShotEcho"
	_echo.process_mode = Node.PROCESS_MODE_PAUSABLE
	_echo_timer = Timer.new()
	_echo_timer.one_shot = true
	_echo_timer.wait_time = SHOT_ECHO_SEC
	_echo_timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	_echo_timer.timeout.connect(_play_echo)
	add_child(_echo_timer)
	_setup_reverb()
	var ducker := _DUCKER.new()
	ducker.name = "Ducker"
	add_child(ducker)
	_wind = _make_player(&"Environment")
	_wind.name = "WindLayer"
	_wind.stream = _force_loop(WIND_SFX)
	_wind.volume_db = WIND_DB
	# CONTENT UX / FINAL INTEGRATION wave: real mastered rain over metal
	# roofs/cars replaces the procedural white-noise placeholder.
	_rain.stream = _force_loop(RAIN_SFX)
	_rain.volume_db = -80.0
	# Wind and rain wait for the first input like the music: boot stays silent (X17).
	MusicManager.audio_unlocked.connect(func() -> void:
		_install_comfort_eq()
		_unlocked = true
		if ensure_voice_slot():
			_wind.play()
		_morph_weather())
	_action.volume_db = -80.0
	# Player-state loops (GDD low-HP tension cue): silent until HP<30%,
	# started/stopped once on threshold cross in _on_player_health, not
	# every frame - see _low_hp guard.
	_heartbeat = _make_player(&"Combat")
	_heartbeat.name = "HeartbeatLayer"
	_heartbeat.stream = _force_loop(HEARTBEAT_SFX)
	_heartbeat.volume_db = -6.0
	_breath = _make_player(&"Combat")
	_breath.name = "BreathLayer"
	_breath.stream = _force_loop(BREATH_SFX)
	_breath.volume_db = -6.0
	EventBus.game_state_changed.connect(_on_state_changed)
	EventBus.weather_changed.connect(_on_weather)
	EventBus.player_health_changed.connect(_on_player_health)
	EventBus.flashlight_state_changed.connect(_on_flashlight_toggled)
	EventBus.player_detected.connect(func(_id: StringName) -> void: _one_shot(PLAYER_DETECTED_SFX, -12.0, &"Combat"))
	# BaseMonster owns attack and death vocals at the source position.
	# Озвучка игровых событий (раньше были немыми).
	# Physical pickups already play their object-specific clip in ItemPickup3D.
	EventBus.purchase_success.connect(func(_id: StringName) -> void: _one_shot(PURCHASE_SUCCESS_SFX, -5.0, &"UI"))
	# Explicit purchase rejection belongs to UISFX; a second tone masks its meaning.
	EventBus.puzzle_solved.connect(func(_p: StringName, _d: StringName) -> void: _one_shot(PUZZLE_SOLVED_SFX, -6.0, &"UI"))
	EventBus.district_restored.connect(func(_a: StringName, _b: int) -> void:
		if not _has_ui_sting("district_restored_sting"):
			_one_shot(DISTRICT_STING, -4.0, &"UI"))
	# UISFX owns quest and boss feedback. Keep fallbacks only for optional stings.
	EventBus.achievement_unlocked.connect(func(_id: StringName) -> void:
		if not _has_ui_sting("achievement_sting"):
			_one_shot(preload("res://assets/audio/jingles/ach_unlock.ogg"), -6.0, &"UI"))
	EventBus.secret_found.connect(func(_id: StringName) -> void:
		if not _has_ui_sting("secret_discovery_sting"):
			_one_shot(preload("res://assets/audio/jingles/skill_unlock.ogg"), -8.0, &"UI"))
	EventBus.player_damaged.connect(_on_player_damaged)
	EventBus.ui_screen_opened.connect(func(_id: StringName) -> void:
		if not _has_ui_sting("menu_click"):
			_one_shot(PURCHASE_SUCCESS_SFX, -16.0, &"UI"))

# Install on first input. Leave reverb first on the world buses and ducking last on Ambient.
func _install_comfort_eq() -> void:
	for bus: StringName in PRESENCE_DB:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			continue
		var eq := AudioEffectEQ10.new()
		var cut: float = PRESENCE_DB[bus]
		eq.set_band_gain_db(6, cut * 0.35) # 2 kHz
		eq.set_band_gain_db(7, cut) # 4 kHz
		eq.set_band_gain_db(8, cut * 0.45) # 8 kHz
		AudioServer.add_bus_effect(index, eq, 0 if bus == &"Ambient" else -1)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_app_paused = true
		NOTIFICATION_APPLICATION_RESUMED:
			_app_paused = false
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focus_lost = true
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focus_lost = false
		_:
			return
	var suspended := _app_paused or _focus_lost
	if suspended == _bg_muted or not is_inside_tree():
		return
	_bg_muted = suspended
	if suspended:
		_pre_bg_master_mute = AudioServer.is_bus_mute(0)
		AudioServer.set_bus_mute(0, true)
		_finish_resume()
	for bed: AudioStreamPlayer in [_wind, _rain, _action, _heartbeat, _breath]:
		if is_instance_valid(bed) and (bed.playing or bed.stream_paused):
			bed.stream_paused = suspended
	suspension_changed.emit(suspended)
	if not suspended:
		if _unlocked and is_instance_valid(_wind) and not _wind.playing and not _wind.stream_paused and ensure_voice_slot():
			_wind.play()
		# Fade before the existing limiter, leaving every user slider untouched.
		if not _pre_bg_master_mute and AudioServer.get_bus_effect_count(0) > 0:
			_limiter = AudioServer.get_bus_effect(0, 0) as AudioEffectHardLimiter
			if _limiter != null:
				_normal_gain = _limiter.pre_gain_db
				_limiter.pre_gain_db = -60.0
				_resume_fade = create_tween().set_ignore_time_scale(true)
				_resume_fade.finished.connect(_finish_resume, CONNECT_ONE_SHOT)
				_resume_fade.tween_property(_limiter, "pre_gain_db", _normal_gain, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		AudioServer.set_bus_mute(0, _pre_bg_master_mute)

func _finish_resume() -> void:
	if is_instance_valid(_resume_fade) and _resume_fade.is_running():
		_resume_fade.kill()
	_resume_fade = null
	if _limiter != null:
		_limiter.pre_gain_db = _normal_gain
		_limiter = null

func _on_state_changed(state: int) -> void:
	if state == GameManager.GameState.MENU:
		_drain_world()

func _drain_world() -> void:
	for player in _pool:
		player.stop()
		player.stream = null
	for player in _pool_3d:
		_release_voice(player)
	for voice in _envelopes.keys():
		if is_instance_valid(voice):
			_release_voice(voice)
	_envelopes.clear()
	_recent_clips.clear()
	_impact_ready_ms.clear()
	_low_hp = false
	_heartbeat.stop()
	_breath.stop()
	_action.stop()
	_echo_timer.stop()
	_echo.stop()
	_echo.stream = null

func prepare_audio_shutdown() -> void:
	_unlocked = false
	_drain_world()
	_finish_resume()
	process_mode = Node.PROCESS_MODE_DISABLED
	if is_instance_valid(_reverb_tween) and _reverb_tween.is_running():
		_reverb_tween.kill()
	_reverb_tween = null
	if is_instance_valid(_rain_fade) and _rain_fade.is_running():
		_rain_fade.kill()
	_rain_fade = null
	for bed: AudioStreamPlayer in [_wind, _rain, _action, _heartbeat, _breath]:
		bed.stop()
		bed.stream = null

func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null and tree.node_added.is_connected(_track_emitter):
		tree.node_added.disconnect(_track_emitter)
	if tree != null and tree.node_removed.is_connected(_forget_emitter):
		tree.node_removed.disconnect(_forget_emitter)
	_emitters.clear()
	prepare_audio_shutdown()
	if _bg_muted:
		AudioServer.set_bus_mute(0, _pre_bg_master_mute)
		_bg_muted = false
	if EventBus != null:
		if EventBus.weather_changed.is_connected(_on_weather):
			EventBus.weather_changed.disconnect(_on_weather)
		if EventBus.player_health_changed.is_connected(_on_player_health):
			EventBus.player_health_changed.disconnect(_on_player_health)
		if EventBus.flashlight_state_changed.is_connected(_on_flashlight_toggled):
			EventBus.flashlight_state_changed.disconnect(_on_flashlight_toggled)
		if EventBus.player_damaged.is_connected(_on_player_damaged):
			EventBus.player_damaged.disconnect(_on_player_damaged)
	_pool.clear()
	_pool_3d.clear()
	_impacts.clear()
	_impact_ready_ms.clear()

static func _has_ui_sting(sting_name: String) -> bool:
	return ResourceLoader.exists("res://assets/audio/ui/ui_" + sting_name + ".ogg")

const LIGHT_DISRUPTED_SFX := preload("res://assets/audio/sfx/interact/fuse_box_close.ogg")
const PLAYER_DETECTED_SFX := preload("res://assets/audio/sfx/sfx_enemy_warn.ogg")
const PURCHASE_SUCCESS_SFX := preload("res://assets/audio/craft/sfx_ui_confirm_click.ogg")
const PUZZLE_SOLVED_SFX := preload("res://assets/audio/jingles/quest_complete.ogg")
const PLAYER_IMPACT_SFX := preload("res://assets/audio/sfx/sfx_hit.ogg")
const HURT_SFX := preload("res://assets/audio/sfx/sfx_hurt.ogg")
const WIND_SFX := preload("res://assets/audio/sfx/amb_wind.ogg")
const FLASHLIGHT_ON_SFX := preload("res://assets/audio/sfx/sfx_flashlight_on.ogg")
const FLASHLIGHT_OFF_SFX := preload("res://assets/audio/sfx/sfx_flashlight_off.ogg")
const RAIN_SFX := preload("res://assets/audio/one_shots/rain_on_metal_loop.ogg")
const THUNDER_NEAR_SFX := preload("res://assets/audio/one_shots/thunder_near.ogg")
const THUNDER_FAR_SFX := preload("res://assets/audio/one_shots/thunder_far.ogg")
const HEARTBEAT_SFX := preload("res://assets/audio/one_shots/heartbeat_low_loop.ogg")
const BREATH_SFX := preload("res://assets/audio/one_shots/breath_low_loop.ogg")
const LOW_HP_THRESHOLD: float = 0.30

## .import не в репозитории (см. .gitignore) - loop_mode/loop сбрасывается
## на дефолт на свежем клоне, тот же паттерн, что MusicDirector._force_loop().
static func _force_loop(s: AudioStream) -> AudioStream:
	if s is AudioStreamWAV:
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	elif s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	return s

func _on_player_health(ratio: float) -> void:
	var low := _unlocked and ratio < LOW_HP_THRESHOLD
	if low == _low_hp:
		return
	_low_hp = low
	if low:
		if ensure_voice_slot():
			_heartbeat.play()
		if ensure_voice_slot():
			_breath.play()
	else:
		_heartbeat.stop()
		_breath.stop()

## Щелчок фонаря: реальные сэмплы вместо процедурного клика.
func _on_flashlight_toggled(enabled: bool) -> void:
	_one_shot(FLASHLIGHT_ON_SFX if enabled else FLASHLIGHT_OFF_SFX, -10.0, &"Environment")

func _on_player_damaged(amount: float) -> void:
	if amount > 0.0 and is_finite(amount):
		# Separate chip damage from a heavy contact without raising the peak.
		_one_shot(PLAYER_IMPACT_SFX, lerpf(-12.0, -9.0, smoothstep(1.0, 24.0, amount)), &"Combat")

const SFX_DIR := "res://assets/audio/sfx/"

## bus: an SFX child (Footsteps, Combat, UI, Environment); plain SFX when nothing fits better.
func play_sfx(stream: AudioStream, volume_db: float = 0.0, bus: StringName = &"SFX") -> void:
	if stream:
		_one_shot(stream, volume_db, bus)

## Intensity is normalized contact speed. Share the spatial budget with combat.
func play_physics_impact(world_pos: Vector3, material_kind: StringName, intensity: float) -> void:
	if not world_pos.is_finite() or not is_finite(intensity) or intensity <= 0.0:
		return
	if not is_inside_tree() or get_tree().paused or not IMPACT_SOUNDS.has(material_kind):
		return
	var now := Time.get_ticks_msec()
	if now < _impact_ready_ms.get(material_kind, 0) or _impacts.size() >= IMPACT_LIMIT:
		return
	if not _unlocked or not has_voice_room(2):
		return
	var voice := _take_player_3d()
	if voice == null:
		return
	var strength := minf(intensity, 1.0)
	var takes: Array = IMPACT_SOUNDS[material_kind]
	var hard := strength >= 0.55 and takes.size() > 1
	var clip: AudioStream = takes[1] if hard else takes[0]
	voice.bus = &"Environment"
	if not admit_clip(clip, voice):
		return
	voice.stream = clip
	_spatial_profile(voice, clip)
	voice.global_position = world_pos
	voice.volume_db = lerpf(-28.0, -11.0, sqrt(strength)) + detail_gain_db()
	voice.max_db = voice.volume_db
	voice.pitch_scale = lerpf(0.99, 1.01, strength) + _foley_rng.randf_range(-0.05, 0.05)
	_impacts.append(voice)
	_impact_ready_ms[material_kind] = now + IMPACT_INTERVAL_MS
	if not hard and IMPACT_SLICES.has(material_kind):
		play_foley_slice(voice, IMPACT_SLICES[material_kind])
	else:
		voice.play()

## The span is (offset, duration) in source seconds. Fade both cut edges.
func play_foley_slice(voice: AudioStreamPlayer3D, span: Vector2) -> void:
	if not _unlocked or _bg_muted:
		return
	_cancel_envelope(voice)
	var gain := voice.volume_db
	var duration := span.y / voice.pitch_scale
	voice.volume_db = -70.0
	voice.play(span.x)
	var envelope := voice.create_tween()
	_envelopes[voice] = envelope
	envelope.tween_property(voice, "volume_db", gain, 0.025)
	envelope.tween_interval(duration * 0.65 - 0.025)
	envelope.tween_property(voice, "volume_db", -70.0, duration * 0.35)
	envelope.finished.connect(_release_voice.bind(voice), CONNECT_ONE_SHOT)

func _cancel_envelope(voice: AudioStreamPlayer3D) -> void:
	var tw: Tween = _envelopes.get(voice)
	_envelopes.erase(voice)
	if is_instance_valid(tw) and tw.is_running():
		tw.kill()

func _release_voice(voice: AudioStreamPlayer3D) -> void:
	_cancel_envelope(voice)
	voice.stop()
	voice.stream = null
	if voice in _impacts:
		_impacts.erase(voice)
		voice.max_db = 3.0

## Positional one-shot. Every current caller is a combat sound (weapons, monster
## cues, hits, player hurt), so Combat is the default; pass &"Environment" for props. Returns the pooled player that took it.
func play_sound_3d(stream: AudioStream, position: Vector3, volume_db: float = 0.0, bus: StringName = &"Combat", span := Vector2.ZERO, authored_pitch := 0.0) -> AudioStreamPlayer3D:
	# Player3D requests the legacy creature grunt just before player_damaged.
	# Wait for confirmed damage and play only the dry impact above.
	if bus == &"Combat" and stream == HURT_SFX:
		return null
	if stream == null or not position.is_finite() or not is_inside_tree() or _bg_muted:
		return null
	var player := _take_player_3d() if has_voice_room(0 if bus == &"Combat" else 2) else null
	bus = _resolve_sfx_bus(bus)
	if player == null and _unlocked and bus == &"Combat" and _weapon_fire(stream):
		player = _shot_victim()
	if player == null:
		return null
	# Route idle voices before unlock. Leave a victim untouched until the
	# duplicate filter accepts the new shot (victims are always world SFX).
	if not player.playing:
		player.bus = &"Environment" if bus == &"SFX" else bus
	if not _unlocked:
		return player
	if not admit_clip(stream, player):
		return null
	if player.playing:
		_release_voice(player)
		player.bus = bus
	player.stream = stream
	_spatial_profile(player, stream)
	_mix_one_shot(player, bus, volume_db)
	# A vocal has an authored register. Set it before a timed source slice starts.
	if authored_pitch > 0.0:
		var path: String = stream.get_meta(&"clip_path", stream.resource_path)
		if not path.ends_with("_step.ogg"):
			player.pitch_scale = authored_pitch
	player.global_position = position
	if span == Vector2.ZERO:
		player.play()
	else:
		play_foley_slice(player, span)
	return player

func _weapon_fire(stream: AudioStream) -> bool:
	var path: String = stream.get_meta(&"clip_path", stream.resource_path)
	return path.begins_with(SFX_DIR + "weapons/") and path.ends_with("_fire.ogg")

# Prefer the oldest impact or environmental cue. A rifle tail lasts longer
# than six fire intervals, so a pool of just shots must also be recyclable.
func _shot_victim() -> AudioStreamPlayer3D:
	var tail: AudioStreamPlayer3D = null
	for voice in _pool_3d:
		if not voice.playing or voice.stream_paused or voice.has_meta(&"vocal_owner") or voice.is_in_group(&"attack_warnings"):
			continue
		if voice.bus in [&"Environment", &"Footsteps"] or (voice.bus == &"Combat" and not _weapon_fire(voice.stream)):
			return voice
		if tail == null and voice.bus == &"Combat":
			tail = voice
	return tail

# Set every distance control on reuse, including the close-field gain cap.
func _spatial_profile(voice: AudioStreamPlayer3D, stream: AudioStream) -> void:
	# Keep the bounded pool in playback order, independent of pitch and slice offsets.
	_pool_3d.erase(voice)
	_pool_3d.append(voice)
	var path: String = stream.get_meta(&"clip_path", stream.resource_path)
	var cue := path.get_file().get_basename()
	var reach := Vector2(3.5, 36.0)
	if cue.ends_with("_fire") or cue.ends_with("_distant") or cue.begins_with("shot_") or cue == "sfx_shoot":
		reach = Vector2(8.0, 112.0)
	elif cue.ends_with("_roar") or cue.ends_with("_scream") or cue.ends_with("_sting"):
		reach = Vector2(6.5, 86.0)
	elif cue.ends_with("_step") or voice.bus == &"Footsteps":
		reach = Vector2(2.8, 24.0)
	elif cue.begins_with("mon_") or cue.begins_with("monster_"):
		reach = Vector2(4.5, 54.0)
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	voice.unit_size = reach.x
	voice.max_distance = reach.y
	# Tame point-blank calls without reducing the reach of a distant warning.
	voice.max_db = -5.0 if cue.ends_with("_scream") or cue.ends_with("_roar") else 0.0

func _take_player_3d() -> AudioStreamPlayer3D:
	for pooled in _pool_3d:
		if not pooled.playing and not pooled.stream_paused:
			_cancel_envelope(pooled)
			if pooled.has_meta(&"vocal_owner"):
				pooled.remove_meta(&"vocal_owner")
			return pooled
	if _pool_3d.size() < _spatial_limit:
		var fresh := AudioStreamPlayer3D.new()
		fresh.process_mode = Node.PROCESS_MODE_PAUSABLE
		fresh.max_distance = 52.0
		fresh.unit_size = 5.0
		fresh.attenuation_filter_cutoff_hz = ATTEN_CUTOFF_HZ
		fresh.attenuation_filter_db = ATTEN_FILTER_DB
		add_child(fresh)
		fresh.finished.connect(_release_voice.bind(fresh))
		_pool_3d.append(fresh)
		return fresh
	return null

func _setup_reverb() -> void:
	for bus in REVERB_BUSES:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0 and AudioServer.get_bus_effect_count(index) > 0:
			var reverb := AudioServer.get_bus_effect(index, 0) as AudioEffectReverb
			if reverb != null:
				_reverbs.append(reverb)
				if bus == &"Environment":
					_environment_reverb = reverb
	_apply_reverb_tier(int(SettingsManager.get_setting("graphics_tier", 2)))
	EventBus.settings_changed.connect(func(key: String, value: Variant) -> void:
		if key == "graphics_tier":
			_apply_reverb_tier(int(value)))
	var timer := Timer.new()
	timer.process_callback = Timer.TIMER_PROCESS_PHYSICS
	timer.wait_time = REVERB_SENSE_SEC
	timer.timeout.connect(_sense_reverb)
	add_child(timer)
	timer.start()

func _apply_reverb_tier(tier: int) -> void:
	for bus in REVERB_BUSES:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0 and AudioServer.get_bus_effect_count(index) > 0:
			AudioServer.set_bus_effect_enabled(index, 0, tier >= REVERB_MIN_TIER)

## The share of the five rays (sky and four sides, REVERB_RAY_M long) that meet the world from the player's head. The query needs the
## physics step, hence the physics timer.
var _reverb_ray := PhysicsRayQueryParameters3D.new()
var _reverb_actor := RID()

func _sense_reverb() -> void:
	var player := get_tree().get_first_node_in_group("player") as CollisionObject3D
	if player == null:
		_set_shelter(false)
		return
	var head: Vector3 = player.global_position + Vector3.UP * REVERB_HEAD_M
	_set_shelter(_zone in [&"room", &"tunnel"] or (_zone == &"" and DistrictArchitect11.interior_at(self, head)))
	if _zone != &"":
		return
	var space := player.get_world_3d().direct_space_state
	var hits: int = 0
	if _reverb_actor != player.get_rid():
		_reverb_actor = player.get_rid()
		_reverb_ray.exclude = [_reverb_actor]
		_reverb_ray.collision_mask = REVERB_MASK
	_reverb_ray.from = head
	for direction in REVERB_DIRECTIONS:
		_reverb_ray.to = head + direction * REVERB_RAY_M
		if not space.intersect_ray(_reverb_ray).is_empty():
			hits += 1
	set_enclosure(float(hits) / REVERB_DIRECTIONS.size())

## 0 is open sky, 1 is walled in: the reverbs follow it over REVERB_FADE_SEC so a doorway does not click. The same amount again keeps the
## running fade: restarting it on every sensing tick would stretch the fade to a crawl.
func set_enclosure(amount: float) -> void:
	var closed: float = clampf(amount, 0.0, 1.0)
	if is_equal_approx(closed, _enclosure):
		return
	_enclosure = closed
	if is_instance_valid(_reverb_tween) and _reverb_tween.is_running():
		_reverb_tween.kill()
	_reverb_tween = create_tween().set_parallel(true)
	_reverb_tween.finished.connect(func() -> void: _reverb_tween = null, CONNECT_ONE_SHOT)
	for reverb in _reverbs:
		_reverb_tween.tween_property(reverb, "wet", lerpf(REVERB_WET_OPEN, REVERB_WET_CLOSED, closed), REVERB_FADE_SEC)
		_reverb_tween.tween_property(reverb, "room_size", lerpf(REVERB_ROOM_OPEN, REVERB_ROOM_CLOSED, closed), REVERB_FADE_SEC)

## A reverb zone took the player in: its preset fades in and the rays stop deciding. Leaving gives the reverb back to them (the next sensing
## tick sees an enclosure it has not applied and fades to it).
func enter_reverb_zone(preset: StringName) -> void:
	if not ZONE_PRESETS.has(preset):
		return
	_zone = preset
	if is_instance_valid(_reverb_tween) and _reverb_tween.is_running():
		_reverb_tween.kill()
	_reverb_tween = create_tween().set_parallel(true)
	_reverb_tween.finished.connect(func() -> void: _reverb_tween = null, CONNECT_ONE_SHOT)
	var values: Dictionary = ZONE_PRESETS[preset]
	for reverb in _reverbs:
		for property: String in values:
			if reverb == _environment_reverb and property == "damping":
				continue
			_reverb_tween.tween_property(reverb, property, float(values[property]), REVERB_FADE_SEC)

func exit_reverb_zone(preset: StringName) -> void:
	if _zone == preset:
		_zone = &""
		_enclosure = -1.0

func _make_player(bus: StringName = &"SFX") -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = _resolve_sfx_bus(bus)
	add_child(p)
	return p

func play_thunder() -> void:
	if not _unlocked or not _storm or get_tree().paused or not GameManager.is_playing():
		return
	var clap: AudioStream = THUNDER_NEAR_SFX if _foley_rng.randf() < 0.4 else THUNDER_FAR_SFX
	_one_shot(clap, -6.0 + weather_trim_db, &"Environment")

func _set_shelter(inside: bool) -> void:
	if inside != _sheltered:
		_sheltered = inside
		_morph_weather()

func _morph_weather() -> void:
	if is_instance_valid(_rain_fade) and _rain_fade.is_running():
		_rain_fade.kill()
	var trim := -14.0 if _sheltered else 0.0
	_rain_fade = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_rain_fade.finished.connect(func() -> void: _rain_fade = null, CONNECT_ONE_SHOT)
	_rain_fade.tween_property(self, "weather_trim_db", trim, REVERB_FADE_SEC)
	# MusicManager supplies outdoor rain. Bring up the roof texture only under cover.
	var roof := _unlocked and _storm and _sheltered
	if roof and not _rain.playing and not _rain.stream_paused and ensure_voice_slot():
		_rain.play()
		_rain.stream_paused = _bg_muted
	_rain_fade.tween_property(_rain, "volume_db", _rain_base_db if roof else -80.0, REVERB_FADE_SEC)
	if not roof:
		_rain_fade.tween_callback(_rain.stop).set_delay(REVERB_FADE_SEC)
	_rain_fade.tween_property(_wind, "volume_db", WIND_DB + trim, REVERB_FADE_SEC)
	if _environment_reverb != null:
		# Pull the direct sound back as the darker room reflections take over.
		_rain_fade.tween_property(_environment_reverb, "dry", 0.87 if _sheltered else 1.0, REVERB_FADE_SEC)
		_rain_fade.tween_property(_environment_reverb, "damping", 0.94 if _sheltered else 0.74, REVERB_FADE_SEC)

func _on_weather(_w: int, _name: String, _fog: float, rain: float) -> void:
	_rain_base_db = maxf(-80.0, linear_to_db(clampf(rain, 0.0001, 1.0)) - 17.0)
	_storm = _w == WeatherSystem.Weather.STORM
	_morph_weather()

func _one_shot(stream: AudioStream, vol: float, bus: StringName) -> void:
	if stream == null or not has_voice_room():
		return
	bus = _resolve_sfx_bus(bus)
	for p in _pool:
		if not p.playing:
			# Non-spatial SFX share the dry, filtered UI send.
			p.bus = &"UI" if bus == &"SFX" else bus
			if not _unlocked or not admit_clip(stream, p):
				return
			p.stream = stream
			_mix_one_shot(p, bus, vol)
			p.play()
			return

func _resolve_sfx_bus(bus: StringName) -> StringName:
	if AudioServer.get_bus_index(bus) >= 0:
		return bus
	return &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"

# Footsteps and pooled cues share a five percent linear variation.
func detail_gain_db() -> float:
	return linear_to_db(_foley_rng.randf_range(0.95, 1.05))

func _mix_one_shot(voice: Node, bus: StringName, gain_db: float) -> void:
	# Older callers still request a +9 dB boost for UI stingers.
	voice.volume_db = minf(gain_db, 0.0) if bus == &"UI" else gain_db
	voice.pitch_scale = 1.0
	if bus in WORLD_SFX_BUSES or voice.stream.resource_path.begins_with(SFX_DIR + "interact/"):
		voice.volume_db += detail_gain_db()
		voice.pitch_scale = _foley_rng.randf_range(0.95, 1.05)
		if bus == &"Combat" and _weapon_fire(voice.stream):
			if absf(voice.pitch_scale - _last_shot_pitch) < 0.015:
				voice.pitch_scale = _last_shot_pitch + (0.02 if _last_shot_pitch < 1.0 else -0.02)
			_last_shot_pitch = voice.pitch_scale

# A pickup or hit may arrive through both a spatial voice and a UI signal.
# Cancelled, freed voices have no tail. Pooled voices retain the full window.
func admit_clip(stream: AudioStream, voice: Node) -> bool:
	# A restoration lasts six seconds, far longer than the button debounce.
	if stream == DISTRICT_STING:
		for emitter in _emitters:
			if emitter.playing and emitter.stream == stream:
				return false
	var key: String = stream.get_meta(&"clip_path", stream.resource_path)
	if key.is_empty():
		key = str(stream.get_instance_id())
	var now := Time.get_ticks_msec()
	for recent: String in _recent_clips.keys():
		if _recent_clips[recent].until_ms <= now:
			_recent_clips.erase(recent)
	if _recent_clips.has(key) and is_instance_valid(_recent_clips[key].voice):
		return false
	var interval := UI_CLIP_INTERVAL_MS if voice.bus == &"UI" else CLIP_INTERVAL_MS
	_recent_clips[key] = {"until_ms": now + interval, "voice": voice}
	if voice.bus == &"Footsteps" and voice is AudioStreamPlayer3D and voice not in _pool_3d:
		_vary_stride.call_deferred(voice, stream)
	return true

# The dedicated player sets its gait pitch after admission. Add 3.5% to its
# 1–1.5% spread around that gait, leaving pooled footfalls on their own mix.
func _vary_stride(voice: AudioStreamPlayer3D, stream: AudioStream) -> void:
	if is_instance_valid(voice) and voice.is_inside_tree() and voice.stream == stream and voice.playing:
		voice.pitch_scale *= _foley_rng.randf_range(0.965, 1.035)

func _buf(seconds: float) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(int(seconds * MIX))
	return b

func _wrap(b: PackedByteArray) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = MIX
	s.stereo = false
	s.data = b
	return s

func _gen_click() -> AudioStreamWAV:
	var b := _buf(0.05)
	for i in b.size():
		var t := float(i) / float(MIX)
		var env := 1.0 - float(i) / float(b.size())
		var v := sin(t * 1800.0 * TAU) * env
		b[i] = clampi(int(128.0 + v * 120.0), 0, 255)
	return _wrap(b)

## Последовательность тонов с затуханием каждой ноты (для UI/событий).
func _gen_notes(freqs: Array, note_dur: float = 0.09, amp: float = 110.0) -> AudioStreamWAV:
	var per: int = int(note_dur * MIX)
	var b := PackedByteArray()
	b.resize(per * freqs.size())
	var idx: int = 0
	for f_v in freqs:
		var f: float = float(f_v)
		for i in per:
			var t := float(i) / float(MIX)
			var env := 1.0 - float(i) / float(per)
			var v := sin(t * f * TAU) * env * env
			b[idx] = clampi(int(128.0 + v * amp), 0, 255)
			idx += 1
	return _wrap(b)

func _gen_pickup() -> AudioStreamWAV:
	return _gen_notes([880.0, 1320.0], 0.06)

func _gen_fanfare() -> AudioStreamWAV:
	return _gen_notes([523.0, 659.0, 784.0, 1047.0], 0.12)

func _gen_chime() -> AudioStreamWAV:
	return _gen_notes([1047.0, 1568.0], 0.18, 90.0)

func _gen_powerup() -> AudioStreamWAV:
	return _gen_notes([392.0, 523.0, 659.0, 880.0], 0.14)

func _gen_error() -> AudioStreamWAV:
	return _gen_notes([196.0, 165.0], 0.13, 95.0)

func _gen_boom() -> AudioStreamWAV:
	var b := _buf(1.4)
	var prev := 128
	for i in b.size():
		var t := float(i) / float(MIX)
		var env := exp(-t * 2.0)
		var n := randi() % 256
		prev = (prev * 2 + n) / 3
		var v := sin(t * (46.0 - t * 8.0) * TAU) * env
		v += (float(prev) / 255.0 - 0.5) * 0.5 * env
		b[i] = clampi(int(128.0 + v * 150.0), 0, 255)
	return _wrap(b)
