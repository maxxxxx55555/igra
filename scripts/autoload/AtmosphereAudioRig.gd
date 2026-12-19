extends Node
## Spatial one-shot effects for footsteps, repairs and boss telegraphs.

const DREAD_INTERVAL_MS := 15000
const DREAD_CUES: Array[AudioStream] = [
	preload("res://assets/audio/sfx/monster_watcher_breath.ogg"),
	preload("res://assets/audio/ambience/district_details/suburbs_porch_creak.ogg"),
	preload("res://assets/audio/ambience/district_details/warehouses_chain_rattle.ogg"),
	preload("res://assets/audio/ambience/district_details/park_branch_snap.ogg"),
]
# Offset and duration of each isolated detail. The breath is already a one-shot.
const DREAD_SLICES := [Vector2.ZERO, Vector2(17.21, 1.8), Vector2(23.90, 0.95), Vector2(18.90, 0.72)]
var _dread_voice: AudioStreamPlayer3D
var _dread_ready_ms := 0
var _last_dread := -1

# Short spatial accents over the continuous district bed. Start and length in seconds.
const DISTRICT_ACCENTS := {
	"suburbs": [["suburbs_porch_creak", Vector2(17.21, 1.80)]],
	"residential": [["residential_window_rattle", Vector2(8.93, 0.84)]],
	"park": [["park_bare_trees_wind", Vector2(10.5, 2.4)], ["park_branch_snap", Vector2(18.90, 0.72)]],
	"school": [["school_locker_slam", Vector2(5.89, 0.94)]],
	"hospital": [["hospital_gurney_wheels", Vector2(14.93, 1.1)], ["hospital_monitor_beep", Vector2(6.9, 0.9)],
		["hospital_elevator_distant", Vector2(27.0, 1.9)]],
	"gas_station": [["gas_station_gravel_crunch", Vector2(13.99, 0.54)]],
	"police": [["police_radio_static", Vector2(19.90, 0.78)], ["police_boots_concrete", Vector2(18.8, 1.4)]],
	"warehouses": [["warehouses_chain_rattle", Vector2(23.90, 0.95)], ["warehouses_metal_creak", Vector2(3.1, 1.4)]],
	"industrial": [["industrial_pipe_hiss", Vector2(20.3, 1.7)]],
	"substation": [["industrial_vent_rattle", Vector2(18.15, 1.0)]],
	"power_station": [["power_station_cooling_fan", Vector2(16.53, 1.1)], ["power_station_hv_whine", Vector2(9.4, 2.2)]],
}
var _accent_district := ""
var _accent_delay := 0.0
var _accent_index := 0
var _accent_voice: AudioStreamPlayer3D

const RATE: int = 11025
const CUES: Array[StringName] = [&"asphalt", &"metal", &"gravel", &"spark", &"surge"]
## Wave 3: the wet night boot steps of the owner's reference.
const CANON_DIR: String = "res://assets/audio/menu_canon/"
const STEP_FILES: Array[String] = [
	"sfx_step_wet_asphalt_01.ogg",
	"sfx_step_wet_asphalt_02.ogg",
	"sfx_step_wet_asphalt_03.ogg",
]

@export_range(3, 24) var effect_voices: int = 10
@export var ogg_paths: Dictionary[StringName, String] = {}

var _sounds: Dictionary[StringName, AudioStream] = {}
var _steps: Array[AudioStream] = []
var _step_bag: Array[int] = []
var _last_step: int = -1
var _last_step_pitch := -1.0
var _effects: Array[AudioStreamPlayer3D] = []
var _priorities: PackedInt32Array = PackedInt32Array()
var _ages: PackedInt64Array = PackedInt64Array()
var _serial: int = 0
var _director: Node
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	for bus: StringName in [&"Music", &"SFX"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var index: int = AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus)
			AudioServer.set_bus_send(index, &"Master")
	_rng.seed = 916371
	for cue: StringName in CUES:
		_sounds[cue] = _load_sound(cue)
	for file: String in STEP_FILES:
		var path: String = CANON_DIR + file
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStream
			if stream != null:
				_steps.append(stream)
	_rng.randomize()
	_accent_voice = _new_emitter()
	_accent_voice.bus = &"Environment"
	_accent_voice.unit_size = 6.0
	_dread_voice = _new_emitter()
	_dread_voice.bus = &"Ambient"
	_dread_voice.attenuation_filter_cutoff_hz = 6200.0
	_dread_voice.attenuation_filter_db = -9.0
	for i: int in range(effect_voices):
		_effects.append(_new_emitter())
		_priorities.append(0)
		_ages.append(0)
	get_tree().node_added.connect(_on_node_added)
	_sync_director()
	AudioManager.suspension_changed.connect(_on_suspension_changed)
	EventBus.game_state_changed.connect(_on_state_changed)

