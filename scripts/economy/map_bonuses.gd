extends Node
## A claim is granted only after its receipt and wallet balance commit together.

signal changed

const CONFIG_PATH := "res://data/config/ads_config.json"
const READY := &"BONUS_READY"
const SAVE_FAILED := &"BONUS_SAVE_FAILED"
const CLOCK_SLACK_SEC := 120
const MAX_AD_CLAIMS := 3

var _config: Dictionary = {}
var _bridge: Object
var _trusted_at_start: int
var _wall_at_start: int
var _ticks_at_start: int
var _boot_count := -1
var _ad_token := ""
var _ad_run := ""
var _ad_earned := false
var _retry_at := 0
var _committing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if raw is Dictionary and _valid_config(raw):
		_config = raw
	if OS.get_name() == "Android" and Engine.has_singleton("MapRewardAds"):
		_bridge = Engine.get_singleton("MapRewardAds")
		_bridge.connect("completed", _on_ad_completed)
		_bridge.connect("privacy_changed", changed.emit)
		_boot_count = int(_bridge.call("bootCount"))
	_wall_at_start = int(Time.get_unix_time_from_system())
	_ticks_at_start = _ticks()
	_trusted_at_start = int(SecurityVault.bonus_ledger().get("max_seen_utc", 0))
	set_process(false)


func _exit_tree() -> void:
	if is_instance_valid(_bridge):
		if _bridge.is_connected("completed", _on_ad_completed):
			_bridge.disconnect("completed", _on_ad_completed)
		if _bridge.is_connected("privacy_changed", changed.emit):
			_bridge.disconnect("privacy_changed", changed.emit)
		cancel_unshown_ad()
	_bridge = null
	_ad_token = ""
	_ad_run = ""
	_ad_earned = false
	_retry_at = 0
	set_process(false)


func _valid_config(raw: Dictionary) -> bool:
	if not (raw.get("test_mode") is bool):
		return false
	for key: String in ["android_app_id", "android_rewarded_unit_id"]:
		if not (raw.get(key) is String) or raw[key].is_empty():
			return false
	for key: String in ["supply_cooldown_sec", "supply_reward_coins", "ad_reward_coins", "max_ad_bonuses_per_12h"]:
		var value: Variant = raw.get(key)
		if not (value is float or value is int) or value < 1 or value > 86400 or value != floor(value):
			return false
	return raw.max_ad_bonuses_per_12h <= MAX_AD_CLAIMS


func _ticks() -> int:
	return int(_bridge.call("elapsedMillis")) if is_instance_valid(_bridge) else Time.get_ticks_msec()


func _now(ledger: Dictionary) -> int:
	var wall := int(Time.get_unix_time_from_system())
	var ticks := _ticks()
	var eff := _effective_time(ledger, wall, ticks,
		_boot_count, _wall_at_start, _ticks_at_start, _trusted_at_start)
	if eff <= 0:
		SecurityVault.tamper_detected.emit(&"clock_tamper")
		return 0
	if not SecurityVault.check_clock(eff, ticks):
		return 0
	return eff


static func _effective_time(ledger: Dictionary, wall: int, ticks: int, boot_count: int,
		wall_at_start: int, ticks_at_start: int, trusted_at_start: int) -> int:
	var floor_utc := int(ledger.get("max_seen_utc", 0))
	if ticks < ticks_at_start or wall < floor_utc:
		return 0
	var elapsed := (ticks - ticks_at_start) / 1000
	var expected := wall_at_start + elapsed
	if absi(wall - expected) > CLOCK_SLACK_SEC:
		return 0
	if boot_count >= 0 and int(ledger.get("boot_count", -1)) == boot_count:
		var previous_ticks := int(ledger.boot_elapsed_ms)
		if ticks < previous_ticks:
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
	var cutoff := now - int(_config.supply_cooldown_sec)
	return (ledger.ad_claim_times as Array).filter(func(stamp: int) -> bool: return stamp > cutoff)


func _available() -> bool:
	return not _config.is_empty() and SecurityVault.integrity_ok and not SecurityVault.save_rejected and GameManager.is_playing()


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
	return maxi(0, int(ledger.get("last_supply_utc", 0)) + int(_config.supply_cooldown_sec) - now)


func online_offer() -> bool:
	return _available() and is_instance_valid(_bridge) and bool(_bridge.call("isOnline"))


func ad_slots() -> int:
	if not online_offer():
		return 0
	var ledger := _ledger()
	var now := _now(ledger)
	return int(_config.max_ad_bonuses_per_12h) - _recent_ads(ledger, now).size() if now > 0 else 0


func ad_in_progress() -> bool:
	return not _ad_token.is_empty()


func privacy_options_available() -> bool:
	return online_offer() and bool(_bridge.call("privacyOptionsRequired"))


func show_privacy_options() -> void:
	if privacy_options_available() and not ad_in_progress():
		_bridge.call("showPrivacyOptions")


## Contract aliases for the UMP API exposed by the native Android bridge.
func is_privacy_options_required() -> bool:
	if not is_instance_valid(_bridge):
		return false
	if _bridge.has_method("isPrivacyOptionsRequired"):
		return bool(_bridge.call("isPrivacyOptionsRequired"))
	return bool(_bridge.call("privacyOptionsRequired"))


func open_privacy_options() -> void:
	if not is_instance_valid(_bridge) or ad_in_progress() or not is_privacy_options_required():
		return
	if _bridge.has_method("showPrivacyOptionsForm"):
		_bridge.call("showPrivacyOptionsForm")
	else:
		_bridge.call("showPrivacyOptions")


## Ad-free owners claim the same 12h supply drop directly, never through an ad prompt.
func supply_requires_ad() -> bool:
	return online_offer() and not BillingService.is_ad_free()


func claim_supply() -> bool:
	if supply_wait() != 0:
		return false
	var ledger := _ledger()
	var now := _now(ledger)
	if now <= 0 or now - int(ledger.get("last_supply_utc", 0)) < int(_config.supply_cooldown_sec):
		return false
	ledger["last_supply_utc"] = now
	return _commit(ledger, now, supply_coins(), _receipt())


func watch_ad() -> bool:
	if ad_in_progress() or ad_slots() <= 0 or not SecurityVault.bonus_integrity_ok():
		return false
	if CoinWallet.guarded_balance() > CoinWallet.MAX_COINS - ad_coins():
		return false
	_ad_token = _receipt()
	if _ad_token.is_empty():
		return false
	_ad_run = SaveSystem.get_run_id()
	var use_test_unit := OS.is_debug_build() and bool(_config.test_mode)
	_bridge.call("requestReward", _ad_token, String(_config.android_rewarded_unit_id), use_test_unit)
	changed.emit()
	return true


func cancel_unshown_ad() -> void:
	if is_instance_valid(_bridge) and ad_in_progress() and not _ad_earned:
		_bridge.call("cancelUnshown", _ad_token)


func _on_ad_completed(token: String, earned: bool) -> void:
	if token != _ad_token or _ad_token.is_empty():
		return
	if not earned or not is_instance_valid(_bridge) or not bool(_bridge.call("takeEarnedReward", token)):
		_clear_ad()
		return
	_ad_earned = true
	_process(0.0)


func _process(_delta: float) -> void:
	if _committing or not _ad_earned or Time.get_ticks_msec() < _retry_at:
		return
	if SecurityVault.save_rejected or _ad_run != SaveSystem.get_run_id():
		_clear_ad()
		return
	var ledger := _ledger()
	var now := _now(ledger)
	if _available() and now > 0:
		var recent := _recent_ads(ledger, now)
		if recent.size() < int(_config.max_ad_bonuses_per_12h):
			recent.append(now)
			ledger.ad_claim_times = recent
			if _commit(ledger, now, ad_coins(), _ad_token):
				EventBus.toast_requested.emit(LocalizationManager.tf("MAP_BONUS_CREDITED", [ad_coins()]), "success")
				_clear_ad()
				return
	# Retry a failed disk write using the same receipt and without replaying the ad.
	_retry_at = Time.get_ticks_msec() + 1000
	set_process(true)


func _clear_ad() -> void:
	_ad_token = ""
	_ad_run = ""
	_ad_earned = false
	_retry_at = 0
	set_process(false)
	changed.emit()


func _commit(ledger: Dictionary, now: int, amount: int, receipt: String) -> bool:
	if _committing or amount <= 0 or receipt.is_empty() or receipt == ledger.last_claim_id or not SecurityVault.bonus_integrity_ok():
		return false
	SecurityVault.advance_clock_watermark(now)
	ledger.max_seen_utc = now
	ledger.last_claim_id = receipt
	ledger.run_id = SaveSystem.get_run_id()
	ledger.boot_count = _boot_count
	ledger.boot_elapsed_ms = _ticks() if _boot_count >= 0 else 0
	var balance := CoinWallet.guarded_balance() + amount
	if balance > CoinWallet.MAX_COINS:
		return false
	_committing = true
	var result := SaveSystem.commit_bonus(ledger, {"coins": balance}, func() -> StringName:
		return READY if _available() else SAVE_FAILED)
	if result == READY:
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
	return Crypto.new().generate_random_bytes(16).hex_encode()
