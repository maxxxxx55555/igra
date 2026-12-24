extends Node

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
		if DirAccess.dir_exists_absolute(snap) or not QaLaunchGuard.snapshot(base, snap, OS.get_process_id()):
			get_tree().quit(2)
			return
		QaLaunchGuard._owned_snapshot = snap
	await get_tree().process_frame
	_check_saves()
	_check_runtime()
	await preload("res://tests/security_anticheat_c39/combat.gd").run(self)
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
	var run := SaveSystem._new_run_id()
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
	check(not IntegrityGuard.window_is_off(10.0, 10.5) and IntegrityGuard.window_is_off(20.0, 10.0), "clock divergence")

func _check_policy() -> void:
	check(not SecurityVault.permitted_bridge(false, true, false), "release rejects mock billing and ads")
	var launch := FileAccess.get_file_as_string("res://scripts/core/qa_launch_guard.gd")
	check(launch.contains("if not OS.is_debug_build():") and launch.find("Engine.print_to_stdout = false") < launch.find('if _has_arg("--shot")'), "release exits before QA dispatch")
	check(SecurityVault.identity_mismatch({"play_installer": true, "play_signer_match": false}), "Play certificate mismatch")
	check(not SecurityVault.identity_mismatch({"play_installer": false}), "sideload is not proof of tampering")
	for action: StringName in [&"retry", &"craft", &"upgrade", &"buy"]:
		check(InputService.accept_action(self, action) and not InputService.accept_action(self, action), "debounce " + action)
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
