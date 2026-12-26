extends Node
## Register as the first Autoload singleton named `SecurityVault`.
## Provides authenticated AES checkpoints (including legacy CBC reads), dynamic XOR runtime memory
## guards, and SHA-256 asset integrity verification for Windows and Android.

signal tamper_detected(key: StringName)

const SAVE := "user://last_streetlight.vault"
const KEY_DIR := "user://last_streetlight.keys"
const KEY_FILE := KEY_DIR + "/master"
const MANIFEST := "res://data/integrity_manifest.json"
const _Scan := preload("res://scripts/security/integrity_scan.gd")
const _Districts := preload("res://scripts/world/power_grid.gd")
const MAX_SKILL_POINTS := 9999
const MAX_UPGRADE_MASK := 15
const _PEPPER_MASKED: Array[int] = [14, 1, 39, 64, 52, 25, 226, 205, 189, 219, 253, 248, 29, 62, 92, 74, 127, 144, 155, 174, 196, 250, 255, 114, 52, 86, 77, 0, 157, 240, 173]
const MAX_WALLET_RECEIPTS := 64
const MAX_IAP_TOKEN_HISTORY := 64
# The hot ring is bounded. Retired SHA-256 digests stay in the authenticated
# profile. Stop accepting new orders rather than evicting proof of a payment.
const MAX_IAP_RETIRED := 32768
const IAP_RETIRED_KEY := "retired_iap_tokens"
const PACKAGE_NAME := "com.maxsimkasky.laststreetlight"
const SWEEP_INTERVAL_USEC := 3000000
const GUARDED_ECONOMY := [
	&"coins", &"health", &"battery", &"warmth", &"runtime_survival_warmth", &"runtime_survival_battery",
	&"skill_points", &"runtime_coin_wallet_balance", &"upgrade_owned_mask", &"runtime_lantern_tier",
	&"runtime_battery_drain_mult", &"runtime_backpack_weight_bonus",
	&"runtime_backpack_slot_bonus", &"runtime_patron_owned", &"runtime_ad_free_owned", &"runtime_ammo",
]
const MAX_WALL_CLOCK_UTC: int = 253402300799
const CLOCK_JUMP_SLACK_SEC: int = 120
const UPGRADE_MASK_KEY: StringName = &"upgrade_owned_mask"
const CLOCK_WATERMARK_KEY := "clock_watermark_utc"
const IAP_TOKENS_KEY := "claimed_iap_tokens"
const CAMPAIGN_KEY := "campaign_endings"
const THROW_KEY := "throw_deadlines"
const RUN_ECONOMIES := "run_economies"
const DAILY_RECEIPT := "daily_claim"
const ACTIVE_ECONOMY := "active_economy_run"
const IMPORT_RECEIPT := "save_import_receipt"
const NG_RECEIPT := "banked_campaigns"
var _economy_run := ""
const THROW_IDS := [&"firework", &"molotov"]
const WIN_IDS := [&"", &"hope", &"light", &"truth"]
const THROW_MS: int = 6000
const MAX_CAMPAIGNS := 4096
# Real elapsed time within this process; the signed civil deadline bridges restarts.
var _throw_wall_base_ms := int(Time.get_unix_time_from_system() * 1000.0)
var _throw_tick_base_ms := Time.get_ticks_msec()
var _bound_run := ""
const PROFILE_SCHEMA: int = 1
const PROFILE_FIELDS := [
	"schema", "coins", "skill_points", "streak_days", "unlocked_skills",
	"completed_districts", "settings", "vault_ints", "vault_floats", "bonus_ledger",
	"wallet_paid", "claimed_iap_tokens", "retired_iap_tokens", "clock_watermark_utc", CAMPAIGN_KEY, THROW_KEY, RUN_ECONOMIES, ACTIVE_ECONOMY, DAILY_RECEIPT, NG_RECEIPT, IMPORT_RECEIPT,
]
const LIMIT := 4 * 1024 * 1024
const HEADER := 36 # LSV1, 16-byte salt, 16-byte IV
const TAG := 32
const WALLET_BALANCE_KEY: StringName = &"runtime_coin_wallet_balance"
const CORE_INT_KEYS := [&"coins", &"skill_points"]
const CORE_FLOAT_KEYS := [&"battery", &"warmth", &"health"]

# Independent samples avoid extrapolating a pause into a speed violation.
# Only repeated accelerated physics or monotonic windows block new grants.
class SpeedWindow:
	const INTERVAL_USEC := 4000000
	const MAX_RATE := 1.35
	var start_usec := -1
	var last_usec := -1
	var start_wall := 0.0
	var physics := 0.0
	var strikes := 0
	var blocked := false

	func reset() -> void:
		start_usec = -1
		last_usec = -1
		physics = 0.0
		strikes = 0

	func observe(now_usec: int, wall: float, step: float) -> bool:
		if now_usec < 0 or not is_finite(wall) or not is_finite(step) or step < 0.0 or step > 1.0:
			reset()
			return blocked
		if last_usec < 0 or now_usec < last_usec or now_usec - last_usec > 1000000:
			reset()
			start_usec = now_usec
			start_wall = wall
			last_usec = now_usec
			return blocked
		last_usec = now_usec
		physics += step
		var elapsed := now_usec - start_usec
		if elapsed < INTERVAL_USEC:
			return blocked
		var monotonic := float(elapsed) / 1000000.0
		var real := wall - start_wall
		# Suspend, civil clock correction and stalled frames are not evidence.
		if real < 1.0 or real > monotonic * 2.0:
			strikes = 0
		elif minf(physics, monotonic) > MAX_RATE * real or physics > MAX_RATE * maxf(real, monotonic) \
				or monotonic > MAX_RATE * maxf(real, physics):
			strikes = mini(3, strikes + 1)
			if strikes == 3:
				blocked = true
		else:
			strikes = 0
			blocked = false
		start_usec = now_usec
		start_wall = wall
		physics = 0.0
		return blocked


var _speed := SpeedWindow.new()
var _suspended := false
var _next_sweep_usec := 0
var _apk_blocked := false
var _device_salt := PackedByteArray()
var integrity_ok: bool = false
var last_load_error: Error = OK
var save_rejected: bool = false
var _crypto := Crypto.new()
var _session: PackedByteArray
# Bind both halves to the latest write so replaying a matching old pair fails.
var _guard_revision: Dictionary[StringName, int] = {}
var _primary: Dictionary[StringName, PackedByteArray] = {}
var _shadow: Dictionary[StringName, PackedByteArray] = {}
var _dynamic_int_keys: Dictionary[StringName, bool] = {}
var _dynamic_float_keys: Dictionary[StringName, bool] = {}
var _cached_save: Dictionary = {}
var _iap_tokens: Array[String] = []
var _clock_watermark_utc: int = 0
var _clock_session_start_utc: int = 0
var _clock_session_start_ticks_ms: int = 0
var _clock_last_ticks_ms: int = 0


func _init() -> void:
	_cached_save = default_save()
	_clock_session_start_utc = maxi(0, int(Time.get_unix_time_from_system()))
	_clock_session_start_ticks_ms = elapsed_msec()
	_clock_last_ticks_ms = _clock_session_start_ticks_ms
	_session = _crypto.generate_random_bytes(32)
	if _session.size() != 32:
		push_error("SecurityVault could not initialize the memory guard.")
		return
	for key: StringName in CORE_INT_KEYS:
		set_guarded_int(key, 0)
	for key: StringName in CORE_FLOAT_KEYS:
		set_guarded_float(key, 0.0)


func _ready() -> void:
	verify_integrity()
	load_game()
	_next_sweep_usec = Time.get_ticks_usec() + SWEEP_INTERVAL_USEC
	check_apk_identity()


static func _fingerprint(raw: String) -> String:
	return raw.to_upper().replace(":", "").replace(" ", "").replace("\t", "").replace("\n", "").replace("\r", "")


static func identity_mismatch(report: Dictionary, pins: String = "") -> bool:
	var package_id: Variant = report.get("package_name")
	if (package_id is String and not package_id.is_empty() and package_id != PACKAGE_NAME) or report.get("debuggable") == true:
		return true
	if report.get("play_installer") != true:
		return false
	# The native verdict also covers signing history, absent from signing_sha256.
	if report.get("play_signer_match") is bool:
		return not report.play_signer_match
	var signers: Variant = report.get("signing_sha256")
	if not signers is Array or signers.is_empty():
		return false
	var allowed := PackedStringArray()
	for entry in pins.strip_edges().to_upper().trim_prefix("SHA256:").replace(";", ",").split(",", false):
		var pin := _fingerprint(entry)
		if pin.length() == 64 and pin.is_valid_hex_number(false):
			allowed.append(pin)
	if allowed.is_empty():
		return false
	for signer: Variant in signers:
		if signer is String and _fingerprint(signer) in allowed:
			return false
	return true


func check_apk_identity() -> void:
	if OS.is_debug_build() or OS.get_name() != "Android" or not Engine.has_singleton("PlayStoreBilling"):
		return
	var native := Engine.get_singleton("PlayStoreBilling")
	if not is_instance_valid(native) or not native.has_method("get_apk_integrity_report"):
		return
	var report: Variant = native.call("get_apk_integrity_report")
	if not report is String or report.is_empty() or report.length() > 8192:
		return
	var parsed: Variant = JSON.parse_string(report)
	if parsed is Dictionary and identity_mismatch(parsed, OS.get_environment("TLS_PLAY_SIGNING_SHA256")) and not _apk_blocked:
		_apk_blocked = true
		_security_event(&"apk_identity", "package, release flag or Play signing certificate")


static func permitted_bridge(debug_build: bool, android: bool, native_match: bool) -> bool:
	return debug_build or (android and native_match)


func bridge_allowed(bridge: Object, singleton: StringName) -> bool:
	if not is_instance_valid(bridge):
		return false
	var native_match := Engine.has_singleton(singleton) and Engine.get_singleton(singleton) == bridge
	return permitted_bridge(OS.is_debug_build(), OS.get_name() == "Android", native_match)


func grants_allowed() -> bool:
	return integrity_ok and not save_rejected and not _apk_blocked and not _speed.blocked


func _android_elapsed_msec() -> int:
	# Match MapBonuses' Android elapsedRealtime origin, including deep sleep.
	if OS.get_name() == "Android" and Engine.has_singleton("MapRewardAds"):
		var native := Engine.get_singleton("MapRewardAds")
		if is_instance_valid(native) and native.has_method("elapsedMillis"):
			var value: Variant = native.call("elapsedMillis")
			if value is int and value >= 0:
				return value
	return -1


