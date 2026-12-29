extends Node

signal district_checkpoint(id: StringName, saved: bool)

const SAVE_PATH: String = "user://tls_savegame.save"
const SAVE_VERSION: int = 3
const AUTOSAVE_INTERVAL: float = 30.0
const MAX_SLOTS: int = 4

## RELEASE CONVERGENCE STEP 5 (anti-tamper): the T16 "checksum" was a plain
## SHA-256 of the body — proves *corruption* (bit rot, truncated write) but
## not *authenticity*: anyone can hand-edit data_json and recompute a
## matching sha256_text() with no secret needed. HMAC-SHA256 needs this key
## to produce a valid signature, so a save-editor now has to find the key in
## the binary first, not just re-hash. Honest scope, documented once here so
## it isn't re-litigated per call site: this is a SPEED BUMP, not real
## anti-cheat. The key ships inside the client for an offline single-player
## game with no server to hold a real secret — anyone willing to decompile
## the binary can still forge a signed save. Real server-side anti-cheat is
## impossible without a backend this game doesn't have (see
## docs/KNOWN_ISSUES.md). This still stops the common case (a text editor on
## the JSON) which the old plain hash didn't.
## v10 G-RED2 (V9): the key is two byte tables that meet in _key(), not a string constant, so `strings` on the bundle does not show it. The scope is the one above: every install has the same key,
## because Export Save has to be verifiable on a new phone; this keeps out the text editor and the `strings` reader, not a decompiler. The value is unchanged, so no signed file on a device breaks.
const _KEY_A: PackedByteArray = [26, 41, 178, 210, 145, 108, 44, 253, 63, 83, 14, 240, 30, 207, 16, 229, 135, 149, 180, 136, 195, 159, 242, 136, 175, 16, 125, 243, 219, 245, 228, 153]
const _KEY_B: PackedByteArray = [78, 101, 225, 255, 226, 13, 90, 152, 88, 50, 99, 149, 51, 185, 33, 200, 179, 243, 133, 235, 250, 250, 196, 234, 157, 113, 69, 151, 238, 147, 212, 170]

static func _key() -> PackedByteArray:
	var key := PackedByteArray()
	key.resize(_KEY_A.size())
	for i: int in _KEY_A.size():
		key[i] = _KEY_A[i] ^ _KEY_B[i]
	return key

static func _sign(body: String) -> String:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, _key(), body.to_utf8_buffer()).hex_encode()

## Side saves use the same installation-bound counter and authenticated backups as Continue.
static func write_signed(path: String, data: Variant) -> bool:
	if not SecurityVault._plain_value(data, 0):
		return false
	return SecurityVault.write_checkpoint(path, JSON.stringify(data).to_utf8_buffer())

## The data of a signed side file, or null when it is missing, not an
## envelope, tampered with, or its body does not parse.
static func read_signed(path: String) -> Variant:
	if not SecurityVault._checkpoint_path_ok(path):
		return null
	if SecurityVault.has_checkpoint(path):
		if not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".tmp"):
			return null
		for rank in BACKUP_DEPTH + 1:
			var raw := SecurityVault._checkpoint_bytes(path, rank)
			if raw.is_empty():
				continue
			var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
			if parsed == null:
				continue
			parsed = _safe_side_data(path, parsed)
			if parsed == null:
				continue
			if rank > 0:
				SecurityVault._log_recovery(path, "side backup")
			return parsed
		return null
	if not FileAccess.file_exists(path):
		return null
	var parser := JSON.new()
	var bytes := SecurityVault._read(path, SecurityVault.LIMIT)
	if bytes.is_empty() or parser.parse(bytes.get_string_from_utf8()) != OK:
		return null
	var envelope: Variant = parser.data
	if not (envelope is Dictionary) or not envelope.has("hmac") or not envelope.has("data_json"):
		return null
	if not (envelope["hmac"] is String) or not (envelope["data_json"] is String):
		return null
	var body := String(envelope["data_json"])
	if String(envelope["hmac"]) != _sign(body):
		return null
	if parser.parse(body) != OK:
		return null
	return _safe_side_data(path, parser.data)

## Validate side-save containers before typed consumers or numeric conversions run.
static func _safe_side_data(path: String, value: Variant) -> Variant:
	if not SecurityVault._plain_value(value, 0):
		return null
	if path.ends_with("ng_plus_data.json"):
		if not value is Dictionary or not value.get("modifiers", []) is Array or not value.get("active", false) is bool:
			return null
		var level: Variant = value.get("ng_plus", 0)
		if not (level is int or level is float):
			return null
		value["ng_plus"] = int(clampf(float(level), 0.0, 3.0))
		for modifier: Variant in value.get("modifiers", []):
			if not modifier is String:
				return null
	# MetaLoop checks every field itself; here only the container, so a broken file falls back to its backup.
	if path.ends_with("meta_loop.json") and not value is Dictionary:
		return null
	if path.ends_with("achievements.cfg"):
		if not value is Dictionary:
			return null
		for key: String in ["unlocked", "progress", "speedrun_bests"]:
			if not value.get(key, {}) is Dictionary:
				return null
		for key: Variant in value.get("unlocked", {}):
			if not value.unlocked[key] is bool:
				return null
		for key: Variant in value.get("progress", {}):
			var number: Variant = value.progress[key]
			if not (number is int or number is float):
				return null
			value.progress[key] = int(clampf(float(number), 0.0, 999999.0))
	return value

## RELEASE CONVERGENCE STEP 6 (anti "lost phone"): the live save is the one
## Continue reads (SAVE_PATH, via has_save()/load_all()) - the 4-slot API
## below already carries a static-audit note that its own UI is archived/
## unreachable, so export/import targets SAVE_PATH only, not the slots.
## No native Android share-sheet plugin exists in this project (same
## honest scope as win_screen.gd's clipboard Share) - this writes a real
## file to the OS's own Downloads folder, which the player moves to a new
## device however they like (their file manager, a cloud-drive app, a
## cable), then Import reads it back from that same folder. Documented
## owner-facing flow: RELEASE_CHECKLIST.md.
const EXPORT_FILENAME: String = "tls_save_export.json"

## src_path/dest_path/filename default to the real save + real export name;
## _save_integrity_check.gd's fuzz-style gate overrides them to a scratch
## file instead, the same reason its other checks use _SLOT=97 instead of a
## real slot - this must never be able to touch a developer's actual save.
func _export_path(filename: String = EXPORT_FILENAME) -> String:
	# Explicit paths let callers choose a destination, including disposable QA storage.
	if filename.is_absolute_path():
		return filename
	return OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS).path_join(filename)

