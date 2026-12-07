extends Node

const SecuritySuite := preload("res://tests/security_suite/run_security_tests.gd")

class TestBridge:
	extends RefCounted

	var online := true
	var receipt := ""
	var earned := ""

	func isOnline() -> bool:
		return online

	func elapsedMillis() -> int:
		return Time.get_ticks_msec()

	func privacyOptionsRequired() -> bool:
		return false

	func requestReward(token: String, _unit: String, _test_mode: bool) -> void:
		receipt = token

	func takeEarnedReward(token: String) -> bool:
		if earned != token:
			return false
		earned = ""
		return true

	func cancelUnshown(_token: String) -> void:
		pass


var failures := 0

func verify(condition: bool, description: String) -> void:
	if not condition:
		printerr("FAIL ", description)
		failures += 1


func _ready() -> void:
	await get_tree().process_frame
	if not SecuritySuite.isolated_profile():
		printerr("MAP_BONUS_RUNTIME requires an isolated TLS_SECURITY_TEST_USER_DIR")
		get_tree().quit(2)
		return
	_test_config()
	_test_clock()
	GameManager.current_state = GameManager.GameState.PLAYING
	UIManager._open_blocking.clear()
	for modal in get_tree().get_nodes_in_group(&"modal_screens"):
		modal.remove_from_group(&"modal_screens")

	var map := Wave2ProgressionMap.new()
	add_child(map)
	map.open_full_map()
	verify(map.is_full_map_open(), "opens actual map")
	verify(not map._ad_button.visible, "ad button hidden without Android bridge")
	verify(not map._supply_button.disabled, "first supply can be claimed offline")
	CoinWallet.add(1000)
	var ledger_before_failure := SecurityVault.bonus_ledger()
	var blocked_stage := ProjectSettings.globalize_path(SaveSystem.BONUS_STAGE)
	verify(DirAccess.make_dir_absolute(blocked_stage) == OK, "simulate unavailable save destination")
	verify(not MapBonuses.claim_supply(), "unwritable receipt stage cannot grant a supply drop")
	verify(CoinWallet.get_coins() == 1000 and SecurityVault.bonus_ledger() == ledger_before_failure, "failed commit keeps wallet and receipt unchanged")
	verify(DirAccess.remove_absolute(blocked_stage) == OK, "clear save destination")
	map._supply_button.pressed.emit()
	verify(CoinWallet.get_coins() == 1150, "map button grants exactly 150")
	verify(MapBonuses.supply_wait() >= 43199, "supply enters 12 hour cooldown")
	verify(not MapBonuses.claim_supply(), "repeat claim refused")
	verify(SaveSystem.load_all(), "Continue loads after the committed receipt")
	verify(CoinWallet.get_coins() == 1150, "Continue restores full wallet over legacy cap")
	SecurityVault.load_game()
	verify(SecurityVault.get_guarded_int(SecurityVault.WALLET_BALANCE_KEY) == 1150, "vault restores full wallet")
	verify(not MapBonuses.claim_supply(), "cooldown survives vault reload")
	var supply_ledger := SecurityVault.bonus_ledger()
	verify(supply_ledger.get("last_supply_utc", 0) > 0 and supply_ledger.get("ad_claim_times", []).is_empty(), "independent supply receipt")

	var bridge := TestBridge.new()
	MapBonuses._bridge = bridge
	bridge.online = false
	map._refresh_bonus_controls()
	verify(not map._ad_button.visible and not MapBonuses.watch_ad(), "loss of internet hides and blocks ads")
	bridge.online = true
	map._refresh_bonus_controls()
	verify(map._ad_button.visible and not map._ad_button.disabled, "online rewarded action is available")
	verify(not MapBonuses.watch_ad(&"invalid") and bridge.receipt.is_empty(), "unknown placements cannot request an ad")
	verify(MapBonuses.watch_ad(), "explicit tap requests one ad")
	MapBonuses._on_ad_completed(bridge.receipt, true)
	verify(CoinWallet.get_coins() == 1150, "completion without native earned receipt grants nothing")
	for index in range(3):
		verify(MapBonuses.watch_ad(), "eligible ad %d" % index)
		var receipt := bridge.receipt
		bridge.earned = receipt
		CoinWallet.coins_changed.connect(
			func(_balance: int) -> void: MapBonuses._on_ad_completed(receipt, true),
			CONNECT_ONE_SHOT
		)
		MapBonuses._on_ad_completed(receipt, true)
		MapBonuses._on_ad_completed(receipt, true)
		MapBonuses._process(0.0)
		verify(CoinWallet.get_coins() == 1150 + (index + 1) * 200, "grants exactly 200 once")
	verify(MapBonuses.ad_slots() == 0 and not MapBonuses.watch_ad(), "rolling ad cap reached")
	var final_ledger := SecurityVault.bonus_ledger()
	verify(final_ledger.get("last_supply_utc", 0) == supply_ledger.get("last_supply_utc", 0), "ad leaves supply cooldown intact")
	verify(final_ledger.get("ad_claim_times", []).size() == 3 and SecurityVault.bonus_integrity_ok(), "persisted three valid ad receipts")
	var fixed_ledger := {"ad_claim_times": [1800000000, 1800000001, 1800000002]}
	verify(MapBonuses._remaining_ads(fixed_ledger, 1800043199) == 0, "ad cap holds until the rolling boundary")
	verify(MapBonuses._remaining_ads(fixed_ledger, 1800043200) == 1, "oldest receipt expires at twelve hours")
	MapBonuses._wall_at_start -= 3600
	verify(MapBonuses.supply_wait() == -1, "live clock jump fails closed")
	print("MAP_BONUS_RUNTIME failures=", failures)
	get_tree().quit(failures)


