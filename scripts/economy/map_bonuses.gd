extends Node
## A claim is granted only after its receipt and wallet balance commit together.

signal changed

const CONFIG_PATH := "res://data/config/ads_config.json"
const CONFIG_MAX_BYTES := 4096
const DEMO_PUBLISHER := "ca-app-pub-3940256099942544"
const TEST_APP_ID := DEMO_PUBLISHER + "~3347511713"
const TEST_REWARDED_ID := DEMO_PUBLISHER + "/5224354917"
const READY := &"BONUS_READY"
const SAVE_FAILED := &"BONUS_SAVE_FAILED"
const CLOCK_SLACK_SEC := 120
const COOLDOWN_SEC := 43200
const MAX_AD_CLAIMS := 3
const SUPPLY_DROP := &"supply_drop"
const AD_PLACEMENTS := [SUPPLY_DROP, &"extra_battery"]
const AD_EARNED_KEY := &"runtime_map_ad_earned"
const CLOCK_CHECKPOINT_INTERVAL_SEC := 60

var _config: Dictionary = {}
var _bridge: Object
var _wall_at_start: int
var _ticks_at_start: int
var _boot_count := -1
var _checkpoint_at_start := 0
var _ad_token := ""
var _ad_nonce := PackedByteArray()
var _ad_run := ""
var _ad_placement := &""
var _retry_at := 0
var _committing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var config_file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if config_file != null and config_file.get_length() <= CONFIG_MAX_BYTES:
		var raw: Variant = JSON.parse_string(config_file.get_as_text())
		if raw is Dictionary and _valid_config(raw):
			_config = raw
	if OS.get_name() == "Android" and Engine.has_singleton("MapRewardAds"):
		_bridge = Engine.get_singleton("MapRewardAds")
		_bridge.connect("completed", _on_ad_completed)
		_bridge.connect("privacy_changed", changed.emit)
		_boot_count = int(_bridge.call("bootCount"))
	_wall_at_start = int(Time.get_unix_time_from_system())
	_ticks_at_start = _ticks()
	_checkpoint_at_start = int(SecurityVault.bonus_ledger().get("max_seen_utc", 0))
	set_process(false)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED]:
		_checkpoint_clock()


func _checkpoint_clock() -> void:
	if _committing or not _rewards_allowed():
		return
	var ledger := SecurityVault.bonus_ledger()
	if ledger.get("version") != 2:
		return
	var now := _now(ledger)
	if now - int(ledger.max_seen_utc) < CLOCK_CHECKPOINT_INTERVAL_SEC:
		return
	# Preserve observed time across a clean exit. The current receipt stays intact.
	ledger.max_seen_utc = now
	ledger.boot_count = _boot_count
	ledger.boot_elapsed_ms = _ticks() if _boot_count >= 0 else 0
	SecurityVault.save_game({"bonus_ledger": ledger})


static func _valid_config(raw: Dictionary) -> bool:
	if raw.size() != 7 or not (raw.get("test_mode") is bool):
		return false
	var app: Variant = raw.get("android_app_id")
	var unit: Variant = raw.get("android_rewarded_unit_id")
	if not (app is String and unit is String):
		return false
	if raw.test_mode:
		if app != TEST_APP_ID or unit != TEST_REWARDED_ID:
			return false
	elif not _valid_production_ids(app, unit):
		return false
	return _valid_whole_number(raw.get("supply_cooldown_sec"), COOLDOWN_SEC, COOLDOWN_SEC) \
		and _valid_whole_number(raw.get("supply_reward_coins"), 1, 86400) \
		and _valid_whole_number(raw.get("ad_reward_coins"), 1, 86400) \
		and _valid_whole_number(raw.get("max_ad_bonuses_per_12h"), 1, MAX_AD_CLAIMS)


static func _valid_production_ids(app: String, unit: String) -> bool:
	if app.length() != 38 or unit.length() != 38 or app.left(27) != unit.left(27) \
		or app.begins_with(DEMO_PUBLISHER):
		return false
	var app_pattern := RegEx.create_from_string("\\Aca-app-pub-[0-9]{16}~[0-9]{10}\\z")
	var unit_pattern := RegEx.create_from_string("\\Aca-app-pub-[0-9]{16}/[0-9]{10}\\z")
	return app_pattern.search(app) != null and unit_pattern.search(unit) != null


