extends Node

const SAVE_PATH: String = "user://tls_savegame.save"
const SAVE_VERSION: int = 3
const AUTOSAVE_INTERVAL: float = 30.0
const MAX_SLOTS: int = 4

var last_load_error: Error = OK
var last_write_error: Error = OK
var _bonus_commit_in_progress := false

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
	if not SecurityVault._plain_value(data, 0) or _safe_side_data(path, data) == null:
		return false
	return SecurityVault.write_checkpoint(path, JSON.stringify(data).to_utf8_buffer())


## Returns null for missing or invalid data. Unsigned legacy migrations belong to the callers.
static func read_signed(path: String) -> Variant:
	if not SecurityVault._checkpoint_path_ok(path):
		return null
	if SecurityVault.has_checkpoint(path):
		if not _stored_save_exists(path):
			return null
		for rank: int in range(BACKUP_DEPTH + 1):
			var raw := SecurityVault._checkpoint_bytes(path, rank)
			var parsed: Variant = _safe_side_data(path, _parse_json(raw.get_string_from_utf8()))
			if parsed != null:
				if rank > 0:
					SecurityVault.report_tamper(&"side_save_backup_recovered")
				return parsed
		SecurityVault.report_tamper(&"side_save")
		return null
	var source := SecurityVault.committed_path(path)
	if not FileAccess.file_exists(source):
		return null
	var result := _portable_payload(source)
	if result.error != OK:
		# These two owners still recognize their pre-HMAC profile files.
		if not (path.ends_with("achievements.cfg") or path.ends_with("tls_leaderboard.json")):
			SecurityVault.report_tamper(&"side_save")
		return null
	var validated: Variant = _safe_side_data(path, result.data)
	if validated == null:
		SecurityVault.report_tamper(&"side_save")
	return validated


static func _stored_save_exists(path: String) -> bool:
	return FileAccess.file_exists(SecurityVault.committed_path(path)) or FileAccess.file_exists(path + ".tmp")


static func _same_hmac(expected: String, value: Variant) -> bool:
	return value is String and value.length() == 64 and Crypto.new().constant_time_compare(expected.to_ascii_buffer(), value.to_utf8_buffer())


static func _parse_json(text: String) -> Variant:
	var parser := JSON.new()
	return parser.data if parser.parse(text) == OK else null


static func _portable_payload(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": FileAccess.get_open_error()}
	var length := file.get_length()
	if length <= 0 or length > SecurityVault.LIMIT:
		file.close()
		return {"error": ERR_FILE_CORRUPT}
	var bytes := file.get_buffer(length)
	file.close()
	if bytes.size() != length:
		return {"error": ERR_FILE_CORRUPT}
	var envelope: Variant = _parse_json(bytes.get_string_from_utf8())
	if not (envelope is Dictionary) or envelope.size() != 2:
		return {"error": ERR_FILE_CORRUPT}
	var body: Variant = envelope.get("data_json")
	if not (body is String) or body.is_empty() or not _same_hmac(_sign(body), envelope.get("hmac")):
		return {"error": ERR_FILE_CORRUPT}
	var data: Variant = _parse_json(body)
	if data == null or not SecurityVault._plain_value(data, 0):
		return {"error": ERR_FILE_CORRUPT}
	return {"error": OK, "data": data}

## Validate side-save containers before typed consumers or numeric conversions run.
static func _safe_side_data(path: String, value: Variant) -> Variant:
	if not SecurityVault._plain_value(value, 0):
		return null
	if path.ends_with("ng_plus_data.json"):
		if not value is Dictionary or not value.get("modifiers", []) is Array or not value.get("active", false) is bool:
			return null
		if not _optional_numbers(value, {"ng_plus": [0, 3]}) or not _string_array(value.get("banked_runs", [])):
			return null
		if not _string_array(value.get("modifiers", [])):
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
			if not _number_in_range(value.progress[key], 0, MAX_SAFE_SLOT_ID, true):
				return null
		for best: Variant in value.get("speedrun_bests", {}).values():
			if not _number_in_range(best, 0, MAX_SPEEDRUN_USEC, true):
				return null
	if path.ends_with("flashlight_upgrades.cfg"):
		if not (value is Dictionary):
			return null
		for rank: Variant in value.values():
			if not _number_in_range(rank, 0, FlashlightUpgradeManager.MAX_LEVEL, true):
				return null
	if path.ends_with("tls_daily.json"):
		if not (value is Dictionary) or not (value.get("today_id", "") is String):
			return null
		if not _optional_numbers(value, {"progress": [0, MAX_COUNTER], "last_completed_day": [-1, MAX_COUNTER], "progress_day": [-1, MAX_COUNTER]}):
			return null
	if path.ends_with("tls_leaderboard.json"):
		if not (value is Array):
			return null
		for run: Variant in value:
			if not (run is Dictionary) or not (run.get("ending", "") is String):
				return null
			if not _number_in_range(run.get("time"), 0, MAX_RUN_SECONDS) or not _number_in_range(run.get("unix"), 0, MAX_TIMESTAMP):
				return null
			if not _number_in_range(run.get("kills"), 0, MAX_COUNTER, true) or not _number_in_range(run.get("districts"), 0, 11, true):
				return null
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

func _export_path(filename: String = EXPORT_FILENAME) -> String:
	if filename.is_absolute_path():
		return filename
	return OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS).path_join(filename)


