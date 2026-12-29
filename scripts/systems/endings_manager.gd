extends Node

signal ending_reached(ending_id: StringName)

enum Ending { LIGHT, HOPE, SURVIVOR, DARK, TRUTH }

## Тексты концовок были захардкожены по-русски прямо в словаре: на любом
## из 13 языков игрок видел русский. Здесь лежат ключи, а строки берутся
## из локализации в get_ending_data().
const ENDING_DATA: Dictionary = {
	"light":    {"title": "ENDING_LIGHT_TITLE",    "desc": "ENDING_LIGHT_DESC",    "color": Color("#c9a24a")},
	"hope":     {"title": "ENDING_HOPE_TITLE",     "desc": "ENDING_HOPE_DESC",     "color": Color("#d8d5cc")},
	"survivor": {"title": "ENDING_SURVIVOR_TITLE", "desc": "ENDING_SURVIVOR_DESC", "color": Color("#8a8a85")},
	"dark":     {"title": "ENDING_DARK_TITLE",     "desc": "ENDING_DARK_DESC",     "color": Color("#8a7338")},
	"truth":    {"title": "ENDING_TRUTH_TITLE",    "desc": "ENDING_TRUTH_DESC",    "color": Color("#c0392b")},
}

## P2 (FINAL INTEGRATION wave): GAMEFEEL V2 delivered one sting per ending
## (assets/audio/jingles/ending_*_sting.ogg) but nothing anywhere connected
## to ending_reached - grepped the whole project for ".connect(" on this
## signal before writing this, zero matches. "Full" tracks for light/dark
## specifically (ending_light_full.ogg / ending_dark_full.ogg) didn't exist
## anywhere when this wave started - checked assets/audio/ and every
## delivery report - so all 5 endings were wired to their stings first, a
## strict superset of "something plays for light/dark" using what existed
## at the time. REPORT_UNBLOCK_V2.md then delivered exactly those 2 full
## tracks mid-session (assets/audio/ending_music/), so light/dark now play
## their real 60s loop-safe full track instead; hope/survivor/truth keep
## their stings, per the brief's own "other endings keep stings."
const _STING_PATH: Dictionary = {
	"light": "res://assets/audio/jingles/ending_light_sting.ogg",
	"hope": "res://assets/audio/jingles/ending_hope_sting.ogg",
	"survivor": "res://assets/audio/jingles/ending_survivor_sting.ogg",
	"dark": "res://assets/audio/jingles/ending_dark_sting.ogg",
	"truth": "res://assets/audio/jingles/ending_truth_sting.ogg",
}
const _FULL_TRACK_PATH: Dictionary = {
	"light": "res://assets/audio/ending_music/ending_light_full.ogg",
	"dark": "res://assets/audio/ending_music/ending_dark_full.ogg",
}
# B-AUD-06: Follow opening stings for Hope/Survivor/Truth with sustained thematic beds on the same single deck.
const _TAIL_BED_PATH: Dictionary = {
	"hope": "res://assets/audio/music/scott_buckley_moonlight.ogg",
	"survivor": "res://assets/audio/ending_music/ending_dark_full.ogg",
	"truth": "res://assets/audio/ending_music/ending_light_full.ogg",
}
var _sting_player: AudioStreamPlayer
var _score_rise: Tween
var _pending_ending_audio: StringName = &""
var _pending_tail_ending: StringName = &""
var _pending_retry_sec: float = 0.0

var _achieved_ending: StringName = ""
var _ending_data: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_instance_valid(_sting_player):
		_sting_player = AudioStreamPlayer.new()
		_sting_player.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
		_sting_player.finished.connect(_on_sting_finished)
		add_child(_sting_player)
	EventBus.game_state_changed.connect(_on_state_changed)
	if not ending_reached.is_connected(_play_sting):
		ending_reached.connect(_play_sting)

func _exit_tree() -> void:
	request_ready()
	_cancel_score_rise()
	if is_instance_valid(_sting_player):
		_sting_player.stop()
	if ending_reached.is_connected(_play_sting):
		ending_reached.disconnect(_play_sting)
	if not is_instance_valid(EventBus):
		return
	if EventBus.game_state_changed.is_connected(_on_state_changed):
		EventBus.game_state_changed.disconnect(_on_state_changed)

