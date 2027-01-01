extends Node
var secrets: int = 0
var kills: int = 0
var shadow_kills: int = 0
var puzzles: int = 0
var time_played: float = 0.0
## Legacy short-id marks remain readable in older run saves.
var _ach_done: Dictionary = {}
var _docs: Dictionary = {}
# The journal still indexes every readable item. Truth checks the actual authored
# media collections, not arbitrary journal entries or the auto-snapshot count.
const LORE_MEDIA_PATH := "res://content/districts/%s/lore_notes.json"
var _lore_media_ready: bool = false
var _required_audio_logs: Dictionary = {}
var _required_lore_photos: Dictionary = {}
var _audio_logs: Dictionary = {}
var _lore_photos: Dictionary = {}
## Какие именно секреты найдены. Счётчика `secrets` хватало достижениям, но
## не экрану коллекции: чтобы показать найденный секрет текстом, нужен id.
var _secrets_found: Dictionary = {}
## QA_SWARM_FINDINGS.md P1 (cheater): district_loot.gd's populate() had no
## gate at all, unlike secrets below - leaving and re-entering a district
## (which rebuilds the scene, world_runtime.gd) restocked every common item
## and repair part for free, indefinitely. One flag per district, same
## idempotent-dict shape as _secrets_found.
## Loot keys picked up ("district:index"); DistrictLoot spawns the others again on every rebuild.
var _loot_taken: Dictionary = {}
## G25 (GDD §18): firearms found in the world and the one ammo reserve they share.
const WEAPON_IDS: Array[String] = ["pistol", "rifle", "shotgun"]
const MAX_AMMO_RESERVE: int = 240
const MAGAZINE_CAPACITY := {"pistol": 12, "rifle": 30, "shotgun": 6}


func magazine(id: String) -> int:
	return SecurityVault.get_guarded_int(StringName("runtime_rounds_" + id), MAGAZINE_CAPACITY[id])


func set_magazine(id: String, rounds: int) -> void:
	SecurityVault.set_guarded_int(StringName("runtime_rounds_" + id), clampi(rounds, 0, MAGAZINE_CAPACITY[id]))


func _magazines() -> Dictionary:
	var result := {}
	for id: String in _weapons:
		result[id] = magazine(id)
	return result


## The ceiling the save's own schema gives every counter.
const MAX_COUNTER: int = 2147483647
var ammo: int:
	get: return SecurityVault.get_guarded_int(&"runtime_ammo")
	set(value): SecurityVault.set_guarded_int(&"runtime_ammo", clampi(value, 0, MAX_AMMO_RESERVE))
var _weapons: Dictionary = {}
## G21 (GDD §9): workbench blueprints learned (the pickup is spent on learning) and what was crafted from them.
const BLUEPRINT_IDS: Array[String] = ["enhanced_battery", "uv_flashlight", "strobe_flashlight", "portable_workbench", "battery_l2"]
const BLUEPRINT_ITEM_PREFIX: String = "blueprint_"
## Flashlight capacity from the workbench batteries: 0.2 enhanced, 0.4 level 2, the larger counts.
const MAX_BATTERY_BONUS: float = 0.4
var battery_bonus: float = 0.0
var _blueprints: Dictionary = {}
var _crafted: Dictionary = {}
## G26 (GDD §24.2): the album gets a photo of the moment for every document and audio log, secret, quest, first
## kill of a monster kind, artifact, and for each district entered, lit and saved: photo_total() >= 200 in all.
const PHOTO_DIR: String = "user://photos/"
const PHOTO_SIZE := Vector2i(128, 72)
const CREATURE_IDS: Array[String] = ["shadow", "crawler", "watcher", "hunter", "destroyer", "sharpshooter", "brute", "burner", "rotter", "hound", "tvar", "boss", "starukha"]
const ARTIFACT_ITEMS: Array[String] = ["ancient_key", "scope_lens", "serum", "radio_part"]
const PHOTO_MILESTONES: Dictionary = {50: "ach_09", 100: "ach_10", 200: "ach_17"}
## GDD 24.6, the statistics screen: counters beside kills and time. Saved with the run.
var deaths: int = 0
var shots: int = 0
var jumps: int = 0
var distance: float = 0.0
var items_picked: int = 0
var crafted: int = 0
var damage_taken: float = 0.0
var kills_by: Dictionary = {}
## The monster that landed the last hit on the player (the death screen's cause); cleared when a run starts.
var last_hit_by: StringName = &""
const DOC_ON_DISTRICT := "doc_engineer_log"
const DOC_ON_SECRET := "doc_family_letter"
## Signed JSON still uses floats for numbers. Validate before converting, not after.
func bounded_count(value: Variant, ceiling: int, fallback: int = 0) -> int:
	if value is int:
		return clampi(value, 0, ceiling)
	if value is float and is_finite(value):
		return int(clampf(value, 0.0, float(ceiling)))
	return fallback