func export_save_to_file(src_path: String = SAVE_PATH, filename: String = EXPORT_FILENAME) -> bool:
	if not SecurityVault._checkpoint_path_ok(src_path) or not _export_name_allowed(filename):
		last_write_error = ERR_INVALID_PARAMETER
		return false
	var payload := _read_validated(src_path)
	if payload.is_empty():
		last_write_error = last_load_error
		return false
	# The portable HMAC is deliberately independent of each installation's vault key.
	var body := JSON.stringify(payload)
	var bytes := JSON.stringify({"hmac": _sign(body), "data_json": body}).to_utf8_buffer()
	last_write_error = SecurityVault.write_portable_file(_export_path(filename), bytes)
	return last_write_error == OK


static func _export_name_allowed(filename: String) -> bool:
	if filename.is_empty() or filename.begins_with("res://") or filename.contains(".."):
		return false
	return filename.is_absolute_path() or (not filename.contains("/") and not filename.contains("\\") and not filename.contains(":"))


func import_save_from_file(dest_path: String = SAVE_PATH, filename: String = EXPORT_FILENAME) -> bool:
	if not _export_name_allowed(filename) or not SecurityVault._checkpoint_path_ok(dest_path):
		last_load_error = ERR_INVALID_PARAMETER
		return false
	var source := SecurityVault.committed_path(_export_path(filename))
	var result := _portable_payload(source)
	last_load_error = result.error
	if last_load_error != OK:
		if last_load_error == ERR_FILE_CORRUPT:
			SecurityVault.report_tamper(&"portable_save")
		return false
	var data: Variant = result.data
	if not (data is Dictionary) or not _valid_checkpoint(data):
		last_load_error = ERR_FILE_CORRUPT
		SecurityVault.report_tamper(&"portable_save")
		return false
	if dest_path == SAVE_PATH and not _recover_bonus():
		last_write_error = ERR_FILE_CANT_WRITE
		return false
	if not _write_atomic(dest_path, _migrate(_verify_progress(data))):
		return false
	return load_all() if dest_path == SAVE_PATH else true

var _pending_player_pos: Vector3 = Vector3.INF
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
	if raw is String and RUN_ID_PATTERN.search(raw) != null:
		return String(raw)
	return ""

## A save with no name (every save from before this field) or a forged one starts a new run on load, so it counts as unbanked once.
func _adopt_run_id(raw: Variant) -> void:
	var saved := clean_run_id(raw)
	if saved.is_empty():
		saved = clean_run_id(SecurityVault.bonus_ledger().get("run_id", ""))
	if not saved.is_empty():
		_run_id = saved

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_adopt_profile")
	EventBus.district_restored.connect(func(_a, _b): autosave(), CONNECT_DEFERRED)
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
	var data := _continue_payload()
	if data.is_empty():
		return
	_daily_streak = int(data.get("daily_streak", 0))
	_last_daily_time = int(data.get("last_daily_time", 0))
	_onboard_done = bool(data.get("onboard_done", false))

