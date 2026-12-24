extends Node

const FADE := preload("res://scripts/ui/fade_transition.gd")
const WOW := preload("res://scripts/systems/wow_director.gd")
const BONUSES := preload("res://scripts/economy/map_bonuses.gd")
const CLOCK_GUARD := preload("res://scripts/systems/integrity_guard.gd")
const MAX_INT: int = 9223372036854775807
const TRANSITION := preload("res://scenes/ui/transition_manager.tscn")
const SUBTITLES := preload("res://scripts/ui/subtitle_manager.gd")
const FIXTURE_PATH := "user://web2_qa_checkpoint.save"

var _failures := 0
var _fade_callback_count := 0


func _ready() -> void:
	var isolated_profile := OS.get_environment("TLS_WEB2_QA_PROFILE")
	var user_dir_norm := OS.get_user_data_dir().replace("\\", "/").to_lower()
	var expected_prefix := isolated_profile.replace("\\", "/").path_join("godot/").to_lower()
	if isolated_profile.is_empty() or not user_dir_norm.begins_with(expected_prefix):
		printerr("WEB2_QA requires an isolated XDG_DATA_HOME matching TLS_WEB2_QA_PROFILE")
		get_tree().quit(2)
		return
	await get_tree().process_frame
	_save_integrity()
	_wallet_and_shop()
	_monotonic_rewards()
	_numeric_boundaries()
	_profile_recovery()
	await _teardown()
	await _ui_teardown()
	print("WEB2_QA failures=", _failures)
	GameManager.quit_game(0 if _failures == 0 else 1)


func _expect(result: bool, label: String) -> void:
	if not result:
		_failures += 1
		printerr("WEB2_QA FAIL ", label)


func _save_integrity() -> void:
	var body := "fixture".to_utf8_buffer()
	_expect(SecurityVault.write_checkpoint(FIXTURE_PATH, body), "authenticated fixture writes")
	_expect(SecurityVault._checkpoint_bytes(FIXTURE_PATH, 0) == body, "authenticated fixture reads")
	var raw := FileAccess.get_file_as_bytes(FIXTURE_PATH)
	if raw.is_empty():
		return
	var altered := raw.duplicate()
	altered[altered.size() - 1] ^= 1
	_expect(_store(FIXTURE_PATH, altered), "corruption fixture writes")
	_expect(SecurityVault._checkpoint_bytes(FIXTURE_PATH, 0).is_empty(), "changed checkpoint refuses authentication")
	_expect(_store(FIXTURE_PATH, raw), "original authenticated fixture restores")
	_expect(not SecurityVault._checkpoint_path_ok("user://nested/../outside.save"), "ambiguous checkpoint path is refused")
	_expect(SecurityVault.save_game({"wallet_paid": ["dup", "dup"]}) == ERR_INVALID_DATA, "duplicate persisted receipt rejected")
	if OS.get_name() == "Linux":
		_expect(SecurityVault._write("/dev/full", body) != OK, "buffered save writes report ENOSPC")