func elapsed_msec() -> int:
	var elapsed := _android_elapsed_msec()
	return elapsed if elapsed >= 0 else Time.get_ticks_msec()


func needs_resume_clock_reset() -> bool:
	return OS.get_name() == "Android" and _android_elapsed_msec() < 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		_suspended = what == NOTIFICATION_APPLICATION_PAUSED
		_speed.reset()
		if not _suspended and is_node_ready():
			if needs_resume_clock_reset():
				_clock_session_start_utc = int(Time.get_unix_time_from_system())
				_clock_session_start_ticks_ms = elapsed_msec()
				_clock_last_ticks_ms = _clock_session_start_ticks_ms
			check_apk_identity()


func _physics_process(delta: float) -> void:
	if _suspended or get_tree().paused:
		_speed.reset()
		return
	var now := Time.get_ticks_usec()
	var previously_blocked := _speed.blocked
	if _speed.observe(now, Time.get_unix_time_from_system(), delta) and not previously_blocked:
		_security_event(&"speed_tamper", "sustained time divergence")
	if now >= _next_sweep_usec:
		_next_sweep_usec = now + SWEEP_INTERVAL_USEC
		reconcile_economy()


func reconcile_economy() -> void:
	for key: StringName in GUARDED_ECONOMY:
		_refresh_guard(key)
	# Player nodes already release these instance-bound guards on teardown.
	var player: Node = get_tree().get_first_node_in_group(&"player")
	if is_instance_valid(player):
		var id := player.get_instance_id()
		_refresh_guard(StringName("runtime_player_hp_%d" % id))
		_refresh_guard(StringName("runtime_player_battery_%d" % id))
	var wallet := get_node_or_null("/root/CoinWallet")
	var upgrades := get_node_or_null("/root/UpgradeSystem")
	var billing := get_node_or_null("/root/BillingService")
	if is_instance_valid(wallet):
		wallet.call("guarded_balance")
	if is_instance_valid(upgrades):
		upgrades.call("reconcile_runtime")
	if is_instance_valid(billing):
		billing.call("reconcile_entitlements")


func _refresh_guard(key: StringName) -> void:
	if _guard_revision.has(key) or _primary.has(key) or _shadow.has(key):
		var bits := _load_guard(key)
		if bits.size() == 8:
			_write_guard(key, bits)


func _record_event(kind: StringName, detail: String) -> void:
	var log_script := load("res://scripts/security/security_log.gd") as Script
	if log_script != null:
		log_script.call("record", String(kind), detail)


func _security_event(kind: StringName, detail: String) -> void:
	_record_event(kind, detail)
	tamper_detected.emit(kind)


func report_ram_tamper(key: StringName) -> void:
	# The wallet reports one desync per reconciliation. Preserve the same
	# encrypted audit entry without counting that edit twice in listeners.
	if key == &"coin_wallet_ram_desync":
		_record_event(&"ram_tamper", String(key))
	else:
		_security_event(&"ram_tamper", String(key))
	tamper_detected.emit(key)


func _abs(virtual_path: String) -> String:
	return ProjectSettings.globalize_path(virtual_path)


func _warn(key: StringName) -> void:
	if OS.is_debug_build():
		print_verbose("SecurityVault detected invalid data: %s" % key)
	tamper_detected.emit(key)


func _mac(key: PackedByteArray, data: PackedByteArray) -> PackedByteArray:
	return _crypto.hmac_digest(HashingContext.HASH_SHA256, key, data)


func _read(path: String, maximum: int) -> PackedByteArray:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	var length := file.get_length()
	if length <= 0 or length > maximum:
		return PackedByteArray()
	var data := file.get_buffer(length)
	return data if data.size() == length else PackedByteArray()


func _write(path: String, data: PackedByteArray) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored := file.store_buffer(data)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	# A buffered write can appear successful until flush or close hits ENOSPC.
	if not stored or _read(path, data.size()) != data:
		return ERR_FILE_CANT_WRITE
	return OK


func _master(create: bool) -> PackedByteArray:
	# A first run can legitimately find the key directory already present but
	# empty: the launcher guard pre-creates the profile skeleton, and a crash
	# between mkdir and the key write leaves the same shape. Minting must key
	# off the key FILE, never off the directory, or every later save is refused.
	var existing := _read(KEY_FILE, 32)
	if existing.size() == 32:
		return existing
	# A missing key over an existing checkpoint is data loss or tampering: never
	# mint a replacement, the caller turns this into a rejected save.
	if not create or FileAccess.file_exists(SAVE) or has_checkpoint(SAVE):
		return PackedByteArray()
	var abs_key_dir := _abs(KEY_DIR)
	if DirAccess.make_dir_recursive_absolute(abs_key_dir) != OK and not DirAccess.dir_exists_absolute(abs_key_dir):
		return PackedByteArray()
	var secret := _crypto.generate_random_bytes(32)
	if secret.size() != 32:
		return PackedByteArray()
	# Write-then-rename inside the directory so a torn write can never leave a
	# half key behind, and a concurrent process simply reads the winner.
	var staged := KEY_FILE + ".tmp"
	if _write(staged, secret) != OK:
		DirAccess.remove_absolute(_abs(staged))
		return PackedByteArray()
	if DirAccess.rename_absolute(_abs(staged), _abs(KEY_FILE)) != OK:
		DirAccess.remove_absolute(_abs(staged))
		return _read(KEY_FILE, 32)
	return secret


static func _pepper_bytes() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(_PEPPER_MASKED.size())
	for i: int in _PEPPER_MASKED.size():
		out[i] = _PEPPER_MASKED[i] ^ (0x5A ^ ((i * 23) & 0xFF))
	return out


func _subkey(master: PackedByteArray, salt: PackedByteArray, purpose: String) -> PackedByteArray:
	var context := _pepper_bytes()
	context.append_array((":" + purpose).to_utf8_buffer())
	context.append_array(salt)
	return _mac(master, context)


func _aes(data: PackedByteArray, key: PackedByteArray, iv: PackedByteArray, mode: AESContext.Mode) -> PackedByteArray:
	var aes := AESContext.new()
	if aes.start(mode, key, iv) != OK:
		return PackedByteArray()
	var result := aes.update(data)
	aes.finish()
	return result


func default_save() -> Dictionary:
	return {
		"schema": PROFILE_SCHEMA,
		"coins": 0,
		"skill_points": 0,
		"unlocked_skills": [],
		"streak_days": 0,
		"completed_districts": [],
		"settings": {},
		"vault_ints": {},
		"vault_floats": {}
	}


func _is_allowed_int_key(key: StringName) -> bool:
	if CORE_INT_KEYS.has(key) or key == UPGRADE_MASK_KEY:
		return true
	var s := String(key)
	return s.begins_with("runtime_") or s.begins_with("district_") or s.begins_with("fog_")


func _is_allowed_float_key(key: StringName) -> bool:
	if CORE_FLOAT_KEYS.has(key):
		return true
	var s := String(key)
	return s.begins_with("runtime_") or s.begins_with("district_")


func _plain_value(value: Variant, depth: int) -> bool:
	if depth > 32:
		return false
	match typeof(value):
		TYPE_STRING, TYPE_STRING_NAME:
			return String(value).length() <= 65536
		TYPE_NIL, TYPE_BOOL, TYPE_INT:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			if value.size() > MAX_IAP_RETIRED:
				return false
			for item: Variant in value:
				if not _plain_value(item, depth + 1):
					return false
		TYPE_DICTIONARY:
			if value.size() > 8192 or value.has("billing_entitlements"):
				return false
			for key: Variant in value:
				if typeof(key) not in [TYPE_STRING, TYPE_STRING_NAME] or String(key).length() > 512 or not _plain_value(value[key], depth + 1):
					return false
		_:
			return false
	return true


# Follow the actual district resource graph, not a linear D1..D11 prefix.
# Both legacy set maps and zero-based Wave2 lists are accepted.
func _valid_completed(raw: Variant) -> bool:
	if not (raw is Array or raw is Dictionary) or raw.size() > _Districts._DISTRICTS.size():
		return false
	var completed := {}
	for entry: Variant in raw:
		var id: StringName
		if entry is int and entry >= 0 and entry < _Districts._DISTRICTS.size():
			var indexed: DistrictData = _Districts._DISTRICTS[entry]
			id = indexed.id
		elif entry is String or entry is StringName:
			id = StringName(entry)
		else:
			return false
		var found := false
		for district: DistrictData in _Districts._DISTRICTS:
			if district.id == id:
				found = true
				break
		if not found or completed.has(id):
			return false
		if raw is Dictionary and not (raw[entry] is bool or (raw[entry] is int and raw[entry] in [0, 1])):
			return false
		completed[id] = bool(raw[entry]) if raw is Dictionary else true
	for district: DistrictData in _Districts._DISTRICTS:
		if completed.get(district.id, false):
			for parent: StringName in district.powered_by:
				if not completed.get(parent, false):
					return false
	return true