func has_save() -> bool:
	return not _continue_payload().is_empty()

## T16: сейв-целостность. Раньше JSON писался напрямую в целевой файл —
## обрыв игры/питания посреди записи оставлял битый .save без возможности
## восстановления. Теперь: temp+rename (атомарно), SHA-256 в конверте,
## .bak — копия предыдущего валидного сейва на случай, если новый бит.

## FINAL HARDENING PASS (STEP 4 anti-tamper): districts-lit + progress
## (documents/secrets - what Endings.evaluate() actually keys off of) get
## their OWN signature, independent of the whole-envelope one below.
## Honest scope: today this is mostly redundant with the outer HMAC
## (both cover consistently-signed data), EXCEPT for the one gap that
## makes it worth having - the outer envelope's backward-compat path
## (_read_envelope) still accepts a pre-HMAC save signed with the old
## unkeyed sha256_text() "checksum" field. A save downgraded to that old
## field name could otherwise have power/progress edited freely and
## re-hashed with no secret needed; this second, independent signature on
## exactly the ending-determining fields still needs the real key even
## then. Verified in _read_envelope() below; a mismatch resets power/
## progress to empty rather than trusting a forged win.
## Signs a JSON round-tripped copy so write and verify see the same text:
## the writer holds ints (stage 2), the verifier holds what JSON.parse gives
## back (2.0), and stringify(2) != stringify(2.0). Signing the raw dict made
## every load fail this check and silently reset all district power and
## ProgressTracker data (found by the G16 respawn regression, suite P2r).
func _sign_progress(power: Dictionary, progress: Dictionary) -> String:
	var canon: Variant = JSON.parse_string(JSON.stringify({"power": power, "progress": progress}))
	return _sign(JSON.stringify(canon))

const MAX_TIMESTAMP := 253402300799
const MAX_RUN_SECONDS := 315360000.0
const MAX_COUNTER := 2147483647
const MAX_SPEEDRUN_USEC := 604800000000


static func _number_in_range(value: Variant, low: float, high: float, integral: bool = false) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number >= low and number <= high and (not integral or floorf(number) == number)


static func _optional_numbers(data: Dictionary, ranges: Dictionary, integral: bool = true) -> bool:
	for key: String in ranges:
		var bounds: Array = ranges[key]
		if data.has(key) and not _number_in_range(data[key], bounds[0], bounds[1], integral):
			return false
	return true


static func _string_array(value: Variant) -> bool:
	if not (value is Array):
		return false
	for item: Variant in value:
		if not (item is String or item is StringName):
			return false
	return true