func _process(delta: float) -> void:
	if not GameManager.is_playing() or get_tree().paused or not AudioManager.is_unlocked() or AudioManager.is_suspended():
		return
	var district := DistrictManager.current_district
	if district != _accent_district:
		_accent_voice.stop()
		_accent_voice.stream = null
		_accent_district = district
		_accent_index = 0
		_accent_delay = _rng.randf_range(2.5, 4.5)
	_accent_delay -= delta
	if _accent_delay > 0.0 or not DISTRICT_ACCENTS.has(district):
		return
	_accent_delay = 2.0
	if _dread_voice.playing or _accent_voice.playing or not AudioManager.has_voice_room(2):
		return
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if player == null:
		return
	var cues: Array = DISTRICT_ACCENTS[district]
	var cue: Array = cues[_accent_index]
	_accent_index = (_accent_index + 1) % cues.size()
	_accent_delay = _rng.randf_range(19.0, 32.0) if cues.size() == 1 else _rng.randf_range(12.0, 22.0)
	_accent_voice.stream = load(AudioManager.DETAIL_DIR + String(cue[0]) + ".ogg")
	var offset := Vector3.FORWARD.rotated(Vector3.UP, _rng.randf_range(0.0, TAU))
	_accent_voice.global_position = player.global_position + offset * _rng.randf_range(6.0, 10.0) + Vector3.UP
	_accent_voice.volume_db = _rng.randfn(-17.0, 0.8)
	_accent_voice.volume_db = clampf(_accent_voice.volume_db, -19.0, -15.0)
	_accent_voice.max_db = _accent_voice.volume_db
	_accent_voice.pitch_scale = _rng.randf_range(0.955, 1.045)
	AudioManager.play_foley_slice(_accent_voice, cue[1])

func _on_state_changed(state: int) -> void:
	if state == GameManager.GameState.MENU:
		_dread_ready_ms = 0
		_drain()

func _on_suspension_changed(suspended: bool) -> void:
	if suspended:
		_drain()

func _drain() -> void:
	_accent_district = ""
	_accent_voice.stop()
	_accent_voice.stream = null
	_dread_voice.stop()
	_dread_voice.stream = null
	for emitter in _effects:
		emitter.stop()
		emitter.stream = null

func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null and tree.node_added.is_connected(_on_node_added):
		tree.node_added.disconnect(_on_node_added)
	if is_instance_valid(_director):
		_connect_cues(_director, false)
	_director = null
	_drain()
	_sounds.clear()
	_steps.clear()

func _on_node_added(node: Node) -> void:
	if node.has_signal(&"survival_changed") and node.has_signal(&"boss_telegraph"):
		_sync_director.call_deferred()

func set_bus_gain(bus: StringName, gain: float) -> void:
	if bus not in [&"Master", &"Music", &"SFX"] or not is_finite(gain):
		return
	var index: int = AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(clampf(gain, 0.0001, 1.0)))

func _sync_director() -> void:
	if not is_inside_tree():
		return
	var next: Node = get_tree().get_first_node_in_group(&"gameplay_director")
	if not is_instance_valid(_director):
		_director = null
	if next != _director:
		if _director != null:
			_connect_cues(_director, false)
		_director = next
		if _director != null:
			_connect_cues(_director, true)

func _connect_cues(source: Node, enabled: bool) -> void:
	var cues: Dictionary[StringName, Callable] = {
		&"repair_spark": play_repair_spark,
		&"boss_telegraph": play_boss_telegraph,
	}
	for cue: StringName in cues:
		if source.has_signal(cue):
			var callback: Callable = cues[cue]
			if enabled and not source.is_connected(cue, callback):
				source.connect(cue, callback)
			elif not enabled and source.is_connected(cue, callback):
				source.disconnect(cue, callback)

func _new_emitter() -> AudioStreamPlayer3D:
	var emitter: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	emitter.bus = &"SFX"
	emitter.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	emitter.unit_size = 2.5
	emitter.max_distance = 48.0
	add_child(emitter)
	emitter.top_level = true
	return emitter

## The director chooses darkness and placement. One reusable voice preserves the tail.
func play_dark_dread_cue(world_pos: Vector3) -> void:
	if not world_pos.is_finite() or not is_node_ready() or get_tree().paused or not AudioManager.is_unlocked() or AudioManager.is_suspended():
		return
	var now := Time.get_ticks_msec()
	if now < _dread_ready_ms or _dread_voice.playing or not AudioManager.has_voice_room(2):
		return
	var pick := _rng.randi_range(0, DREAD_CUES.size() - 1)
	if pick == _last_dread:
		pick = (pick + 1) % DREAD_CUES.size()
	if not AudioManager.admit_clip(DREAD_CUES[pick], _dread_voice):
		return
	_last_dread = pick
	_dread_voice.stream = DREAD_CUES[_last_dread]
	_dread_voice.global_position = world_pos
	_dread_voice.volume_db = -16.0 + _rng.randf_range(-1.5, 0.5)
	_dread_voice.max_db = _dread_voice.volume_db
	_dread_voice.pitch_scale = _rng.randf_range(0.95, 1.05)
	var span: Vector2 = DREAD_SLICES[pick]
	if span == Vector2.ZERO:
		_dread_voice.play()
	else:
		AudioManager.play_foley_slice(_dread_voice, span)
	_dread_ready_ms = now + DREAD_INTERVAL_MS