func _valid_save(data: Dictionary) -> bool:
	var schema: Variant = data.get("schema")
	if not schema is int or schema != PROFILE_SCHEMA:
		return false
	for key: Variant in data:
		if not key is String or key not in PROFILE_FIELDS:
			return false
	for key: String in ["coins", "skill_points", "streak_days"]:
		if typeof(data.get(key)) != TYPE_INT or data[key] < 0 or data[key] > 999999:
			return false
	if not _valid_play_receipts(data) or not _valid_progress_records(data):
		return false
	if data.skill_points > MAX_SKILL_POINTS or not _valid_completed(data.get("completed_districts")):
		return false
	if typeof(data.get("unlocked_skills")) not in [TYPE_ARRAY, TYPE_DICTIONARY]:
		return false
	if typeof(data.get("settings")) != TYPE_DICTIONARY:
		return false
	var billing: Variant = data.settings.get("billing", {})
	if not billing is Dictionary:
		return false
	var rights: Variant = billing.get("entitlements", [])
	if not rights is Array or rights.size() > 2:
		return false
	for right: Variant in rights:
		if not right is String or right not in ["patron_badge", "remove_ad_prompts"]:
			return false
	if data.has("vault_ints") and typeof(data["vault_ints"]) != TYPE_DICTIONARY:
		return false
	if data.has("vault_floats") and typeof(data["vault_floats"]) != TYPE_DICTIONARY:
		return false
	for key: Variant in data.get("vault_ints", {}):
		if not key is String or not _is_allowed_int_key(StringName(key)) or not data.vault_ints[key] is int:
			return false
		var ival: int = int(data.vault_ints[key])
		if key == String(UPGRADE_MASK_KEY) and ival > MAX_UPGRADE_MASK:
			return false
		# Session-only or duplicate primary fields do not belong in persistent extras.
		if String(key).begins_with("runtime_") or CORE_INT_KEYS.has(StringName(key)):
			return false
		if ival < 0 or ival > 999999:
			return false
		match String(key):
			"district_version":
				if ival > 1:
					return false
			"district_stage":
				if ival > 4:
					return false
			"district_fuses":
				if ival > 7:
					return false
			"district_hope":
				if ival > 99:
					return false
	for key: Variant in data.get("vault_floats", {}):
		if not key is String or not _is_allowed_float_key(StringName(key)):
			return false
		var value: Variant = data.vault_floats[key]
		if not (value is float or value is int) or not is_finite(float(value)):
			return false
		var fval: float = float(value)
		if String(key).begins_with("runtime_") or absf(fval) > 1.0e9:
			return false
		if CORE_FLOAT_KEYS.has(StringName(key)) or key in ["district_battery", "district_warmth", "district_core"]:
			if fval < 0.0 or fval > 100.0:
				return false
		if key == "district_repair" and (fval < 0.0 or fval > 1.0):
			return false
	if data.has("bonus_ledger") and not _valid_bonus_ledger(data.bonus_ledger):
		return false
	if data.has(CLOCK_WATERMARK_KEY):
		var wm: Variant = data.get(CLOCK_WATERMARK_KEY)
		if typeof(wm) != TYPE_INT or int(wm) < 0 or int(wm) > MAX_WALL_CLOCK_UTC:
			return false
	var purchases := {}
	if not _valid_iap_tokens(data.get(IAP_TOKENS_KEY, []), MAX_IAP_TOKEN_HISTORY, purchases):
		return false
	if not _valid_iap_tokens(data.get(IAP_RETIRED_KEY, []), MAX_IAP_RETIRED, purchases):
		return false
	var receipts: Variant = data.get("wallet_paid", [])
	if not receipts is Array or receipts.size() > MAX_WALLET_RECEIPTS:
		return false
	var seen := {}
	for key: Variant in receipts:
		if not key is String or key.is_empty() or key.length() > 40 or seen.has(key):
			return false
		seen[key] = true
	return _plain_value(data, 0)


func _valid_iap_tokens(raw: Variant, limit: int = MAX_IAP_TOKEN_HISTORY, seen: Dictionary = {}) -> bool:
	if not raw is Array or (raw as Array).size() > limit:
		return false
	for entry: Variant in (raw as Array):
		if not _is_hex_id(entry, 64) or seen.has(entry):
			return false
		seen[entry] = true
	return true


func _valid_bonus_ledger(value: Variant) -> bool:
	if not (value is Dictionary):
		return false
	if value.get("version") == 2:
		return _valid_map_bonus_ledger(value)
	if not (value is Dictionary) or value.size() != 9:
		return false
	for key in ["version", "last_claim_utc", "max_seen_utc", "utc_day", "daily_count"]:
		if typeof(value.get(key)) != TYPE_INT or value[key] < 0:
			return false
	if value.version != 1 or value.max_seen_utc < value.last_claim_utc or value.daily_count > 3:
		return false
	if value.utc_day != value.last_claim_utc / 86400:
		return false
	if not (value.get("revive_used") is bool and value.get("battery_used") is bool):
		return false
	var run: Variant = value.get("run_id")
	var receipt: Variant = value.get("last_claim_id")
	if not (run is String and run.length() == 16 and run.is_valid_hex_number(false) and run == run.to_lower()):
		return false
	if not (receipt is String):
		return false
	if value.last_claim_utc == 0:
		return receipt.is_empty() and value.daily_count == 0 and not value.revive_used and not value.battery_used
	return value.daily_count >= 1 and receipt.length() == 32 and receipt.is_valid_hex_number(false) and receipt == receipt.to_lower()


func _valid_map_bonus_ledger(ledger: Dictionary) -> bool:
	if ledger.size() != (9 if ledger.has("receipts") else 8) or not (ledger.version is int):
		return false
	var receipts: Variant = ledger.get("receipts", [])
	if not receipts is Array or receipts.size() > 256:
		return false
	var seen := {}
	for id: Variant in receipts:
		if not _is_hex_id(id, 32) or seen.has(id):
			return false
		seen[id] = true
	if ledger.has("receipts") and (receipts.is_empty() or receipts.back() != ledger.get("last_claim_id")):
		return false
	for key: String in ["max_seen_utc", "last_supply_utc", "boot_elapsed_ms"]:
		if not (ledger.get(key) is int) or ledger[key] < 0:
			return false
	if not (ledger.get("boot_count") is int) or ledger.boot_count < -1:
		return false
	if ledger.max_seen_utc > MAX_WALL_CLOCK_UTC or ledger.boot_elapsed_ms > MAX_WALL_CLOCK_UTC * 1000:
		return false
	if ledger.last_supply_utc > ledger.max_seen_utc:
		return false
	var times: Variant = ledger.get("ad_claim_times")
	if not (times is Array) or times.size() > 3:
		return false
	var prior := 0
	for stamp: Variant in times:
		if not (stamp is int) or stamp <= 0 or stamp < prior or stamp > ledger.max_seen_utc:
			return false
		prior = stamp
	var run_id: Variant = ledger.get("run_id")
	var receipt: Variant = ledger.get("last_claim_id")
	return _is_hex_id(run_id, 16) and _is_hex_id(receipt, 32)


func _is_hex_id(value: Variant, length: int) -> bool:
	return value is String and value.length() == length and value.is_valid_hex_number(false) and value == value.to_lower()


func bonus_ledger() -> Dictionary:
	var ledger: Variant = _cached_save.get("bonus_ledger", {})
	return ledger.duplicate(true) if _valid_bonus_ledger(ledger) else {}


func _valid_play_receipts(data: Dictionary) -> bool:
	var wins: Variant = data.get(CAMPAIGN_KEY, {})
	var throws: Variant = data.get(THROW_KEY, {})
	if not wins is Dictionary or wins.size() > MAX_CAMPAIGNS or not throws is Dictionary or throws.size() > 64:
		return false
	for run: Variant in wins:
		if not _is_hex_id(run, 16) or not wins[run] is int or wins[run] < 1 or wins[run] >= WIN_IDS.size():
			return false
	for run: Variant in throws:
		if not _is_hex_id(run, 16) or not throws[run] is Dictionary or throws[run].size() > THROW_IDS.size():
			return false
		for item: Variant in throws[run]:
			var deadline: Variant = throws[run][item]
			if not item is String or item not in THROW_IDS or not deadline is int or deadline <= 0 or deadline > MAX_WALL_CLOCK_UTC * 1000:
				return false
	return true



# These records join economy operations which formerly lived in independent files.
# An old slot can restore its world, not an older price, reward or skill balance.
func _valid_progress_records(data: Dictionary) -> bool:
	if data.has(IMPORT_RECEIPT) and not _is_hex_id(data[IMPORT_RECEIPT], 16):
		return false
	var runs: Variant = data.get(RUN_ECONOMIES, {})
	if not runs is Dictionary or runs.size() > MAX_CAMPAIGNS:
		return false
	if data.has(ACTIVE_ECONOMY) and (not _is_hex_id(data[ACTIVE_ECONOMY], 16) or not runs.has(data[ACTIVE_ECONOMY])):
		return false
	for run: Variant in runs:
		var row: Variant = runs[run]
		if not _is_hex_id(run, 16) or not row is Dictionary or row.size() != 5:
			return false
		for key: String in ["coins", "mask", "points", "level"]:
			if not row.get(key) is int or row[key] < 0:
				return false
		if row.coins > 999999 or row.mask > MAX_UPGRADE_MASK or row.points > MAX_SKILL_POINTS or row.level > 60:
			return false
		if not row.get("ranks") is Dictionary or row.ranks.size() > 32:
			return false
		for id: Variant in row.ranks:
			if not id is String or id.length() > 64 or not row.ranks[id] is int or row.ranks[id] < 1 or row.ranks[id] > 3:
				return false
	var claim: Variant = data.get(DAILY_RECEIPT, {})
	if not claim is Dictionary:
		return false
	if not claim.is_empty():
		if claim.size() != 3 or not claim.get("utc") is int or claim.utc <= 0 or claim.utc > MAX_WALL_CLOCK_UTC:
			return false
		if not claim.get("streak") is int or claim.streak <= 0 or claim.streak > 999999 or not claim.get("id") is String or claim.id.length() > 64:
			return false
	var ng: Variant = data.get(NG_RECEIPT, {"runs": [], "mods": []})
	if not ng is Dictionary or not ng.get("runs") is Array or not ng.get("mods") is Array:
		return false
	if ng.runs.size() > 3 or ng.mods.size() > ng.runs.size():
		return false
	var seen := {}
	for run: Variant in ng.runs:
		if not _is_hex_id(run, 16) or seen.has(run) or not data.get(CAMPAIGN_KEY, {}).has(run):
			return false
		seen[run] = true
	for id: Variant in ng.mods:
		if not id is String or id.is_empty() or id.length() > 64 or seen.has(id):
			return false
		seen[id] = true
	return true


func run_economy() -> Dictionary:
	return _cached_save.get(RUN_ECONOMIES, {}).get(_economy_run, {}).duplicate(true)


# A live run may have earned currency before its first skill transaction.
# Adopt that authenticated economy as-is, rather than reseeding it as New Game.
func bind_existing_economy(run: String) -> bool:
	if not _economy_run.is_empty():
		return _economy_run == run and not save_rejected
	var skill_store := get_node_or_null("/root/SkillTreeManager")
	if skill_store == null:
		return false
	var existing_ranks: Dictionary = skill_store.call(&"clean_skills", _cached_save.get("unlocked_skills", {}))
	var current: Dictionary = {
		"coins": int(_cached_save.get("coins", 0)),
		"mask": int(_cached_save.get("vault_ints", {}).get(String(UPGRADE_MASK_KEY), 0)),
		"points": int(_cached_save.get("skill_points", 0)),
		"ranks": existing_ranks,
		"level": 1,
	}
	return bind_run_economy(run, current)