func _valid_checkpoint(data: Dictionary) -> bool:
	if data.is_empty() or not SecurityVault._plain_value(data, 0):
		return false
	# Versions 1–3 were additive. Pre-versioned authenticated files use the version-1 defaults.
	if not _number_in_range(data.get("version", 1), 1, SAVE_VERSION, true):
		return false
	for key: String in ["wallet", "shop", "upgrades", "inventory", "power", "encyclopedia", "progress", "cartography", "settings", "run", "wave2", "puzzles", "quests", "xp", "skill_tree", "flashlight", "speedrun"]:
		if data.has(key) and not (data[key] is Dictionary):
			return false
	var wallet: Dictionary = data.get("wallet", {})
	if not _optional_numbers(wallet, {"coins": [0, IntegrityGuard.MAX_COINS]}) or not _string_array(wallet.get("paid", [])):
		return false
	if not _optional_numbers(data, {"daily_streak": [0, MAX_TIMESTAMP], "last_daily_time": [0, MAX_TIMESTAMP]}):
		return false
	if not _optional_numbers(data, {"timestamp": [0, MAX_TIMESTAMP]}, false):
		return false
	if data.has("slot_id") and not _number_in_range(data.slot_id, 0, MAX_SAFE_SLOT_ID, true):
		return false
	for key: String in ["district", "run_id", "bonus_receipt", "progress_hmac"]:
		if data.has(key) and not (data[key] is String):
			return false
	if not (data.get("onboard_done", false) is bool) or not _string_array(data.get("photos", [])):
		return false
	var position: Variant = data.get("player_pos", [])
	if not (position is Array) or (not position.is_empty() and (position.size() != 3 or not _parse_player_pos(position).is_finite())):
		return false
	var vitals: Variant = data.get("vitals", {})
	if not (vitals is Dictionary) or (not vitals.is_empty() and not _valid_vitals(vitals)):
		return false
	var wave: Dictionary = data.get("wave2", {})
	if not _optional_numbers(wave, {"district": [0, 10], "parts": [0, 6]}):
		return false
	var run: Dictionary = data.get("run", {})
	if not (run.get("hardcore", false) is bool) or not _optional_numbers(run, {"kills": [0, MAX_COUNTER]}) or not _optional_numbers(run, {"play_time": [0, MAX_RUN_SECONDS]}, false):
		return false
	var xp: Dictionary = data.get("xp", {})
	if not _optional_numbers(xp, {"level": [1, XpManager.MAX_LEVEL], "current_xp": [0, MAX_SAFE_SLOT_ID], "xp_to_next": [1, MAX_SAFE_SLOT_ID], "total_skill_points": [0, XpManager.MAX_LEVEL]}):
		return false
	if not _optional_numbers(data.get("skill_tree", {}), {"skill_points": [0, 999]}):
		return false
	var arrays := {"shop": "owned", "upgrades": "applied", "puzzles": "solved", "encyclopedia": "unlocked"}
	for section: String in arrays:
		if not _string_array(data.get(section, {}).get(arrays[section], [])):
			return false
	return _valid_checkpoint_sections(data)


func _valid_checkpoint_sections(data: Dictionary) -> bool:
	var progress: Dictionary = data.get("progress", {})
	for field: String in ["ach", "docs", "secret_ids", "loot_taken", "weapons", "blueprints", "crafted"]:
		if not _string_array(progress.get(field, [])):
			return false
	for field: String in ["secrets", "kills", "shadow_kills", "puzzles", "ammo", "deaths", "shots", "jumps", "items_picked", "crafted_items"]:
		if progress.has(field) and not _number_in_range(progress[field], 0, MAX_COUNTER, true):
			return false
	for field: String in ["time_played", "battery_bonus", "distance", "damage_taken"]:
		if progress.has(field) and not _number_in_range(progress[field], 0, 1.0e15):
			return false
	var stages: Variant = data.get("power", {}).get("stages", {})
	if not (stages is Dictionary):
		return false
	for stage: Variant in stages.values():
		if not _number_in_range(stage, 0, DistrictData.Stage.FULL, true):
			return false
	var inventory: Dictionary = data.get("inventory", {})
	var slots: Variant = inventory.get("slots", [])
	var equipment: Variant = inventory.get("equipment", {})
	if not (slots is Array) or slots.size() > InventoryManager.MAX_SAVED_SLOTS or not (equipment is Dictionary):
		return false
	for slot: Variant in slots:
		if slot != null and (not (slot is Dictionary) or not (slot.get("item_id") is String) or not _number_in_range(slot.get("count"), 1, MAX_COUNTER, true)):
			return false
	for item: Variant in equipment.values():
		if not (item is String):
			return false
	return true


func _valid_vitals(vitals: Dictionary) -> bool:
	var unit: Variant = vitals.get("unit", "")
	if unit not in ["", "percent"]:
		return false
	var max_health := 100.0 if unit == "percent" else MAX_VITAL
	return (
		_number_in_range(vitals.get("hp"), 0, max_health)
		and _number_in_range(vitals.get("battery"), 0, max_health)
		and _number_in_range(vitals.get("stamina"), 0, MAX_VITAL)
		and _number_in_range(vitals.get("warmth", 0), 0, 100)
	)