func _store(path: String, data: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	return file != null and file.store_buffer(data)


func _wallet_and_shop() -> void:
	CoinWallet.from_dict({"coins": 25})
	CoinWallet.coins = CoinWallet.MAX_COINS + 1
	_expect(not CoinWallet.try_spend(26) and CoinWallet.get_coins() == 25, "RAM mutation does not grant spendable coins")
	_expect(not CoinWallet.try_spend(0) and not CoinWallet.try_spend(-1), "nonpositive spend rejected")
	CoinWallet.add(MAX_INT)
	_expect(not CoinWallet.valid_delta(MAX_INT) and CoinWallet.get_coins() == 25, "out-of-range credit is rejected")
	CoinWallet.add(CoinWallet.MAX_COINS)
	_expect(CoinWallet.get_coins() == 25, "credit exceeding remaining capacity is rejected in full")
	CoinWallet.from_dict({"coins": 9000})
	var id := &"upgrade_flashlight_battery"
	var item := ShopService.get_item(id)
	_expect(is_instance_valid(item), "shop fixture exists")
	if item == null:
		return
	var price := item.final_price_coins()
	var nested_buy := func(_balance: int) -> void: ShopService.buy(id)
	CoinWallet.coins_changed.connect(nested_buy, CONNECT_ONE_SHOT)
	ShopService.buy(id)
	ShopService.buy(id)
	_expect(CoinWallet.get_coins() == 9000 - price and UpgradeSystem.is_applied(id), "shop grants one level and debits once")
	UpgradeSystem.from_dict({"applied": [id, id, "invalid", 4]})
	_expect(UpgradeSystem.to_dict().applied == [String(id)], "upgrade restore only accepts unique catalog IDs")
	_expect(FlashlightUpgradeManager.get_cost("battery", 0) == -1, "flashlight cost rejects level zero")
	_expect(not FlashlightUpgradeManager.can_purchase("unknown"), "flashlight purchase rejects unknown track")
	var invalid_price := ShopItem.new()
	invalid_price.price_coins = -1
	invalid_price.discount_percent = -100
	_expect(invalid_price.final_price_coins() == 0, "invalid prices remain unspendable")
	var balance := CoinWallet.get_coins()
	var target := ProjectSettings.globalize_path(SecurityVault.SAVE + ".tmp")
	_expect(DirAccess.make_dir_absolute(target) == OK, "save failure fixture ready")
	_expect(not CoinWallet.try_spend(1) and CoinWallet.get_coins() == balance, "failed write rolls back a spend")
	_expect(not CoinWallet.add_once("zone_test_receipt", 1), "failed write leaves receipt unclaimed")
	_expect(DirAccess.remove_absolute(target) == OK, "save failure fixture removed")
	_expect(CoinWallet.add_once("zone_test_receipt", 1), "same receipt can retry after write failure")
	CoinWallet.from_dict({"coins": balance + 1, "paid": []})
	_expect(not CoinWallet.add_once("zone_test_receipt", 1), "run reset keeps profile receipt")
	var profile := SecurityVault.load_game()
	_expect(profile.get("wallet_paid", []).has("zone_test_receipt"), "receipt persists in authenticated profile")


func _numeric_boundaries() -> void:
	var level: int = NewGamePlus._current_ng_plus
	var modifiers: Array = NewGamePlus.get_active_modifiers()
	NewGamePlus._current_ng_plus = MAX_INT
	_expect(NewGamePlus.get_max_ng_plus() == 3 and SecurityVault.ng_snapshot().get("runs", []).is_empty(), "fresh profile has no banked runs")
	_expect(NewGamePlus.enforce_bounds() and NewGamePlus.get_current_ng_plus() == 0, "NG+ restores only earned levels after overflow")
	_expect(not NewGamePlus.activate_ng_plus(), "NG+ refuses a level without a completed run")
	NewGamePlus._current_ng_plus = -1
	_expect(NewGamePlus.enforce_bounds() and NewGamePlus.get_current_ng_plus() == 0, "NG+ negative level clamps to zero")
	NewGamePlus._current_ng_plus = level
	NewGamePlus._active_modifiers = modifiers

	CoinWallet.from_dict({"coins": -1})
	_expect(CoinWallet.get_coins() == 0 and not CoinWallet.try_spend(MAX_INT), "negative balance and largest debit cannot underflow")
	CoinWallet.add(25)
	CoinWallet.spend_clamped(MAX_INT)
	_expect(CoinWallet.get_coins() == 25, "out-of-range debit cannot drain the wallet")
	CoinWallet.spend_clamped(CoinWallet.MAX_COINS)
	_expect(CoinWallet.get_coins() == 0, "clamped debit saturates at zero")
	for amount: float in [NAN, INF, -INF]:
		CoinWallet.from_dict({"coins": amount})
		_expect(CoinWallet.get_coins() == 0, "nonfinite wallet input cannot create coins")
		_expect(SecurityVault.save_game({}, {"health": amount}) == ERR_INVALID_DATA, "nonfinite vital cannot persist")
		_expect(CLOCK_GUARD.window_is_off(20.0, amount), "nonfinite wall clock is invalid")
	_expect(CLOCK_GUARD.window_is_off(0.0, 0.0), "empty clock window is invalid")
	_expect(not CLOCK_GUARD.window_is_off(20.0, 25.0), "clock tolerance includes its boundary")
	_expect(CLOCK_GUARD.window_is_off(20.0, 25.01), "clock drift above tolerance is invalid")
	_expect(not CLOCK_GUARD.time_scale_is_invalid(0.4), "finite gameplay hit-stop remains valid")
	for scale: float in [0.0, -1.0, 4.0, NAN, INF]:
		_expect(CLOCK_GUARD.time_scale_is_invalid(scale), "invalid engine scale is clamped by the watchdog")


func _profile_recovery() -> void:
	var primary := SecurityVault.SAVE
	var raw := FileAccess.get_file_as_bytes(primary)
	_expect(raw.size() > 1 and FileAccess.get_file_as_bytes(primary + ".bak") == raw, "current authenticated profile has an matching backup")
	if raw.size() <= 1:
		return
	_expect(_store(primary, raw.slice(0, 1)), "truncated profile fixture writes")
	var recovered := SecurityVault.load_game()
	_expect(SecurityVault.last_load_error == OK and recovered.get("schema") == SecurityVault.PROFILE_SCHEMA \
		and recovered.get("wallet_paid", []).has("zone_test_receipt"), "backup restores the committed schema and receipts")
	_expect(_store(primary, raw), "primary profile restored after test")
	_expect(SecurityVault.save_game({"schema": MAX_INT}) == ERR_INVALID_DATA, "unsupported schema cannot persist")
	_expect(SecurityVault.save_game({"unrecognized_field": true}) == ERR_INVALID_DATA, "unknown profile field cannot persist")


func _monotonic_rewards() -> void:
	var now := 800000
	var ledger := {"max_seen_utc": now, "boot_count": 4, "boot_elapsed_ms": 5000}
	_expect(BONUSES._effective_time(ledger, now + 43200, 6000, 4, now, 5000, now) == 0, "forward wall jump rejected")
	_expect(BONUSES._effective_time(ledger, now - 1, 6000, 4, now, 5000, now) == 0, "backward wall jump rejected")
	_expect(BONUSES._effective_time(ledger, now, 4999, 4, now, 5000, now) == 0, "backward monotonic tick rejected")
	_expect(BONUSES._effective_time(ledger, now + 43200, 1000, 5, now + 43200, 0, now) == now + 1, "reboot credits only observed elapsed time")
	_expect(BONUSES._effective_time(ledger, now + 43200, 43205000, 4, now, 5000, now) == now + 43200, "same boot credits genuine elapsed time")


func _teardown() -> void:
	var fade := FADE.new()
	add_child(fade)
	fade.fade_to(_count_fade, 60.0)
	var tween: Tween = fade._tween
	remove_child(fade)
	fade._exit_tree()
	await get_tree().process_frame
	_expect(not tween.is_valid() and _fade_callback_count == 0, "repeated teardown kills the tween before callback")
	_expect(not fade._busy and fade._overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "teardown releases input block")
	fade.free()
	var settings_before: bool = SettingsManager.get_setting("reduce_time_fx", false)
	SettingsManager.set_setting("reduce_time_fx", false)
	var wow := WOW.new()
	add_child(wow)
	var scale_before := Engine.time_scale
	wow.hit_stop()
	_expect(Engine.time_scale < scale_before, "hit-stop owns a temporary time scale")
	remove_child(wow)
	wow._exit_tree()
	_expect(is_equal_approx(Engine.time_scale, scale_before), "repeated hit-stop teardown restores global time")
	wow.free()
	SettingsManager.set_setting("reduce_time_fx", settings_before)


func _ui_teardown() -> void:
	var button := Button.new()
	add_child(button)
	AntiSlopThemeDirector.apply_button_micro_feel(button)
	button.mouse_entered.emit()
	var hover_tween: Tween = button.get_meta(AntiSlopThemeDirector.BUTTON_TWEEN)
	button.mouse_exited.emit()
	var exit_tween: Tween = button.get_meta(AntiSlopThemeDirector.BUTTON_TWEEN)
	_expect(not hover_tween.is_valid(), "mouse exit cancels the superseded hover tween")
	remove_child(button)
	_expect(not exit_tween.is_valid() and button.modulate == Color.WHITE, "button detachment clears its tween and tint")
	button.free()

	var transition := TRANSITION.instantiate()
	add_child(transition)
	var finished := [false]
	_wait_for_transition(transition, finished)
	var fade_tween: Tween = transition._fade_tween
	remove_child(transition)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not fade_tween.is_valid() and finished[0], "detached transition cancels its fade and releases the awaiting caller")
	transition.free()

	var subtitles := SUBTITLES.new()
	add_child(subtitles)
	await get_tree().process_frame
	subtitles._show("QA caption")
	var hold: Timer = subtitles._hold
	var subscription_count: int = subtitles._subscriptions.size()
	_expect(not hold.is_stopped() and subscription_count > 0, "caption holds a running timer and event connections")
	remove_child(subtitles)
	_expect(hold.is_stopped() and subtitles._subscriptions.is_empty(), "detached caption stops its timer and disconnects events")
	add_child(subtitles)
	await get_tree().process_frame
	_expect(subtitles._subscriptions.size() == subscription_count, "reattached caption reconnects each event exactly once")
	subtitles.free()


func _wait_for_transition(transition: Node, finished: Array) -> void:
	await transition.fade_out(60.0)
	finished[0] = true


func _count_fade() -> void:
	_fade_callback_count += 1
