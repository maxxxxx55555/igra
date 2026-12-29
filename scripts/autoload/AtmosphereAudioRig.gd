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
	"suburbs": [["suburbs_porch_creak", Vector2(17.21, 1.80)], ["suburbs_wind_leaves", Vector2(17.5, 2.3)]],
	"residential": [["residential_window_rattle", Vector2(8.93, 0.84)], ["residential_pipe_creak", Vector2(21.8, 1.3)]],
	"park": [["park_bare_trees_wind", Vector2(10.5, 2.4)], ["park_branch_snap", Vector2(18.90, 0.72)]],
	"school": [["school_locker_slam", Vector2(5.89, 0.94)], ["school_bell_echo", Vector2(17.35, 2.0)]],
	"hospital": [["hospital_gurney_wheels", Vector2(14.93, 1.1)], ["hospital_monitor_beep", Vector2(6.9, 0.9)],
		["hospital_elevator_distant", Vector2(27.0, 1.9)]],
	"gas_station": [["gas_station_gravel_crunch", Vector2(13.99, 0.54)], ["gas_station_car_pass", Vector2(18.25, 2.9)]],
	"police": [["police_radio_static", Vector2(19.90, 0.78)], ["police_boots_concrete", Vector2(18.8, 1.4)]],
	"warehouses": [["warehouses_chain_rattle", Vector2(23.90, 0.95)], ["warehouses_metal_creak", Vector2(3.1, 1.4)]],
	"industrial": [["industrial_vent_rattle", Vector2(9.8, 1.1)], ["industrial_pipe_hiss", Vector2(20.3, 1.1)]],
	"substation": [["substation_isolator", Vector2(2.1, 1.8)], ["substation_isolator", Vector2(7.8, 1.5)], ["warehouses_metal_creak", Vector2(20.8, 1.2)]],
	"power_station": [["power_station_cooling_fan", Vector2(16.53, 1.1)], ["power_station_hv_whine", Vector2(9.4, 1.2)]],
}
var _accent_district := ""
var _accent_delay := 0.0
var _accent_indices: Dictionary[String, int] = {}
var _accent_bearing := 0.0
var _accent_voice: AudioStreamPlayer3D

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
		# Let the outgoing slice fade under the new bed. Its envelope releases
		# the voice before the first detail in the next district is due.
		_accent_district = district
		_accent_bearing = _rng.randf_range(0.0, TAU)
		_accent_delay = _rng.randf_range(6.0, 13.0)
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
	var powered := PowerGrid.get_stage(StringName(district)) > 0
	var powered_only := ["power_station_hv_whine", "power_station_cooling_fan", "hospital_monitor_beep",
		"hospital_elevator_distant", "school_bell_echo", "police_radio_static", "substation_isolator"]
	var eligible: Array = []
	for c: Array in cues:
		if powered or String(c[0]) not in powered_only:
			eligible.append(c)
	if eligible.is_empty():
		return
	var index: int = _accent_indices.get(district, 0) % eligible.size()
	var cue: Array = eligible[index]
	_accent_indices[district] = (index + 1) % eligible.size()
	# Leave quiet space after the slice, with longer rests after tonal machinery.
	var detail := String(cue[0])
	var sharp := detail in ["industrial_pipe_hiss", "power_station_hv_whine", "hospital_monitor_beep",
		"school_bell_echo", "police_radio_static", "school_locker_slam"]
	var span: Vector2 = cue[1]
	_accent_delay = span.y + (_rng.randf_range(42.0, 68.0) if sharp else _rng.randf_range(24.0, 47.0))
	_accent_voice.stream = load(AudioManager.DETAIL_DIR + detail + ".ogg")
	# Separate successive bearings; anchor powered machinery near real district props when present.
	_accent_bearing = wrapf(_accent_bearing + _rng.randf_range(1.4, 4.9), 0.0, TAU)
	var offset := Vector3.FORWARD.rotated(Vector3.UP, _accent_bearing)
	var ground := "boots" in detail or "gravel" in detail or "wheels" in detail
	var high := "trees" in detail or "window" in detail or "vent" in detail or "distant" in detail
	var height := 0.15 if ground else (_rng.randf_range(2.8, 4.5) if high else 1.4)
	var radius := _rng.randf_range(10.0, 15.0) if high else _rng.randf_range(5.0, 9.0)
	var target_pos := player.global_position + offset * radius + Vector3.UP * height
	if detail in powered_only:
		# B-AUD-05: Prefer semantic district equipment/building anchors over generic lamps.
		var anchors: Array[Node] = []
		var root := get_tree().current_scene
		if root != null:
			for nname: String in ["FirstRouteIdentity", "HeroAmbulance", "HeroPoliceSedan", "KeeperShed", "DistrictLandmark"]:
				var found := root.find_child(nname, true, false)
				if found is Node3D and found.is_inside_tree():
					anchors.append(found)
		if anchors.is_empty():
			anchors = get_tree().get_nodes_in_group(&"power_switch")
		if anchors.is_empty():
			anchors = get_tree().get_nodes_in_group(&"street_lamps")
		if not anchors.is_empty():
			var nearest := anchors[0] as Node3D
			var best_d := INF
			for a in anchors:
				if a is Node3D and a.is_inside_tree():
					var d := (a as Node3D).global_position.distance_squared_to(player.global_position)
					if d > 9.0 and d < best_d:
						best_d = d
						nearest = a as Node3D
			if nearest != null and best_d < 1600.0:
				target_pos = nearest.global_position + Vector3.UP * height
	# B-AUD-05: Single lightweight occlusion ray attenuates muffled sound behind solid walls.
	var occ_db := 0.0
	if player.get_world_3d() != null:
		var occ_q := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP * 1.4, target_pos, 1)
		if player is CollisionObject3D:
			occ_q.exclude = [(player as CollisionObject3D).get_rid()]
		if not player.get_world_3d().direct_space_state.intersect_ray(occ_q).is_empty():
			occ_db = -5.5
	_accent_voice.attenuation_filter_cutoff_hz = 1650.0 if occ_db < 0.0 else 5800.0
	_accent_voice.global_position = target_pos
	_accent_voice.volume_db = (_rng.randf_range(-26.0, -23.0) if sharp else _rng.randf_range(-21.0, -17.0)) + occ_db
	_accent_voice.max_db = _accent_voice.volume_db
	_accent_voice.pitch_scale = _rng.randf_range(0.93, 0.98) if sharp else _rng.randf_range(0.955, 1.025)
	AudioManager.play_foley_slice(_accent_voice, span)

func _on_state_changed(state: int) -> void:
	if state == GameManager.GameState.MENU:
		_dread_ready_ms = 0
		_accent_indices.clear()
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
	if path.is_empty():
		match cue:
			&"metal", &"gravel":
				path = "res://assets/audio/sfx/footsteps/%s_walk.ogg" % cue
			&"spark":
				path = "res://assets/audio/sfx/interact/cable_connect.ogg"
			&"surge":
				path = "res://assets/audio/sfx/architect_sting.ogg"
			_:
				path = "res://assets/audio/sfx/step_asphalt_dry.ogg"
	if not path.is_empty() and ResourceLoader.exists(path):
		var imported: AudioStreamOggVorbis = load(path) as AudioStreamOggVorbis
		if imported != null:
			var copy: AudioStreamOggVorbis = imported.duplicate() as AudioStreamOggVorbis
			copy.loop = false
			copy.set_meta(&"clip_path", path)
			return copy
	return preload("res://assets/audio/sfx/step_clank.ogg")