func export_save_to_file(src_path: String = SAVE_PATH, filename: String = EXPORT_FILENAME) -> bool:
	if not _path_allowed(src_path) or not _path_allowed(filename):
		return false
	var payload := _read_validated(src_path)
	if payload.is_empty():
		return false
	# Explicit portable exports are signed with the transfer key, never the install key.
	var body := JSON.stringify(payload)
	var dst := _export_path(filename)
	var file := FileAccess.open(dst + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	var stored := file.store_string(JSON.stringify({"hmac":_sign(body), "data_json":body}))
	file.flush()
	var error := file.get_error()
	file.close()
	if stored and error == OK and not _read_envelope(dst + ".tmp").is_empty() \
			and _backup_export(dst) \
			and DirAccess.rename_absolute(dst + ".tmp", dst) == OK:
		return true
	DirAccess.remove_absolute(dst + ".tmp")
	return false

func _backup_export(path: String) -> bool:
	if not FileAccess.file_exists(path) or _read_envelope(path).is_empty():
		return true
	var previous := SecurityVault._read(path, SecurityVault.LIMIT)
	var staged := path + ".bak.tmp"
	if previous.is_empty() or SecurityVault._write(staged, previous) != OK or _read_envelope(staged).is_empty():
		return false
	return DirAccess.rename_absolute(staged, path + ".bak") == OK


static func _path_allowed(path: String) -> bool:
	return not path.is_empty() and not path.contains("..")

## Validates the exported file is a genuine, signature-passing save
## envelope before touching anything - a garbage/foreign file in Downloads
## named the same never reaches dest_path. Backs up the current save to
## .bak first (the same convention _write_atomic() already uses), so an
## accidental import is recoverable the same way a corrupt autosave is.
func import_save_from_file(dest_path: String = SAVE_PATH, filename: String = EXPORT_FILENAME) -> bool:
	if not _path_allowed(filename) or not SecurityVault._checkpoint_path_ok(dest_path):
		return false
	var exported := _read_envelope(_export_path(filename))
	if dest_path != SAVE_PATH:
		var slot := int(exported.get("slot_id", -1))
		if slot < 1 or slot > MAX_SLOTS or dest_path != _get_slot_path(slot):
			return false
	elif exported.has("slot_id"):
		return false
	if exported.is_empty() or _saving:
		return false
	exported.erase("import_receipt")
	if dest_path != SAVE_PATH:
		return _write_atomic(dest_path, exported)
	_saving = true
	var restored := _import_main_checkpoint(exported)
	_saving = false
	return restored


func _import_main_checkpoint(exported: Dictionary) -> bool:
	if not _recover_pending_checkpoints():
		return false
	var run := clean_run_id(exported.get("run_id"))
	if run.is_empty():
		# A legacy portable export without a run ID must still identify the
		# same run each time this exact authenticated snapshot is selected.
		run = JSON.stringify(exported).sha256_text().substr(0, RUN_ID_BYTES * 2)
	exported["run_id"] = run
	var receipt := _new_run_id()
	exported["import_receipt"] = receipt
	if not _write_atomic(IMPORT_STAGE, exported):
		return false
	if not _bind_economy(exported, run, receipt):
		_remove_with_backups(IMPORT_STAGE)
		return false
	# The vault is authoritative once committed. A failure promoting the
	# stage leaves a recoverable checkpoint and cannot let autosave erase it.
	var promoted := _recover_import()
	return _hydrate_checkpoint(exported) and promoted


func prepared_import(run: String, receipt: String) -> Dictionary:
	if not _saving or not FileAccess.file_exists(IMPORT_STAGE):
		return {}
	var staged := _read_envelope(IMPORT_STAGE)
	if staged.get("run_id") != run or staged.get("import_receipt") != receipt:
		return {}
	return staged

var _pending_player_pos: Vector3 = Vector3.INF
var _saving := false
var _recovered_run := false
var _autosave_timer: float = AUTOSAVE_INTERVAL
var _quest_data: Dictionary = {}
var _photos: Array = []
## The streak belongs to the profile like the day's claim in tls_daily.json: reset_all() (New Game, New Game+, a Retry with no
## save) keeps it, wipe_all_saves() (Reset progress, a Hardcore death) clears it. It read "Streak: 0" over "Completed!".
var _daily_streak: int = 0
var _last_daily_time: int = 0
## P1 (FINAL INTEGRATION wave): "seen the onboarding overlay" - deliberately
## NOT touched by reset_all() (a "New Game" reset re-runs progress/inventory/
## quests, not "has this player ever seen the tutorial"), so it survives
## across New Game resets on the same save slot and only ever shows once.
var _onboard_done: bool = false

## One New Game+ level per run (NewGamePlus.activate_ng_plus asks for the name): reset_all() starts a run under a new name, every save of
## the run carries it, and a Continue or a Retry loads the same one back, so the pre-boss save is still the same run. Hex of a fixed
## length, so a name read from a file is checked by its shape; Crypto bytes, not randi(), because a seeded RNG hands two runs one name.
const RUN_ID_BYTES: int = 8
static var RUN_ID_PATTERN := RegEx.create_from_string("^[0-9a-f]{%d}$" % (RUN_ID_BYTES * 2))
var _run_id: String = _new_run_id()

static func _new_run_id() -> String:
	return Crypto.new().generate_random_bytes(RUN_ID_BYTES).hex_encode()

func get_run_id() -> String:
	return _run_id

## The name a file claims, or "" when it is not one this game could have written (5000 characters, a dictionary, a number).
static func clean_run_id(raw: Variant) -> String:
	if raw is String and raw.length() == RUN_ID_BYTES * 2 and RUN_ID_PATTERN.search(raw) != null:
		return String(raw)
	return ""

## A save with no name (every save from before this field) or a forged one starts a new run on load, so it counts as unbanked once.
func _adopt_run_id(raw: Variant) -> void:
	var saved := clean_run_id(raw)
	if saved.is_empty():
		saved = clean_run_id(SecurityVault.bonus_ledger().get("run_id", ""))
	if not saved.is_empty():
		_run_id = saved

func ensure_live_economy() -> bool:
	return SecurityVault.bind_existing_economy(_run_id)


func _bind_economy(data: Dictionary, run: String, import_id: String = "") -> bool:
	var skills: Dictionary = data.get("skill_tree", {})
	var wallet: Dictionary = data.get("wallet", {})
	var mask := 0
	for item: Variant in data.get("upgrades", {}).get("applied", []):
		if item is String or item is StringName:
			mask |= UpgradeSystem.upgrade_bit(StringName(item))
	var balance := ProgressTracker.bounded_count(wallet.get("coins"), CoinWallet.MAX_COINS)
	if not wallet.is_empty() and wallet.get("purchase_marker", "") != SecurityVault.purchase_marker():
		balance = CoinWallet.guarded_balance()
	var initial_economy: Dictionary = {"coins": balance, "mask": mask, "points": ProgressTracker.bounded_count(skills.get("skill_points"), 9999),
		"ranks": SkillTreeManager.clean_skills(skills.get("unlocked_skills", {})), "level": maxi(1, ProgressTracker.bounded_count(data.get("xp", {}).get("level"), 60))}
	# Detect a real previous balance mismatch before deliberately replacing it.
	CoinWallet.guarded_balance()
	if not SecurityVault.bind_run_economy(run, initial_economy, import_id):
		return false
	CoinWallet.sync_committed(false)
	SkillTreeManager.sync_from_vault()
	return true


# Only reached during compaction after thousands of runs; no per-frame slot reads.
func retained_economy_runs() -> Array[String]:
	var kept: Array[String] = [_run_id]
	for slot in range(0, MAX_SLOTS + 1):
		var path := SAVE_PATH if slot == 0 else _get_slot_path(slot)
		var data := _read_envelope(path)
		var run := clean_run_id(data.get("run_id"))
		if not run.is_empty() and not kept.has(run):
			kept.append(run)
	return kept


func apply_daily_receipt() -> void:
	var claim := SecurityVault.daily_receipt()
	if not claim.is_empty() and int(claim.utc) >= _last_daily_time:
		_daily_streak = int(claim.streak)
		_last_daily_time = int(claim.utc)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_adopt_profile")
	EventBus.district_restored.connect(_save_restoration, CONNECT_DEFERRED)
	EventBus.puzzle_solved.connect(func(_a, _b): autosave(), CONNECT_DEFERRED)
	EventBus.purchase_success.connect(func(_a): autosave(), CONNECT_DEFERRED)
	EventBus.secret_found.connect(func(_a): autosave(), CONNECT_DEFERRED)

func _process(delta: float) -> void:
	if not GameManager.is_playing():
		return
	_autosave_timer -= delta
	if _autosave_timer <= 0.0:
		_autosave_timer = AUTOSAVE_INTERVAL
		# BREAK_REPORT B13: this used to write save_slot(4), a slot Continue
		# (load_all() / SAVE_PATH) never reads - the multi-slot picker UI
		# that could load it was archived, so the timer protected nothing.
		# A crash rolled back to the last event-driven _save() (travel,
		# secret, puzzle, purchase), not to within 30 seconds. Writing the
		# real save here is what "protects a crash" actually requires.
		autosave()

## The profile fields of the main save (the daily streak, the day of the last claim, the onboarding flag) are read at launch: a New Game after a relaunch used to start them at zero
## and the next save wrote the zeros over the file. A file that does not read is left alone here; Continue still goes through _read_validated.
func _adopt_profile() -> void:
	if not _recover_pending_checkpoints():
		return
	var data := _read_validated(SAVE_PATH)
	if data.is_empty():
		return
	_daily_streak = int(data.get("daily_streak", 0))
	_last_daily_time = int(data.get("last_daily_time", 0))
	_onboard_done = bool(data.get("onboard_done", false))
	apply_daily_receipt()

func has_save() -> bool:
	return _recover_pending_checkpoints() and not _read_validated(SAVE_PATH).is_empty()

## T16: сейв-целостность. Раньше JSON писался напрямую в целевой файл —
## обрыв игры/питания посреди записи оставлял битый .save без возможности
## восстановления. Теперь: temp+rename (атомарно), SHA-256 в конверте,
## .bak — копия предыдущего валидного сейва на случай, если новый бит.

## Signed portable saves carry a separate signature over ending progress.
## Unsigned migration discards these fields.
## Signs a JSON round-tripped copy so write and verify see the same text:
## the writer holds ints (stage 2), the verifier holds what JSON.parse gives
## back (2.0), and stringify(2) != stringify(2.0). Signing the raw dict made
## every load fail this check and silently reset all district power and
## ProgressTracker data (found by the G16 respawn regression, suite P2r).
func _sign_progress(power: Dictionary, progress: Dictionary) -> String:
	var canon: Variant = JSON.parse_string(JSON.stringify({"power": power, "progress": progress}))
	return _sign(JSON.stringify(canon))

func _bound_field(section: Dictionary, key: String, maximum: float, minimum: float = 0.0) -> bool:
	if not section.has(key):
		return true
	var raw: Variant = section[key]
	if not (raw is int or raw is float) or not is_finite(float(raw)):
		return false
	var bounded := clampf(float(raw), minimum, maximum)
	if raw is int:
		section[key] = int(bounded)
	else:
		section[key] = bounded
	return true


func _valid_checkpoint(data: Dictionary) -> bool:
	if not SecurityVault._plain_value(data, 0):
		return false
	for key: String in ["wallet", "shop", "upgrades", "inventory", "power", "encyclopedia", "progress", "cartography", "settings", "run", "puzzles", "quests", "xp", "skill_tree", "flashlight", "speedrun", "vitals"]:
		if data.has(key) and not data[key] is Dictionary:
			return false
	# The loaders cast these unchecked: a wrong type stopped a load halfway, with one run's wallet and another run's world.
	for rule: Array in [["power", "stages", TYPE_DICTIONARY], ["encyclopedia", "unlocked", TYPE_ARRAY], ["settings", "settings", TYPE_DICTIONARY],
			["speedrun", "run_id", TYPE_STRING], ["vitals", "unit", TYPE_STRING], ["wallet", "purchase_marker", TYPE_STRING]]:
		var section: Dictionary = data.get(rule[0], {})
		if section.has(rule[1]) and typeof(section[rule[1]]) != rule[2]:
			return false
	var inventory: Dictionary = data.get("inventory", {})
	var pack: Variant = inventory.get("slots", [])
	var gear: Variant = inventory.get("equipment", {})
	if not pack is Array or pack.size() > InventoryManager.MAX_SAVED_SLOTS:
		return false
	if not gear is Dictionary or gear.size() > InventoryManager.equipment.size():
		return false
	var stages: Dictionary = data.get("power", {}).get("stages", {})
	if stages.size() > DistrictManager.DISTRICTS.size():
		return false
	for id: Variant in stages:
		if not _bound_field(stages, id, DistrictData.Stage.FULL):
			return false
	for id: Variant in data.get("encyclopedia", {}).get("unlocked", []):
		if not (id is String or id is StringName):
			return false
	if not data.get("tampered", false) is bool or not data.get("onboard_done", false) is bool or not data.get("settings", {}).get("settings", {}).get("hardcore", false) is bool:
		return false
	if data.has("run_id") and clean_run_id(data.run_id).is_empty():
		return false
	if data.has("import_receipt") and clean_run_id(data.import_receipt).is_empty():
		return false
	var skill: Dictionary = data.get("skill_tree", {})
	if not skill.get("unlocked_skills", {}) is Dictionary or not data.get("upgrades", {}).get("applied", []) is Array:
		return false
	for key: String in ["billing", "claimed_iap_tokens", "retired_iap_tokens", "bonus_ledger", "wallet_paid"]:
		if data.has(key) or data.get("settings", {}).has(key):
			return false
	# A checkpoint carries two switches. Any other on/off key was written by hand.
	for key: Variant in data:
		if data[key] is bool and key not in ["tampered", "onboard_done"]:
			return false
	if data.has("bonus_receipt") and not SecurityVault._is_hex_id(data.bonus_receipt, 32):
		return false
	var progress: Dictionary = data.get("progress", {})
	for key: String in ["ach", "docs", "secret_ids", "loot_taken", "weapons", "blueprints", "crafted"]:
		if not progress.get(key, []) is Array:
			return false
		for item: Variant in progress.get(key, []):
			if not (item is String or item is StringName):
				return false
	for key: String in ["secrets", "kills", "shadow_kills", "puzzles", "deaths", "shots", "jumps", "distance", "items_picked", "crafted_items", "damage_taken"]:
		if not _bound_field(progress, key, 2147483647):
			return false
	var magazines: Variant = progress.get("magazines", {})
	if not magazines is Dictionary:
		return false
	for id: String in magazines:
		if not ProgressTracker.MAGAZINE_CAPACITY.has(id) or not _bound_field(magazines, id, ProgressTracker.MAGAZINE_CAPACITY[id]):
			return false
		if floorf(magazines[id]) != magazines[id]:
			return false
	var kills_by: Variant = progress.get("kills_by", {})
	if not kills_by is Dictionary:
		return false
	for enemy: String in kills_by:
		if not _bound_field(kills_by, enemy, 2147483647):
			return false
	if not _bound_field(progress, "battery_bonus", ProgressTracker.MAX_BATTERY_BONUS):
		return false
	var xp: Dictionary = data.get("xp", {})
	if not _bound_field(xp, "level", XpManager.MAX_LEVEL, 1.0):
		return false
	var level := int(xp.get("level", 1))
	var threshold := maxi(1, int(XpManager.base_xp_per_level * pow(XpManager.xp_growth_factor, level - 1)))
	if not _bound_field(xp, "current_xp", threshold - 1 if level < XpManager.MAX_LEVEL else 0) \
			or not _bound_field(xp, "total_skill_points", level - 1):
		return false
	if xp.has("xp_to_next"):
		xp.xp_to_next = threshold
	if not _bound_field(data.get("wallet", {}), "coins", IntegrityGuard.MAX_COINS) \
			or not _bound_field(data.get("skill_tree", {}), "skill_points", 9999) \
			or not _bound_field(data.get("run", {}), "play_time", 315360000.0) \
			or not _bound_field(data.get("progress", {}), "time_played", 315360000.0) \
			or not _bound_field(data.get("progress", {}), "ammo", ProgressTracker.MAX_AMMO_RESERVE) \
			or not _bound_field(data, "daily_streak", 999999) \
			or not _bound_field(data, "last_daily_time", 253402300799.0):
		return false
	if data.has("timestamp"):
		var ts: Variant = data["timestamp"]
		if not (ts is int or ts is float) or not is_finite(float(ts)) or float(ts) < 0.0 or float(ts) > 253402300799.0:
			return false
	if data.has("slot_id"):
		var sid: Variant = data["slot_id"]
		if not (sid is int or sid is float) or not is_finite(float(sid)) or float(sid) != floorf(float(sid)) or float(sid) < 1.0 or float(sid) > MAX_SLOTS:
			return false
	if data.has("district") and not (data.district is String or data.district is StringName):
		return false
	if data.has("district") and not DistrictManager.DISTRICTS.has(String(data.district)):
		data.district = ""
	var version: Variant = data.get("version", 0)
	if data.is_empty() or not (version is int or version is float) or not is_finite(float(version)) or int(version) != version or version < 0 or version > SAVE_VERSION:
		return false
	var wave: Variant = data.get("wave2", {})
	if not wave is Dictionary:
		return false
	for key: String in ["district", "parts"]:
		var val: Variant = wave.get(key, 0)
		if not (val is float or val is int) or not is_finite(float(val)) or int(val) != float(val) or val < 0 or val > (10 if key == "district" else 6):
			return false
	var vitals: Variant = data.get("vitals", {})
	if not vitals is Dictionary or vitals.is_empty():
		return vitals is Dictionary
	if _parse_vitals(vitals).is_empty() or not _bound_field(vitals, "stamina", MAX_VITAL):
		return false
	for key in ["hp", "battery"]:
		if float(vitals[key]) < 0.0 or float(vitals[key]) > 100.0:
			return false
	return true

func _write_atomic(path: String, payload: Dictionary) -> bool:
	if not _valid_checkpoint(payload):
		return false
	if payload.has("power") or payload.has("progress"):
		payload = payload.duplicate()
		payload["progress_hmac"] = _sign_progress(payload.get("power", {}), payload.get("progress", {}))
	return SecurityVault.write_checkpoint(path, JSON.stringify(payload).to_utf8_buffer())

## STEP 4 anti-tamper: keep the last 3 autosaves, not just 1 - a single
## .bak doesn't help if corruption strikes twice in a row (two autosaves
## after a disk starts failing, or a crash mid-write followed immediately
## by another autosave attempt before anyone notices). .bak = newest,
## .bak3 = oldest of the 3 kept.
const BACKUP_DEPTH: int = 3

func _rotate_backups(path: String) -> bool:
	if not SecurityVault.has_checkpoint(path) or path == SecurityVault.SAVE:
		return false
	var master := SecurityVault._master(false)
	var state := SecurityVault._anchor(path, master)
	return not state.is_empty() and SecurityVault._rotate_verified(path, master, state)

## Читает и проверяет конверт по указанному пути; {} если файла нет,
## JSON битый, чек-сумма не сошлась или версия сейва новее движка.
## reason выводится через print() у вызывающей стороны — сама функция
## только классифицирует, чтобы не дублировать текст на каждый return.
func _read_envelope(path: String, out_reason: Array = []) -> Dictionary:
	if not _path_allowed(path):
		return {}
	var base := path
	var rank := 0
	for n in range(1, BACKUP_DEPTH + 1):
		var suffix := ".bak" if n == 1 else ".bak%d" % n
		if base.ends_with(suffix):
			base = base.trim_suffix(suffix)
			rank = n
			break
	if SecurityVault.has_checkpoint(base):
		var status := {}
		var raw := SecurityVault._checkpoint_bytes(base, rank, status, base != BONUS_STAGE and base != IMPORT_STAGE)
		if not raw.is_empty():
			var value: Variant = JSON.parse_string(raw.get_string_from_utf8())
			if value is Dictionary and _valid_checkpoint(value):
				if status.get("recovered", false):
					# An earlier disqualification survives even a clean crash recovery.
					_disqualify(value)
				return _migrate(value)
		if not out_reason.is_empty() and FileAccess.file_exists(path):
			out_reason[0] = "invalid checkpoint"
		return {}
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > SecurityVault.LIMIT:
		return {}
	if file.get_buffer(4).get_string_from_ascii() == SecurityVault.CHECKPOINT_MAGIC:
		return {}
	file.seek(0)
	var txt := file.get_as_text()
	file.close()
	var outer := JSON.new()
	if outer.parse(txt) != OK or not (outer.data is Dictionary):
		if not out_reason.is_empty(): out_reason[0] = "битый JSON"
		return {}
	var envelope: Dictionary = outer.data
	if not envelope.get("data_json") is String:
		return {}
	var body: String = envelope.data_json
	if body.is_empty():
		return {}
	if not envelope.has("hmac"):
		# A checksum detects corruption only. Never promote balances, inventory,
		# achievements, unlocks or arbitrary run IDs from an unsigned file.
		if rank != 0 or envelope.get("checksum") != body.sha256_text():
			return {}
		return _promote_legacy(path, body)
	if not envelope.hmac is String or _sign(body) != envelope.hmac:
		if not out_reason.is_empty(): out_reason[0] = "invalid signature"
		return {}
	var inner := JSON.new()
	if inner.parse(body) != OK or not (inner.data is Dictionary):
		if not out_reason.is_empty(): out_reason[0] = "битый data_json"
		return {}
	var data: Dictionary = inner.data
	if typeof(data.get("version", 0)) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(data.get("version", 0))):
		return {}
	if int(data.get("version", 0)) > SAVE_VERSION:
		if not out_reason.is_empty(): out_reason[0] = "версия сейва новее билда"
		return {}
	if not _valid_checkpoint(data):
		return {}
	data = _verify_progress(data)
	return _migrate(data)