func import_receipt() -> String:
	return String(_cached_save.get(IMPORT_RECEIPT, ""))


func bind_run_economy(run: String, initial_economy: Dictionary, import_id: String = "") -> bool:
	if not _is_hex_id(run, 16) or save_rejected:
		return false
	var rows: Dictionary = _cached_save.get(RUN_ECONOMIES, {})
	var row: Dictionary = rows.get(run, initial_economy).duplicate()
	if row.is_empty():
		return false
	if run == _economy_run and rows.has(run) and import_id.is_empty():
		return true
	var update := {}
	if not import_id.is_empty():
		var saves := get_node_or_null("/root/SaveSystem")
		if not _is_hex_id(import_id, 16) or saves == null:
			return false
		var staged: Dictionary = saves.call(&"prepared_import", run, import_id)
		if staged.is_empty():
			return false
		var wallet: Dictionary = staged.get("wallet", {})
		# Restoring an authored export can accept a lower balance, not re-credit
		# a known run or roll back a more recent acknowledged purchase.
		if rows.has(run) and wallet.has("coins") and wallet.get("purchase_marker", "") == purchase_marker():
			row.coins = mini(int(row.coins), int(wallet.coins))
		update[IMPORT_RECEIPT] = import_id
	var previous := _economy_run
	_economy_run = run
	update["coins"] = row.coins
	update["skill_points"] = row.points
	update["unlocked_skills"] = row.ranks
	if not rows.has(run) and rows.size() >= MAX_CAMPAIGNS:
		# Keep all live save slots when compacting the historical index.
		var saves := get_node_or_null("/root/SaveSystem")
		if saves == null:
			_economy_run = previous
			return false
		var retained := {}
		for id: String in saves.call(&"retained_economy_runs"):
			if rows.has(id):
				retained[id] = rows[id]
		update[RUN_ECONOMIES] = retained
	if _commit_profile(update, {}, int(row.mask), int(row.level)) == OK:
		return true
	_economy_run = previous
	return false


# Point awards cannot change ranks. The only rank writer pays the canonical cost
# from the same persisted snapshot as the prerequisites and the next rank.
func adjust_skill_points(delta: int, previous: int, paid_level: int = -1) -> bool:
	var row := run_economy()
	if row.is_empty() or delta == 0 or delta < -MAX_SKILL_POINTS or delta > MAX_SKILL_POINTS or previous != int(row.points):
		return false
	var next := clampi(previous + delta, 0, MAX_SKILL_POINTS)
	if previous == next or (delta > 0 and not grants_allowed()):
		return false
	if paid_level >= 0:
		var xp := get_node_or_null("/root/XpManager")
		var guard := get_node_or_null("/root/IntegrityGuard")
		if xp == null or guard == null or guard.get("awarding_xp") != true or delta != 1 or paid_level != int(xp.call(&"get_level")) or paid_level <= int(row.level):
			return false
	return _commit_profile({"skill_points": next}, {}, -1, paid_level) == OK


func purchase_skill(id: StringName) -> bool:
	var row := run_economy()
	var skills := get_node_or_null("/root/SkillTreeManager")
	if row.is_empty() or skills == null or not grants_allowed():
		return false
	var fee := int(skills.call(&"price_for_rank", id, row.ranks, int(row.points)))
	if fee <= 0 or fee > int(row.points):
		return false
	var next: Dictionary = row.ranks.duplicate()
	next[String(id)] = int(next.get(id, 0)) + 1
	return _commit_profile({"skill_points": int(row.points) - fee, "unlocked_skills": next}, {}) == OK


func daily_receipt() -> Dictionary:
	return _cached_save.get(DAILY_RECEIPT, {}).duplicate()


# A clock correction may delay rollover, but cannot advance it past elapsed time.
func daily_utc() -> int:
	var wall := int(Time.get_unix_time_from_system())
	var ticks := elapsed_msec()
	if ticks < _clock_last_ticks_ms or wall < clock_watermark_utc() or wall > MAX_WALL_CLOCK_UTC:
		return 0
	var expected := _clock_session_start_utc + (ticks - _clock_session_start_ticks_ms) / 1000
	return mini(wall, expected) if absi(wall - expected) <= CLOCK_JUMP_SLACK_SEC else 0


func settle_daily(day: int, id: String, streak: int, coins: int, reward: int) -> bool:
	var now := daily_utc()
	var previous := daily_receipt()
	if not grants_allowed() or reward <= 0 or coins < 0 or reward > 999999 - coins or coins != get_guarded_int(WALLET_BALANCE_KEY):
		return false
	if now <= 0 or day != floori(float(now) / 86400.0) or (not previous.is_empty() and day <= floori(float(previous.utc) / 86400.0)):
		return false
	var daily_manager: Node = get_node_or_null("/root/DailyChallengeManager")
	if daily_manager == null or daily_manager.call(&"matches_pending_claim", day, id, streak, reward) != true or not check_clock(now):
		return false
	var record := {"utc": now, "id": id, "streak": streak}
	return _commit_profile({DAILY_RECEIPT: record, "streak_days": streak, "coins": coins + reward}, {}) == OK


func ng_snapshot() -> Dictionary:
	return _cached_save.get(NG_RECEIPT, {}).duplicate(true)


func verified_campaign(run: String) -> bool:
	return _is_hex_id(run, 16) and _cached_save.get(CAMPAIGN_KEY, {}).has(run)


func bank_ng(run: String) -> bool:
	if not grants_allowed() or campaign_ending().is_empty() or run != _bound_run or not verified_campaign(run):
		return false
	var state := ng_snapshot()
	var runs: Array = state.get("runs", [])
	if runs.has(run) or runs.size() >= 3:
		return false
	runs.append(run)
	return _commit_profile({NG_RECEIPT: {"runs": runs, "mods": state.get("mods", [])}}, {}) == OK


func select_ng_modifier(id: String) -> bool:
	var state := ng_snapshot()
	var runs: Array = state.get("runs", [])
	var mods: Array = state.get("mods", [])
	var ng := get_node_or_null("/root/NewGamePlus")
	if not grants_allowed() or ng == null or mods.size() >= runs.size() or mods.has(id) or ng.call(&"can_select", id) != true:
		return false
	mods.append(id)
	return _commit_profile({NG_RECEIPT: {"runs": runs, "mods": mods}}, {}) == OK


func import_ng_once(runs: Array, mods: Array) -> bool:
	if _cached_save.has(NG_RECEIPT) or runs.is_empty() or runs.size() > 3:
		return false
	for run: String in runs:
		if not verified_campaign(run):
			return false
	return _commit_profile({NG_RECEIPT: {"runs": runs, "mods": mods}}, {}) == OK


func reset_ng_progress() -> bool:
	return _commit_profile({NG_RECEIPT: {"runs": [], "mods": []}}, {}) == OK


func _throw_wall_ms() -> int:
	return _throw_wall_base_ms + (Time.get_ticks_msec() - _throw_tick_base_ms)


# Each slot supplies its own run ID. Never hydrate a victory receipt from the
# ordinary Continue payload; it may be a legitimate older manual checkpoint.
func _bind_play_receipts() -> bool:
	# This vault boots before the save singleton and the shop catalog's resources.
	var saves := get_node_or_null("/root/SaveSystem")
	if saves == null:
		return false
	var run := String(saves.call(&"get_run_id"))
	if not _is_hex_id(run, 16) or save_rejected:
		return false
	if _bound_run == run:
		return true
	if not _ledger_matches_disk():
		return false
	_bound_run = run
	var wins: Dictionary = _cached_save.get(CAMPAIGN_KEY, {})
	set_guarded_int(&"runtime_campaign_ending", int(wins.get(run, 0)))
	var due: Dictionary = _cached_save.get(THROW_KEY, {}).get(run, {})
	for item: StringName in THROW_IDS:
		var remaining := clampi(int(due.get(String(item), 0)) - _throw_wall_ms(), 0, THROW_MS)
		set_guarded_float(StringName("runtime_throw_" + String(item)), float(Time.get_ticks_msec() + remaining))
	return true


func campaign_ending() -> StringName:
	if not _bind_play_receipts():
		return &""
	var index := get_guarded_int(&"runtime_campaign_ending")
	return WIN_IDS[index] if index > 0 and index < WIN_IDS.size() else &""


func record_architect_defeat(ending: StringName) -> bool:
	var index := WIN_IDS.find(ending)
	var director := get_node_or_null("/root/FinaleDirector")
	if index <= 0 or director == null or director.call(&"has_verified_defeat") != true or not _bind_play_receipts():
		return false
	if not campaign_ending().is_empty():
		return false
	var wins: Dictionary = _cached_save.get(CAMPAIGN_KEY, {}).duplicate()
	if wins.size() >= MAX_CAMPAIGNS or wins.has(_bound_run):
		return false
	wins[_bound_run] = index
	if _commit_profile({CAMPAIGN_KEY: wins}, {}) != OK:
		return false
	set_guarded_int(&"runtime_campaign_ending", index)
	return true


func throw_ready(item: StringName) -> bool:
	if item not in THROW_IDS or not _bind_play_receipts():
		return false
	return Time.get_ticks_msec() >= get_guarded_float(StringName("runtime_throw_" + String(item)))


func begin_throw_cooldown(item: StringName) -> bool:
	if not throw_ready(item):
		return false
	var now := _throw_wall_ms()
	var retained: Dictionary = {}
	var previous: Dictionary = _cached_save.get(THROW_KEY, {})
	for run: String in previous:
		var recent: Dictionary = {}
		for id: String in previous[run]:
			var due: int = previous[run][id]
			if due > now:
				recent[id] = due
		if not recent.is_empty():
			retained[run] = recent
	var deadlines: Dictionary = retained.get(_bound_run, {})
	deadlines[String(item)] = now + THROW_MS
	retained[_bound_run] = deadlines
	if _commit_profile({THROW_KEY: retained}, {}) != OK:
		return false
	set_guarded_float(StringName("runtime_throw_" + String(item)), float(Time.get_ticks_msec() + THROW_MS))
	return true


func settings_snapshot() -> Dictionary:
	var settings: Variant = _cached_save.get("settings", {})
	return settings.duplicate(true) if settings is Dictionary else {}