func _write_atomic(path: String, payload: Dictionary) -> bool:
	if not _valid_checkpoint(payload):
		last_write_error = ERR_INVALID_DATA
		return false
	if payload.has("power") or payload.has("progress"):
		payload = payload.duplicate()
		payload["progress_hmac"] = _sign_progress(payload.get("power", {}), payload.get("progress", {}))
	last_write_error = SecurityVault.write_checkpoint_error(path, JSON.stringify(payload).to_utf8_buffer())
	return last_write_error == OK


const BACKUP_DEPTH: int = 3


func _read_envelope(path: String, out_reason: Array = []) -> Dictionary:
	var result := _inspect_envelope(path)
	if not out_reason.is_empty() and result.error != OK and result.error != ERR_FILE_NOT_FOUND:
		out_reason[0] = error_string(result.error)
	return result.get("data", {})


func _inspect_envelope(path: String) -> Dictionary:
	if not SecurityVault._checkpoint_path_ok(path):
		return {"error": ERR_INVALID_PARAMETER}
	var base := path
	var rank := 0
	for n in range(1, BACKUP_DEPTH + 1):
		var suffix := ".bak" if n == 1 else ".bak%d" % n
		if base.ends_with(suffix):
			base = base.trim_suffix(suffix)
			rank = n
			break
	var value: Variant
	if SecurityVault.has_checkpoint(base):
		var raw := SecurityVault._checkpoint_bytes(base, rank)
		if raw.is_empty():
			return {"error": ERR_FILE_CORRUPT if _stored_save_exists(path) else ERR_FILE_NOT_FOUND}
		value = _parse_json(raw.get_string_from_utf8())
	else:
		var result := _portable_payload(SecurityVault.committed_path(path))
		if result.error != OK:
			return result
		value = result.data
	if not (value is Dictionary) or not _valid_checkpoint(value):
		return {"error": ERR_FILE_CORRUPT}
	if not SecurityVault.has_checkpoint(base):
		value = _verify_progress(value)
	return {"error": OK, "data": _migrate(value)}

## STEP 4 anti-tamper: recomputes _sign_progress() over the loaded power/
## progress fields and compares to the stored progress_hmac.
## BREAK_REPORT B4: a save with no progress_hmac at all used to skip this
## check entirely and trust power/progress unverified - the exact same
## "just omit the field" bypass as the outer envelope's legacy checksum
## (P-01). Missing the field is now treated the same as failing the check:
## power/progress get reset to empty rather than trusted either way.
func _verify_progress(data: Dictionary) -> Dictionary:
	var expected: String = _sign_progress(data.get("power", {}), data.get("progress", {}))
	if (data.has("power") or data.has("progress")) and not _same_hmac(expected, data.get("progress_hmac")):
		SecurityVault.report_tamper(&"save_progress")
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

## Keep successful authenticated backup recovery visible to the integrity guard.
func _read_validated(path: String, expected_slot: int = -1) -> Dictionary:
	var result := _inspect_envelope(path)
	last_load_error = result.error
	if last_load_error == ERR_INVALID_PARAMETER:
		return {}
	if last_load_error == OK and _matches_slot(result.data, expected_slot):
		return result.data
	if last_load_error == OK:
		last_load_error = ERR_FILE_CORRUPT
	for i in range(1, BACKUP_DEPTH + 1):
		var suffix := ".bak" if i == 1 else ".bak%d" % i
		var backup := _inspect_envelope(path + suffix)
		if backup.error == OK and _matches_slot(backup.data, expected_slot):
			SecurityVault.report_tamper(&"save_backup_recovered")
			return backup.data
		if backup.error != ERR_FILE_NOT_FOUND and last_load_error == ERR_FILE_NOT_FOUND:
			last_load_error = ERR_FILE_CORRUPT
	if last_load_error == ERR_FILE_CORRUPT:
		SecurityVault.report_tamper(&"save_checkpoint")
		var source := SecurityVault.committed_path(path)
		if FileAccess.file_exists(source):
			var quarantine := path + ".corrupt-" + str(Time.get_unix_time_from_system())
			DirAccess.rename_absolute(ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(quarantine))
	return {}