func _promote_legacy(path: String, body: String) -> Dictionary:
	var parser := JSON.new()
	if parser.parse(body) != OK or not parser.data is Dictionary:
		return {}
	var old: Dictionary = parser.data
	if not _valid_checkpoint(old) or int(old.get("version", 0)) not in [1, 2]:
		return {}
	var slot := int(old.get("slot_id", 0))
	if path != (SAVE_PATH if slot == 0 else _get_slot_path(slot)):
		return {}
	var clean := {"version": SAVE_VERSION, "run_id": _new_run_id(),
		"onboard_done": old.get("onboard_done", false),
		"run": {"play_time": old.get("run", {}).get("play_time", 0)},
		"speedrun": {"eligible": false}}
	if slot > 0:
		clean.slot_id = slot
	# Bind before returning so a crash or a second read cannot replay the import.
	return clean if _write_atomic(path, clean) else {}


func _disqualify(data: Dictionary) -> void:
	data.tampered = true
	var timer: Dictionary = data.get("speedrun", {})
	timer.eligible = false
	data.speedrun = timer


## STEP 4 anti-tamper: recomputes _sign_progress() over the loaded power/
## progress fields and compares to the stored progress_hmac.
## BREAK_REPORT B4: a save with no progress_hmac at all used to skip this
## check entirely and trust power/progress unverified - the exact same
## "just omit the field" bypass as the outer envelope's legacy checksum
## (P-01). Missing the field is now treated the same as failing the check:
## power/progress get reset to empty rather than trusted either way.
func _verify_progress(data: Dictionary) -> Dictionary:
	var expected: String = _sign_progress(data.get("power", {}), data.get("progress", {}))
	if not data.has("progress_hmac") or expected != String(data["progress_hmac"]):
		SecurityVault._log_recovery(SAVE_PATH, "invalid progress signature")
		data["power"] = {}
		data["progress"] = {}
	return data