## Reauthenticate the stored ledger without restoring an older snapshot of live guards.
func bonus_integrity_ok() -> bool:
	return integrity_ok and not save_rejected and _ledger_matches_disk()


func _ledger_matches_disk() -> bool:
	var verified := _read_save()
	if save_rejected:
		return false
	for key: String in [RUN_ECONOMIES, ACTIVE_ECONOMY, DAILY_RECEIPT, NG_RECEIPT, IMPORT_RECEIPT]:
		if verified.get(key, {}) != _cached_save.get(key, {}):
			_reject_save()
			return false
	if verified.get("bonus_ledger", {}) != _cached_save.get("bonus_ledger", {}) \
		or verified.get(CAMPAIGN_KEY, {}) != _cached_save.get(CAMPAIGN_KEY, {}) \
		or verified.get(THROW_KEY, {}) != _cached_save.get(THROW_KEY, {}) \
		or verified.get("wallet_paid", []) != _cached_save.get("wallet_paid", []) \
		or verified.get(IAP_RETIRED_KEY, []) != _cached_save.get(IAP_RETIRED_KEY, []) \
		or verified.get("settings", {}) != _cached_save.get("settings", {}) \
		or verified.get(IAP_TOKENS_KEY, []) != _cached_save.get(IAP_TOKENS_KEY, []) \
		or int(verified.get(CLOCK_WATERMARK_KEY, 0)) != int(_cached_save.get(CLOCK_WATERMARK_KEY, 0)):
		_reject_save()
		return false
	return true


func save_game(data: Dictionary = {}, vitals: Dictionary = {}) -> Error:
	for key: String in [RUN_ECONOMIES, ACTIVE_ECONOMY, DAILY_RECEIPT, NG_RECEIPT, IMPORT_RECEIPT, "skill_points", "unlocked_skills"]:
		if data.has(key):
			return ERR_INVALID_DATA
	if data.has(IAP_TOKENS_KEY) or data.has(IAP_RETIRED_KEY) or data.has(CAMPAIGN_KEY) or data.has(THROW_KEY):
		return ERR_INVALID_DATA
	if data.has("wallet_paid"):
		var receipts: Variant = data["wallet_paid"]
		for key: String in committed_receipts():
			if not receipts is Array or not receipts.has(key):
				return ERR_INVALID_DATA
	var requested: Variant = data.get("coins")
	if requested is int and requested > get_guarded_int(WALLET_BALANCE_KEY, 0) and not grants_allowed():
		return ERR_UNAUTHORIZED
	return _commit_profile(data, vitals)


## One-time payments the profile has already made. A later commit may add to them, never drop one.
func committed_receipts() -> Array[String]:
	var out: Array[String] = []
	out.assign(_cached_save.get("wallet_paid", []))
	return out


# Commit the fixed-price debit and ownership together. Free grants are the existing
# blueprint path and never flow through the public paid purchase API.
func _save_catalog_upgrade(id: StringName, charge: int, from_blueprint: bool) -> Error:
	var shop := get_node_or_null("/root/ShopService")
	var upgrades := get_node_or_null("/root/UpgradeSystem")
	if not grants_allowed() or shop == null or upgrades == null:
		return ERR_UNAUTHORIZED
	var quote: int = int(shop.call(&"upgrade_price", id))
	var bit: int = int(upgrades.call(&"upgrade_bit", id))
	if bit <= 0:
		return ERR_INVALID_DATA
	if quote <= 0 or (from_blueprint and charge != 0) or (not from_blueprint and charge != quote):
		return ERR_INVALID_DATA
	var owned := get_guarded_int(UPGRADE_MASK_KEY)
	var balance := get_guarded_int(WALLET_BALANCE_KEY)
	if owned & bit or balance < charge:
		return ERR_UNAVAILABLE
	return _commit_profile({"coins": balance - charge}, {}, owned | bit)


func confirmed_wallet_balance() -> int:
	var data := _read_save()
	if last_load_error != OK or save_rejected:
		return -1
	return int(data.coins)


func _commit_profile(data: Dictionary, vitals: Dictionary, upgrade_mask: int = -1, paid_level: int = -1) -> Error:
	if save_rejected or ((has_checkpoint(SAVE) or FileAccess.file_exists(SAVE)) and not _ledger_matches_disk()):
		return ERR_FILE_CORRUPT
	var payload := _cached_save.duplicate(true)
	payload["coins"] = get_guarded_int(WALLET_BALANCE_KEY, get_guarded_int(&"coins"))
	payload["skill_points"] = maxi(0, get_guarded_int(&"skill_points"))
	for k: Variant in data:
		if not (k is String or k is StringName):
			return ERR_INVALID_DATA
		payload[String(k)] = data.get(k)
	var v_ints: Dictionary = {}
	for k: StringName in _dynamic_int_keys:
		v_ints[String(k)] = get_guarded_int(k)
	if upgrade_mask >= 0:
		v_ints[String(UPGRADE_MASK_KEY)] = upgrade_mask
	var v_floats: Dictionary = {}
	for k: Variant in vitals:
		var fk := StringName(String(k))
		if not _is_allowed_float_key(fk):
			return ERR_INVALID_DATA
		var rv: Variant = vitals[k]
		if not (rv is float or rv is int) or not is_finite(float(rv)):
			return ERR_INVALID_DATA
		var fv := float(rv)
		if CORE_FLOAT_KEYS.has(fk) and (fv < 0.0 or fv > 100.0):
			return ERR_INVALID_DATA
	for k: StringName in CORE_FLOAT_KEYS:
		v_floats[String(k)] = vitals.get(String(k), get_guarded_float(k))
	for k: StringName in _dynamic_float_keys:
		v_floats[String(k)] = get_guarded_float(k)
	payload["vault_ints"] = v_ints
	payload["vault_floats"] = v_floats
	var watermark: Variant = payload.get(CLOCK_WATERMARK_KEY, 0)
	if not watermark is int or watermark < 0:
		return ERR_INVALID_DATA
	var wm := maxi(_clock_watermark_utc, watermark)
	if payload.has("bonus_ledger"):
		var bl: Variant = payload.get("bonus_ledger")
		if not _valid_bonus_ledger(bl):
			return ERR_INVALID_DATA
		wm = maxi(wm, int(bl.get("max_seen_utc", 0)))
	payload[CLOCK_WATERMARK_KEY] = wm
	if not _economy_run.is_empty():
		var rows: Dictionary = payload.get(RUN_ECONOMIES, {})
		var old: Dictionary = rows.get(_economy_run, {})
		rows[_economy_run] = {"coins": payload.coins, "points": payload.skill_points,
			"ranks": payload.unlocked_skills.duplicate() if payload.unlocked_skills is Dictionary else {},
			"mask": int(v_ints.get(String(UPGRADE_MASK_KEY), 0)),
			"level": paid_level if paid_level >= 0 else int(old.get("level", 1))}
		payload[RUN_ECONOMIES] = rows
		payload[ACTIVE_ECONOMY] = _economy_run
	if not _valid_save(payload):
		return ERR_INVALID_DATA
	var plain := var_to_bytes(payload)
	if plain.is_empty() or plain.size() > LIMIT:
		return ERR_INVALID_DATA
	var error := OK if write_checkpoint(SAVE, plain) else ERR_FILE_CANT_WRITE
	if error == OK:
		_cached_save = payload.duplicate(true)
		_clock_watermark_utc = wm
		if upgrade_mask >= 0:
			set_guarded_int(UPGRADE_MASK_KEY, upgrade_mask)
		if payload.has(IAP_TOKENS_KEY) and _valid_iap_tokens(payload[IAP_TOKENS_KEY]):
			_sync_iap_token_cache(payload[IAP_TOKENS_KEY])
		if data.has("coins"):
			set_guarded_int(WALLET_BALANCE_KEY, int(payload.coins))
		for k: StringName in CORE_INT_KEYS:
			if data.has(k):
				set_guarded_int(k, int(payload[k]))
		for k: StringName in CORE_FLOAT_KEYS:
			if vitals.has(k):
				set_guarded_float(k, float(v_floats[k]))
	return error


func _sync_iap_token_cache(raw: Variant) -> void:
	_iap_tokens.clear()
	if not raw is Array:
		return
	for item: Variant in (raw as Array):
		if _is_hex_id(item, 64) and not _iap_tokens.has(String(item)):
			_iap_tokens.append(String(item))
	if _iap_tokens.size() > MAX_IAP_TOKEN_HISTORY:
		_iap_tokens = _iap_tokens.slice(_iap_tokens.size() - MAX_IAP_TOKEN_HISTORY)


func has_claimed_iap_token(token_hash: String) -> bool:
	if not _is_hex_id(token_hash, 64):
		return false
	if _iap_tokens.has(token_hash):
		return true
	var cached: Variant = _cached_save.get(IAP_TOKENS_KEY, [])
	var retired: Variant = _cached_save.get(IAP_RETIRED_KEY, [])
	return (cached is Array and cached.has(token_hash)) or (retired is Array and retired.has(token_hash))


func claimed_iap_tokens() -> Array[String]:
	return _iap_tokens.duplicate()


func purchase_marker() -> String:
	# Keep a run snapshot from overwriting a later, already acknowledged order
	# when Android stopped before the next Continue save. Never store the token.
	var recent: Array = _cached_save.get(IAP_TOKENS_KEY, [])
	if recent.is_empty():
		return ""
	return String(recent.back()).sha256_text()


func can_record_purchase() -> bool:
	var recent: Array = _cached_save.get(IAP_TOKENS_KEY, [])
	var retired: Array = _cached_save.get(IAP_RETIRED_KEY, [])
	return recent.size() < MAX_IAP_TOKEN_HISTORY or retired.size() < MAX_IAP_RETIRED