func _test_config() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MapBonuses.CONFIG_PATH))
	verify(MapBonuses._valid_config(config), "bundled ad configuration is valid")
	for pair: Array in [
		["test_mode", false], ["test_mode", "true"], ["max_ad_bonuses_per_12h", 4],
		["supply_cooldown_sec", 43199], ["supply_reward_coins", -1], ["ad_reward_coins", INF],
		["ad_reward_coins", 0.5], ["android_app_id", "bad"], ["android_rewarded_unit_id", "../unit"],
		["unexpected_key", true],
	]:
		var invalid := config.duplicate()
		invalid[pair[0]] = pair[1]
		verify(not MapBonuses._valid_config(invalid), "configuration fails closed for %s" % pair[0])
	var missing := config.duplicate()
	missing.erase("android_app_id")
	verify(not MapBonuses._valid_config(missing), "configuration requires an AdMob application ID")


func _test_clock() -> void:
	var origin := 1800000000
	var ledger := {"max_seen_utc": origin, "boot_elapsed_ms": 100000, "boot_count": 5}
	verify(MapBonuses._effective_time(ledger, origin + 43199, 43299000, 5, origin, 100000, origin) == origin + 43199, "same boot is one second short of twelve hours")
	verify(MapBonuses._effective_time(ledger, origin + 43200, 43300000, 5, origin, 100000, origin) == origin + 43200, "same boot earns a full twelve hours")
	verify(MapBonuses._effective_time(ledger, origin + 43200, 101000, 5, origin, 100000, origin) == 0, "live wall clock jump fails closed")
	verify(MapBonuses._effective_time(ledger, origin, 101000, 5, origin, 100000, origin) <= origin + 1, "rolling back the wall clock cannot accelerate the claim")
	verify(MapBonuses._effective_time(ledger, origin + 43200, 4000, 6, origin + 43200, 3000, origin) == origin + 1, "reboot does not credit unproven wall time")
	verify(MapBonuses._effective_time(ledger, origin + 43200, 4000, -1, origin + 43200, 3000, origin) == origin + 1, "missing boot count credits only measured time")