## Save-file versioning (STEP 4): a hook for the next real schema change,
## not a claim one has happened yet. Versions 1-3 have been additive-only
## (new keys read with a safe .get() default elsewhere in this file and in
## every *.from_dict()/load_data() this session touched) - nothing to
## transform. Runs on every load regardless, so the mechanism exists
## before it's needed under time pressure rather than being invented then.
func _migrate(data: Dictionary) -> Dictionary:
	var from_version: int = int(data.get("version", 1))
	if from_version >= SAVE_VERSION:
		return data
	data["version"] = SAVE_VERSION
	return data

## Основной файл -> .bak при провале основного (битый/пустой) -> {}.
## TRUTH WAVE P0.2: раньше провал был полностью тихим — залипший битый
## файл никак не давал о себе знать в логах, и следующая загрузка снова
## молча пыталась его прочитать. Теперь: лог о причине, а если и .bak не
## читается — карантин (переименование в .corrupt-<unix>), чтобы файл не
## путался под ногами при следующей попытке и чтобы это было видно на диске.
func _checkpoint_matches_slot(data: Dictionary, expected: int) -> bool:
	if data.is_empty():
		return false
	if expected == 0:
		return not data.has("slot_id")
	return expected < 0 or int(data.get("slot_id", -1)) == expected


