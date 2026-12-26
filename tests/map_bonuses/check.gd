extends Node

class TestBridge:
	extends RefCounted

	signal completed(token: String, earned_reward: bool)
	signal privacy_changed

	var online := true
	var receipt := ""
	var earned := ""
	var reason := ""
	var showing := false
	var cancelled := ""

	func isAdShowing(token: String) -> bool:
		return showing and token == receipt

	func adFailure(token: String) -> String:
		return reason if token == receipt else ""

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

	func cancelUnshown(token: String) -> void:
		cancelled = token


const FIXTURE_ARG := "--map-bonus-profile"

var failures := 0
var checks := 0
var message := ""

func verify(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		printerr("FAIL ", description)
		failures += 1


# Start the real autoloads on a fresh profile, even if another gate used this home.
# All test saves go to the disposable directory; do not reset the player's ledger.
func _run_in_fresh_profile() -> int:
	var fixture := DirAccess.create_temp("tls-map-bonus")
	if fixture == null:
		printerr("FAIL could not create a map bonus test profile")
		return 1
	var home := fixture.get_current_dir()
	var env_key := "XDG_DATA_HOME"
	match OS.get_name():
		"Windows":
			env_key = "APPDATA"
		"macOS":
			env_key = "HOME"
	var had_home := OS.has_environment(env_key)
	var prior := OS.get_environment(env_key)
	OS.set_environment(env_key, home)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		scene_file_path, "--", FIXTURE_ARG, home]), output, true)
	if had_home:
		OS.set_environment(env_key, prior)
	else:
		OS.unset_environment(env_key)
	var log_text := "\n".join(output).replace("\r\n", "\n")
	print(log_text.strip_edges())
	return 0 if code == 0 and log_text.split("\n").has("MAP_BONUS_RUNTIME failures=0") else 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != FIXTURE_ARG:
		get_tree().quit(_run_in_fresh_profile())
		return
	if not OS.get_user_data_dir().simplify_path().begins_with(args[1].simplify_path() + "/"):
		printerr("FAIL map bonus profile was not isolated")
		get_tree().quit(1)
		return
	await get_tree().process_frame
	# Fail closed at the end of this frame if any synchronous assertion path aborts.
	get_tree().quit(1)
	_run_checks()