func _metric(value: Variant) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), 0.0, 1.0e12)
	return 0.0

var _clock_anchor: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_lore_media_catalog()
	EventBus.secret_found.connect(_on_secret_found)
	EventBus.enemy_killed.connect(_on_kill)
	EventBus.puzzle_solved.connect(_on_puzzle)
	EventBus.district_restored.connect(_on_restored)
	EventBus.item_picked_up.connect(_on_item_picked_up)
	EventBus.game_over.connect(_on_death)
	EventBus.game_started.connect(_on_start)
	EventBus.player_damaged.connect(_on_damage)
	EventBus.quest_completed.connect(_on_quest)
	EventBus.district_entered.connect(_on_entered)
	EventBus.district_stage_changed.connect(_on_stage_photo)

func _exit_tree() -> void:
	request_ready()
	if not is_instance_valid(EventBus):
		return
	if EventBus.secret_found.is_connected(_on_secret_found):
		EventBus.secret_found.disconnect(_on_secret_found)
	if EventBus.enemy_killed.is_connected(_on_kill):
		EventBus.enemy_killed.disconnect(_on_kill)
	if EventBus.puzzle_solved.is_connected(_on_puzzle):
		EventBus.puzzle_solved.disconnect(_on_puzzle)
	if EventBus.district_restored.is_connected(_on_restored):
		EventBus.district_restored.disconnect(_on_restored)
	if EventBus.item_picked_up.is_connected(_on_item_picked_up):
		EventBus.item_picked_up.disconnect(_on_item_picked_up)
	if EventBus.game_over.is_connected(_on_death):
		EventBus.game_over.disconnect(_on_death)
	if EventBus.game_started.is_connected(_on_start):
		EventBus.game_started.disconnect(_on_start)
	if EventBus.player_damaged.is_connected(_on_damage):
		EventBus.player_damaged.disconnect(_on_damage)
	if EventBus.quest_completed.is_connected(_on_quest):
		EventBus.quest_completed.disconnect(_on_quest)
	if EventBus.district_entered.is_connected(_on_entered):
		EventBus.district_entered.disconnect(_on_entered)
	if EventBus.district_stage_changed.is_connected(_on_stage_photo):
		EventBus.district_stage_changed.disconnect(_on_stage_photo)

func _on_puzzle(_puzzle: StringName, _district: StringName) -> void:
	puzzles += 1

func _on_restored(_district: StringName, _stage: int) -> void:
	_unlock_doc(DOC_ON_DISTRICT)

func _on_death() -> void:
	deaths += 1

func _on_start() -> void:
	last_hit_by = &""

func _on_damage(amount: float) -> void:
	damage_taken += _metric(amount)

func _on_quest(id: String) -> void:
	_add_photo("quest_" + id)

func _on_entered(id: StringName) -> void:
	# Keep the album, signal and milestones. Only silence the automatic first toast.
	var arrival := id == &"suburbs" and distance < 0.5 and items_picked == 0
	_add_photo("district_%s_entered" % id, not arrival)

func _on_item_picked_up(item_id: StringName, _amount: int = 1) -> void:
	items_picked += 1
	var id := String(item_id)
	if ARTIFACT_ITEMS.has(id):
		_add_photo("artifact_" + id)
	if not id.begins_with(BLUEPRINT_ITEM_PREFIX) or not learn_blueprint(id.substr(BLUEPRINT_ITEM_PREFIX.length())):
		return
	InventoryManager.remove(item_id)
	EventBus.inventory_notice.emit(LocalizationManager.tf("BLUEPRINT_LEARNED", [LocalizationManager.name_for("ITEM_", item_id)]))

func _on_stage_photo(id: StringName, stage: int) -> void:
	if stage == DistrictData.Stage.STREETS:
		_add_photo("district_%s_lit" % id)
	elif stage == DistrictData.Stage.FULL:
		_add_photo("district_%s_saved" % id)