func _read_validated(path: String, expected_slot: int = -1) -> Dictionary:
	if path == SAVE_PATH:
		expected_slot = 0
	var main_reason := [""]
	var data := _read_envelope(path, main_reason)
	if _checkpoint_matches_slot(data, expected_slot):
		return data
	if not data.is_empty():
		# A valid checkpoint requested under the wrong slot is not corrupt.
		return {}
	# The vault already handled torn writes with the exact signed predecessor.
	# Other fallbacks (including stale generations) cannot retain medals.
	for i in range(1, BACKUP_DEPTH + 1):
		var suffix: String = ".bak" if i == 1 else ".bak%d" % i
		var bak_reason := [""]
		data = _read_envelope(path + suffix, bak_reason)
		if _checkpoint_matches_slot(data, expected_slot):
			SecurityVault._log_recovery(path, suffix)
			SecurityVault.mark_recovered(path)
			_disqualify(data)
			return data
	if main_reason[0] != "" and FileAccess.file_exists(path):
		var quarantine := path + ".corrupt-" + str(Time.get_unix_time_from_system())
		DirAccess.rename_absolute(path, quarantine)
		SecurityVault._log_recovery(path, "quarantine")
	return {}

func set_checkpoint(_scene_path: String, pos: Vector3) -> void:
	_pending_player_pos = pos
	_save()

func save_all() -> void:
	_save()

# The deferred snapshot includes XP, the opened gate and the reward ledger.
# A skipped or failed write must never display the save check mark.
func _save_restoration(id: StringName, stage: int) -> void:
	if stage == DistrictData.Stage.FULL and PowerGrid.get_stage(id) == stage:
		district_checkpoint.emit(id, autosave())


## Settings > Auto-save: the timer, the milestone saves and the district-entry save go through here.
func autosave() -> bool:
	# A deferred call after a hardcore death must not recreate the wiped save.
	if not GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]:
		return false
	return bool(SettingsManager.get_setting("autosave", true)) and _save()

func _live_payload() -> Dictionary:
	IntegrityGuard.check_progress()
	return {
		"tampered": _recovered_run or IntegrityGuard.tampered,
		"version": SAVE_VERSION,
		"wallet": CoinWallet.to_dict(),
		"shop": ShopService.to_dict(),
		"upgrades": UpgradeSystem.to_dict(),
		"inventory": InventoryManager.to_dict(),
		"power": PowerGrid.to_dict(),
		"encyclopedia": Encyclopedia.to_dict(),
		"progress": ProgressTracker.to_dict(),
		"cartography": Cartography.to_dict(),
		"settings": SettingsManager.to_dict(),
		"player_pos": _read_player_pos(),
		"vitals": _read_player_vitals(),
		"wave2": Wave2Flow.to_dict(),
		"puzzles": PuzzleSystem.to_dict(),
		"district": _current_district(),
		"quests": QuestManager.serialize(),
		"xp": XpManager.save_data(),
		"skill_tree": SkillTreeManager.save_data(),
		"flashlight": FlashlightUpgradeManager.to_dict(),
		"photos": _photos,
		"daily_streak": clampi(_daily_streak, 0, 999999),
		"last_daily_time": clampi(_last_daily_time, 0, 253402300799),
		"onboard_done": _onboard_done,
		"run_id": _run_id,
		"run": GameManager.run_data(),
		"speedrun": AchievementManager.speedrun_to_dict(),
	}

## The vault receipt commits a prepared, signed Continue checkpoint. After a
## crash between the two renames the same receipt promotes it on next launch.
const BONUS_STAGE := SAVE_PATH + ".bonus"
const IMPORT_STAGE := SAVE_PATH + ".import"


func _recover_pending_checkpoints() -> bool:
	return _recover_bonus() and _recover_import()


func _recover_import() -> bool:
	if not FileAccess.file_exists(IMPORT_STAGE):
		return true
	if SecurityVault.save_rejected:
		return false
	var staged := _read_envelope(IMPORT_STAGE)
	if staged.is_empty():
		return false
	var receipt := SecurityVault.import_receipt()
	if receipt.is_empty() or staged.get("import_receipt") != receipt:
		return _remove_with_backups(IMPORT_STAGE)
	staged.erase("import_receipt")
	var wallet: Dictionary = staged.get("wallet", {})
	wallet["coins"] = SecurityVault.get_guarded_int(SecurityVault.WALLET_BALANCE_KEY)
	wallet["purchase_marker"] = SecurityVault.purchase_marker()
	staged["wallet"] = wallet
	return _write_atomic(SAVE_PATH, staged) and _remove_with_backups(IMPORT_STAGE)

func _recover_bonus() -> bool:
	if not FileAccess.file_exists(BONUS_STAGE):
		return true
	var staged := _read_envelope(BONUS_STAGE)
	var receipt: String = SecurityVault.bonus_ledger().get("last_claim_id", "")
	if not receipt.is_empty() and staged.get("bonus_receipt", "") == receipt:
		if not _write_atomic(SAVE_PATH, staged):
			return false
		_remove_with_backups(BONUS_STAGE)
		return true
	if SecurityVault.save_rejected:
		return false
	return DirAccess.remove_absolute(BONUS_STAGE) == OK