static func _matches_slot(data: Dictionary, expected: int) -> bool:
	return expected < 0 or data.get("slot_id", -1) == expected

func set_checkpoint(_scene_path: String, pos: Vector3) -> void:
	_pending_player_pos = pos
	_save()

func save_all() -> void:
	_save()

## Settings > Auto-save: the timer, the milestone saves and the district-entry save go through here.
func autosave() -> void:
	# A deferred call after a hardcore death must not recreate the wiped save.
	if not GameManager.current_state in [GameManager.GameState.PLAYING, GameManager.GameState.PAUSED]:
		return
	if bool(SettingsManager.get_setting("autosave", true)):
		_save()

func _live_payload() -> Dictionary:
	return {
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
		"daily_streak": _daily_streak,
		"last_daily_time": _last_daily_time,
		"onboard_done": _onboard_done,
		"run_id": _run_id,
		"run": GameManager.run_data(),
		"speedrun": AchievementManager.speedrun_to_dict(),
	}

## The vault receipt commits a prepared, signed Continue checkpoint. After a
## crash between the two renames the same receipt promotes it on next launch.
const BONUS_STAGE := SAVE_PATH + ".bonus"


func _committed_bonus_payload() -> Dictionary:
	if SecurityVault.save_rejected or not _stored_save_exists(BONUS_STAGE):
		return {}
	var staged := _read_envelope(BONUS_STAGE)
	var receipt: String = SecurityVault.bonus_ledger().get("last_claim_id", "")
	if not receipt.is_empty() and staged.get("bonus_receipt", "") == receipt:
		return staged
	return {}


func _recover_bonus() -> bool:
	if not _stored_save_exists(BONUS_STAGE):
		return true
	var staged := _committed_bonus_payload()
	if not staged.is_empty() and not _write_atomic(SAVE_PATH, staged):
		return false
	_remove_with_backups(BONUS_STAGE)
	return true


func _continue_payload() -> Dictionary:
	if not _recover_bonus():
		# The vault already committed this receipt and balance. A read-only
		# profile can still Continue from that authenticated snapshot.
		return _committed_bonus_payload()
	return _read_validated(SAVE_PATH)

func commit_bonus(ledger: Dictionary, target: Dictionary, connection: Callable) -> StringName:
	if _bonus_commit_in_progress:
		return &"BONUS_SAVE_FAILED"
	_bonus_commit_in_progress = true
	var result := _commit_bonus(ledger, target, connection)
	_bonus_commit_in_progress = false
	return result


func _commit_bonus(ledger: Dictionary, target: Dictionary, connection: Callable) -> StringName:
	if target.is_empty() or not _recover_bonus():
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
		_remove_with_backups(BONUS_STAGE)
		return state if state != &"BONUS_READY" else &"BONUS_SAVE_FAILED"
	_recover_bonus()
	return &"BONUS_READY"

func _save() -> void:
	var payload := _live_payload()
	if not _recover_bonus():
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")
		return
	# Guarded mirror: the vault carries the same five core values the owner
	# asked to protect (coins/skill points are written by their own autoloads).
	# Continue retains the full checkpoint; the vault also serves its own consumers.
	var vitals: Dictionary = _read_player_vitals()
	if not vitals.is_empty():
		SecurityVault.set_guarded_float(&"health", float(vitals.get("hp", 0.0)))
		SecurityVault.set_guarded_float(&"battery", float(vitals.get("battery", 0.0)))
	SecurityVault.set_guarded_float(&"warmth", GameplayDirector.warmth)
	SecurityVault.save_game()
	# A full disk fails the write without a word: the player must know the run is not saved.
	if not _write_atomic(SAVE_PATH, payload):
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")
		UISFX.save_failed()