static func _valid_whole_number(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and value >= minimum and value <= maximum and value == floor(value)


func _ticks() -> int:
	return int(_bridge.call("elapsedMillis")) if _bridge != null else Time.get_ticks_msec()


func _now(ledger: Dictionary) -> int:
	return _effective_time(ledger, int(Time.get_unix_time_from_system()), _ticks(), _boot_count,
		_wall_at_start, _ticks_at_start, _checkpoint_at_start)


@warning_ignore("integer_division")
static func _effective_time(ledger: Dictionary, wall: int, ticks: int, boot_count: int,
		wall_at_start: int, ticks_at_start: int, checkpoint_at_start: int) -> int:
	var floor_utc := int(ledger.get("max_seen_utc", 0))
	if ticks < ticks_at_start or wall < floor_utc:
		return 0
	var elapsed := (ticks - ticks_at_start) / 1000
	var expected := wall_at_start + elapsed
	if absi(wall - expected) > CLOCK_SLACK_SEC:
		return 0
	var trusted := expected
	if boot_count >= 0 and int(ledger.get("boot_count", -1)) == boot_count:
		var previous_ticks := int(ledger.get("boot_elapsed_ms", 0))
		if ticks < previous_ticks:
			return 0
		@warning_ignore("integer_division")
		trusted = floor_utc + (ticks - previous_ticks) / 1000
	elif checkpoint_at_start > 0:
		# Across a reboot or an unknown boot ID, only the live process proves elapsed time.
		trusted = checkpoint_at_start + elapsed
	return maxi(floor_utc, mini(mini(wall, expected), trusted))


func _ledger() -> Dictionary:
	var saved := SecurityVault.bonus_ledger()
	if saved.get("version") == 2:
		return saved
	var recent_ads: Array[int] = []
	if saved.get("version") == 1 and saved.last_claim_utc > 0:
		for index: int in range(saved.daily_count):
			recent_ads.append(saved.last_claim_utc)
	return {
		"version": 2,
		"last_supply_utc": int(saved.get("last_claim_utc", 0)),
		"max_seen_utc": int(saved.get("max_seen_utc", 0)),
		"ad_claim_times": recent_ads,
		"run_id": SaveSystem.get_run_id(),
		"last_claim_id": String(saved.get("last_claim_id", "")),
		"boot_count": -1,
		"boot_elapsed_ms": 0,
	}


func _recent_ads(ledger: Dictionary, now: int) -> Array:
	var cutoff := now - COOLDOWN_SEC
	return (ledger.ad_claim_times as Array).filter(func(stamp: int) -> bool: return stamp > cutoff)


func _available() -> bool:
	return _rewards_allowed() and GameManager.is_playing()


func _rewards_allowed() -> bool:
	return not _config.is_empty() and SecurityVault.integrity_ok and not SecurityVault.save_rejected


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
	return maxi(0, ledger.last_supply_utc + COOLDOWN_SEC - now)


func online_offer() -> bool:
	return _available() and _ad_online()


func _ad_online() -> bool:
	return _rewards_allowed() and _bridge != null \
		and (not _config.test_mode or OS.is_debug_build()) and bool(_bridge.call("isOnline"))


func ad_slots() -> int:
	if not online_offer():
		return 0
	var ledger := _ledger()
	return _remaining_ads(ledger, _now(ledger))


func _remaining_ads(ledger: Dictionary, now: int) -> int:
	var cap := clampi(int(_config.get("max_ad_bonuses_per_12h", 0)), 0, MAX_AD_CLAIMS)
	return maxi(0, cap - _recent_ads(ledger, now).size()) if now > 0 else 0


func ad_in_progress() -> bool:
	return not _ad_token.is_empty()


func privacy_options_available() -> bool:
	return online_offer() and bool(_bridge.call("privacyOptionsRequired"))


func show_privacy_options() -> void:
	if privacy_options_available() and not ad_in_progress():
		_bridge.call("showPrivacyOptions")


func claim_supply() -> bool:
	if _committing or supply_wait() != 0:
		return false
	var ledger := _ledger()
	var now := _now(ledger)
	if now <= 0 or now - ledger.last_supply_utc < COOLDOWN_SEC:
		return false
	ledger.last_supply_utc = now
	return _commit(ledger, now, _coin_target(supply_coins()), _receipt(), SUPPLY_DROP)


func watch_ad(placement: StringName = SUPPLY_DROP) -> bool:
	if _committing or ad_in_progress() or placement not in AD_PLACEMENTS or not _ad_online():
		return false
	var ledger := _ledger()
	if _remaining_ads(ledger, _now(ledger)) == 0 or _ad_target(placement).is_empty() \
		or not _rewards_allowed() or not SecurityVault.bonus_integrity_ok():
		return false
	_ad_nonce = Crypto.new().generate_random_bytes(32)
	if _ad_nonce.size() != 32:
		return false
	_ad_run = SaveSystem.get_run_id()
	_ad_token = _bound_receipt(_ad_run, placement)
	if _ad_token.is_empty():
		return false
	SecurityVault.set_guarded_int(AD_EARNED_KEY, 0)
	_ad_placement = placement
	_bridge.call("requestReward", _ad_token, String(_config.android_rewarded_unit_id), bool(_config.test_mode))
	changed.emit()
	return true


func cancel_unshown_ad() -> void:
	if _bridge != null and ad_in_progress() and not _has_earned_ad():
		_bridge.call("cancelUnshown", _ad_token)


func _on_ad_completed(token: String, earned: bool) -> void:
	if token != _ad_token or _ad_token.is_empty() or _has_earned_ad():
		return
	if not earned or _bridge == null or not bool(_bridge.call("takeEarnedReward", token)) \
		or not _ad_context_valid():
		_clear_ad()
		return
	SecurityVault.set_guarded_int(AD_EARNED_KEY, 1)
	set_process(true)


func _process(_delta: float) -> void:
	if _committing or Time.get_ticks_msec() < _retry_at:
		return
	if not _has_earned_ad() or not _ad_context_valid() or not _rewards_allowed():
		_clear_ad()
		return
	var ledger := _ledger()
	if _ad_token == ledger.last_claim_id:
		_clear_ad()
		return
	var target := _ad_target(_ad_placement)
	if target.is_empty():
		_clear_ad()
		return
	var now := _now(ledger)
	if now > 0:
		if _remaining_ads(ledger, now) == 0:
			_clear_ad()
			return
		var recent := _recent_ads(ledger, now)
		recent.append(now)
		ledger.ad_claim_times = recent
		if _commit(ledger, now, target, _ad_token, _ad_placement):
			if _ad_placement == SUPPLY_DROP:
				EventBus.toast_requested.emit(LocalizationManager.tf("MAP_BONUS_CREDITED", [ad_coins()]), "success")
			_clear_ad()
			return
	# Retry a failed disk write using the same receipt and without replaying the ad.
	_retry_at = Time.get_ticks_msec() + 1000
	set_process(true)


func _clear_ad() -> void:
	_ad_token = ""
	_ad_nonce.clear()
	_ad_run = ""
	_ad_placement = &""
	SecurityVault.set_guarded_int(AD_EARNED_KEY, 0)
	_retry_at = 0
	set_process(false)
	changed.emit()


func _has_earned_ad() -> bool:
	return SecurityVault.get_guarded_int(AD_EARNED_KEY, 0) == 1


func _ad_context_valid() -> bool:
	return _ad_nonce.size() == 32 and _ad_placement in AD_PLACEMENTS \
		and _ad_run == SaveSystem.get_run_id() and _ad_token == _bound_receipt(_ad_run, _ad_placement)


func _bound_receipt(run_id: String, placement: StringName) -> String:
	var context := ("%s/%s" % [run_id, placement]).to_utf8_buffer()
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, _ad_nonce, context).slice(0, 16).hex_encode()


