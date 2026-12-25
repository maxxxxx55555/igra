extends Node

const _SaveStore := preload("res://scripts/core/save_system.gd")

signal achievement_unlocked(achievement_id: StringName)
signal speedrun_medal_awarded(scope: String, tier: String, elapsed_usec: int)

const SPEEDRUN_TIERS: Array[String] = ["gold", "silver", "bronze"]
const MEDAL_KEYS := {"gold": "SPEEDRUN_GOLD", "silver": "SPEEDRUN_SILVER", "bronze": "SPEEDRUN_BRONZE"}
const DISTRICT_LIMITS: Array[int] = [150, 240, 360]
const CITY_LIMITS: Array[int] = [2100, 3000, 4200]
var _speedrun_bests: Dictionary = {}
var _speedrun_elapsed_usec: int = 0
var _speedrun_district_usec: Dictionary = {}
var _speedrun_completed: Array[String] = []
var _speedrun_eligible: bool = false
var _speedrun_clock_anchor: int = 0


const ACHIEVEMENTS: Dictionary = {
	"ach_01": {
		"id": &"ach_01",
		"name": "ACH_01_NAME",
		"description": "ACH_01_DESC",
		"secret": false,
		"condition": "district_1_full"
	},
	"ach_02": {
		"id": &"ach_02",
		"name": "ACH_02_NAME",
		"description": "ACH_02_DESC",
		"secret": false,
		"condition": "any_district_full"
	},
	"ach_03": {
		"id": &"ach_03",
		"name": "ACH_03_NAME",
		"description": "ACH_03_DESC",
		"secret": false,
		"condition": "all_districts_full"
	},
	"ach_04": {
		"id": &"ach_04",
		"name": "ACH_04_NAME",
		"description": "ACH_04_DESC",
		"secret": false,
		"condition": "all_documents_collected"
	},
	"ach_05": {
		"id": &"ach_05",
		"name": "ACH_05_NAME",
		"description": "ACH_05_DESC",
		"secret": false,
		"condition": "kill_shadows_50"
	},
	"ach_06": {
		"id": &"ach_06",
		"name": "ACH_06_NAME",
		"description": "ACH_06_DESC",
		"secret": false,
		"condition": "district3_stealth"
	},
	"ach_07": {
		"id": &"ach_07",
		"name": "ACH_07_NAME",
		"description": "ACH_07_DESC",
		"secret": false,
		"condition": "combo3_x10"
	},
	"ach_08": {
		"id": &"ach_08",
		"name": "ACH_08_NAME",
		"description": "ACH_08_DESC",
		"secret": false,
		"condition": "overload_5min"
	},
	"ach_09": {
		"id": &"ach_09",
		"name": "ACH_09_NAME",
		"description": "ACH_09_DESC",
		"secret": false,
		"condition": "photos_50"
	},
	"ach_10": {
		"id": &"ach_10",
		"name": "ACH_10_NAME",
		"description": "ACH_10_DESC",
		"secret": false,
		"condition": "photos_100"
	},
	"ach_11": {
		"id": &"ach_11",
		"name": "ACH_11_NAME",
		"description": "ACH_11_DESC",
		"secret": false,
		"condition": "coins_5000"
	},
	"ach_12": {
		"id": &"ach_12",
		"name": "ACH_12_NAME",
		"description": "ACH_12_DESC",
		"secret": false,
		"condition": "district4_no_damage"
	},
	"ach_13": {
		"id": &"ach_13",
		"name": "ACH_13_NAME",
		"description": "ACH_13_DESC",
		"secret": false,
		"condition": "boss_defeated"
	},
	"ach_14": {
		"id": &"ach_14",
		"name": "ACH_14_NAME",
		"description": "ACH_14_DESC",
		"secret": true,
		"condition": "ending_truth"
	},
	"ach_15": {
		"id": &"ach_15",
		"name": "ACH_15_NAME",
		"description": "ACH_15_DESC",
		"secret": true,
		"condition": "ending_dark"
	},
	"ach_16": {
		"id": &"ach_16",
		"name": "ACH_16_NAME",
		"description": "ACH_16_DESC",
		"secret": true,
		"condition": "speedrun_4h"
	},
	"ach_17": {
		"id": &"ach_17",
		"name": "ACH_17_NAME",
		"description": "ACH_17_DESC",
		"secret": true,
		"condition": "photos_200"
	},
	"ach_18": {
		"id": &"ach_18",
		"name": "ACH_18_NAME",
		"description": "ACH_18_DESC",
		"secret": true,
		"condition": "hardcore_clear"
	},
	"ach_19": {
		"id": &"ach_19",
		"name": "ACH_19_NAME",
		"description": "ACH_19_DESC",
		"secret": true,
		"condition": "sleep_in_bed"
	},
	"ach_20": {
		"id": &"ach_20",
		"name": "ACH_20_NAME",
		"description": "ACH_20_DESC",
		"secret": true,
		"condition": "hallucinations_5"
	},
	# GOLD MASTER v5 hooks pass: one achievement per district — name
	# reuses the district's own already-13-locale-translated
	# DISTRICT_NAME_<ID> key verbatim (it already reads naturally as an
	# achievement title, e.g. "Suburbs"); one shared description key
	# avoids 11 near-duplicate translated sentences with per-language
	# grammatical-agreement risk. Trigger: _on_district_restored() above.
	"ach_district_suburbs": {"id": &"ach_district_suburbs", "name": "DISTRICT_NAME_SUBURBS", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_suburbs_full"},
	"ach_district_residential": {"id": &"ach_district_residential", "name": "DISTRICT_NAME_RESIDENTIAL", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_residential_full"},
	"ach_district_park": {"id": &"ach_district_park", "name": "DISTRICT_NAME_PARK", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_park_full"},
	"ach_district_school": {"id": &"ach_district_school", "name": "DISTRICT_NAME_SCHOOL", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_school_full"},
	"ach_district_hospital": {"id": &"ach_district_hospital", "name": "DISTRICT_NAME_HOSPITAL", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_hospital_full"},
	"ach_district_gas_station": {"id": &"ach_district_gas_station", "name": "DISTRICT_NAME_GAS_STATION", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_gas_station_full"},
	"ach_district_police": {"id": &"ach_district_police", "name": "DISTRICT_NAME_POLICE", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_police_full"},
	"ach_district_warehouses": {"id": &"ach_district_warehouses", "name": "DISTRICT_NAME_WAREHOUSES", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_warehouses_full"},
	"ach_district_industrial": {"id": &"ach_district_industrial", "name": "DISTRICT_NAME_INDUSTRIAL", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_industrial_full"},
	"ach_district_substation": {"id": &"ach_district_substation", "name": "DISTRICT_NAME_SUBSTATION", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_substation_full"},
	"ach_district_power_station": {"id": &"ach_district_power_station", "name": "DISTRICT_NAME_POWER_STATION", "description": "ACH_DISTRICT_FULL_DESC", "secret": false, "condition": "district_power_station_full"},
}

var _unlocked: Dictionary = {}
var _progress: Dictionary = {}
var _pref_path: String = "user://achievements.cfg"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load()
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.district_restored.connect(_on_district_restored)
	EventBus.streetlight_activated.connect(_on_streetlight_activated)
	EventBus.document_unlocked.connect(_on_document_unlocked)
	EventBus.quest_completed.connect(_on_quest_completed)
	EventBus.game_won.connect(_on_game_won)
	EventBus.game_over.connect(_on_player_died)
	EventBus.combo_chain_landed.connect(_on_combo_chain_landed)
	EventBus.combo_chain_broken.connect(_on_combo_broken)
	EventBus.player_detected.connect(_on_detected)
	EventBus.player_damaged.connect(_on_hurt)
	EventBus.slept.connect(_on_slept)
	EventBus.hallucination_heard.connect(_on_hallucination)

func _exit_tree() -> void:
	request_ready()
	if not is_instance_valid(EventBus):
		return
	if EventBus.enemy_killed.is_connected(_on_enemy_killed):
		EventBus.enemy_killed.disconnect(_on_enemy_killed)
	if EventBus.district_restored.is_connected(_on_district_restored):
		EventBus.district_restored.disconnect(_on_district_restored)
	if EventBus.streetlight_activated.is_connected(_on_streetlight_activated):
		EventBus.streetlight_activated.disconnect(_on_streetlight_activated)
	if EventBus.document_unlocked.is_connected(_on_document_unlocked):
		EventBus.document_unlocked.disconnect(_on_document_unlocked)
	if EventBus.quest_completed.is_connected(_on_quest_completed):
		EventBus.quest_completed.disconnect(_on_quest_completed)
	if EventBus.game_won.is_connected(_on_game_won):
		EventBus.game_won.disconnect(_on_game_won)
	if EventBus.game_over.is_connected(_on_player_died):
		EventBus.game_over.disconnect(_on_player_died)
	if EventBus.combo_chain_landed.is_connected(_on_combo_chain_landed):
		EventBus.combo_chain_landed.disconnect(_on_combo_chain_landed)
	if EventBus.combo_chain_broken.is_connected(_on_combo_broken):
		EventBus.combo_chain_broken.disconnect(_on_combo_broken)
	if EventBus.player_detected.is_connected(_on_detected):
		EventBus.player_detected.disconnect(_on_detected)
	if EventBus.player_damaged.is_connected(_on_hurt):
		EventBus.player_damaged.disconnect(_on_hurt)
	if EventBus.slept.is_connected(_on_slept):
		EventBus.slept.disconnect(_on_slept)
	if EventBus.hallucination_heard.is_connected(_on_hallucination):
		EventBus.hallucination_heard.disconnect(_on_hallucination)

func _on_combo_broken() -> void:
	_progress["ach_07"] = 0

func _on_detected(_monster: StringName) -> void:
	_remember(&"seen_", &"park")

func _on_hurt(_amount: float) -> void:
	_remember(&"hurt_", &"school")

func _on_slept() -> void:
	_check_unlock(&"ach_19", true)


## QA_SWARM_FINDINGS.md P2 (cheater): this file used to be plain JSON, unlike
## save_system.gd's HMAC-signed envelope - hand-editing "unlocked": true was
## a one-line achievement forge. Reuses SaveSystem's existing static _sign()
## (same key, same algorithm) instead of standing up a second signing
## mechanism. A forged/edited signed body fails to verify and loads empty,
## same "reject, don't substitute garbage" shape as the main save - but an
## existing player's pre-existing PLAIN (unsigned) file must still load once
## and get migrated forward, exactly like save_system.gd's own _migrate()
## does for legacy saves, or this would silently wipe real trophies instead
## of just closing the hole going forward.
func _load() -> void:
	var data: Variant = _SaveStore.read_signed(_pref_path)
	if data is Dictionary:
		_restore_profile(data)
		_speedrun_bests = _clean_speedrun_times(data.get("speedrun_bests", {}))
		return
	if SecurityVault.has_checkpoint(_pref_path) or not FileAccess.file_exists(_pref_path):
		return
	# Migrate pre-signing JSON only when no authenticated checkpoint exists.
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(_pref_path)) != OK:
		return
	var legacy: Variant = parser.data
	if legacy is Dictionary and not legacy.has("hmac") and not legacy.has("data_json"):
		_restore_profile(legacy)
		_save()

func _restore_profile(data: Dictionary) -> void:
	var unlocked: Variant = data.get("unlocked")
	var progress: Variant = data.get("progress")
	_unlocked.clear()
	_progress.clear()
	if unlocked is Dictionary:
		for key in unlocked:
			if ACHIEVEMENTS.has(key) and unlocked[key] is bool and unlocked[key]:
				_unlocked[key] = true
	if progress is Dictionary:
		for key in progress:
			_progress[key] = ProgressTracker.bounded_count(progress[key], 2147483647)

func _save() -> void:
	_SaveStore.write_signed(_pref_path, {"unlocked": _unlocked, "progress": _progress, "speedrun_bests": _speedrun_bests})

func is_unlocked(achievement_id: StringName) -> bool:
	return _unlocked.get(String(achievement_id), false)

func get_progress(achievement_id: StringName) -> int:
	return _progress.get(String(achievement_id), 0)

func get_all() -> Array:
	var result: Array = []
	for aid in ACHIEVEMENTS:
		var data = ACHIEVEMENTS[aid].duplicate()
		data["unlocked"] = is_unlocked(aid)
		data["progress"] = get_progress(aid)
		data["name"] = LocalizationManager.t(String(data.get("name", aid)))
		data["description"] = LocalizationManager.t(String(data.get("description", "")))
		result.append(data)
	result.append_array(_speedrun_entries())
	return result

func _unlock(achievement_id: StringName) -> void:
	if not ACHIEVEMENTS.has(achievement_id):
		return
	# GAME_AUDIT/arena design audit P6: the Ghost NG+ modifier's "no
	# achievements" cost only worked for the handful of callers routed
	# through the public unlock() wrapper below - _check_unlock() (27 of the
	# 31 achievements: district clears, documents, secrets, the finale...)
	# called _unlock() directly and skipped the check entirely. Moved here,
	# the one place both paths converge, so it actually covers all of them.
	if not NewGamePlus.get_modifier_toggle("achievements", true):
		return
	if _unlocked.get(String(achievement_id), false):
		return
	_unlocked[String(achievement_id)] = true
	_save()
	achievement_unlocked.emit(achievement_id)
	# Локального сигнала мало: на EventBus.achievement_unlocked висят звук
	# достижения (UISFX), фанфара (AudioManager) и подписи Смотрителя
	# (CaptionsManager), а сюда его никто не пробрасывал. Из 31 достижения
	# только 4 приходили на шину — те, что выдаёт ProgressTracker сам.
	# Остальные 27 открывались беззвучно и без подписи.
	EventBus.achievement_unlocked.emit(achievement_id)

# Public API for external callers
func unlock(short_id: String) -> void:
	# Модификатор NG+ "ghost" отключает достижения целиком: он даёт крупное
	# послабление (ползуны игнорируют игрока), и цена за него — прогон,
	# который не засчитывается в трофеи. Gate lives in _unlock() now (below),
	# shared with _check_unlock()'s internal callers.
	var map: Dictionary = {
		"architect": &"ach_13",
		"first_light": &"ach_01",
		"photographer": &"ach_09",
		"electrician": &"ach_02",
		"beacon": &"ach_03",
		"librarian": &"ach_04",
		"shadow_hunter": &"ach_05",
		"silent_mouse": &"ach_06",
		"combo_master": &"ach_07",
		"overload": &"ach_08",
		"seeker": &"ach_10",
		"economist": &"ach_11",
		"unscathed": &"ach_12",
		"truth": &"ach_14",
		"darkness": &"ach_15",
		"speedrunner": &"ach_16",
		"collector": &"ach_17",
		"iron_man": &"ach_18",
		"summer_night": &"ach_19",
		"who_there": &"ach_20",
	}
	var full_id = map.get(short_id, short_id)
	_unlock(full_id)

# Public property for UI
func get_achievements() -> Dictionary:
	var result: Dictionary = {}
	for aid in ACHIEVEMENTS:
		var data = ACHIEVEMENTS[aid].duplicate()
		data["unlocked"] = is_unlocked(aid)
		data["name"] = LocalizationManager.t(String(data.get("name", aid)))
		data["description"] = LocalizationManager.t(String(data.get("description", "")))
		data["title"] = data["name"]
		result[aid] = data
	return result

func _increment_progress(achievement_id: StringName, amount: int = 1) -> void:
	if amount <= 0 or is_unlocked(achievement_id):
		return
	var current := mini(get_progress(achievement_id) + mini(amount, 2147483647), 2147483647)
	_progress[String(achievement_id)] = current
	_save()

func _on_enemy_killed(monster_id: StringName) -> void:
	if monster_id == &"shadow":
		_increment_progress(&"ach_05")
		_check_unlock(&"ach_05", 50)
	_increment_progress(&"ach_13")

## "Quiet as a Mouse" (District 3) and "Without a Scratch" (District 4): the district is restored with no monster
## having noticed the player there / no damage taken there. The marks live in _progress, so a save keeps them.
const SPEEDRUN_SEC: float = 4.0 * 3600.0
const OVERLOAD_KG: float = 39.0
const OVERLOAD_SEC: float = 300.0
const COMBO_CHAINS: int = 10
const COINS_GOAL: int = 5000
var _poll: float = 0.0
var _overload_sec: float = 0.0

func _remember(prefix: StringName, district: StringName) -> void:
	if DistrictManager.current_district == String(district):
		_progress[String(prefix) + String(district)] = 1

## "Darkness" is the Dark ending, not any death: a death with only the power station lit resolves to Survivor (GDD 12.4). GameManager listens to
## the same signal before this node does (autoload order), so the ending is resolved when this runs.
func _on_player_died() -> void:
	_check_unlock(&"ach_15", EndingsManager.get_ending() == &"dark")

## "Quiet as a Mouse" and "Without a Scratch" ask about one run, but their marks (seen_park, hurt_school) sit in the profile-wide achievements file:
## a New Game (SaveSystem.reset_all) starts them empty, or one noticed minute in a first run would forfeit both for good.
func reset_run_marks() -> void:
	reset_speedrun()
	_poll = 0.0
	_overload_sec = 0.0
	_progress.erase("ach_07")
	for key in _progress.keys():
		if String(key).begins_with("seen_") or String(key).begins_with("hurt_"):
			_progress.erase(key)
	_save()

func _on_combo_chain_landed() -> void:
	_increment_progress(&"ach_07")
	_check_unlock(&"ach_07", COMBO_CHAINS)

func _on_hallucination() -> void:
	_increment_progress(&"ach_20")
	_check_unlock(&"ach_20", 5)

func _process(delta: float) -> void:
	_sync_speedrun_clock()
	if not is_finite(delta) or delta <= 0.0 or _suspended or get_tree().paused or not GameManager.is_playing():
		return
	_poll += minf(delta, 0.25)
	if _poll < 1.0:
		return
	_overload_sec = _overload_sec + _poll if InventoryManager.current_weight > OVERLOAD_KG else 0.0
	_poll = 0.0
	_check_unlock(&"ach_08", _overload_sec >= OVERLOAD_SEC)
	_check_unlock(&"ach_11", CoinWallet.get_coins() >= COINS_GOAL)

func _on_district_restored(district_id: StringName, stage: int) -> void:
	if stage >= 3:
		_finish_speedrun_district(String(district_id))
		if district_id == &"park":
			_check_unlock(&"ach_06", not _progress.has("seen_park"))
		if district_id == &"school":
			_check_unlock(&"ach_12", not _progress.has("hurt_school"))
		_check_unlock(&"ach_02", true)
		_check_unlock(&"ach_03", _all_districts_full())
		# GOLD MASTER v5 hooks pass: one achievement per district, generic
		# id/trigger (no per-district special-casing needed) — 11 new
		# achievements from a single line.
		_check_unlock(StringName("ach_district_" + String(district_id)), true)

## WAVE 6 P5: ach_01 "first_light" gets its own real trigger - the FIRST
## district reaching STREETS (streetlights on), not shared with ach_02
## "electrician" (which fires on the LATER full-restoration event).
## EventBus.streetlight_activated fires exactly once per district when
## it crosses into Stage.STREETS (power_grid.gd's advance_district()) -
## _unlock()'s own idempotency guard means only the genuine first
## occurrence across any district actually unlocks anything.
func _on_streetlight_activated(_district_id: String) -> void:
	_check_unlock(&"ach_01", true)

func _on_document_unlocked(doc_id: StringName) -> void:
	_increment_progress(&"ach_04")
	_check_unlock(&"ach_04", _all_docs_collected())

func _on_quest_completed(quest_id: StringName) -> void:
	_increment_progress(&"ach_13")

func _on_game_won() -> void:
	_sync_speedrun_clock()
	if _speedrun_completed.size() == 11 and PowerGrid.all_restored():
		_record_speedrun("city", _speedrun_elapsed_usec)
	_check_unlock(&"ach_13", true)
	for ending in Endings.evaluate():
		if ending.get("id", "") == "truth":
			_check_unlock(&"ach_14", true)
	var played := ProgressTracker.time_played
	_check_unlock(&"ach_16", is_finite(played) and played > 0.0 and played < SPEEDRUN_SEC)
	_check_unlock(&"ach_18", GameManager.run_hardcore)

## condition is either a bool (milestone already met/not) or an int target
## (compared against the running _progress counter _increment_progress()
## keeps). Previously any int target >= 1 unlocked immediately on the
## first call regardless of actual progress (e.g. "kill 50 shadows"
## unlocked on the first kill) - the threshold branch below was dead
## (`pass`).
func _check_unlock(achievement_id: StringName, condition: Variant) -> void:
	if condition is bool:
		if condition:
			_unlock(achievement_id)
	elif condition is int:
		var current: int = int(_progress.get(String(achievement_id), 0))
		if current >= int(condition):
			_unlock(achievement_id)

## Раньше стадии спрашивались по выдуманным id вида "district_0".. "district_10",
## которых нет ни в PowerGrid, ни в DistrictManager: get_stage() всегда
## возвращал 0, и достижение «весь город» не открывалось никогда.
## Источник правды один — PowerGrid.
func _all_districts_full() -> bool:
	var pg = get_node_or_null("/root/PowerGrid")
	if not pg:
		return false
	return pg.all_restored()

func _all_docs_collected() -> bool:
	var pt = get_node_or_null("/root/ProgressTracker")
	if not pt:
		return false
	return pt.get_found_documents() >= pt.get_total_documents() and pt.get_total_documents() > 0

## Only called from a new game reset. Legacy checkpoints cannot earn instant medals.
func reset_speedrun() -> void:
	_speedrun_elapsed_usec = 0
	_speedrun_district_usec.clear()
	_speedrun_completed.clear()
	_speedrun_eligible = true
	_speedrun_clock_anchor = IntegrityGuard.gameplay_clock_usec
	SecurityVault.set_guarded_float(&"runtime_speedrun_usec", _speedrun_seal())

## The guard covers the splits and the finished districts as well as the total: each of them decides a medal.
func _speedrun_seal() -> float:
	return float(hash([_speedrun_elapsed_usec, _speedrun_district_usec, _speedrun_completed, _speedrun_clock_anchor, _speedrun_eligible]))

var _suspended: bool = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_suspended = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_sync_speedrun_clock()
		_suspended = false

func _sync_speedrun_clock() -> void:
	var clock: int = IntegrityGuard.gameplay_clock_usec
	# IntegrityGuard adds at most MAX_FRAME_USEC per active frame. Never turn
	# background time or a discontinuity into a fast, valid split.
	if not _speedrun_eligible:
		return
	var elapsed := clock - _speedrun_clock_anchor
	if elapsed < 0 or elapsed > IntegrityGuard.MAX_FRAME_USEC or IntegrityGuard.tampered \
			or SecurityVault.get_guarded_float(&"runtime_speedrun_usec", -1.0) != _speedrun_seal() \
			or _speedrun_elapsed_usec + elapsed > 604800000000:
		_speedrun_eligible = false
		SecurityVault.set_guarded_float(&"runtime_speedrun_usec", -1.0)
		return
	if elapsed == 0:
		return
	_speedrun_clock_anchor = clock
	if _suspended or get_tree().paused:
		SecurityVault.set_guarded_float(&"runtime_speedrun_usec", _speedrun_seal())
		return
	_speedrun_elapsed_usec += elapsed
	var district := String(DistrictManager.current_district)
	if DistrictManager.DISTRICTS.has(district) and not _speedrun_completed.has(district):
		_speedrun_district_usec[district] = int(_speedrun_district_usec.get(district, 0)) + elapsed
	SecurityVault.set_guarded_float(&"runtime_speedrun_usec", _speedrun_seal())

func speedrun_to_dict() -> Dictionary:
	_sync_speedrun_clock()
	return {"rev": 1, "run_id": SaveSystem.get_run_id(), "eligible": _speedrun_eligible,
		"elapsed_usec": _speedrun_elapsed_usec, "district_usec": _speedrun_district_usec.duplicate(),
		"completed": _speedrun_completed.duplicate()}

func speedrun_from_dict(raw: Variant) -> void:
	_speedrun_eligible = false
	_speedrun_elapsed_usec = 0
	_speedrun_district_usec.clear()
	_speedrun_completed.clear()
	_speedrun_clock_anchor = IntegrityGuard.gameplay_clock_usec
	SecurityVault.set_guarded_float(&"runtime_speedrun_usec", _speedrun_seal())
	if not raw is Dictionary or raw.get("run_id") != SaveSystem.get_run_id():
		return
	var revision: Variant = raw.get("rev")
	if not (revision is int or revision is float) or revision != 1:
		return
	var value: Variant = raw.get("elapsed_usec")
	if not _valid_usec(value):
		return
	var times: Variant = raw.get("district_usec")
	var completed: Variant = raw.get("completed")
	if not times is Dictionary or not completed is Array:
		return
	var splits := _clean_speedrun_times(times)
	if splits.size() != times.size() or splits.has("city"):
		return
	var total := 0
	for usec: int in splits.values():
		total += usec
	if total > int(value):
		return
	var finished: Array[String] = []
	for district: Variant in completed:
		if not district is String or not splits.has(district) or district in finished:
			return
		finished.append(district)
	_speedrun_elapsed_usec = int(value)
	_speedrun_district_usec = splits
	_speedrun_completed.assign(finished)
	var eligible: Variant = raw.get("eligible")
	_speedrun_eligible = eligible is bool and eligible and not IntegrityGuard.tampered
	SecurityVault.set_guarded_float(&"runtime_speedrun_usec", _speedrun_seal())

func _valid_usec(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var n := float(value)
	return is_finite(n) and n >= 0.0 and n <= 604800000000.0 and n == floorf(n)

func _clean_speedrun_times(raw: Variant) -> Dictionary:
	var clean := {}
	if raw is Dictionary:
		for scope: Variant in raw:
			if scope is String and (scope == "city" or DistrictManager.DISTRICTS.has(scope)):
				var value: Variant = raw[scope]
				if _valid_usec(value) and value > 0:
					clean[scope] = int(value)
	return clean

static func speedrun_tier(elapsed_usec: int, city: bool = false) -> String:
	if elapsed_usec <= 0:
		return ""
	var limits := CITY_LIMITS if city else DISTRICT_LIMITS
	for index in limits.size():
		if elapsed_usec <= limits[index] * 1000000:
			return SPEEDRUN_TIERS[index]
	return ""

func _finish_speedrun_district(district: String) -> void:
	_sync_speedrun_clock()
	if not _speedrun_eligible or _speedrun_completed.has(district) or not _speedrun_district_usec.has(district):
		return
	_speedrun_completed.append(district)
	SecurityVault.set_guarded_float(&"runtime_speedrun_usec", _speedrun_seal())
	_record_speedrun(district, int(_speedrun_district_usec[district]))

func _record_speedrun(scope: String, elapsed_usec: int) -> void:
	var tier := speedrun_tier(elapsed_usec, scope == "city")
	if tier.is_empty() or not _speedrun_eligible or IntegrityGuard.tampered or not NewGamePlus.get_modifier_toggle("achievements", true):
		return
	if _speedrun_bests.has(scope) and int(_speedrun_bests[scope]) <= elapsed_usec:
		return
	_speedrun_bests[scope] = elapsed_usec
	_save()
	speedrun_medal_awarded.emit(scope, tier, elapsed_usec)
	var path := "res://assets/audio/ui/" + "sfx_speedrun_medal_unlock.ogg"
	if not ResourceLoader.exists(path):
		path = "res://assets/audio/sfx/" + "ui_achievement.ogg"
	if ResourceLoader.exists(path):
		AudioManager.play_sfx(load(path) as AudioStream, -8.0)
	EventBus.inventory_notice.emit(speedrun_summary(scope))

func speedrun_summary(scope: String) -> String:
	var elapsed_usec := int(_speedrun_bests.get(scope, 0))
	var tier := speedrun_tier(elapsed_usec, scope == "city")
	if tier.is_empty():
		return ""
	var seconds := ceili(float(elapsed_usec) / 1000000.0)
	return LocalizationManager.tf("SPEEDRUN_SPLIT", [LocalizationManager.t(MEDAL_KEYS[tier]), "%02d:%02d" % [seconds / 60, seconds % 60]])

func _speedrun_entries() -> Array:
	var entries: Array = []
	var scopes: Array = DistrictManager.DISTRICTS.duplicate()
	scopes.append("city")
	for scope: String in scopes:
		var elapsed_usec := int(_speedrun_bests.get(scope, 0))
		var best_tier := speedrun_tier(elapsed_usec, scope == "city")
		var scope_name := LocalizationManager.t("SPEEDRUN_CITY" if scope == "city" else "DISTRICT_NAME_" + scope.to_upper())
		for index in SPEEDRUN_TIERS.size():
			var tier := SPEEDRUN_TIERS[index]
			var unlocked := not best_tier.is_empty() and SPEEDRUN_TIERS.find(best_tier) <= index
			entries.append({"id": "speedrun_" + tier + "_" + scope, "name": scope_name + " · " + LocalizationManager.t(MEDAL_KEYS[tier]),
				"description": speedrun_summary(scope) if unlocked else LocalizationManager.tf("SPEEDRUN_LIMIT", [(CITY_LIMITS if scope == "city" else DISTRICT_LIMITS)[index]]),
				"badge": "res://assets/textures/badges/badge_speedrun_%s_128.webp" % tier, "secret": false, "unlocked": unlocked})
	return entries