func claim_iap_token(token_hash: String, data: Dictionary = {}, sku: String = "", token: String = "") -> Error:
	if not _is_hex_id(token_hash, 64):
		return ERR_INVALID_DATA
	if not OS.is_debug_build():
		if OS.get_name() != "Android" or token.is_empty() or token.sha256_text() != token_hash \
				or not Engine.has_singleton("PlayStoreBilling"):
			return ERR_UNAUTHORIZED
		var native := Engine.get_singleton("PlayStoreBilling")
		if not is_instance_valid(native) or not native.has_method("matchesPurchase") \
				or native.call("matchesPurchase", sku, token) != true:
			return ERR_UNAUTHORIZED
	if not grants_allowed() or not _ledger_matches_disk():
		return ERR_UNAVAILABLE
	if has_claimed_iap_token(token_hash):
		return ERR_ALREADY_EXISTS
	var next_tokens: Array[String] = []
	next_tokens.assign(_cached_save.get(IAP_TOKENS_KEY, _iap_tokens))
	var retired: Array = _cached_save.get(IAP_RETIRED_KEY, []).duplicate()
	if next_tokens.size() >= MAX_IAP_TOKEN_HISTORY:
		if retired.size() >= MAX_IAP_RETIRED:
			return ERR_OUT_OF_MEMORY
		retired.append(next_tokens.pop_front())
	next_tokens.append(token_hash)
	var merged := data.duplicate(true)
	merged[IAP_TOKENS_KEY] = next_tokens
	merged[IAP_RETIRED_KEY] = retired
	return _commit_profile(merged, {})


func clock_watermark_utc() -> int:
	var bl: Variant = _cached_save.get("bonus_ledger", {})
	var bl_max: int = int((bl as Dictionary).get("max_seen_utc", 0)) if bl is Dictionary else 0
	return maxi(_clock_watermark_utc, bl_max)


func check_clock(wall_utc: int, ticks_ms: int = -1, observed_utc: int = -1) -> bool:
	var now_ticks: int = elapsed_msec() if ticks_ms < 0 else ticks_ms
	var wm := clock_watermark_utc()
	if wall_utc <= 0 or wall_utc > MAX_WALL_CLOCK_UTC or now_ticks < _clock_last_ticks_ms:
		_warn(&"clock_tamper")
		return false
	if wm > 0 and wall_utc < wm:
		_warn(&"clock_tamper")
		return false
	if _clock_session_start_utc > 0 and _clock_session_start_ticks_ms >= 0:
		var elapsed_sec: int = maxi(0, (now_ticks - _clock_session_start_ticks_ms) / 1000)
		var expected_utc: int = _clock_session_start_utc + elapsed_sec
		var observed := wall_utc if observed_utc < 0 else observed_utc
		if observed > MAX_WALL_CLOCK_UTC or absi(observed - expected_utc) > CLOCK_JUMP_SLACK_SEC:
			_warn(&"clock_tamper")
			return false
	_clock_last_ticks_ms = now_ticks
	_clock_watermark_utc = maxi(_clock_watermark_utc, wall_utc)
	return true


func advance_clock_watermark(wall_utc: int) -> void:
	if wall_utc > _clock_watermark_utc and wall_utc <= MAX_WALL_CLOCK_UTC:
		_clock_watermark_utc = wall_utc


func _reject_save() -> Dictionary:
	last_load_error = ERR_FILE_CORRUPT
	save_rejected = true
	_warn(&"save")
	return default_save()


func _decode_profile(plain: PackedByteArray, legacy: bool = false) -> Dictionary:
	# The payload is decoded only after authenticating the enclosing record.
	if plain.size() < 8 or plain.decode_u32(0) != TYPE_DICTIONARY:
		return {}
	var decoded: Variant = bytes_to_var(plain)
	if not decoded is Dictionary:
		return {}
	# Profiles written before the schema field are migrated only after MAC verification.
	if not decoded.has("schema"):
		if not legacy:
			return {}
		decoded["schema"] = PROFILE_SCHEMA
		# Older writers may have serialized runtime mirrors. Rebuild transient
		# values at boot; the authenticated primary fields remain authoritative.
		for field: String in ["vault_ints", "vault_floats"]:
			var slots: Variant = decoded.get(field)
			if slots is Dictionary:
				for key: Variant in slots.keys():
					if key is String and (key.begins_with("runtime_") or (field == "vault_ints" and CORE_INT_KEYS.has(StringName(key)))):
						slots.erase(key)
	return decoded if _valid_save(decoded) else {}


func _read_save() -> Dictionary:
	last_load_error = OK
	if has_checkpoint(SAVE):
		# Only the current profile can establish which receipts were already paid.
		var format := {}
		var checkpoint_plain := _checkpoint_bytes(SAVE, 0, format)
		var current := _decode_profile(checkpoint_plain, bool(format.get("legacy", false)))
		return _reject_save() if current.is_empty() else current
	if not FileAccess.file_exists(SAVE):
		if FileAccess.file_exists(SAVE + ".bak") or FileAccess.file_exists(SAVE + ".mirror"):
			return _reject_save()
		last_load_error = ERR_FILE_NOT_FOUND
		return default_save()
	var raw := _read(SAVE, HEADER + LIMIT + 16 + TAG)
	var count := raw.size() - HEADER - TAG
	if count < 16 or count % 16 != 0 or raw.slice(0, 4) != "LSV1".to_ascii_buffer():
		return _reject_save()
	var master := _master(false)
	if master.size() != 32:
		return _reject_save()
	var salt := raw.slice(4, 20)
	var end := raw.size() - TAG
	var expected := _mac(_subkey(master, salt, "LSV1/sign"), raw.slice(0, end))
	if not _crypto.constant_time_compare(expected, raw.slice(end)):
		return _reject_save()
	var plain := _aes(
		raw.slice(HEADER, end),
		_subkey(master, salt, "LSV1/encrypt"),
		raw.slice(20, HEADER),
		AESContext.MODE_CBC_DECRYPT
	)
	if plain.size() != count:
		return _reject_save()
	var padding := int(plain[-1])
	if padding < 1 or padding > 16 or count <= padding or count - padding > LIMIT:
		return _reject_save()
	for index: int in range(count - padding, count):
		if plain[index] != padding:
			return _reject_save()
	plain.resize(count - padding)
	var decoded := _decode_profile(plain, true)
	return _reject_save() if decoded.is_empty() else decoded


func load_game() -> Dictionary:
	var loaded := _read_save()
	if save_rejected:
		return default_save()
	if last_load_error != OK:
		if _cached_save.has(RUN_ECONOMIES) or _cached_save.has(DAILY_RECEIPT) or _cached_save.has(NG_RECEIPT) or _cached_save.has(CAMPAIGN_KEY) or _cached_save.has(THROW_KEY) or _cached_save.has("bonus_ledger") or _cached_save.has(IAP_TOKENS_KEY) or _cached_save.has(IAP_RETIRED_KEY):
			return _reject_save()
		_cached_save = loaded.duplicate(true)
		return loaded
	set_guarded_int(&"coins", int(loaded.get("coins", 0)))
	set_guarded_int(WALLET_BALANCE_KEY, int(loaded.get("coins", 0)))
	set_guarded_int(&"skill_points", int(loaded.get("skill_points", 0)))
	var v_ints: Variant = loaded.get("vault_ints", {})
	if typeof(v_ints) == TYPE_DICTIONARY:
		for k: Variant in v_ints:
			var key_sn := StringName(String(k))
			if _is_allowed_int_key(key_sn) and typeof(v_ints[k]) == TYPE_INT:
				set_guarded_int(key_sn, int(v_ints[k]))
	var v_floats: Variant = loaded.get("vault_floats", {})
	if typeof(v_floats) == TYPE_DICTIONARY:
		for k: Variant in v_floats:
			var key_sn := StringName(String(k))
			if _is_allowed_float_key(key_sn) and (typeof(v_floats[k]) == TYPE_FLOAT or typeof(v_floats[k]) == TYPE_INT):
				set_guarded_float(key_sn, float(v_floats[k]))
	_cached_save = loaded.duplicate(true)
	_economy_run = String(loaded.get(ACTIVE_ECONOMY, ""))
	if loaded.has(IAP_TOKENS_KEY):
		_sync_iap_token_cache(loaded[IAP_TOKENS_KEY])
	else:
		var legacy_billing: Variant = (loaded.get("settings", {}) as Dictionary).get("billing", {})
		if legacy_billing is Dictionary:
			_sync_iap_token_cache((legacy_billing as Dictionary).get("claimed_iap_tokens", []))
		else:
			_iap_tokens.clear()
	var bl_loaded: Variant = loaded.get("bonus_ledger", {})
	var bl_utc: int = int((bl_loaded as Dictionary).get("max_seen_utc", 0)) if bl_loaded is Dictionary else 0
	_clock_watermark_utc = maxi(int(loaded.get(CLOCK_WATERMARK_KEY, 0)), bl_utc)
	return loaded


func set_guarded_int(key: StringName, val: int) -> void:
	if not _is_allowed_int_key(key):
		push_error("Invalid guarded integer key: %s" % key)
		return
	if not CORE_INT_KEYS.has(key) and not String(key).begins_with("runtime_"):
		_dynamic_int_keys[key] = true
	var safe_val: int = clampi(val, 0, 999999)
	if key == &"skill_points":
		safe_val = clampi(val, 0, MAX_SKILL_POINTS)
	elif key == UPGRADE_MASK_KEY:
		safe_val = clampi(val, 0, MAX_UPGRADE_MASK)
	var bits := PackedByteArray()
	bits.resize(8)
	bits.encode_s64(0, safe_val)
	_store_guard(key, bits)


func get_guarded_int(key: StringName, default_val: int = 0) -> int:
	if not _is_allowed_int_key(key):
		push_error("Invalid guarded integer key: %s" % key)
		return default_val
	if not _guard_revision.has(key) and not _primary.has(key) and not _shadow.has(key):
		return default_val
	var bits := _load_guard(key)
	return bits.decode_s64(0) if bits.size() == 8 else default_val


func set_guarded_float(key: StringName, val: float) -> void:
	if not _is_allowed_float_key(key) or not is_finite(val):
		push_error("Invalid guarded float: %s" % key)
		return
	if not CORE_FLOAT_KEYS.has(key) and not String(key).begins_with("runtime_"):
		_dynamic_float_keys[key] = true
	var safe_val: float = val
	if key == &"battery" or key == &"warmth" or key == &"health":
		safe_val = clampf(val, 0.0, 100.0)
	var bits := PackedByteArray()
	bits.resize(8)
	bits.encode_double(0, safe_val)
	_store_guard(key, bits)


func get_guarded_float(key: StringName, default_val: float = 0.0) -> float:
	if not _is_allowed_float_key(key):
		push_error("Invalid guarded float key: %s" % key)
		return default_val
	if not _guard_revision.has(key) and not _primary.has(key) and not _shadow.has(key):
		return default_val
	var bits := _load_guard(key)
	return bits.decode_double(0) if bits.size() == 8 else default_val