func _run_checks() -> void:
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
	var daily_before := DailyChallengeManager.get_today()
	var progress_before := DailyChallengeManager.get_progress()
	var completed_before := DailyChallengeManager.is_completed_today()
	verify(not BillingService.is_live_store_ready() and not BillingService.restore_purchases(), "desktop/offline billing stays unavailable")
	verify(not MapBonuses.privacy_options_available(), "no consent bridge is safe")
	MapBonuses.open_privacy_options()
	verify(not MapBonuses.ad_in_progress(), "unavailable privacy action cannot lock map")
	for i in range(3):
		map.close_full_map()
		map.open_full_map()
		verify(map.is_full_map_open() and not map._supply_button.disabled, "offline map reopen %d" % i)
	verify(DailyChallengeManager.get_today() == daily_before and DailyChallengeManager.get_progress() == progress_before
		and DailyChallengeManager.is_completed_today() == completed_before, "offline navigation leaves daily state unchanged")

	CoinWallet.add(1000)
	map._supply_button.pressed.emit()
	verify(CoinWallet.get_coins() == 1150, "map button grants exactly 150")
	verify(MapBonuses.supply_wait() >= 43199, "supply enters 12 hour cooldown")
	verify(not MapBonuses.claim_supply(), "repeat claim refused")
	verify(SaveSystem.load_all(), "Continue loads after the committed receipt")
	verify(CoinWallet.get_coins() == 1150, "Continue restores full wallet over legacy cap")
	var profile := SecurityVault.load_game()
	verify(SecurityVault.last_load_error == OK and profile.get("coins", -1) == 1150, "profile persists full wallet")
	verify(SecurityVault.get_guarded_int(SecurityVault.WALLET_BALANCE_KEY, -1) == 1150, "vault restores full wallet")
	verify(not MapBonuses.claim_supply(), "cooldown survives vault reload")
	var supply_ledger := SecurityVault.bonus_ledger()
	var supply_utc := int(supply_ledger.get("last_supply_utc", 0))
	var supply_ads: Variant = supply_ledger.get("ad_claim_times")
	verify(supply_ledger.get("version") == 2 and supply_utc > 0
		and supply_ads is Array and supply_ads.is_empty(), "independent supply receipt")

	var bridge := TestBridge.new()
	MapBonuses._bridge = bridge
	bridge.completed.connect(MapBonuses._on_ad_completed)
	bridge.privacy_changed.connect(MapBonuses.changed.emit)
	EventBus.toast_requested.connect(func(text: String, _type: String) -> void: message = text)
	bridge.online = false
	map._refresh_bonus_controls()
	verify(not map._ad_button.visible and not MapBonuses.watch_ad(), "loss of internet hides and blocks ads")
	verify(message == LocalizationManager.t("MAP_AD_OFFLINE") and not MapBonuses.ad_in_progress(), "offline feedback, no lock")
	bridge.online = true
	for locale in ["en", "ru"]:
		LocalizationManager.set_language(locale)
		for failure in ["no_fill", "timeout"]:
			bridge.reason = failure
			verify(MapBonuses.watch_ad(), "request " + failure)
			bridge.completed.emit(bridge.receipt, false)
			var key := "AD_NO_FILL" if failure == "no_fill" else "AD_TIMEOUT"
			verify(not MapBonuses.ad_in_progress() and message == LocalizationManager.t(key) and message != key, "localized failure " + locale + failure)
	bridge.reason = ""
	verify(MapBonuses.watch_ad(), "start stalled request")
	MapBonuses._requested_ms -= MapBonuses.LOAD_TIMEOUT_MS + 1
	bridge.showing = true
	MapBonuses._process(0.0)
	verify(MapBonuses.ad_in_progress(), "load watchdog respects playback")
	bridge.showing = false
	MapBonuses._process(0.0)
	verify(not MapBonuses.ad_in_progress() and bridge.cancelled == bridge.receipt and message == tr(&"AD_TIMEOUT"), "missing callback unlocks")
	bridge.earned = bridge.receipt
	bridge.completed.emit(bridge.receipt, true)
	verify(CoinWallet.get_coins() == 1150 and MapBonuses.ad_slots() == 3, "late callback cannot grant coins or consume a slot")
	map._refresh_bonus_controls()
	verify(map._ad_button.visible and not map._ad_button.disabled, "online rewarded action is available")
	verify(MapBonuses.watch_ad(), "explicit tap requests one ad")
	bridge.completed.emit(bridge.receipt, true)
	verify(CoinWallet.get_coins() == 1150, "completion without native earned receipt grants nothing")
	for index in range(3):
		verify(MapBonuses.watch_ad(), "eligible ad %d" % index)
		var receipt := bridge.receipt
		bridge.earned = receipt
		bridge.completed.emit(receipt, true)
		bridge.completed.emit(receipt, true)
		verify(CoinWallet.get_coins() == 1150 + (index + 1) * 200, "grants exactly 200 once")
	verify(MapBonuses.ad_slots() == 0 and not MapBonuses.watch_ad(), "rolling ad cap reached")
	var final_ledger := SecurityVault.bonus_ledger()
	var final_ads: Variant = final_ledger.get("ad_claim_times")
	verify(supply_utc > 0 and int(final_ledger.get("last_supply_utc", 0)) == supply_utc, "ad leaves supply cooldown intact")
	verify(final_ads is Array and final_ads.size() == 3 and SecurityVault.bonus_integrity_ok(), "persisted three valid ad receipts")
	var restored: Dictionary = SecurityVault.load_game().get("bonus_ledger", {})
	var receipts: Array = restored.get("receipts", [])
	verify(receipts.size() == 4 and receipts.front() == supply_ledger.last_claim_id, "receipt history survives profile reload")
	restored.erase("receipts")
	restored.last_claim_id = supply_ledger.last_claim_id
	var replay := SaveSystem.commit_bonus(restored, {"coins": 1950}, func() -> StringName: return &"BONUS_READY")
	verify(replay == &"BONUS_SAVE_FAILED" and CoinWallet.get_coins() == 1750, "older supply receipt cannot be replayed after three ads")
	MapBonuses._wall_at_start -= 3600
	verify(MapBonuses.supply_wait() == -1, "live clock jump fails closed")
	MapBonuses._exit_tree()
	verify(bridge.completed.get_connections().is_empty() and bridge.privacy_changed.get_connections().is_empty(), "teardown disconnects the native bridge signals")
	print("MAP_BONUS_CHECKS ", checks)
	print("MAP_BONUS_RUNTIME failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