func load_all() -> bool:
	var data := _continue_payload()
	if data.is_empty():
		return false
	PowerGrid.from_dict(data.get("power", {}))
	CoinWallet.from_dict(data.get("wallet", {}))
	ShopService.from_dict(data.get("shop", {}))
	UpgradeSystem.from_dict(data.get("upgrades", {}))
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
	# Saves from before C8 round 3 lack the key: keep the cfg-loaded levels.
	FlashlightUpgradeManager.from_dict(data.get("flashlight", FlashlightUpgradeManager.to_dict()))
	_onboard_done = bool(data.get("onboard_done", false))
	_adopt_run_id(data.get("run_id", ""))
	AchievementManager.speedrun_from_dict(data.get("speedrun", {}))
	return true

func is_onboard_done() -> bool:
	return _onboard_done

func mark_onboard_done() -> void:
	if _onboard_done:
		return
	_onboard_done = true
	_save()

func reset_all(new_run: bool = true) -> void:
	if new_run:
		_run_id = _new_run_id()
	GameManager.reset_run()
	Wave2Flow.restore({})
	PowerGrid.reset()
	Cartography.reset()
	UpgradeSystem.reset()
	CoinWallet.from_dict({})
	ShopService.from_dict({})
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
func _parse_player_pos(pp) -> Vector3:
	if not (pp is Array) or pp.size() < 3:
		return Vector3.INF
	for coordinate in pp.slice(0, 3):
		if not (coordinate is float or coordinate is int):
			return Vector3.INF
	var v := Vector3(pp[0], pp[1], pp[2])
	return v if v.is_finite() else Vector3.INF

func consume_pending_player_pos() -> Vector3:
	var p := _pending_player_pos
	_pending_player_pos = Vector3.INF
	return p

## GDD 10 saves health, stamina and the battery; a Continue used to start with all three full. A dead player saves
## none (the death autosave would bring Continue back with 0 health), and a file's numbers are clamped like any input.
const MAX_VITAL: float = 1000.0
var _pending_vitals: Dictionary = {}

func _read_player_vitals() -> Dictionary:
	var p := get_tree().get_first_node_in_group("player")
	if not is_instance_valid(p) or float(p.get("hp")) <= 0.0:
		return {}
	var stats: Variant = p.get("stats")
	var max_hp: float = float(stats.max_hp) if stats != null else 100.0
	return {"unit": "percent", "hp": clampf(100.0 * float(p.get("hp")) / maxf(0.001, max_hp), 0.0, 100.0),
		"stamina": float(p.get("stamina")), "battery": clampf(100.0 * float(p.get("battery")) / maxf(0.001, float(p.get("battery_max"))), 0.0, 100.0),
		"warmth": GameplayDirector.warmth}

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
	return _daily_streak

## True when a daily reward was counted today: the profile's own record of the claim, which a restored or deleted tls_daily.json cannot reopen.
func daily_counted_today() -> bool:
	return _last_daily_time > 0 and floori(Time.get_unix_time_from_system() / 86400.0) == floori(float(_last_daily_time) / 86400.0)

func increment_daily_streak(save_now: bool = true) -> void:
	if daily_counted_today():
		return
	var now := Time.get_unix_time_from_system()
	var last := _last_daily_time
	if now - last > 86400 * 2:
		_daily_streak = 0
	_daily_streak += 1
	_last_daily_time = int(now)
	if save_now:
		_save()

func _current_district() -> String:
	var dm := get_node_or_null("/root/DistrictManager")
	return String(dm.current_district) if dm != null else ""

func _read_player_pos() -> Array:
	var p := get_tree().get_first_node_in_group("player")
	if is_instance_valid(p):
		var pos: Vector3 = p.global_position
		if p.get_meta("inside_well", false):
			pos = p.get_meta("well_exit_position", pos)
		return [pos.x, pos.y, pos.z]
	# No player in the tree (New Game and Continue set PLAYING before the world is built): no position, a load takes the spawn.
	return []

# Existing callers include archived, numbered scratch slots outside the four UI slots.
const MAX_SAFE_SLOT_ID := 9007199254740991


func _get_slot_path(slot: Variant) -> String:
	if not (slot is int) or slot < 0 or slot > MAX_SAFE_SLOT_ID:
		return ""
	return "user://tls_savegame_slot%d.save" % slot