func _mask(slot: PackedByteArray, nonce: PackedByteArray, bits: PackedByteArray) -> PackedByteArray:
	var pad := _mac(_session, "mask".to_ascii_buffer() + slot + nonce)
	var masked := bits.duplicate()
	for index: int in range(8):
		masked[index] ^= pad[index]
	return masked


func _seal(slot: PackedByteArray, bits: PackedByteArray) -> PackedByteArray:
	var nonce := _crypto.generate_random_bytes(16)
	if nonce.size() != 16:
		return PackedByteArray()
	var payload := nonce + _mask(slot, nonce, bits)
	return payload + _mac(_session, "tag".to_ascii_buffer() + slot + payload)


func _open_guard(slot: PackedByteArray, record: PackedByteArray) -> PackedByteArray:
	if record.size() != 56:
		return PackedByteArray()
	var expected := _mac(_session, "tag".to_ascii_buffer() + slot + record.slice(0, 24))
	if not _crypto.constant_time_compare(expected, record.slice(24)):
		return PackedByteArray()
	return _mask(slot, record.slice(0, 16), record.slice(16, 24))


func _store_guard(key: StringName, bits: PackedByteArray) -> void:
	if _session.size() != 32:
		return
	if _guard_revision.has(key) or _primary.has(key) or _shadow.has(key):
		if _load_guard(key) == bits:
			return
	_write_guard(key, bits)

func _write_guard(key: StringName, bits: PackedByteArray) -> void:
	var revision := int(_guard_revision.get(key, 0)) + 1
	var slot := "%s/%d" % [key, revision]
	var primary := _seal((slot + "/primary").to_utf8_buffer(), bits)
	var shadow := _seal((slot + "/shadow").to_utf8_buffer(), bits)
	if primary.size() != 56 or shadow.size() != 56:
		push_error("SecurityVault could not update the guard.")
		return
	_guard_revision[key] = revision
	_primary[key] = primary
	_shadow[key] = shadow


func _load_guard(key: StringName) -> PackedByteArray:
	if _session.size() != 32:
		return PackedByteArray()
	var slot := "%s/%d" % [key, _guard_revision.get(key, 0)]
	var primary := _open_guard(
		(slot + "/primary").to_utf8_buffer(),
		_primary.get(key, PackedByteArray())
	)
	var shadow := _open_guard(
		(slot + "/shadow").to_utf8_buffer(),
		_shadow.get(key, PackedByteArray())
	)
	if primary.size() == 8 and primary == shadow:
		return primary
	var recovered := shadow if shadow.size() == 8 else primary
	if recovered.is_empty():
		recovered.resize(8)
		if key in GUARDED_ECONOMY:
			var disk := _read_save()
			var mask: int = disk.get("vault_ints", {}).get(String(UPGRADE_MASK_KEY), 0)
			if key == WALLET_BALANCE_KEY or key == &"coins":
				recovered.encode_s64(0, disk.get("coins", 0))
			elif key == &"skill_points":
				recovered.encode_s64(0, clampi(disk.get("skill_points", 0), 0, 9999))
			elif key == UPGRADE_MASK_KEY:
				recovered.encode_s64(0, mask)
			elif key in CORE_FLOAT_KEYS:
				recovered.encode_double(0, float(disk.get("vault_floats", {}).get(String(key), 0.0)))
			elif key == &"runtime_patron_owned" or key == &"runtime_ad_free_owned":
				var billing: Variant = disk.get("settings", {}).get("billing", {})
				var rights: Variant = billing.get("entitlements", []) if billing is Dictionary else []
				var right := "patron_badge" if key == &"runtime_patron_owned" else "remove_ad_prompts"
				recovered.encode_s64(0, int(rights is Array and rights.has(right)))
	_write_guard(key, recovered)
	report_ram_tamper(key)
	return recovered


func verify_integrity() -> bool:
	var failures := _Scan.mismatches()
	integrity_ok = failures.is_empty()
	if not integrity_ok:
		_warn(StringName(failures[0]))
	return integrity_ok


# The installation keeps an authenticated high-water mark outside each rotating save.
# Only its current digest may occupy the live slot. Older digests belong to backups.
const CHECKPOINT_MAGIC := "TLS2" # SaveSystem/checkpoint compatibility
const PROFILE_MAGIC := "TLS3"
const MAX_RECORD := LIMIT + 28 + 16 + TAG
const CHECKPOINT_DEPTH := 3

func _checkpoint_path_ok(path: String) -> bool:
	var filename := path.trim_prefix("user://")
	return filename != path and not filename.is_empty() and filename != "." and not filename.contains("/") \
		and not filename.contains(":") and not filename.contains("..") and not filename.contains("\\")

func _anchor_path(path: String) -> String:
	return KEY_DIR + "/" + path.sha256_text()

func has_checkpoint(path: String) -> bool:
	return _checkpoint_path_ok(path) and FileAccess.file_exists(_anchor_path(path))

func _anchor(path: String, master: PackedByteArray) -> Dictionary:
	var raw := _read(_anchor_path(path), 4096)
	if raw.size() <= TAG:
		return {}
	var data := raw.slice(TAG)
	if not _crypto.constant_time_compare(raw.slice(0, TAG), _mac(_subkey(master, path.to_utf8_buffer(), "counter"), data)):
		return {}
	var state: Variant = bytes_to_var(data)
	if not state is Dictionary or not state.get("count") is int or not state.get("heads") is Array:
		return {}
	if state.count <= 0 or state.count >= 9223372036854775807 or state.heads.is_empty() or state.heads.size() > CHECKPOINT_DEPTH + 1:
		return {}
	for digest: Variant in state.heads:
		if not digest is String or digest.length() != 64 or not digest.is_valid_hex_number(false):
			return {}
	return state

func _commit_anchor(path: String, master: PackedByteArray, state: Dictionary) -> bool:
	var record := var_to_bytes(state)
	var anchor_file := _anchor_path(path)
	var tag := _mac(_subkey(master, path.to_utf8_buffer(), "counter"), record)
	if _write(anchor_file + ".tmp", tag + record) != OK:
		return false
	return DirAccess.rename_absolute(_abs(anchor_file + ".tmp"), _abs(anchor_file)) == OK


# Keep a recovered generation ineligible even if its intact primary is
# subsequently copied back. Do not rotate away any remaining backups.
func mark_recovered(path: String) -> void:
	if not has_checkpoint(path):
		return
	var master := _master(false)
	if master.size() != 32:
		return
	var state := _anchor(path, master)
	if state.is_empty() or state.get("recovered", false):
		return
	state.recovered = true
	if not _commit_anchor(path, master, state):
		_record_event(&"recovery", "could not persist recovery flag")


func _sha(data: PackedByteArray) -> String:
	if data.is_empty():
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()

# AES in counter mode. A fresh random nonce and installation-derived key protect
# each checkpoint. The HMAC covers the format, monotonic counter, nonce and bytes.
func _crypt_checkpoint(data: PackedByteArray, master: PackedByteArray, nonce: PackedByteArray) -> PackedByteArray:
	var blocks := PackedByteArray()
	blocks.resize(ceili(data.size() / 16.0) * 16)
	for offset in range(0, blocks.size(), 16):
		blocks.encode_u64(offset + 8, offset / 16)
	var stream := _aes(blocks, _subkey(master, nonce, "checkpoint/encrypt"), PackedByteArray(), AESContext.MODE_ECB_ENCRYPT)
	if stream.size() != blocks.size():
		return PackedByteArray()
	var result := data.duplicate()
	for i in result.size():
		result[i] ^= stream[i]
	return result

# TLS3 is bound to the Android app-scoped device ID (when available) and
# the random installation key. Never serialize or log a device identifier.
# This local anchor cannot detect rollback of the entire private app directory.
func _profile_master(master: PackedByteArray) -> PackedByteArray:
	if _device_salt.is_empty():
		var device := OS.get_unique_id() if OS.get_name() == "Android" else ""
		_device_salt = ("TLS3/device/" + device).sha256_buffer()
	return _mac(master, _device_salt)


func _profile_cipher(data: PackedByteArray, master: PackedByteArray, iv: PackedByteArray) -> PackedByteArray:
	var padded := data.duplicate()
	var padding := 16 - data.size() % 16
	for index in padding:
		padded.append(padding)
	var key := _subkey(_profile_master(master), iv, "TLS3/encrypt")
	return _aes(padded, key, iv, AESContext.MODE_CBC_ENCRYPT)


func _decrypt_profile(cipher: PackedByteArray, master: PackedByteArray, iv: PackedByteArray) -> PackedByteArray:
	if cipher.is_empty() or cipher.size() % 16 != 0:
		return PackedByteArray()
	var key := _subkey(_profile_master(master), iv, "TLS3/encrypt")
	var plain := _aes(cipher, key, iv, AESContext.MODE_CBC_DECRYPT)
	if plain.size() != cipher.size():
		return PackedByteArray()
	var padding := int(plain[-1])
	if padding < 1 or padding > 16 or plain.size() <= padding or plain.size() - padding > LIMIT:
		return PackedByteArray()
	for i in range(plain.size() - padding, plain.size()):
		if plain[i] != padding:
			return PackedByteArray()
	plain.resize(plain.size() - padding)
	return plain


func _record_mac(path: String, master: PackedByteArray, body: PackedByteArray) -> PackedByteArray:
	if path == SAVE and body.slice(0, 4) == PROFILE_MAGIC.to_ascii_buffer():
		return _mac(_subkey(_profile_master(master), path.to_utf8_buffer(), "TLS3/sign"), body)
	return _mac(_subkey(master, path.to_utf8_buffer(), "checkpoint/sign"), body)


func _verify_checkpoint_blob(path: String, master: PackedByteArray, raw: PackedByteArray, expected_counter: int, expected_digest: String = "") -> bool:
	if raw.size() <= 28 + TAG or raw.size() > MAX_RECORD or expected_counter <= 0 or master.size() != 32:
		return false
	var magic := raw.slice(0, 4)
	if magic != CHECKPOINT_MAGIC.to_ascii_buffer() and not (path == SAVE and magic == PROFILE_MAGIC.to_ascii_buffer()):
		return false
	if raw.decode_s64(4) != expected_counter or (not expected_digest.is_empty() and _sha(raw) != expected_digest):
		return false
	var body := raw.slice(0, raw.size() - TAG)
	return _crypto.constant_time_compare(_record_mac(path, master, body), raw.slice(body.size()))