func _coin_target(amount: int) -> Dictionary:
	var balance := CoinWallet.guarded_balance()
	return {"coins": balance + amount} if amount > 0 and balance <= CoinWallet.MAX_COINS - amount else {}


func _ad_target(placement: StringName) -> Dictionary:
	if placement == SUPPLY_DROP:
		return _coin_target(ad_coins()) if GameManager.is_playing() else {}
	return GameManager.bonus_target(placement)


func _commit(ledger: Dictionary, now: int, target: Dictionary, receipt: String, placement: StringName) -> bool:
	if _committing or target.is_empty() or receipt.is_empty() or receipt == ledger.last_claim_id \
		or not _rewards_allowed() or not SecurityVault.bonus_integrity_ok():
		return false
	var run_id := SaveSystem.get_run_id()
	ledger.max_seen_utc = now
	ledger.last_claim_id = receipt
	ledger.run_id = run_id
	ledger.boot_count = _boot_count
	ledger.boot_elapsed_ms = _ticks() if _boot_count >= 0 else 0
	_committing = true
	var result := SaveSystem.commit_bonus(ledger, target, func() -> StringName:
		return READY if _rewards_allowed() and run_id == SaveSystem.get_run_id() else SAVE_FAILED)
	if result == READY:
		if target.has("coins"):
			CoinWallet.apply_saved_balance(target.coins)
		else:
			GameManager.apply_saved_bonus(placement, target)
		changed.emit()
	_committing = false
	return result == READY


func _receipt() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()