func commit_bonus(ledger: Dictionary, target: Dictionary, connection: Callable) -> StringName:
	if target.is_empty() or not connection.is_valid() or not SecurityVault._valid_bonus_ledger(ledger):
		return &"BONUS_SAVE_FAILED"
	var current := SecurityVault.bonus_ledger()
	# A caller cannot trim history or replay an older claim with a fresh timestamp.
	var history: Array = current.get("receipts", []).duplicate()
	if history.is_empty() and not str(current.get("last_claim_id", "")).is_empty():
		history.append(current.last_claim_id)
	if ledger.last_claim_id in history:
		return &"BONUS_SAVE_FAILED"
	history.append(ledger.last_claim_id)
	if history.size() > 256:
		history.pop_front()
	ledger.receipts = history
	if ledger.last_claim_id.is_empty() or ledger.last_claim_id == current.get("last_claim_id", "") \
		or int(ledger.max_seen_utc) < int(current.get("max_seen_utc", 0)) or not SecurityVault.bonus_integrity_ok() \
		or not _recover_pending_checkpoints():
		return &"BONUS_SAVE_FAILED"
	var payload := _live_payload()
	var vault_data := {"bonus_ledger": ledger}
	var guarded_vitals := {}
	if target.has("coins"):
		payload.wallet.coins = target.coins
		vault_data.coins = target.coins
	for key: String in ["hp", "battery", "stamina"]:
		if target.has(key):
			var cap: float = 100.0
			var actor := get_tree().get_first_node_in_group("player")
			if is_instance_valid(actor) and key == "battery":
				cap = float(actor.get("battery_max"))
			elif is_instance_valid(actor) and key == "hp" and actor.get("stats") != null:
				cap = float(actor.get("stats").max_hp)
			payload.vitals[key] = clampf(float(target[key]) * 100.0 / maxf(cap, 0.001), 0.0, 100.0) if key != "stamina" and payload.vitals.get("unit") == "percent" else target[key]
	for key: String in ["hp", "battery"]:
		if payload.vitals.has(key):
			guarded_vitals["health" if key == "hp" else "battery"] = payload.vitals[key]
	payload.bonus_receipt = ledger.last_claim_id
	if not _write_atomic(BONUS_STAGE, payload):
		return &"BONUS_SAVE_FAILED"
	var state: StringName = connection.call()
	if state != &"BONUS_READY" or SecurityVault.save_game(vault_data, guarded_vitals) != OK:
		DirAccess.remove_absolute(BONUS_STAGE)
		return state if state != &"BONUS_READY" else &"BONUS_SAVE_FAILED"
	_recover_bonus()
	return &"BONUS_READY"

func _save() -> bool:
	if _saving:
		return false
	_saving = true
	var written := _save_now()
	_saving = false
	return written


func _save_now() -> bool:
	if not _recover_pending_checkpoints():
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")
		return false
	var payload := _live_payload()
	# Guarded mirror: the vault carries the same five core values the owner
	# asked to protect (coins/skill points are written by their own autoloads).
	# Continue retains the full checkpoint; the vault also serves its own consumers.
	var vitals: Dictionary = _read_player_vitals()
	if not vitals.is_empty():
		SecurityVault.set_guarded_float(&"health", float(vitals.get("hp", 0.0)))
		SecurityVault.set_guarded_float(&"battery", float(vitals.get("battery", 0.0)))
	SecurityVault.set_guarded_float(&"warmth", GameplayDirector.warmth)
	var vault_result := SecurityVault.save_game()
	# A full disk fails the write without a word: the player must know the run is not saved.
	if vault_result != OK or not _write_atomic(SAVE_PATH, payload):
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")
		UISFX.save_failed()
		return false
	return true

func load_all() -> bool:
	return _load_checkpoint(SAVE_PATH, 0)


func _load_checkpoint(path: String, slot: int) -> bool:
	if _saving:
		return false
	# Hydration emits synchronous inventory/quest signals. Never let a listener
	# snapshot the half-restored profile, or switch slots under this load.
	_saving = true
	var restored := false
	if _recover_pending_checkpoints():
		var data := _read_validated(path, slot)
		restored = not data.is_empty() and _hydrate_checkpoint(data)
	_saving = false
	if restored:
		_autosave_timer = AUTOSAVE_INTERVAL
	return restored


func _hydrate_checkpoint(data: Dictionary) -> bool:
	if data.get("tampered", false) == true:
		_disqualify(data)
	var previous := _run_id
	_adopt_run_id(data.get("run_id", ""))
	if not _bind_economy(data, _run_id):
		_run_id = previous
		return false
	UpgradeSystem.from_dict(data.get("upgrades", {}))
	_recovered_run = data.get("tampered", false) == true
	ShopService.from_dict(data.get("shop", {}))
	PowerGrid.from_dict(data.get("power", {}))
	InventoryManager.from_dict(data.get("inventory", {}))
	Encyclopedia.from_dict(data.get("encyclopedia", {}))
	ProgressTracker.from_dict(data.get("progress", {}))
	# a save from before the map rules has no memory of restored light: it starts uncharted, nothing else changes
	Cartography.from_dict(data.get("cartography", {}))
	SettingsManager.apply_run_settings(data.get("settings", {}))
	GameManager.restore_run(data.get("run", {}))
	Wave2Flow.restore(data.get("wave2", {}))
	PuzzleSystem.from_dict(data.get("puzzles", {}))
	_pending_player_pos = _parse_player_pos(data.get("player_pos", null))
	_pending_vitals = _parse_vitals(data.get("vitals", null))
	_quest_data = data.get("quests", {})
	# Прогресс квестов раньше оседал в буфере _quest_data и никому не отдавался:
	# после загрузки все 19 квестов снова были на нуле.
	QuestManager.from_dict(_quest_data)
	# Текущий район раньше хранил только SaveLoad; без него загрузка всегда
	# возвращала игрока в стартовые пригороды.
	var dm := get_node_or_null("/root/DistrictManager")
	var did: String = String(data.get("district", ""))
	# SECURITY_PATCH_SPEC R-03/R-05: a forged/corrupt district id used to be
	# written straight to DistrictManager.current_district with no check -
	# DistrictSceneFactory.build() already falls back safely so this never
	# crashed, but the tainted string persisted as "current district" for
	# every OTHER reader (UI, minimap, achievement/quest conditions).
	if dm != null and not did.is_empty() and dm.DISTRICTS.has(did):
		dm.current_district = did
	_photos = _clean_photos(data.get("photos", []))
	_daily_streak = int(data.get("daily_streak", 0))
	_last_daily_time = int(data.get("last_daily_time", 0))
	SkillTreeManager.load_data(data.get("skill_tree", {}))
	XpManager.load_data(data.get("xp", {}))
	IntegrityGuard.sync_progress()
	# Saves from before C8 round 3 lack the key: keep the cfg-loaded levels.
	FlashlightUpgradeManager.from_dict(data.get("flashlight", FlashlightUpgradeManager.to_dict()))
	_onboard_done = bool(data.get("onboard_done", false))
	apply_daily_receipt()
	AchievementManager.speedrun_from_dict(data.get("speedrun", {}))
	CoinWallet.sync_committed()
	return true

func is_onboard_done() -> bool:
	return _onboard_done

func mark_onboard_done() -> void:
	if _onboard_done:
		return
	_onboard_done = true
	_save()

