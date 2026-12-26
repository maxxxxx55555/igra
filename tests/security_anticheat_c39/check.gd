extends Node

const _QA_GUARD := preload("res://scripts/core/qa_launch_guard.gd")
const _SAVE := preload("res://scripts/core/save_system.gd")
const _VAULT := preload("res://scripts/autoload/SecurityVault.gd")
const _INTEGRITY := preload("res://scripts/systems/integrity_guard.gd")
const _INPUT := preload("res://scripts/core/input_service.gd")

var passed := 0
var failed := 0

func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("C39: " + label)

func _ready() -> void:
	# This scene deliberately injects RAM corruption under its own profile snapshot.
	if not OS.is_debug_build():
		get_tree().quit(2)
		return
	var base := OS.get_user_data_dir()
	var snap := base + QaLaunchGuard.SNAPSHOT_SUFFIX
	if OS.get_environment("TLS_UDG_GUARDED") != "1" and QaLaunchGuard._owned_snapshot.is_empty():
		if DirAccess.dir_exists_absolute(snap) or not _QA_GUARD.snapshot(base, snap, OS.get_process_id()):
			get_tree().quit(2)
			return
		QaLaunchGuard._owned_snapshot = snap
	await get_tree().process_frame
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_check_saves()
	_check_recovery()
	_check_cascade()
	_check_clocks()
	_check_signers()
	_check_runtime()
	await preload("res://tests/security_anticheat_c39/combat.gd").run(self)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	await preload("res://tests/security_anticheat_c39/races.gd").run(self)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_check_policy()
	_check_copy()
	print("C39 passed=%d failed=%d" % [passed, failed])
	GameManager.quit_game(0 if failed == 0 else 1)