func get_slot_info(slot: Variant) -> Dictionary:
	var path := _get_slot_path(slot)
	var data := _read_validated(path, int(slot)) if not path.is_empty() else _read_validated(path)
	if data.is_empty():
		return {"exists": false}
	var progress = data.get("progress", {})

	# Static audit 2026-09-08: "level" always fell to its else-branch (1)
	# because save_slot() never writes a "current_scene" key at all, and
	# "modified" was hardcoded 0.0 instead of the "timestamp" field that IS
	# saved. "district" is what's actually saved and closest to "level"
	# for this project. Note: this slot API only feeds save_slots_ui.gd/
	# save_slot_entry.gd, both archived/unreachable per KNOWN_ISSUES.md -
	# fixed anyway since it's cheap, but not currently player-visible.
	return {
		"exists": true,
		"level": data.get("district", "") if data.get("district", "") != "" else 1,
		"playtime": progress.get("time_played", 0.0),
		"modified": data.get("timestamp", 0.0),
		"scene": data.get("current_scene", "")
	}

func save_slot(slot: Variant) -> bool:
	var path := _get_slot_path(slot)
	if path.is_empty():
		last_write_error = ERR_INVALID_PARAMETER
		return false
	var payload := _live_payload()
	payload["timestamp"] = Time.get_unix_time_from_system()
	payload["slot_id"] = slot
	return _write_atomic(path, payload)


## SECURITY_PATCH_SPEC P-06: every slot shares the same HMAC key with no
## slot identity in the signed body, so a validly-signed save from slot B
## copied over slot A's file loaded cleanly as if it were A's own data -
## not corruption, but a silent profile-swap with no signal to the player.
## slot_id is now part of the signed payload; a file whose slot_id doesn't
## match the slot being loaded is rejected the same as a bad HMAC.
func load_slot(slot: Variant) -> bool:
	var path := _get_slot_path(slot)
	var data := _read_validated(path, int(slot)) if not path.is_empty() else _read_validated(path)
	if data.is_empty():
		return false
	PowerGrid.from_dict(data.get("power", {}))
	CoinWallet.from_dict(data.get("wallet", {}))
	ShopService.from_dict(data.get("shop", {}))
	UpgradeSystem.from_dict(data.get("upgrades", {}))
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
	QuestManager.from_dict(_quest_data)
	# Mirror load_all(): restore current district so a slot load returns
	# the player to the district they saved in (previously hardcoded
	# suburbs the same way the main save was before TRUTH WAVE P0.2).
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
	_onboard_done = bool(data.get("onboard_done", false))
	_adopt_run_id(data.get("run_id", ""))
	AchievementManager.speedrun_from_dict(data.get("speedrun", {}))

	# Load skill tree
	if SkillTreeManager:
		SkillTreeManager.load_data(data.get("skill_tree", {}))
	FlashlightUpgradeManager.from_dict(data.get("flashlight", FlashlightUpgradeManager.to_dict()))

	# Load XP
	if XpManager:
		XpManager.load_data(data.get("xp", {}))

	return true

func delete_slot(slot: Variant) -> bool:
	var path := _get_slot_path(slot)
	return not path.is_empty() and _remove_with_backups(path)

## G17: load step 4 falls back through .bak/.bak2/.bak3, so a delete that
## leaves any of them lets the "wiped" save come back.
func _remove_with_backups(path: String) -> bool:
	var existed := _stored_save_exists(path)
	var removed := true
	for suffix: String in ["", ".tmp", ".bak", ".bak2", ".bak3"]:
		for extension: String in ["", SecurityVault.REPLACEMENT_BACKUP]:
			var filename := path + suffix + extension
			if FileAccess.file_exists(filename):
				removed = DirAccess.remove_absolute(ProjectSettings.globalize_path(filename)) == OK and removed
	return existed and removed

## TRUTH WAVE P0: "Reset progress" (settings_screen.gd) and boot-time
## quarantine of an unreadable/mismatched save both need this — reset_all()
## alone only clears autoload state in memory, it never touched the actual
## save files, so a restart would resurrect the old progress via Continue.
func wipe_all_saves() -> void:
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