func play_footstep(at: Vector3, surface: StringName = &"asphalt") -> void:
	var pitch := _rng.randf_range(0.95, 1.05)
	if absf(pitch - _last_step_pitch) < 0.015:
		pitch = _last_step_pitch + (0.02 if _last_step_pitch < 1.0 else -0.02)
	_last_step_pitch = pitch
	# Wave 3: on asphalt the boot steps are the three wet-night files of the
	# owner's reference. The next step is never the same file twice in a row
	# and the pitch wanders inside 0.95..1.05, so a walk never machine-guns.
	if surface == &"asphalt" and _steps.size() >= 2:
		if _step_bag.is_empty():
			_step_bag.assign(range(_steps.size()))
			_step_bag.shuffle()
			if _step_bag.back() == _last_step:
				_step_bag.push_front(_step_bag.pop_back())
		var pick: int = _step_bag.pop_back()
		_last_step = pick
		_play_at(&"asphalt", at, -8.0, pitch, 1, _steps[pick])
		return
	var cue: StringName = surface if surface in [&"gravel", &"metal"] else &"asphalt"
	_play_at(cue, at, -8.0, pitch, 1)

func play_repair_spark(at: Vector3) -> void:
	_play_at(&"spark", at, -7.0, _rng.randf_range(0.95, 1.05), 2)

func play_boss_telegraph(at: Vector3) -> void:
	_play_at(&"surge", at, -3.0, 1.0, 3)

func _play_at(cue: StringName, at: Vector3, gain_db: float, pitch: float, priority: int, stream_override: AudioStream = null) -> void:
	if not at.is_finite() or not AudioManager.is_unlocked() or AudioManager.is_suspended() or get_tree().paused:
		return
	var room := AudioManager.has_voice_room(0 if priority == 3 else 2)
	if not room and priority < 3:
		return
	var slot: int = -1
	for i: int in range(_effects.size()):
		if not _effects[i].playing:
			if room:
				slot = i
				break
			continue
		if _priorities[i] > priority:
			continue
		if slot < 0 or _priorities[i] < _priorities[slot] or (_priorities[i] == _priorities[slot] and _ages[i] < _ages[slot]):
			slot = i
	if slot >= 0:
		var emitter: AudioStreamPlayer3D = _effects[slot]
		var clip: AudioStream = stream_override if stream_override != null else _sounds[cue]
		if not AudioManager.admit_clip(clip, emitter):
			return
		emitter.stop()
		emitter.bus = &"Footsteps" if priority == 1 else (&"Environment" if priority == 2 else &"Combat")
		emitter.stream = clip
		emitter.global_position = at
		emitter.volume_db = gain_db + (_rng.randf_range(-1.5, 0.5) if priority < 3 else 0.0)
		emitter.pitch_scale = pitch
		_priorities[slot] = priority
		_serial += 1
		_ages[slot] = _serial
		emitter.play()

func _load_sound(cue: StringName) -> AudioStream:
	var path: String = ogg_paths.get(cue, "")
	if path.is_empty() and cue in [&"metal", &"gravel"]:
		path = "res://assets/audio/sfx/footsteps/%s_walk.ogg" % cue
	if not path.is_empty() and ResourceLoader.exists(path):
		var imported: AudioStreamOggVorbis = load(path) as AudioStreamOggVorbis
		if imported != null:
			var copy: AudioStreamOggVorbis = imported.duplicate() as AudioStreamOggVorbis
			copy.loop = false
			copy.set_meta(&"clip_path", path)
			return copy
	var length_s: float = 0.30
	if cue == &"surge":
		length_s = 0.86
	var count: int = roundi(length_s * RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var smooth_noise: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / RATE
		var noise: float = _rng.randf_range(-1.0, 1.0)
		smooth_noise += 0.18 * (noise - smooth_noise)
		var s: float = 0.0
		match cue:
			&"metal":
				s = exp(-18.0 * t) * (0.40 * sin(1900.0 * t) + 0.26 * sin(3120.0 * t)) + 0.33 * noise * exp(-70.0 * t)
			&"gravel":
				s = smooth_noise * exp(-13.0 * t) + noise * exp(-18.0 * t) * (0.31 + 0.26 * sin(170.0 * t))
			&"spark":
				s = (noise - smooth_noise) * exp(-17.0 * t) * pow(absf(cos(95.0 * t)), 7.0)
			&"surge":
				s = 0.55 * sin(TAU * (110.0 * t + 94.0 * t * t)) + 0.17 * sin(TAU * 221.0 * t)
				s *= sin(PI * t / length_s)
			_:
				s = 0.55 * exp(-24.0 * t) * sin(TAU * (62.0 * t + 0.32 * (1.0 - exp(-30.0 * t))))
				s += 0.75 * smooth_noise * exp(-21.0 * t)
		s *= clampf(t * 500.0, 0.0, 1.0) * clampf((length_s - t) * 150.0, 0.0, 1.0)
		data.encode_s16(i * 2, roundi(clampf(s, -1.0, 1.0) * 32767.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav
