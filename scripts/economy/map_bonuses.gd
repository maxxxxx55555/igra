extends Node
## A claim is granted only after its receipt and wallet balance commit together.

signal changed

const CONFIG_PATH := "res://data/config/ads_config.json"
const READY := &"BONUS_READY"
const SAVE_FAILED := &"BONUS_SAVE_FAILED"
const CLOCK_SLACK_SEC := 120
const MAX_AD_CLAIMS := 3
const MIN_WATCH_MS := 1000
const MAX_SESSION_MS := 180000
const LOAD_TIMEOUT_MS := 23000  # native UMP + load limit, plus callback delivery
const SETTLEMENT_GRACE_MS := 30000
const BRIDGE_NAME := &"MapRewardAds"

var _config: Dictionary = {}
var _bridge: Object
var _trusted_at_start: int
var _wall_at_start: int
var _ticks_at_start: int
var _boot_count := -1
var _ad_token := ""
var _requested_ms := -1
var _ad_run := ""
var _revive_player_id := 0
var _ad_earned := false
var _retry_at := 0
var _settle_until := 0
var _committing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if raw is Dictionary and _valid_config(raw):
		_config = raw
	if OS.get_name() == "Android" and Engine.has_singleton("MapRewardAds"):
		_bridge = Engine.get_singleton("MapRewardAds")
		if is_instance_valid(_bridge) and _bridge.has_signal("completed"):
			_bridge.connect("completed", _on_ad_completed)
		if is_instance_valid(_bridge) and _bridge.has_signal("privacy_changed"):
			_bridge.connect("privacy_changed", changed.emit)
		if _bridge_has(&"bootCount"):
			var count: Variant = _bridge.call("bootCount")
			_boot_count = count if count is int and count >= 0 else -1
	_wall_at_start = int(Time.get_unix_time_from_system())
	_ticks_at_start = _ticks()
	_trusted_at_start = SecurityVault.clock_watermark_utc()
	set_process(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and is_node_ready():
		cancel_unshown_ad()
	if what == NOTIFICATION_APPLICATION_RESUMED and is_node_ready() and SecurityVault.needs_resume_clock_reset():
		# Without elapsedRealtime, suspend duration is unproved. Preserve the
		# previously measured watermark, neither minting time nor flagging sleep.
		_ticks_at_start = _ticks()
		_wall_at_start = int(Time.get_unix_time_from_system())
		_trusted_at_start = SecurityVault.clock_watermark_utc()
		_boot_count = -1


func _exit_tree() -> void:
	if is_instance_valid(_bridge):
		if _bridge.has_signal("completed") and _bridge.is_connected("completed", _on_ad_completed):
			_bridge.disconnect("completed", _on_ad_completed)
		if _bridge.has_signal("privacy_changed") and _bridge.is_connected("privacy_changed", changed.emit):
			_bridge.disconnect("privacy_changed", changed.emit)
		cancel_unshown_ad()
		if _bridge_has(&"cancelPreload"):
			_bridge.call("cancelPreload")
	_bridge = null
	_ad_token = ""
	_requested_ms = -1
	_ad_run = ""
	_revive_player_id = 0
	_ad_earned = false
	_retry_at = 0
	_settle_until = 0
	set_process(false)


func _valid_config(raw: Dictionary) -> bool:
	if not (raw.get("test_mode") is bool):
		return false
	for key: String in ["android_app_id", "android_rewarded_unit_id"]:
		if not (raw.get(key) is String) or raw.get(key).strip_edges().is_empty():
			return false
	for key: String in ["supply_cooldown_sec", "supply_reward_coins", "ad_reward_coins", "max_ad_bonuses_per_12h"]:
		var value: Variant = raw.get(key)
		if not (value is float or value is int) or not is_finite(float(value)) or value < 1 or value > 86400 or value != floor(value):
			return false
	return int(raw.get("max_ad_bonuses_per_12h", 0)) <= MAX_AD_CLAIMS


func _bridge_has(method: StringName) -> bool:
	return SecurityVault.bridge_allowed(_bridge, BRIDGE_NAME) and _bridge.has_method(method)


func _ticks() -> int:
	return SecurityVault.elapsed_msec()


func _now(ledger: Dictionary) -> int:
	var wall := int(Time.get_unix_time_from_system())
	var ticks := _ticks()
	var eff := _effective_time(ledger, wall, ticks,
		_boot_count, _wall_at_start, _ticks_at_start, _trusted_at_start)
	if eff <= 0:
		SecurityVault.tamper_detected.emit(&"clock_tamper")
		return 0
	if not SecurityVault.check_clock(eff, ticks, wall):
		return 0
	return eff


static func _effective_time(ledger: Dictionary, wall: int, ticks: int, boot_count: int,
		wall_at_start: int, ticks_at_start: int, trusted_at_start: int) -> int:
	var floor_value: Variant = ledger.get("max_seen_utc", 0)
	if not floor_value is int or floor_value < 0 or floor_value > SecurityVault.MAX_WALL_CLOCK_UTC:
		return 0
	var floor_utc := int(floor_value)
	if wall <= 0 or wall > SecurityVault.MAX_WALL_CLOCK_UTC or wall_at_start <= 0 or wall_at_start > SecurityVault.MAX_WALL_CLOCK_UTC:
		return 0
	if ticks_at_start < 0 or ticks < ticks_at_start or ticks > SecurityVault.MAX_WALL_CLOCK_UTC * 1000 or wall < floor_utc:
		return 0
	var elapsed := (ticks - ticks_at_start) / 1000
	var expected := wall_at_start + elapsed
	if absi(wall - expected) > CLOCK_SLACK_SEC:
		return 0
	if boot_count >= 0 and ledger.get("boot_count", -1) == boot_count:
		var previous_ticks: Variant = ledger.get("boot_elapsed_ms")
		if not previous_ticks is int or previous_ticks < 0 or ticks < previous_ticks:
			return 0
		expected = mini(expected, floor_utc + (ticks - previous_ticks) / 1000)
	elif trusted_at_start > 0:
		# An unknown boot or process restart proves only time observed since startup.
		expected = mini(expected, trusted_at_start + elapsed)
	return maxi(floor_utc, mini(wall, expected))


func _ledger() -> Dictionary:
	var saved := SecurityVault.bonus_ledger()
	if saved.get("version") == 2:
		return saved
	return {
		"version": 2,
		"last_supply_utc": int(saved.get("last_claim_utc", 0)),
		"max_seen_utc": int(saved.get("max_seen_utc", 0)),
		"ad_claim_times": [],
		"run_id": SaveSystem.get_run_id(),
		"last_claim_id": String(saved.get("last_claim_id", "")),
		"boot_count": -1,
		"boot_elapsed_ms": 0,
	}


func _recent_ads(ledger: Dictionary, now: int) -> Array:
	var cutoff := now - int(_config.get("supply_cooldown_sec", 0))
	var times: Array = ledger.get("ad_claim_times", [])
	return times.filter(func(stamp: int) -> bool: return stamp > cutoff)


func _available(revive := false) -> bool:
	if not _valid_config(_config) or not SecurityVault.grants_allowed():
		return false
	if not revive:
		return GameManager.is_playing()
	return GameManager.is_dead() and not GameManager.is_changing_run() and not Routes.is_changing() \
		and not BillingService.is_ad_free() and not GameManager.bonus_target(&"revive").is_empty()


func supply_coins() -> int:
	return int(_config.get("supply_reward_coins", 0))


func ad_coins() -> int:
	return int(_config.get("ad_reward_coins", 0))


## -1 means the clock, storage or active run is unavailable.
func supply_wait() -> int:
	if not _available() or CoinWallet.get_coins() > CoinWallet.MAX_COINS - supply_coins():
		return -1
	var ledger := _ledger()
	var now := _now(ledger)
	if now <= 0:
		return -1
	return maxi(0, int(ledger.get("last_supply_utc", 0)) + int(_config.get("supply_cooldown_sec", 0)) - now)


func _online() -> bool:
	return _bridge_has(&"isOnline") and _bridge.call("isOnline") == true


func online_offer(revive := false) -> bool:
	if not _available(revive) or not _online():
		return false
	return OS.is_debug_build() or _config.get("test_mode", true) == false


func ad_slots(revive := false) -> int:
	if not online_offer(revive):
		return 0
	var ledger := _ledger()
	var now := _now(ledger)
	return maxi(0, int(_config.get("max_ad_bonuses_per_12h", 0)) - _recent_ads(ledger, now).size()) if now > 0 else 0


func ad_in_progress() -> bool:
	return not _ad_token.is_empty()


func privacy_options_available() -> bool:
	return _online() and is_privacy_options_required()


func show_privacy_options() -> void:
	if privacy_options_available() and not ad_in_progress():
		open_privacy_options()


## Contract aliases for the UMP API exposed by the native Android bridge.
func is_privacy_options_required() -> bool:
	if _bridge_has(&"isPrivacyOptionsRequired"):
		return _bridge.call("isPrivacyOptionsRequired") == true
	return _bridge_has(&"privacyOptionsRequired") and _bridge.call("privacyOptionsRequired") == true


func open_privacy_options() -> void:
	if ad_in_progress():
		return
	if not privacy_options_available():
		EventBus.toast_requested.emit(LocalizationManager.t("SETTINGS_AD_PRIVACY_HINT"), "info")
		return
	if _bridge_has(&"showPrivacyOptionsForm"):
		_bridge.call("showPrivacyOptionsForm")
	elif _bridge_has(&"showPrivacyOptions"):
		_bridge.call("showPrivacyOptions")
	else:
		_ad_unavailable()


## Ad-free owners claim the same 12h supply drop directly, never through an ad prompt.
func supply_requires_ad() -> bool:
	return online_offer() and not BillingService.is_ad_free()


func claim_supply() -> bool:
	if supply_wait() != 0:
		return false
	var ledger := _ledger()
	var now := _now(ledger)
	if now <= 0 or now - int(ledger.get("last_supply_utc", 0)) < int(_config.get("supply_cooldown_sec", 0)):
		return false
	ledger["last_supply_utc"] = now
	return _commit(ledger, now, supply_coins(), _receipt())


func _preloading() -> bool:
	return _bridge_has(&"isPreloadPending") and _bridge.call("isPreloadPending") == true


func _ad_unavailable() -> void:
	if not _online():
		EventBus.toast_requested.emit(LocalizationManager.t("MAP_AD_OFFLINE"), "info")
	else:
		EventBus.toast_requested.emit(LocalizationManager.t("MAP_AD_UNAVAILABLE"), "info")


func watch_ad(revive := false) -> bool:
	if ad_in_progress() or _committing:
		return false
	if not _available(revive) or not SecurityVault.bonus_integrity_ok():
		_ad_unavailable()
		return false
	var unit := String(_config.get("android_rewarded_unit_id", ""))
	var use_test_unit: bool = OS.is_debug_build() and _config.test_mode
	if not OS.is_debug_build() and _config.test_mode:
		_ad_unavailable()
		return false
	if not _online() or _preloading():
		# A preload never owns a receipt or locks the claim button.
		if not _preloading() and _bridge_has(&"requestPreload"):
			_bridge.call("requestPreload", unit, use_test_unit)
		_ad_unavailable()
		return false
	if not _bridge_has(&"requestReward") or not _bridge_has(&"takeEarnedReward"):
		_ad_unavailable()
		return false
	var ledger := _ledger()
	var now := _now(ledger)
	if now <= 0 or (not revive and CoinWallet.guarded_balance() > CoinWallet.MAX_COINS - ad_coins()):
		EventBus.toast_requested.emit(LocalizationManager.t("MAP_REWARD_BLOCKED"), "info")
		return false
	if _recent_ads(ledger, now).size() >= int(_config.max_ad_bonuses_per_12h):
		EventBus.toast_requested.emit(LocalizationManager.t("MAP_AD_LIMIT"), "info")
		return false
	_ad_token = _receipt()
	if _ad_token.is_empty():
		_ad_unavailable()
		return false
	_ad_run = SaveSystem.get_run_id()
	if revive:
		_revive_player_id = get_tree().get_first_node_in_group(&"player").get_instance_id()
	_requested_ms = _ticks()
	set_process(true)
	_bridge.call("requestReward", _ad_token, unit, use_test_unit)
	changed.emit()
	return true


func cancel_revive() -> void:
	if _revive_player_id == 0 or _committing:
		return
	var token := _ad_token
	_clear_ad()
	if _bridge_has(&"cancelUnshown"):
		_bridge.call("cancelUnshown", token)


func cancel_unshown_ad() -> void:
	if _bridge_has(&"cancelUnshown") and ad_in_progress() and not _ad_earned:
		_bridge.call("cancelUnshown", _ad_token)


static func _watch_window(elapsed: int, debug_fixture: bool) -> bool:
	return elapsed >= 0 and elapsed <= MAX_SESSION_MS and (debug_fixture or elapsed >= MIN_WATCH_MS)


func _on_ad_completed(token: Variant, earned: Variant) -> void:
	if not token is String or token != _ad_token or _ad_token.is_empty() or _ad_earned:
		return
	if _committing:
		_on_ad_completed.call_deferred(token, earned)
		return
	var debug_fixture := OS.is_debug_build() and OS.get_name() != "Android"
	var ticks := _ticks()
	if not earned is bool or not earned or not _watch_window(ticks - _requested_ms, debug_fixture) \
			or not _bridge_has(&"takeEarnedReward") or _bridge.call("takeEarnedReward", token) != true:
		var reason := str(_bridge.call("adFailure", token)) if _bridge_has(&"adFailure") else ""
		_clear_ad()
		if not _online():
			_ad_unavailable()
		elif reason == "no_fill" or reason == "timeout":
			EventBus.toast_requested.emit(tr(&"AD_NO_FILL") if reason == "no_fill" else tr(&"AD_TIMEOUT"), "info")
		elif _preloading():
			_ad_unavailable()
		else:
			# The bridge uses the same negative result for consent failure and dismissal.
			EventBus.toast_requested.emit(LocalizationManager.t("MAP_AD_INCOMPLETE"), "info")
		return
	_ad_earned = true
	_settle_until = ticks + SETTLEMENT_GRACE_MS
	_process(0.0)


func _process(_delta: float) -> void:
	if _committing or not ad_in_progress():
		return
	var revive := _revive_player_id != 0
	if revive and (not GameManager.is_dead() or instance_from_id(_revive_player_id) != get_tree().get_first_node_in_group(&"player")):
		cancel_revive()
		return
	var ticks := _ticks()
	# A lost callback must not keep the map or retry button busy for three
	# minutes. A showing ad retains its full playback and settlement windows.
	var loading_expired: bool = not _ad_earned and ticks - _requested_ms >= LOAD_TIMEOUT_MS \
		and _bridge_has(&"isAdShowing") and _bridge.call("isAdShowing", _ad_token) != true
	var expired := loading_expired or ticks < _requested_ms or ticks > (_settle_until if _ad_earned else _requested_ms + MAX_SESSION_MS)
	if expired or SecurityVault.save_rejected or _ad_run != SaveSystem.get_run_id() or (not _ad_earned and not is_instance_valid(_bridge)):
		# Invalidate before cancellation, which may synchronously deliver a callback.
		var cancelled := _ad_token
		var earned := _ad_earned
		_clear_ad()
		if not earned and _bridge_has(&"cancelUnshown"):
			_bridge.call("cancelUnshown", cancelled)
		if not earned and expired:
			EventBus.toast_requested.emit(tr(&"AD_TIMEOUT") if _online() else LocalizationManager.t("MAP_AD_OFFLINE"), "info")
		else:
			EventBus.toast_requested.emit(LocalizationManager.t("MAP_REWARD_BLOCKED"), "info")
		return
	if not _ad_earned or ticks < _retry_at:
		return
	var ledger := _ledger()
	var now := _now(ledger)
	if _available(revive) and now > 0:
		var recent := _recent_ads(ledger, now)
		if recent.size() >= int(_config.max_ad_bonuses_per_12h):
			_clear_ad()
			EventBus.toast_requested.emit(LocalizationManager.t("MAP_AD_LIMIT"), "info")
			return
		recent.append(now)
		ledger.ad_claim_times = recent
		if _commit(ledger, now, ad_coins(), _ad_token, revive):
			_clear_ad()
			if not revive:
				EventBus.toast_requested.emit(LocalizationManager.tf("MAP_BONUS_CREDITED", [ad_coins()]), "success")
			return
	# Bound disk retries to the settlement window, independent of watch duration.
	var first_retry := _retry_at == 0
	_retry_at = ticks + 1000
	if first_retry:
		EventBus.toast_requested.emit(LocalizationManager.t("MAP_AD_SAVING"), "info")


func _clear_ad() -> void:
	_ad_token = ""
	_requested_ms = -1
	_ad_run = ""
	_revive_player_id = 0
	_ad_earned = false
	_retry_at = 0
	_settle_until = 0
	set_process(false)
	changed.emit()


func _commit(ledger: Dictionary, now: int, amount: int, receipt: String, revive := false) -> bool:
	var current := _ledger()
	if ledger.get("last_claim_id") != current.get("last_claim_id") or now <= 0 or now < current.get("max_seen_utc", 0):
		return false
	if ledger.get("ad_claim_times", []) != current.get("ad_claim_times", []) and (not _ad_earned or receipt != _ad_token or _ad_run != SaveSystem.get_run_id()):
		return false
	if revive and (not _ad_earned or _revive_player_id == 0 or receipt != _ad_token):
		return false
	if _committing or not CoinWallet.valid_delta(amount) or receipt.is_empty() or receipt == ledger.get("last_claim_id", "") \
			or receipt in ledger.get("receipts", []) \
			or not _available(revive) or not SecurityVault.bonus_integrity_ok():
		return false
	ledger.max_seen_utc = now
	ledger.erase("receipts")  # SaveSystem rebuilds the window from the committed profile.
	ledger.last_claim_id = receipt
	ledger.run_id = SaveSystem.get_run_id()
	ledger.boot_count = _boot_count
	ledger.boot_elapsed_ms = _ticks() if _boot_count >= 0 else 0
	var balance := CoinWallet.guarded_balance() + amount
	if not revive and balance > CoinWallet.MAX_COINS:
		return false
	var target := GameManager.bonus_target(&"revive") if revive else {"coins": balance}
	_committing = true
	var result := SaveSystem.commit_bonus(ledger, target, func() -> StringName:
		return READY if _available(revive) else SAVE_FAILED)
	if result == READY and revive:
		GameManager.apply_saved_bonus(&"revive", target)
	elif result == READY:
		# Publish the receipt only with the full balance committed to the wallet guard.
		var stored_balance := SecurityVault.get_guarded_int(SecurityVault.WALLET_BALANCE_KEY, -1)
		if stored_balance != balance:
			_committing = false
			SecurityVault.tamper_detected.emit(&"uncommitted_wallet_balance")
			return false
		CoinWallet.apply_saved_balance(stored_balance)
		changed.emit()
	_committing = false
	return result == READY


func _receipt() -> String:
	var entropy := Crypto.new().generate_random_bytes(16)
	return entropy.hex_encode() if entropy.size() == 16 else ""