func reset_all(new_run: bool = true) -> void:
	# Retry without a checkpoint starts a fresh world as well. Never rebind a clean
	# wallet to a completed/crashed run's upgrade and completion receipts.
	var candidate := _new_run_id() if new_run or not SecurityVault.run_economy().is_empty() else _run_id
	if not _recover_pending_checkpoints() or not _bind_economy({}, candidate):
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")
		return
	_run_id = candidate
	_recovered_run = false
	UpgradeSystem.reset()
	ShopService.from_dict({})
	GameManager.reset_run()
	Wave2Flow.restore({})
	PowerGrid.reset()
	Cartography.reset()
	InventoryManager.from_dict({})
	Encyclopedia.from_dict({})
	_pending_player_pos = Vector3.INF
	_pending_vitals = {}
	PuzzleSystem.reset()
	_quest_data = {}
	QuestManager.reset()
	_photos = []
	Endings.reset()
	# TRUTH WAVE P0.2: эти двое сохранялись через SaveSystem (см. _save()/
	# load_all()), но reset_all() их не трогал — "новая игра" стартовала
	# с уровнем/скиллами от прошлого забега на этом сейв-профиле.
	XpManager.reset()
	IntegrityGuard.sync_progress()
	SkillTreeManager.reset()
	FlashlightUpgradeManager.from_dict({})
	# Тот же класс ошибки, что и TRUTH WAVE P0.2 выше, только про другую
	# систему. ProgressTracker несёт счётчики секретов/убийств/пазлов и список
	# уже найденных секретов. Без сброса «новая игра» стартовала бы со
	# статистикой прошлого забега, а найденные секреты не появились бы
	# заново вовсе (DistrictLoot теперь пропускает те, что помнит
	# ProgressTracker).
	ProgressTracker.from_dict({})
	# The marks of Quiet as a Mouse and Without a Scratch live in the profile-wide achievements file: same gap, another system.
	AchievementManager.reset_run_marks()
	# GAME_AUDIT P1: same reset gap as XP/skills above, for the district
	# pointer - load_all() sets dm.current_district from the save (line
	# ~304-307), but reset_all() never set it back to the start district, so
	# "New Game" pressed mid-run (death screen, or Play after a save exists)
	# left the player's district pointer stale at wherever they died/quit.
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null:
		dm.current_district = dm.START_DISTRICT
	CoinWallet.sync_committed()
	# GAME_AUDIT P1: NewGamePlus.reset_for_new_game() deliberately NOT called
	# here, unlike the systems above. victory_screen.gd's NG+ button calls
	# NewGamePlus.activate_ng_plus() then routes straight to the main menu;
	# the only way to actually START that harder run is the menu's "Play"
	# button, which is start_new_game() -> reset_all(). Wiping NG+ here made
	# NG+ unreachable in practice - activating it and starting the run
	# immediately reset it to 0. A genuinely fresh save (NG+ level already 0)
	# is unaffected either way.

## SECURITY_PATCH_SPEC R-03: a forged/corrupt save could supply a
## non-finite (NaN) or wildly-out-of-bounds-but-finite player_pos and it
## was applied directly - Vector3.INF is the existing "no saved position,
## use the district's own spawn" sentinel, so routing a bad value through
## that same sentinel is the natural, minimal fix rather than inventing a
## new failure mode.
const MAX_PLAYER_COORD: float = 100000.0

func _parse_player_pos(pp) -> Vector3:
	if not (pp is Array) or pp.size() < 3:
		return Vector3.INF
	for coordinate in pp.slice(0, 3):
		if not (coordinate is float or coordinate is int) or not is_finite(float(coordinate)):
			return Vector3.INF
	var v := Vector3(pp[0], pp[1], pp[2])
	if not v.is_finite() or absf(v.x) > MAX_PLAYER_COORD or absf(v.y) > MAX_PLAYER_COORD or absf(v.z) > MAX_PLAYER_COORD:
		return Vector3.INF
	return v

func pending_player_pos() -> Vector3:
	return _pending_player_pos

func has_pending_vitals() -> bool:
	return not _pending_vitals.is_empty()

func consume_pending_player_pos() -> Vector3:
	var p := _pending_player_pos
	_pending_player_pos = Vector3.INF
	return p if _clear_checkpoint(p) else Vector3.INF


# Empty positions use the district's authored entry. Recheck on placement
# because a loaded district can have different patrols from the saved one.
func _clear_checkpoint(pos: Vector3) -> bool:
	if not pos.is_finite() or pos.y < -1.0:
		return false
	for group: StringName in [&"open_well", &"boss_hazard", &"enemies"]:
		var radius := 1.45 if group == &"open_well" else 3.0
		for risk in get_tree().get_nodes_in_group(group):
			if not risk is Node3D or risk.is_queued_for_deletion():
				continue
			var offset := (risk as Node3D).global_position - pos
			if absf(offset.y) < 4.0 and Vector2(offset.x, offset.z).length_squared() < radius * radius:
				return false
	return true

## GDD 10 saves health, stamina and the battery; a Continue used to start with all three full. A dead player saves
## none (the death autosave would bring Continue back with 0 health), and a file's numbers are clamped like any input.
const MAX_VITAL: float = 1000.0
var _pending_vitals: Dictionary = {}

func _read_player_vitals() -> Dictionary:
	var p := get_tree().get_first_node_in_group("player")
	if not is_instance_valid(p):
		return {}
	var raw_hp := float(p.get("hp"))
	if not is_finite(raw_hp) or raw_hp <= 0.0:
		return {}
	var stats: Variant = p.get("stats")
	var max_hp: float = float(stats.max_hp) if stats != null else 100.0
	var max_stamina: float = float(stats.stamina_max) if stats != null else 100.0
	var max_bat: float = float(p.get("battery_max"))
	var raw_stamina := float(p.get("stamina"))
	var raw_bat := float(p.get("battery"))
	var raw_warmth := float(GameplayDirector.warmth)
	if not is_finite(raw_stamina) or not is_finite(raw_bat) or not is_finite(raw_warmth) or not is_finite(max_hp) or not is_finite(max_stamina) or not is_finite(max_bat):
		return {}
	var vitals := {
		"unit": "percent",
		"hp": clampf(100.0 * raw_hp / maxf(0.001, max_hp), 0.0, 100.0),
		"stamina": clampf(raw_stamina, 0.0, clampf(max_stamina, 1.0, MAX_VITAL)),
		"battery": clampf(100.0 * raw_bat / maxf(0.001, max_bat), 0.0, 100.0),
		"warmth": clampf(raw_warmth, 0.0, 100.0),
	}
	if p.has_method("checkpoint_pose"):
		vitals.merge(p.checkpoint_pose())
	return vitals

func _parse_vitals(v: Variant) -> Dictionary:
	if not (v is Dictionary):
		return {}
	var out := {}
	for key in ["hp", "stamina", "battery"]:
		var n: Variant = v.get(key, null)
		if not (n is float or n is int) or not is_finite(float(n)):
			return {}
		if v.get("unit") == "percent" and key != "stamina" and (float(n) < 0.0 or float(n) > 100.0):
			return {}
		out[key] = clampf(float(n), 0.0, MAX_VITAL)
	if v.get("unit") == "percent":
		out["unit"] = "percent"
	if v.has("warmth"):
		var warmth: Variant = v.warmth
		if typeof(warmth) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(warmth)) or warmth < 0 or warmth > 100:
			return {}
		out["warmth"] = warmth
	# Optional fields keep pre-pose checkpoints valid. Never cast arbitrary
	# JSON values to booleans or apply a non-finite transform.
	for key: String in ["yaw", "pitch"]:
		if v.has(key):
			var angle: Variant = v[key]
			if typeof(angle) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(angle)):
				return {}
			out[key] = wrapf(float(angle), -PI, PI) if key == "yaw" else clampf(float(angle), -1.5, 1.5)
	for key: String in ["beam_on", "depleted", "crouched", "winded"]:
		if v.has(key):
			if not v[key] is bool:
				return {}
			out[key] = v[key]
	return out