func _log_recovery(path: String, source: String) -> void:
	# Logging uses this same checkpoint machinery. Never log its own recovery.
	if path == "user://security.log":
		return
	_record_event(&"recovery", source)


# After a torn save some backup slots could not rotate. A crash between the
# anchor commit and pruning must not turn those exact leftovers into replays.
func _finish_rotation(path: String, state: Dictionary) -> void:
	var skipped: Dictionary = state.get("skipped", {})
	for rank in skipped:
		var target := path + String(CHECKPOINT_SUFFIXES[rank])
		var raw := _read(target, MAX_RECORD)
		if not raw.is_empty() and _sha(raw) == skipped[rank]:
			DirAccess.remove_absolute(_abs(target))


func _restore_latest(path: String, master: PackedByteArray, raw: PackedByteArray, state: Dictionary) -> PackedByteArray:
	var head: String = state.heads[0]
	# A kill after the anchor commit can leave the complete PREVIOUS primary
	# in place. Only a staged record named by this exact commit may supersede it.
	var staged := _read(path + ".tmp", MAX_RECORD)
	if _verify_checkpoint_blob(path, master, staged, state.count, head):
		_finish_rotation(path, state)
		DirAccess.rename_absolute(_abs(path + ".tmp"), _abs(path))
		_log_recovery(path, "crash recovery committed staging file")
		return staged
	if path != SAVE:
		return PackedByteArray()
	if raw.is_empty() and FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() != 0:
			return PackedByteArray()
		file.close()
	for suffix: String in [".bak", ".bak.tmp", ".mirror"]:
		var copy := _read(path + suffix, MAX_RECORD)
		if not _verify_checkpoint_blob(path, master, copy, state.count, head):
			continue
		# Recover only a strict prefix of the authenticated committed bytes.
		# A full stale record, a read error or an edited prefix stays rejected.
		if raw.size() >= copy.size() or raw != copy.slice(0, raw.size()):
			return PackedByteArray()
		if _write(path + ".tmp", copy) == OK:
			DirAccess.rename_absolute(_abs(path + ".tmp"), _abs(path))
		_log_recovery(path, suffix)
		return copy
	return PackedByteArray()


func _interrupted_checkpoint(path: String, raw: PackedByteArray, state: Dictionary, rank: int) -> bool:
	if raw.is_empty():
		# _read also returns empty on oversized records and failed reads.
		if not FileAccess.file_exists(path):
			return true
		var file := FileAccess.open(path, FileAccess.READ)
		return file != null and file.get_length() == 0
	var header := CHECKPOINT_MAGIC.to_ascii_buffer()
	header.resize(12)
	header.encode_s64(4, int(state.count) - rank)
	var sizes: Array = state.get("sizes", [state.get("size", 28 + TAG + 1)])
	var size: int = sizes[rank] if rank < sizes.size() else 28 + TAG + 1
	if raw.slice(0, 4) == header.slice(0, mini(raw.size(), 4)):
		return raw.size() < size and raw.slice(0, 12) == header.slice(0, mini(raw.size(), 12))
	# Legacy torn text was possible only at the primary path.
	return rank == 0 and not raw.has(0) and JSON.new().parse(raw.get_string_from_ascii()) != OK


const CHECKPOINT_SUFFIXES := ["", ".bak", ".bak2", ".bak3"]


func _checkpoint_bytes(path: String, rank: int, format: Dictionary = {}, audit_chain := false) -> PackedByteArray:
	if not _checkpoint_path_ok(path) or rank < 0 or rank > CHECKPOINT_DEPTH or (path == SAVE and rank != 0):
		return PackedByteArray()
	var master := _master(false)
	if master.size() != 32:
		return PackedByteArray()
	var state := _anchor(path, master)
	if state.is_empty() or rank >= state.heads.size():
		return PackedByteArray()
	format["recovered"] = state.get("recovered", false)
	var raw := PackedByteArray()
	var selected := -1
	var suspect := false
	var cascade := audit_chain and rank == 0 and path != SAVE
	# Check every generation, including older siblings of a valid head.
	for i in range(rank, CHECKPOINT_DEPTH + 1 if cascade else rank + 1):
		var source := path + String(CHECKPOINT_SUFFIXES[i])
		var candidate := _read(source, MAX_RECORD)
		if i == 0 and _sha(candidate) != state.heads[0]:
			var staged := _restore_latest(path, master, candidate, state)
			if not staged.is_empty():
				candidate = staged
		if i < state.heads.size() and _verify_checkpoint_blob(path, master, candidate, int(state.count) - i, state.heads[i]):
			if selected < 0:
				raw = candidate
				selected = i
		elif cascade and not _interrupted_checkpoint(source, candidate, state, i):
			# Rotation precedes the anchor commit. A verified pending write can
			# leave a duplicate of the immediately newer generation here.
			if i > 0 and i <= state.heads.size() and _sha(candidate) == state.heads[i - 1] \
					and _verify_checkpoint_blob(path, master, _read(path + ".tmp", MAX_RECORD), int(state.count) + 1):
				continue
			suspect = true
	if suspect:
		mark_recovered(path)
		format["recovered"] = true
	if selected < 0:
		return PackedByteArray()
	if selected > rank:
		_log_recovery(path, ("backup recovery " if suspect else "crash recovery ") + String(CHECKPOINT_SUFFIXES[selected]))
	format["legacy"] = raw.slice(0, 4) != PROFILE_MAGIC.to_ascii_buffer()
	var encrypted := raw.slice(28, raw.size() - TAG)
	var iv := raw.slice(12, 28)
	if raw.slice(0, 4) == PROFILE_MAGIC.to_ascii_buffer():
		return _decrypt_profile(encrypted, master, iv)
	return _crypt_checkpoint(encrypted, master, iv)


# Copy only authenticated generations. Leave each destination intact until
# its replacement has survived flush, close and a second MAC verification.
func _stage_record(path: String, target: String, master: PackedByteArray, raw: PackedByteArray, count: int, digest: String) -> bool:
	if _write(target, raw) != OK:
		return false
	return _verify_checkpoint_blob(path, master, _read(target, MAX_RECORD), count, digest)


func _rotate_verified(path: String, master: PackedByteArray, state: Dictionary, stale: Dictionary = {}) -> bool:
	for i in range(CHECKPOINT_DEPTH, 0, -1):
		var source := path if i == 1 else (path + ".bak" if i == 2 else path + ".bak%d" % (i - 1))
		var destination := path + (".bak" if i == 1 else ".bak%d" % i)
		var raw := _read(source, MAX_RECORD)
		var index: int = state.heads.find(_sha(raw))
		if index != i - 1:
			if FileAccess.file_exists(destination):
				stale[i] = _sha(_read(destination, MAX_RECORD))
			continue
		var count := int(state.count) - index
		if not _verify_checkpoint_blob(path, master, raw, count, state.heads[index]):
			continue
		if not _stage_record(path, destination + ".tmp", master, raw, count, state.heads[index]):
			return false
		if DirAccess.rename_absolute(_abs(destination + ".tmp"), _abs(destination)) != OK:
			return false
	return true


func write_checkpoint(path: String, data: PackedByteArray) -> bool:
	if not _checkpoint_path_ok(path) or data.is_empty() or data.size() > LIMIT:
		return false
	var master := _master(true)
	if master.size() != 32:
		return false
	var state := _anchor(path, master)
	if state.is_empty():
		if has_checkpoint(path):
			return false
		state = {"count": 0, "heads": []}
	if int(state.count) >= 9223372036854775806:
		return false
	var nonce := _crypto.generate_random_bytes(16)
	if nonce.size() != 16:
		return false
	var cipher := _profile_cipher(data, master, nonce) if path == SAVE else _crypt_checkpoint(data, master, nonce)
	var expected_size := data.size() + (16 - data.size() % 16 if path == SAVE else 0)
	if cipher.size() != expected_size:
		return false
	var count := int(state.count) + 1
	var body := (PROFILE_MAGIC if path == SAVE else CHECKPOINT_MAGIC).to_ascii_buffer()
	body.resize(12)
	body.encode_s64(4, count)
	body.append_array(nonce)
	body.append_array(cipher)
	body.append_array(_record_mac(path, master, body))
	# Finish a previously committed promotion before reusing either staging file.
	var heads: Array = state.heads.duplicate()
	for target_path: String in [path, path + ".bak"] if path == SAVE else [path]:
		if not heads.is_empty() and FileAccess.file_exists(target_path + ".tmp"):
			if _sha(_read(target_path + ".tmp", MAX_RECORD)) == heads[0]:
				_finish_rotation(path, state)
				if DirAccess.rename_absolute(_abs(target_path + ".tmp"), _abs(target_path)) != OK:
					return false
	var stale := {}
	var staged_digest := _sha(body)
	if not _stage_record(path, path + ".tmp", master, body, count, staged_digest):
		return false
	if path == SAVE:
		# A prior profile would roll back paid receipts. Mirror the committed head.
		if not _stage_record(path, path + ".bak.tmp", master, body, count, staged_digest):
			return false
	elif not heads.is_empty() and not _rotate_verified(path, master, state, stale):
		return false
	heads.push_front(staged_digest)
	heads.resize(mini(heads.size(), CHECKPOINT_DEPTH + 1))
	var sizes: Array = state.get("sizes", [state.get("size", 28 + TAG + 1)])
	sizes.push_front(body.size())
	sizes.resize(mini(sizes.size(), heads.size()))
	var next_state := {"count": count, "heads": heads, "size": body.size(), "sizes": sizes}
	if not stale.is_empty():
		next_state.skipped = stale
	if not _commit_anchor(path, master, next_state):
		return false
	_finish_rotation(path, next_state)
	# The anchor is the commit point. A failed promotion still leaves a verified
	# committed .tmp; callers must not repeat a charge after this point.
	DirAccess.rename_absolute(_abs(path + ".tmp"), _abs(path))
	if path == SAVE:
		DirAccess.rename_absolute(_abs(path + ".bak.tmp"), _abs(path + ".bak"))
	return true


func forget_runtime_guard(key: StringName) -> void:
	if String(key).begins_with("runtime_"):
		_guard_revision.erase(key)
		_primary.erase(key)
		_shadow.erase(key)