# CMB-08: Voluntary Survivor evacuation after powering D11 (requires confirmation; never forces death!).
func can_evacuate_as_survivor() -> bool:
	var dm := get_node_or_null("/root/DistrictManager")
	if dm == null:
		return false
	var total: int = dm.get_district_count() if dm.has_method("get_district_count") else 11
	var full := 0
	for i in range(total):
		var did = dm.get_district_id(i) if dm.has_method("get_district_id") else StringName("district_" + str(i))
		if dm.get_stage(did) >= 3:
			full += 1
	return dm.get_stage(&"power_station") >= 3 and full < total

func evacuate_as_survivor(confirmed: bool = false) -> bool:
	if not confirmed or not can_evacuate_as_survivor():
		return false
	_set_ending(&"survivor")
	MusicManager.fade_for_ending(false)
	ending_reached.emit(&"survivor")
	return true

func evaluate_victory_ending() -> void:
	_evaluate_ending(false)

## GDD §12.4: a run that ends in death resolves to Dark ("сеть не починена")
## or Survivor ("только D11" — the power station was lit but the grid was
## left incomplete; reachable because school/gas_station are optional leaf
## districts, so a power_station-FULL run can still have full < total).
## Called from GameManager.trigger_death().
func evaluate_death_ending() -> void:
	_evaluate_ending(true)

## Revive / retry / new game leaves the DEAD or WIN screen — kill any ending
## sting (the Dark full track loops, so it must be stopped explicitly).
func _on_state_changed(state: int) -> void:
	if state in [GameManager.GameState.PLAYING, GameManager.GameState.MENU]:
		_cancel_score_rise()
		_pending_ending_audio = &""
		_pending_tail_ending = &""
		_pending_retry_sec = 0.0
		_sting_player.stop()
		_sting_player.stream = null
		if _achieved_ending != &"":
			_achieved_ending = &""
			_ending_data = {}
			Endings.reset()

func _evaluate_ending(is_death: bool = false) -> void:
	_set_ending(_choose_current_ending(is_death))
	MusicManager.fade_for_ending(is_death)
	ending_reached.emit(_achieved_ending)

## FinaleDirector can checkpoint the canonical result before emitting game_won.
func preview_victory_ending() -> StringName:
	return _choose_current_ending(false)

## A completed campaign reopens its saved screen, not another ending event.
func restore_victory_ending(id: StringName) -> void:
	if id in [&"truth", &"light", &"hope"]:
		_set_ending(id)
		MusicManager.fade_for_ending(false)

func _choose_current_ending(is_death: bool) -> StringName:
	var dm: Node = get_node_or_null("/root/DistrictManager")
	var pt: Node = get_node_or_null("/root/ProgressTracker")
	var dm_districts: int = 0
	var dm_full: int = 0
	var power_station_full: bool = false
	var docs_total: int = 0
	var docs_found: int = 0
	var has_bunker: bool = false
	var has_all_docs: bool = false
	var has_all_audio: bool = false
	var has_all_photos: bool = false

	if dm:
		dm_districts = dm.get_district_count() if dm.has_method("get_district_count") else 11
		dm_full = 0
		for i in range(dm_districts):
			var did = dm.get_district_id(i) if dm.has_method("get_district_id") else StringName("district_" + str(i))
			if dm.get_stage(did) >= 3:
				dm_full += 1
		power_station_full = dm.get_stage(&"power_station") >= 3

	if pt:
		docs_total = pt.get_total_documents() if pt.has_method("get_total_documents") else 0
		docs_found = pt.get_found_documents() if pt.has_method("get_found_documents") else 0
		has_all_docs = docs_found >= docs_total and docs_total > 0
		has_all_audio = pt.has_all_audio_logs() if pt.has_method("has_all_audio_logs") else false
		has_all_photos = pt.has_all_photos() if pt.has_method("has_all_photos") else false
		has_bunker = pt.is_bunker_accessed() if pt.has_method("is_bunker_accessed") else false

	return _determine_ending(dm_full, dm_districts, has_all_docs, has_bunker, has_all_audio, has_all_photos, is_death, power_station_full)

func _set_ending(id: StringName) -> void:
	_achieved_ending = id
	_ending_data = ENDING_DATA.get(String(id), {})