## Called when the loaded game places its player (WorldRuntime), before a respawn's half health is applied over it.
func apply_pending_vitals(player: Node) -> void:
	if _pending_vitals.is_empty():
		# No Continue payload: a guarded vault from an earlier session can
		# still restore health and battery. A positive health is the marker
		# that the slot was really written (player vitals are never zero on
		# a living save).
		SecurityVault.load_game()
		var vault_hp: float = SecurityVault.get_guarded_float(&"health", -1.0)
		if vault_hp <= 0.0:
			return
		_pending_vitals = {"unit": "percent", "hp": vault_hp, "battery": maxf(0.0, SecurityVault.get_guarded_float(&"battery", 0.0))}
	if player == null:
		return
	var stats: Variant = player.get("stats")
	var max_hp: float = float(stats.max_hp) if stats != null else 100.0
	var max_stamina: float = float(stats.stamina_max) if stats != null else 100.0
	var max_battery: float = float(player.get("battery_max"))
	if _pending_vitals.get("unit") == "percent":
		_pending_vitals.hp = _pending_vitals.hp * 0.01 * max_hp
		_pending_vitals.battery = _pending_vitals.battery * 0.01 * max_battery
	if _pending_vitals.has("warmth"):
		GameplayDirector.warmth = float(_pending_vitals.warmth)
	player.set("hp", clampf(float(_pending_vitals["hp"]), 1.0, max_hp))
	player.set("stamina", clampf(float(_pending_vitals.get("stamina", float(player.get("stamina")))), 0.0, max_stamina))
	player.set("battery", clampf(float(_pending_vitals["battery"]), 0.0, max_battery))
	if player.has_method("restore_checkpoint_pose"):
		player.restore_checkpoint_pose(_pending_vitals)
	_pending_vitals = {}
	EventBus.player_health_changed.emit(float(player.get("hp")) / max_hp)
	EventBus.player_stamina_changed.emit(float(player.get("stamina")) / max_stamina)
	EventBus.player_battery_changed.emit(float(player.get("battery")) / maxf(max_battery, 0.001))

func add_photo(photo_id: String) -> bool:
	if photo_id in _photos or not PHOTO_ID_PATTERN.search(photo_id) or _photos.size() >= MAX_PHOTOS:
		return false
	_photos.append(photo_id)
	return true

## Ids are file names under user://photos: lowercase words only, and no more than a game can give.
const MAX_PHOTOS: int = 400
static var PHOTO_ID_PATTERN := RegEx.create_from_string("^[a-z0-9_]{1,80}$")

static func _clean_photos(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for id in raw:
			if id is String and PHOTO_ID_PATTERN.search(id) != null and not out.has(id) and out.size() < MAX_PHOTOS:
				out.append(id)
	return out

func get_photos() -> Array:
	return _photos.duplicate()

func get_photo_count() -> int:
	return _photos.size()

func get_daily_streak() -> int:
	apply_daily_receipt()
	return _daily_streak

## True when a daily reward was counted today: the profile's own record of the claim, which a restored or deleted tls_daily.json cannot reopen.
func daily_counted_today() -> bool:
	apply_daily_receipt()
	return _last_daily_time > 0 and floori(float(SecurityVault.daily_utc()) / 86400.0) == floori(float(_last_daily_time) / 86400.0)

func increment_daily_streak(save_now: bool = true) -> void:
	if daily_counted_today():
		return
	var now := SecurityVault.daily_utc()
	var last := _last_daily_time
	if now <= last:
		return
	if now - last > 86400 * 2:
		_daily_streak = 0
	_daily_streak += 1
	_last_daily_time = int(now)
	if save_now:
		_save()

func _current_district() -> String:
	# A transition signal changes the manager before the deferred teleport.
	# Pair the snapshot with the district that owns the live transform.
	var p := GameManager.player
	if is_instance_valid(p) and p.get_parent() != null:
		var runtime := p.get_parent().get_node_or_null("WorldRuntime")
		if runtime != null and runtime.has_method("current_district"):
			var live := String(runtime.current_district())
			if not live.is_empty():
				return live
	var dm := get_node_or_null("/root/DistrictManager")
	return String(dm.current_district) if dm != null else ""

func _read_player_pos() -> Array:
	var p := get_tree().get_first_node_in_group("player")
	if is_instance_valid(p):
		var pos: Vector3 = p.checkpoint_position() if p.has_method("checkpoint_position") else p.global_position
		if p.get_meta("inside_well", false):
			pos = p.get_meta("well_exit_position", pos)
		if _clear_checkpoint(pos) and absf(pos.x) <= MAX_PLAYER_COORD and absf(pos.y) <= MAX_PLAYER_COORD and absf(pos.z) <= MAX_PLAYER_COORD:
			return [pos.x, pos.y, pos.z]
	# No player in the tree (New Game and Continue set PLAYING before the world is built): no position, a load takes the spawn.
	return []

func _get_slot_path(slot: int) -> String:
	return "user://tls_savegame_slot%d.save" % slot

func get_slot_info(slot: int) -> Dictionary:
	if slot < 1 or slot > MAX_SLOTS:
		return {"exists": false}
	var data := _read_validated(_get_slot_path(slot), slot)
	if data.is_empty() or int(data.get("slot_id", -1)) != slot:
		return {"exists": false}
	var progress = data.get("progress", {})

	# Static audit 2026-09-08: "level" always fell to its else-branch (1)
	# because save_slot() never writes a "current_scene" key at all, and
	# "modified" was hardcoded 0.0 instead of the "timestamp" field that IS
	# saved. "district" is what's actually saved and closest to "level"
	# for this project. The live Saves card uses the same slot ID check as load_slot.
	return {
		"exists": true,
		"level": data.get("district", "") if data.get("district", "") != "" else 1,
		"playtime": progress.get("time_played", 0.0),
		"modified": data.get("timestamp", 0.0),
		"scene": data.get("current_scene", "")
	}

func save_slot(slot: int) -> bool:
	if _saving or slot < 1 or slot > MAX_SLOTS or not _recover_pending_checkpoints():
		return false
	_saving = true
	var payload := _live_payload()
	payload["timestamp"] = Time.get_unix_time_from_system()
	payload["slot_id"] = slot
	var done := _write_atomic(_get_slot_path(slot), payload)
	_saving = false
	return done


func load_slot(slot: int) -> bool:
	return slot >= 1 and slot <= MAX_SLOTS and _load_checkpoint(_get_slot_path(slot), slot)


func delete_slot(slot: int) -> bool:
	if slot < 1 or slot > MAX_SLOTS:
		return false
	return _remove_with_backups(_get_slot_path(slot))

## G17: load step 4 falls back through .bak/.bak2/.bak3, so a delete that
## leaves any of them lets the "wiped" save come back.
func _remove_with_backups(path: String) -> bool:
	# A recoverable slot may only have a backup. Report success for that slot
	# too, but never report success if a loadable copy could not be removed.
	var removed := false
	for suffix: String in [".tmp", ".bak", ".bak2", ".bak3", ".bak.tmp", ".bak2.tmp", ".bak3.tmp", ""]:
		if FileAccess.file_exists(path + suffix):
			if DirAccess.remove_absolute(path + suffix) != OK:
				return false
			removed = true
	return removed

## TRUTH WAVE P0: "Reset progress" (settings_screen.gd) and boot-time
## quarantine of an unreadable/mismatched save both need this — reset_all()
## alone only clears autoload state in memory, it never touched the actual
## save files, so a restart would resurrect the old progress via Continue.
func wipe_all_saves() -> void:
	_remove_with_backups(IMPORT_STAGE)
	_remove_with_backups(BONUS_STAGE)
	_remove_with_backups(SAVE_PATH)
	for i in range(1, MAX_SLOTS + 1):
		delete_slot(i)
	reset_all(false)
	_daily_streak = 0
	_last_daily_time = 0
	# BREAK_REPORT B5: NewGamePlus owns its own save file entirely outside
	# SaveSystem's scope (unlike reset_all() above, which deliberately does
	# NOT touch it - see that function's own comment, activate-then-Play is
	# the real flow). "Reset Progress" is different: the player asked for
	# an actually fresh start, and an earned NG+ level surviving that isn't
	# the same "activate then Play" case reset_all() protects.
	if NewGamePlus:
		NewGamePlus.reset_for_new_game()
	var ngp_path := "user://ng_plus_data.json"
	if FileAccess.file_exists(ngp_path):
		DirAccess.remove_absolute(ngp_path)
	MetaLoop.wipe()