func _put(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()

func _check_saves() -> void:
	var path := SaveSystem._get_slot_path(4)
	var run := _SAVE._new_run_id()
	var payload := {"version": 3, "slot_id": 4, "run_id": run, "wallet": {"coins": 4},
		"progress": {"ammo": 7}, "vitals": {"hp": 40, "battery": 30, "stamina": 50},
		"speedrun": {"eligible": true, "run_id": run}}
	check(SaveSystem._write_atomic(path, payload), "initial signed checkpoint")
	var first := FileAccess.get_file_as_bytes(path)
	check(SaveSystem._write_atomic(path, payload), "second checkpoint")
	var second := FileAccess.get_file_as_bytes(path)
	check(second.decode_s64(4) == first.decode_s64(4) + 1, "counter increments")
	check(FileAccess.get_file_as_bytes(path + ".bak") == first, "authenticated rotation")
	check(SaveSystem._read_validated(path, 4).speedrun.eligible, "clean signed head eligible")
	var forged := payload.duplicate(true)
	forged.vitals.hp = 100
	forged.wallet.coins = 999
	forged.progress = {"ammo": 400, "ach": ["ach_16"]}
	forged.xp = {"level": 50}
	forged.district = "power_station"
	forged.power = {"stages": {"suburbs": 2}}
	_put(path, forged)
	var recovered := SaveSystem._read_validated(path, 4)
	check(recovered.get("vitals", {}).get("hp") == 40 and recovered.wallet.coins == 4 and recovered.progress.ammo == 7, "reject forged stats")
	check(not recovered.has("power") and not recovered.has("xp") and not recovered.has("district") and not recovered.get("progress", {}).has("ach"), "reject forged world and unlocks")
	check(recovered.get("tampered", false) and not recovered.speedrun.eligible, "backup loses medal eligibility")
	check(SaveSystem._read_validated(path, 3).is_empty(), "slot mismatch")
	_put(path, {})
	check(not SaveSystem._read_validated(path, 4).get("speedrun", {}).get("eligible", true), "short primary cannot mask backup recovery")
	var altered := second.duplicate()
	altered[30] ^= 1
	SecurityVault._write(path, altered)
	check(SaveSystem._read_validated(path, 4).get("tampered", false), "ciphertext edit rejected")
	SecurityVault._write(path, first)
	check(SaveSystem._read_validated(path, 4).get("tampered", false), "authenticated old primary cannot roll back the counter")
	SecurityVault._write(path, second)
	check(not SaveSystem._read_validated(path, 4).speedrun.eligible, "copying back the old head cannot undo disqualification")
	var legacy_path := SaveSystem._get_slot_path(3)
	var body := JSON.stringify({"version": 1, "slot_id": 3, "onboard_done": true, "run": {"play_time": 81}, "wallet": {"coins": 500}})
	var legacy := {"data_json": body, "checksum": body.sha256_text()}
	_put(legacy_path, legacy)
	var migrated := SaveSystem._read_validated(legacy_path, 3)
	check(migrated.get("onboard_done", false) and migrated.get("version") == SaveSystem.SAVE_VERSION, "migrate old slot")
	check(not migrated.has("wallet") and not migrated.get("speedrun", {}).get("eligible", false), "untrusted legacy cannot mint rewards")
	check(SecurityVault.has_checkpoint(legacy_path), "legacy promotion anchored")
	check(SaveSystem._read_validated(legacy_path, 3).get("run", {}).get("play_time") == 81, "signed legacy time survives reload")
	_put(legacy_path, legacy)
	check(SaveSystem._read_validated(legacy_path, 3).is_empty(), "reject unsigned replay")

func _check_recovery() -> void:
	var path := SaveSystem._get_slot_path(2)
	var payload := {"version": 3, "slot_id": 2, "run_id": _SAVE._new_run_id(),
		"wallet": {"coins": 8}, "speedrun": {"eligible": true}}
	check(SaveSystem._write_atomic(path, payload), "create recovery baseline")
	var backup := FileAccess.get_file_as_bytes(path)
	payload.wallet.coins = 9
	check(SaveSystem._write_atomic(path, payload), "commit next generation")
	var head := FileAccess.get_file_as_bytes(path)
	SecurityVault._write(path + ".tmp", head)
	SecurityVault._write(path, backup)
	var latest := SaveSystem._read_validated(path, 2)
	check(latest.wallet.coins == 9 and latest.speedrun.eligible, "committed stage wins after interrupted rename")
	for fragment: PackedByteArray in [PackedByteArray(), head.slice(0, 10), head.slice(0, head.size() - 1),
			"not JSON".to_utf8_buffer(), "{\"data_json\":".to_utf8_buffer()]:
		check(SecurityVault._write(path, fragment) == OK, "simulate interrupted write")
		var restored := SaveSystem._read_validated(path, 2)
		check(restored.get("wallet", {}).get("coins") == 8 and restored.speedrun.eligible
			and not restored.get("tampered", false), "crash preserves medals and authenticated baseline")
	var events := preload("res://scripts/security/security_log.gd").read()
	check(not events.is_empty() and events.back().detail == "crash recovery .bak", "audit crash recovery")
	SecurityVault._write(path, head)
	check(SaveSystem._read_validated(path, 2).speedrun.eligible, "crash did not taint anchor")
	for attack in ["forged JSON", "bad tag", "rollback", "empty object"]:
		payload.wallet.coins = 8
		check(SaveSystem._write_atomic(path, payload), "fresh baseline for " + attack)
		backup = FileAccess.get_file_as_bytes(path)
		payload.wallet.coins = 9
		check(SaveSystem._write_atomic(path, payload), "fresh head for " + attack)
		head = FileAccess.get_file_as_bytes(path)
		match attack:
			"forged JSON":
				_put(path, {"data_json": "{\"coins\":999}", "hmac": "0".repeat(64)})
			"bad tag":
				var edited := head.duplicate()
				edited[-1] ^= 1
				SecurityVault._write(path, edited)
			"rollback":
				SecurityVault._write(path, backup)
			"empty object":
				_put(path, {})
		var recovered := SaveSystem._read_validated(path, 2)
		check(recovered.get("tampered", false) and not recovered.speedrun.eligible
			and recovered.wallet.coins == 8, "reject " + attack)
		SecurityVault._write(path, head)
		check(SaveSystem._read_validated(path, 2).get("tampered", false), "disqualification persists on disk")
		SecurityVault._write(path, PackedByteArray())
		check(SaveSystem._read_validated(path, 2).get("tampered", false), "later crash cannot clear a penalty")
		SecurityVault._write(path, head)
	check(SaveSystem._write_atomic(path, payload), "advance past the earlier backup")
	SecurityVault._write(path + ".bak", backup)
	SecurityVault._write(path, PackedByteArray())
	check(SaveSystem._read_validated(path, 2).get("tampered", false), "older signed backup cannot masquerade as immediate predecessor")


func _check_cascade() -> void:
	var path := SaveSystem._get_slot_path(1)
	var payload := {"version": 3, "slot_id": 1, "run_id": _SAVE._new_run_id(), "speedrun": {"eligible": true}}
	for coins in [1, 20, 300, 4000]:
		payload.wallet = {"coins": coins}
		check(SaveSystem._write_atomic(path, payload), "commit cascade generation")
	var head := FileAccess.get_file_as_bytes(path)
	var first := FileAccess.get_file_as_bytes(path + ".bak")
	var second := FileAccess.get_file_as_bytes(path + ".bak2")
	SecurityVault._write(path, head.slice(0, 3))
	SecurityVault._write(path + ".bak", first.slice(0, first.size() - 1))
	var data := SaveSystem._read_validated(path, 1)
	check(data.get("wallet", {}).get("coins") == 20 and data.speedrun.eligible, "two torn generations preserve medals")
	SecurityVault._write(path + ".bak2", second.slice(0, 29))
	data = SaveSystem._read_validated(path, 1)
	check(data.get("wallet", {}).get("coins") == 1 and data.speedrun.eligible, "third backup preserves medals")
	var oldest := FileAccess.get_file_as_bytes(path + ".bak3")
	check(SaveSystem._write_atomic(path, payload) and SaveSystem._read_validated(path, 1).speedrun.eligible, "resave after cascade stays clean")
	# Recreate the instant after committing the resave but before pruning and promotion.
	var committed := FileAccess.get_file_as_bytes(path)
	SecurityVault._write(path + ".tmp", committed)
	SecurityVault._write(path, head.slice(0, 3))
	SecurityVault._write(path + ".bak", first.slice(0, first.size() - 1))
	SecurityVault._write(path + ".bak2", second.slice(0, 29))
	SecurityVault._write(path + ".bak3", oldest)
	data = SaveSystem._read_validated(path, 1)
	check(data.get("wallet", {}).get("coins") == 4000 and data.speedrun.eligible, "interrupted cleanup preserves committed resave and medals")
	check(not FileAccess.file_exists(path + ".bak3") and SaveSystem._read_validated(path, 1).speedrun.eligible, "restart finishes stale backup cleanup")
	for coins in [10, 11, 12]:
		payload.wallet = {"coins": coins}
		check(SaveSystem._write_atomic(path, payload), "rotate after cascade")
	head = FileAccess.get_file_as_bytes(path)
	first = FileAccess.get_file_as_bytes(path + ".bak")
	var third := FileAccess.get_file_as_bytes(path + ".bak3")
	_put(path + ".bak3", {"godmode": true, "claimed_iap_tokens": ["a".repeat(64)]})
	data = SaveSystem._read_validated(path, 1)
	check(data.get("tampered", false) and not data.speedrun.eligible and data.wallet.coins == 12, "edited tail taints clean primary")
	SecurityVault._write(path + ".bak3", third)
	check(SaveSystem._read_validated(path, 1).get("tampered", false), "tail penalty survives replacement")
	check(SaveSystem._write_atomic(path, payload), "new chain for mixed corruption")
	SecurityVault._write(path, PackedByteArray())
	SecurityVault._write(path + ".bak", first)
	data = SaveSystem._read_validated(path, 1)
	check(data.get("tampered", false) and data.wallet.coins == 11 and not data.speedrun.eligible, "misranked signed backup detected under torn head")
	SecurityVault._write(path + ".bak", head)
	check(SaveSystem._read_validated(path, 1).get("tampered", false), "rollback penalty persists")
	var profile := SecurityVault.default_save()
	profile.claimed_iap_tokens = ["c".repeat(64)]
	profile.retired_iap_tokens = profile.claimed_iap_tokens.duplicate()
	check(not SecurityVault._valid_save(profile), "active and retired purchases must be disjoint")
	for key in ["godmode", "bonus_ledger", "claimed_iap_tokens", "retired_iap_tokens"]:
		var injected := payload.duplicate(true)
		injected[key] = true
		check(not SaveSystem._valid_checkpoint(injected), "reject injected " + key)


func _check_clocks() -> void:
	var active := {}
	for day in DailyChallengeManager._templates.size():
		active[DailyChallengeManager._index_for_day(day)] = true
	check(active.size() == 30 and DailyChallengeManager._templates.size() == 30, "all 30 daily challenges reachable in a fresh city")
	var start := SecurityVault._clock_session_start_utc
	var prior := DailyChallengeManager.get_today()
	SecurityVault._clock_session_start_utc -= 86400
	check(DailyChallengeManager._today_index() < 0 and DailyChallengeManager.get_today() == prior, "forward jump cannot replace today's challenge")
	SecurityVault._clock_session_start_utc = start + 86400
	check(SecurityVault.daily_utc() == 0, "backwards correction cannot roll daily time back")
	SecurityVault._clock_session_start_utc = start
	var held := AchievementManager.speedrun_to_dict()
	IntegrityGuard.tampered = false
	AchievementManager.reset_speedrun()
	AchievementManager._speedrun_elapsed_usec += 1
	check(not AchievementManager.speedrun_to_dict().eligible, "edited elapsed time rejects medals")
	AchievementManager._speedrun_elapsed_usec -= 1
	AchievementManager._speedrun_eligible = true
	check(not AchievementManager.speedrun_to_dict().eligible, "restoring the timer cannot clear rejection")
	AchievementManager.reset_speedrun()
	AchievementManager._speedrun_clock_anchor -= 1
	check(not AchievementManager.speedrun_to_dict().eligible, "edited clock anchor rejects medals")
	AchievementManager.speedrun_from_dict(held)


func _check_signers() -> void:
	var old_pin := "A1".repeat(32)
	var new_pin := "b2".repeat(32)
	var report := {"play_installer": true, "signing_sha256": ["C3".repeat(32), new_pin]}
	check(not _VAULT.identity_mismatch(report, ""), "empty pinning is disabled")
	check(not _VAULT.identity_mismatch(report, old_pin + "," + "B2: ".repeat(31) + "B2"), "second allowed signer")
	check(not _VAULT.identity_mismatch(report, "sha256:" + old_pin + "; " + new_pin), "rotated signer in manifest")
	check(_VAULT.identity_mismatch(report, old_pin), "unknown Play signers")
	check(_VAULT.identity_mismatch(report, new_pin.left(63) + ";" + old_pin), "no partial fingerprint match")
	report.play_signer_match = true
	check(not _VAULT.identity_mismatch(report, old_pin), "native signing history is authoritative")
	report.play_signer_match = false
	check(_VAULT.identity_mismatch(report, new_pin), "native mismatch is authoritative")
	report.play_installer = false
	check(not _VAULT.identity_mismatch(report, old_pin), "pinning limited to Play")


func _check_runtime() -> void:
	InventoryManager.from_dict({"slots": [{"item_id": "scrap", "count": 2}]})
	InventoryManager.slots[0].count = 99
	check(not InventoryManager.remove(&"scrap", 3), "edited scrap rejected before spend")
	check(InventoryManager.count_of(&"scrap") == 2, "scrap restored")
	check(InventoryManager.exchange({&"scrap": 1}, {}), "legitimate verified exchange")
	InventoryManager.slots[0].count = 99
	check(InventoryManager.to_dict().slots[0].count == 1, "scrap restored before save")
	IntegrityGuard.tampered = false
	IntegrityGuard._notification(NOTIFICATION_APPLICATION_PAUSED)
	IntegrityGuard._process(20.0)
	IntegrityGuard._notification(NOTIFICATION_APPLICATION_RESUMED)
	IntegrityGuard._process(20.0)
	check(not IntegrityGuard.tampered, "background interval exempt")
	check(not _INTEGRITY.window_is_off(10.0, 10.5) and _INTEGRITY.window_is_off(20.0, 10.0), "clock divergence")

func _check_policy() -> void:
	check(not _VAULT.permitted_bridge(false, true, false), "release rejects mock billing and ads")
	var launch := FileAccess.get_file_as_string("res://scripts/core/qa_launch_guard.gd")
	check(launch.contains("if not OS.is_debug_build():") and launch.find("Engine.print_to_stdout = false") < launch.find('if _has_arg("--shot")'), "release exits before QA dispatch")
	check(_VAULT.identity_mismatch({"play_installer": true, "play_signer_match": false}), "Play certificate mismatch")
	check(not _VAULT.identity_mismatch({"play_installer": false}), "sideload is not proof of tampering")
	for action: StringName in [&"retry", &"craft", &"upgrade", &"buy"]:
		check(_INPUT.accept_action(self, action) and not _INPUT.accept_action(self, action), "debounce " + action)
	var old_balance := CoinWallet.get_coins()
	MapBonuses._ad_token = "a".repeat(32)
	MapBonuses._on_ad_completed(MapBonuses._ad_token, true)
	check(not MapBonuses._ad_earned and CoinWallet.get_coins() == old_balance, "signal alone cannot grant coins")
	var a := "1".repeat(32)
	var b := "2".repeat(32)
	var ledger := {"version": 2, "run_id": SaveSystem.get_run_id(), "max_seen_utc": 10,
		"last_supply_utc": 10, "ad_claim_times": [], "last_claim_id": b, "boot_count": -1,
		"boot_elapsed_ms": 0, "receipts": [a, b]}
	check(SecurityVault._valid_bonus_ledger(ledger), "two distinct nonces accepted")
	ledger.receipts.append(b)
	check(not SecurityVault._valid_bonus_ledger(ledger), "duplicate nonce rejected")
	ledger.receipts.pop_back()
	check(not MapBonuses._commit(ledger, 11, 1, a), "non-head reward replay rejected")


func _check_copy() -> void:
	var original := LocalizationManager.current_lang
	var messages := preload("res://scripts/ui/phone_strings.gd").MESSAGES
	for locale in ["en", "ru"]:
		LocalizationManager.set_language(locale, false)
		var unresolved := []
		for key: String in messages:
			var value := LocalizationManager.t(key)
			if value == key or value.is_empty() or value.contains("KEY_") or value.contains("TODO"):
				unresolved.append(key)
		check(unresolved.is_empty(), "%s missing or developer copy %s" % [locale, unresolved])
		check(LocalizationManager.t("TIP_2").length() <= 48 and LocalizationManager.t("DEATH_TITLE").length() <= 16, "%s compact prompts" % locale)
	LocalizationManager.set_language(original, false)