func _determine_ending(full: int, total: int, all_docs: bool, bunker: bool, all_audio: bool, all_photos: bool, is_death: bool, power_station_full: bool) -> StringName:
	# GDD §12.4 death outcomes — evaluated from GameManager.trigger_death().
	if is_death:
		# Survivor ("только D11"): the power station was restored but the grid
		# was left incomplete (school/gas_station are optional leaves).
		if power_station_full and full < total:
			return &"survivor"
		# Dark ("сеть не починена"): died before the grid was whole.
		return &"dark"
	# All three victory endings require the complete grid, including Truth.
	var restored := total > 0 and full >= total
	if restored and all_docs and bunker and all_audio and all_photos:
		return &"truth"
	# Light: all districts full + all docs
	if restored and all_docs:
		return &"light"
	# Hope: all districts full but missing docs
	if restored:
		return &"hope"
	# Defensive (game_won only fires after all_restored(), so this is not
	# expected on the live win path): a win with an incomplete grid maps to
	# Survivor if the station is up, else Dark.
	if power_station_full and full < total:
		return &"survivor"
	return &"dark"

func get_ending() -> StringName:
	return _achieved_ending

## Возвращает уже переведённые title/description — вызывающему коду
## (экран победы, экран концовок) не нужно знать про ключи.
func get_ending_data(ending_id: StringName = "") -> Dictionary:
	var id: StringName = ending_id if ending_id else _achieved_ending
	return _localized(ENDING_DATA.get(String(id), {}))

func _localized(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	return {
		"title": LocalizationManager.t(String(entry.get("title", ""))),
		"description": LocalizationManager.t(String(entry.get("desc", ""))),
		"color": entry.get("color", Color.WHITE),
	}

func force_ending(ending_id: StringName) -> void:
	_set_ending(ending_id)
	ending_reached.emit(ending_id)

func has_ending_score() -> bool:
	return _achieved_ending != &"" and is_instance_valid(_sting_player) and _sting_player.stream != null

func _cancel_score_rise() -> void:
	if _score_rise != null:
		_score_rise.kill()
		_score_rise = null

func _process(delta: float) -> void:
	if _pending_ending_audio == &"":
		return
	_pending_retry_sec -= delta
	if _pending_retry_sec > 0.0:
		return
	_pending_retry_sec = 0.25
	if is_instance_valid(AudioManager) and AudioManager.ensure_voice_slot():
		var id := _pending_ending_audio
		_pending_ending_audio = &""
		_play_sting(id)

func _on_sting_finished() -> void:
	if _pending_tail_ending == &"" or not is_instance_valid(_sting_player):
		return
	var tail_path: String = _TAIL_BED_PATH.get(String(_pending_tail_ending), "")
	_pending_tail_ending = &""
	if tail_path.is_empty() or not ResourceLoader.exists(tail_path):
		return
	if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
		return
	var track: AudioStream = load(tail_path)
	if track is AudioStreamOggVorbis:
		(track as AudioStreamOggVorbis).loop = true
	_sting_player.stream = track
	_sting_player.volume_db = -18.0
	_sting_player.play()
	_cancel_score_rise()
	_score_rise = create_tween().set_ignore_time_scale(true)
	_score_rise.tween_property(_sting_player, "volume_db", -2.5, 2.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _play_sting(ending_id: StringName) -> void:
	_cancel_score_rise()
	_pending_ending_audio = &""
	_pending_tail_ending = &""
	_sting_player.volume_db = 0.0
	_sting_player.stop()
	_sting_player.stream = null
	if is_instance_valid(AudioManager) and not AudioManager.ensure_voice_slot():
		# A03: Never spawn a 25th voice or evict protected warnings; defer until a slot frees.
		_pending_ending_audio = ending_id
		_pending_retry_sec = 0.25
		return
	var full_path: String = _FULL_TRACK_PATH.get(String(ending_id), "")
	if full_path != "" and ResourceLoader.exists(full_path):
		var track: AudioStream = load(full_path)
		if track is AudioStreamOggVorbis:
			(track as AudioStreamOggVorbis).loop = true
		_sting_player.stream = track
		# The orchestral loop enters under the retiring bed. Short stings keep their attack.
		_sting_player.volume_db = -4.0
		_sting_player.play()
		_score_rise = create_tween().set_ignore_time_scale(true)
		_score_rise.tween_property(_sting_player, "volume_db", 0.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		return
	var path: String = _STING_PATH.get(String(ending_id), "")
	if path == "" or not ResourceLoader.exists(path):
		return
	if _TAIL_BED_PATH.has(String(ending_id)):
		_pending_tail_ending = ending_id
	_sting_player.stream = load(path)
	_sting_player.play()