## One photo per id: stored in the save (SaveSystem.get_photos), its thumbnail beside it as a 128x72 snapshot of
## the view. A photo that counts towards a milestone unlocks the achievement (Photographer 50, Seeker 100,
## Collector 200).
func _add_photo(id: String, notify: bool = true) -> void:
	if not SaveSystem.add_photo(id):
		return
	_snap_thumbnail(id)
	var total: int = SaveSystem.get_photo_count()
	EventBus.photo_added.emit(total)
	if notify:
		EventBus.inventory_notice.emit(LocalizationManager.tf("PHOTO_ADDED", [total]))
	if PHOTO_MILESTONES.has(total):
		AchievementManager.unlock(String(PHOTO_MILESTONES[total]))

func _snap_thumbnail(id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var shot := get_viewport().get_texture().get_image()
	if shot == null or shot.is_empty():
		return
	shot.resize(PHOTO_SIZE.x, PHOTO_SIZE.y, Image.INTERPOLATE_BILINEAR)
	DirAccess.make_dir_recursive_absolute(PHOTO_DIR)
	shot.save_png(PHOTO_DIR + id + ".png")

## Every photo the game can give: its documents and audio logs, secrets, quests, monster kinds, artifacts
## (story items, weapons, blueprints) and three per district.
func photo_total() -> int:
	return Endings.get_total_documents() + MAX_SECRETS + QuestManager.get_all_quests().size() + CREATURE_IDS.size() \
		+ ARTIFACT_ITEMS.size() + WEAPON_IDS.size() + BLUEPRINT_IDS.size() + 3 * DistrictSceneFactory.DISTRICTS.size()

func unlock_weapon(id: String) -> bool:
	if not WEAPON_IDS.has(id) or _weapons.has(id):
		return false
	_weapons[id] = true
	_add_photo("artifact_weapon_" + id)
	return true

func has_weapon(id: String) -> bool:
	return _weapons.has(id)

func get_weapons() -> Array:
	return _weapons.keys()

func add_ammo(count: int) -> void:
	ammo += count

func learn_blueprint(id: String) -> bool:
	if not BLUEPRINT_IDS.has(id) or _blueprints.has(id):
		return false
	_blueprints[id] = true
	_add_photo("artifact_blueprint_" + id)
	return true

func knows_blueprint(id: String) -> bool:
	return _blueprints.has(id)

func mark_crafted(id: String) -> void:
	if BLUEPRINT_IDS.has(id):
		_crafted[id] = true

func has_crafted(id: String) -> bool:
	return _crafted.has(id)

func blueprints_known() -> int:
	return _blueprints.size()

func raise_battery_bonus(bonus: float) -> void:
	if is_finite(bonus):
		battery_bonus = clampf(maxf(battery_bonus, bonus), 0.0, MAX_BATTERY_BONUS)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_clock_anchor = 0

func _process(_delta: float) -> void:
	# Statistics use foreground elapsed time, not simulation delta or the
	# separately guarded medal clock. The leaderboard ranks by it, so a hitch
	# counts up to the same limit; only a pause or lost focus starts afresh.
	if not GameManager.is_playing() or get_tree().paused or AudioManager.is_suspended() or UIManager.is_hud_blocked():
		_clock_anchor = 0
		return
	var player := GameManager.player
	if not is_instance_valid(player) or not bool(player.get("gameplay_active")):
		_clock_anchor = 0
		return
	var now := Time.get_ticks_usec()
	if _clock_anchor > 0:
		time_played += float(clampi(now - _clock_anchor, 0, IntegrityGuard.MAX_FRAME_USEC)) / 1000000.0
	_clock_anchor = now

## Один и тот же секрет не должен считаться дважды: он queue_free()-ится
## при взятии, но сохранение/загрузка в том же сеансе могла бы повторить id.
func _on_secret_found(id: StringName) -> void:
	var key := String(id)
	if key != "" and _secrets_found.has(key):
		return
	if key != "":
		_secrets_found[key] = true
	secrets += 1
	_add_photo("secret_" + key)
	_unlock_doc(DOC_ON_SECRET)

func is_secret_found(id: String) -> bool:
	return _secrets_found.get(id, false)

func is_loot_taken(key: String) -> bool:
	return _loot_taken.get(key, false)

func mark_loot_taken(key: String) -> void:
	_loot_taken[key] = true

func _on_kill(id: StringName) -> void:
	kills += 1
	kills_by[String(id)] = int(kills_by.get(String(id), 0)) + 1
	if CREATURE_IDS.has(String(id)):
		_add_photo("creature_" + String(id))
	if id == &"shadow":
		shadow_kills += 1

func _load_lore_media_catalog() -> void:
	_lore_media_ready = false
	var audio: Dictionary = {}
	var photos: Dictionary = {}
	for district: StringName in DistrictLoot.LORE_DOCS:
		var path := LORE_MEDIA_PATH % district
		if not FileAccess.file_exists(path):
			return
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary or not parsed.get("notes") is Array:
			return
		var placed: Array = DistrictLoot.LORE_DOCS[district]
		var seen: Dictionary = {}
		for entry: Variant in parsed["notes"]:
			if not entry is Dictionary:
				continue
			var id: Variant = entry.get("id")
			if not id is String or not placed.has(id) or seen.has(id):
				continue
			match entry.get("item_type"):
				"audio_log": audio[id] = true
				"photo": photos[id] = true
				"document": pass
				_: return
			seen[id] = true
		if seen.size() != placed.size():
			return
	_required_audio_logs = audio
	_required_lore_photos = photos
	_lore_media_ready = not audio.is_empty() and not photos.is_empty()

## What the find is made of: a print, a cassette or paper. Its prop and its Journal page both ask here.
func media_kind(id: String) -> StringName:
	return &"audio_log" if _required_audio_logs.has(id) else &"photo" if _required_lore_photos.has(id) else &"document"

func _unlock_doc(id: String) -> void:
	if _docs.get(id, false):
		return
	_docs[id] = true
	if _required_audio_logs.has(id):
		_audio_logs[id] = true
	elif _required_lore_photos.has(id):
		_lore_photos[id] = true
	_add_photo("doc_" + id)
	EventBus.document_unlocked.emit(StringName(id))
## Публичная обёртка: документы поднимаются ещё и руками с земли,
## а не только выдаются за события.
func unlock_doc(id: String) -> void:
	_unlock_doc(id)

func is_doc_unlocked(id: String) -> bool:
	return _docs.get(id, false)

func count_docs() -> int:
	return _docs.size()
func _districts_restored() -> int:
	var n := 0
	for d in PowerGrid.all_districts():
		if d.stage >= DistrictData.Stage.FULL:
			n += 1
	return n
## Ниже — API, которое спрашивают EndingsManager и AchievementManager
## через has_method(). Этих методов здесь не было, поэтому проверки молча
## возвращали 0/false: концовка «Свет» (все документы) была недостижима,
## а «Истина» — тем более. Считаем по тем же 13 документам, что и Endings.
func get_total_documents() -> int:
	return Endings.get_total_documents()

func get_found_documents() -> int:
	return count_docs()

func get_found_audio_logs() -> int:
	return _audio_logs.size()

func get_total_audio_logs() -> int:
	return _required_audio_logs.size()

func get_found_lore_photos() -> int:
	return _lore_photos.size()

func get_total_lore_photos() -> int:
	return _required_lore_photos.size()

func has_all_audio_logs() -> bool:
	return _lore_media_ready and get_found_audio_logs() == get_total_audio_logs()

func has_all_photos() -> bool:
	return _lore_media_ready and get_found_lore_photos() == get_total_lore_photos()

## GDD.md:350 (G34) "бункер D11": the bunker is real content - secret
## secret_power_station_02 (content/secrets.json, zone z_bunker, spawned by
## DistrictLoot). It used to be aliased to "power station FULL", which every
## winning run already has, so the Truth ending never asked for the bunker.
const BUNKER_SECRET_ID: String = "secret_power_station_02"
func is_bunker_accessed() -> bool:
	return is_secret_found(BUNKER_SECRET_ID)

func get_stats() -> Dictionary:
	return {"secrets": secrets, "kills": kills, "puzzles": puzzles, "time_played": time_played, "districts": _districts_restored()}
func to_dict() -> Dictionary:
	return {"secrets": secrets, "kills": kills, "shadow_kills": shadow_kills, "puzzles": puzzles, "time_played": time_played,
		"ach": _ach_done.keys().map(func(k): return String(k)),
		"docs": _docs.keys().filter(func(k): return _docs[k]).map(func(k): return String(k)),
		"audio_logs": _audio_logs.keys(), "lore_photos": _lore_photos.keys(),
		"secret_ids": _secrets_found.keys().map(func(k): return String(k)),
		"loot_taken": _loot_taken.keys().map(func(k): return String(k)),
		"weapons": _weapons.keys(), "ammo": ammo, "magazines": _magazines(), "blueprints": _blueprints.keys(), "crafted": _crafted.keys(),
		"battery_bonus": battery_bonus, "deaths": deaths, "shots": shots, "jumps": jumps, "distance": distance,
		"items_picked": items_picked, "crafted_items": crafted, "damage_taken": damage_taken, "kills_by": kills_by}
## content/secrets.json ships exactly 26 secrets (district_loot.gd/secret.gd
## both document this) - a real, fixed content total, unlike kills/puzzles
## below which have no such fixed roster in this project (kills accumulate
## indefinitely across a playthrough; inventing a puzzle total without a
## documented source would risk a wrong cap breaking a legitimate save).
const MAX_SECRETS: int = 26

func _restore_media_ids(raw: Variant, required: Dictionary) -> Dictionary:
	var found: Dictionary = {}
	if not raw is Array:
		return found
	for id: Variant in raw:
		if id is String and required.has(id) and _docs.has(id):
			found[id] = true
			if found.size() == required.size():
				break
	return found

func from_dict(d: Dictionary) -> void:
	_clock_anchor = 0
	# SECURITY_PATCH_SPEC P-07: every field here used to be trusted raw off
	# a signed-but-hand-editable save. secrets has a real fixed total to
	# clamp against; kills/puzzles don't (see MAX_SECRETS comment), but
	# negative counters and a nonsensical shadow_kills > kills are always
	# wrong regardless of any total, so those are still worth closing.
	secrets = bounded_count(d.get("secrets"), MAX_SECRETS)
	kills = bounded_count(d.get("kills"), MAX_COUNTER)
	shadow_kills = bounded_count(d.get("shadow_kills"), kills)
	puzzles = bounded_count(d.get("puzzles"), MAX_COUNTER)
	time_played = _metric(d.get("time_played", 0.0))
	_ach_done.clear()
	for k in d.get("ach", []):
		_ach_done[String(k)] = true
	_docs.clear()
	for k in d.get("docs", []):
		_docs[String(k)] = true
	# Older v3 saves have only the journal IDs. Backfill only a media item's
	# own collected ID, never infer completion from the number of entries.
	var legacy_ids: Array = _docs.keys()
	_audio_logs = _restore_media_ids(d.get("audio_logs", legacy_ids), _required_audio_logs)
	_lore_photos = _restore_media_ids(d.get("lore_photos", legacy_ids), _required_lore_photos)
	_secrets_found.clear()
	for k in d.get("secret_ids", []):
		_secrets_found[String(k)] = true
	_loot_taken.clear()
	for k in d.get("loot_taken", []):
		_loot_taken[String(k)] = true
	_weapons.clear()
	for k in d.get("weapons", []):
		if WEAPON_IDS.has(String(k)):
			_weapons[String(k)] = true
	ammo = bounded_count(d.get("ammo"), MAX_AMMO_RESERVE)
	var saved: Variant = d.get("magazines", {})
	for id: String in WEAPON_IDS:
		var capacity: int = MAGAZINE_CAPACITY[id]
		var rounds: int = bounded_count(saved[id], capacity) if saved is Dictionary and saved.has(id) else capacity
		set_magazine(id, rounds)
	_blueprints.clear()
	for k in d.get("blueprints", []):
		if BLUEPRINT_IDS.has(String(k)):
			_blueprints[String(k)] = true
	_crafted.clear()
	for k in d.get("crafted", []):
		if BLUEPRINT_IDS.has(String(k)):
			_crafted[String(k)] = true
	battery_bonus = minf(_metric(d.get("battery_bonus", 0.0)), MAX_BATTERY_BONUS)
	deaths = bounded_count(d.get("deaths"), MAX_COUNTER)
	shots = bounded_count(d.get("shots"), MAX_COUNTER)
	jumps = bounded_count(d.get("jumps"), MAX_COUNTER)
	distance = _metric(d.get("distance", 0.0))
	items_picked = bounded_count(d.get("items_picked"), MAX_COUNTER)
	crafted = bounded_count(d.get("crafted_items"), MAX_COUNTER)
	damage_taken = _metric(d.get("damage_taken", 0.0))
	kills_by.clear()
	var by: Variant = d.get("kills_by", {})
	if by is Dictionary:
		for k in by:
			var count := bounded_count(by[k], MAX_COUNTER)
			if String(k).length() <= 24 and count > 0:
				kills_by[String(k)] = count
