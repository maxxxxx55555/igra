extends Node

const PORTABLE_FIXTURE := "user://security_suite_export.json"
const IMPORT_FIXTURE := "user://security_suite_import.save"

var failures := 0
var tamper_events: Array[StringName] = []


func _ready() -> void:
	await get_tree().process_frame
	if not isolated_profile():
		printerr("SECURITY_SUITE requires an isolated TLS_SECURITY_TEST_USER_DIR")
		get_tree().quit(2)
		return
	_test_integrity_policy()
	_test_slots()
	_test_save_schema()
	_test_portable_save()
	_test_wallet_and_shop()
	_test_shadow_guard()
	print("SECURITY_SUITE failures=", failures)
	get_tree().quit(failures)


static func isolated_profile() -> bool:
	var expected := OS.get_environment("TLS_SECURITY_TEST_USER_DIR").replace("\\", "/").simplify_path()
	var actual := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	return expected == actual and "/tls-security-qa-" in actual


func verify(condition: bool, description: String) -> void:
	if not condition:
		printerr("FAIL ", description)
		failures += 1


func _test_integrity_policy() -> void:
	verify(IntegrityGuard.has_method("allows_sensitive_actions"), "competitive actions have a local integrity gate")
	verify(not PlayIntegrityService.is_available(), "offline build reports no attestation service")
	var verdicts: Array[Dictionary] = []
	PlayIntegrityService.integrity_checked.connect(func(verdict: Dictionary) -> void: verdicts.append(verdict), CONNECT_ONE_SHOT)
	PlayIntegrityService.request_integrity_token("security-suite")
	verify(verdicts.size() == 1 and verdicts[0].get("allows_remote_actions") == false, "unavailable attestation cannot approve remote actions")
	verify(IntegrityGuard.allows_sensitive_actions(), "clean offline profile can use local rewards")


func _test_slots() -> void:
	for slot in range(4):
		CoinWallet.from_dict({"coins": 1700 + slot})
		verify(SaveSystem.save_slot(slot), "write slot %d" % slot)
	for slot in range(4):
		CoinWallet.from_dict({"coins": 0})
		verify(SaveSystem.load_slot(slot), "read slot %d" % slot)
		verify(CoinWallet.get_coins() == 1700 + slot, "slot %d restores its wallet" % slot)
	verify(not SaveSystem.load_slot.call("../slot"), "invalid slot name rejected")
	verify(SaveSystem.last_load_error == ERR_INVALID_PARAMETER, "invalid slot returns a typed error")


func _test_save_schema() -> void:
	for coins: Variant in [-1, NAN, INF, -INF, 9999999, 1.5, "20"]:
		verify(not SaveSystem._valid_checkpoint({"version": 3, "wallet": {"coins": coins}}), "invalid checkpoint coins %s" % str(coins))
	verify(not SaveSystem._valid_checkpoint({"version": 99, "wallet": {"coins": 1}}), "unknown checkpoint version")
	verify(not SaveSystem._valid_checkpoint({"version": 3, "wallet": self}), "Object values rejected")


func _test_portable_save() -> void:
	var export_path := ProjectSettings.globalize_path(PORTABLE_FIXTURE)
	var slot_path := SaveSystem._get_slot_path(0)
	verify(SaveSystem.export_save_to_file(slot_path, export_path), "write portable export to isolated profile")
	var original := FileAccess.get_file_as_string(PORTABLE_FIXTURE)
	var envelope: Variant = JSON.parse_string(original)
	verify(envelope is Dictionary, "portable export contains a signed envelope")
	if not envelope is Dictionary:
		return
	verify(SaveSystem.import_save_from_file(IMPORT_FIXTURE, export_path), "read the intact portable export")
	var original_hash := FileAccess.get_sha256(IMPORT_FIXTURE)
	SecurityVault.tamper_detected.connect(_record_tamper)
	var altered := (envelope as Dictionary).duplicate()
	altered["data_json"] = String(altered["data_json"]).replace("1700", "1701")
	verify(altered["data_json"] != envelope["data_json"], "body fixture contains the expected wallet value")
	_reject_import(JSON.stringify(altered).to_utf8_buffer(), export_path, original_hash, "edited body")
	altered = (envelope as Dictionary).duplicate()
	var mac: String = altered["hmac"]
	altered["hmac"] = ("1" if mac.begins_with("0") else "0") + mac.substr(1)
	_reject_import(JSON.stringify(altered).to_utf8_buffer(), export_path, original_hash, "edited HMAC")
	_reject_import(original.substr(0, original.length() / 2).to_utf8_buffer(), export_path, original_hash, "truncated file")
	var oversized := PackedByteArray()
	oversized.resize(4 * 1024 * 1024 + 1)
	_reject_import(oversized, export_path, original_hash, "oversized file")
	verify(not tamper_events.is_empty(), "rejected portable save emits a vault tamper signal")
	SecurityVault.tamper_detected.disconnect(_record_tamper)


func _reject_import(bytes: PackedByteArray, path: String, original_hash: String, label: String) -> void:
	var fixture := FileAccess.open(path, FileAccess.WRITE)
	verify(fixture != null, "open %s fixture" % label)
	if fixture == null:
		return
	verify(fixture.store_buffer(bytes), "write %s fixture" % label)
	fixture.close()
	verify(not SaveSystem.import_save_from_file(IMPORT_FIXTURE, path), "reject %s" % label)
	verify(SaveSystem.last_load_error == ERR_FILE_CORRUPT, "%s returns a typed corruption error" % label)
	verify(FileAccess.get_sha256(IMPORT_FIXTURE) == original_hash, "%s preserves the valid destination" % label)


func _test_wallet_and_shop() -> void:
	CoinWallet.from_dict({"coins": 25})
	verify(not CoinWallet.try_spend(-5) and CoinWallet.get_coins() == 25, "negative spend rejected")
	verify(not CoinWallet.try_spend(26) and CoinWallet.get_coins() == 25, "wallet underflow rejected")
	CoinWallet.add(9223372036854775807)
	verify(CoinWallet.get_coins() == 999999, "wallet addition saturates before overflow")
	var item := ShopItem.new()
	item.id = &"security_suite_item"
	item.kind = ShopItem.Kind.SKIN
	item.price_coins = -5
	item.discount_percent = 200
	ShopService._spend_and_grant(item)
	verify(not ShopService.is_owned(item.id) and CoinWallet.get_coins() == 999999, "invalid price and discount cannot grant an item")


func _test_shadow_guard() -> void:
	var key := &"runtime_security_suite_counter"
	SecurityVault.set_guarded_int(key, 2468)
	SecurityVault.tamper_detected.connect(_record_tamper)
	var record: PackedByteArray = SecurityVault._shadow[key].duplicate()
	record[record.size() - 1] ^= 1
	SecurityVault._shadow[key] = record
	verify(SecurityVault.get_guarded_int(key) == 2468, "intact primary restores shadow")
	verify(tamper_events.has(key), "shadow corruption emits a tamper signal")
	verify(not IntegrityGuard.allows_sensitive_actions(), "tamper blocks local competitive and rewarded actions")
	var recorded := LocalLeaderboard.get_top_runs().size()
	LocalLeaderboard.record_run(1.0, 0, 0, "security-suite")
	verify(LocalLeaderboard.get_top_runs().size() == recorded, "tainted session cannot add a leaderboard entry")
	SecurityVault.tamper_detected.disconnect(_record_tamper)


func _record_tamper(key: StringName) -> void:
	tamper_events.append(key)
