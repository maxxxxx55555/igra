extends Node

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


class BatteryPlayer:
	extends Node3D

	var hp := 100.0
	var stats: Resource
	var stamina := 100.0
	var battery := 20.0
	var battery_max := 100.0

	func add_battery(amount: float) -> void:
		battery = minf(battery + amount, battery_max)


var failures := 0

func verify(condition: bool, description: String) -> void:
	if not condition:
		printerr("FAIL ", description)
		failures += 1


func _ready() -> void:
	await get_tree().process_frame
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
	verify(supply_ledger.last_supply_utc > 0 and supply_ledger.ad_claim_times.is_empty(), "independent supply receipt")

	var bridge := TestBridge.new()
	MapBonuses._bridge = bridge
	bridge.online = false
	map._refresh_bonus_controls()
	verify(not map._ad_button.visible and not MapBonuses.watch_ad(), "loss of internet hides and blocks ads")
	bridge.online = true
	map._refresh_bonus_controls()
	verify(map._ad_button.visible and not map._ad_button.disabled, "online rewarded action is available")
	verify(MapBonuses.watch_ad(), "explicit tap requests one ad")
	MapBonuses._on_ad_completed(bridge.receipt, true)
	verify(CoinWallet.get_coins() == 1150, "completion without native earned receipt grants nothing")
	for index in range(3):
		verify(MapBonuses.watch_ad(), "eligible ad %d" % index)
		var receipt := bridge.receipt
		bridge.earned = receipt
		MapBonuses._on_ad_completed(receipt, true)
		MapBonuses._process(0.0)
		MapBonuses._on_ad_completed(receipt, true)
		verify(CoinWallet.get_coins() == 1150 + (index + 1) * 200, "grants exactly 200 once")
	verify(MapBonuses.ad_slots() == 0 and not MapBonuses.watch_ad(), "rolling ad cap reached")
	var final_ledger := SecurityVault.bonus_ledger()
	verify(final_ledger.last_supply_utc == supply_ledger.last_supply_utc, "ad leaves supply cooldown intact")
	verify(final_ledger.ad_claim_times.size() == 3 and SecurityVault.bonus_integrity_ok(), "persisted three valid ad receipts")
	var player := BatteryPlayer.new()
	add_child(player)
	player.add_to_group("player")
	# Start a fresh rolling window while keeping the same authenticated profile.
	final_ledger.ad_claim_times = []
	verify(SecurityVault.save_game({"bonus_ledger": final_ledger}) == OK, "test opens a new ad window")
	var before := CoinWallet.get_coins()
	verify(MapBonuses.watch_ad(&"extra_battery"), "battery placement starts with a depleted battery")
	var battery_receipt := bridge.receipt
	MapBonuses._on_ad_completed(battery_receipt, true)
	verify(player.battery == 20.0, "battery requires a native earned receipt")
	verify(MapBonuses.watch_ad(&"extra_battery"), "battery placement may retry")
	battery_receipt = bridge.receipt
	bridge.earned = battery_receipt
	MapBonuses._on_ad_completed(battery_receipt, true)
	MapBonuses._process(0.0)
	MapBonuses._on_ad_completed(battery_receipt, true)
	verify(player.battery == 70.0 and CoinWallet.get_coins() == before, "battery reward applies exactly once without coins")
	verify(SecurityVault.bonus_ledger().last_claim_id == battery_receipt, "battery receipt committed")
	player.free()
	MapBonuses._wall_at_start -= 3600
	verify(MapBonuses.supply_wait() == -1, "live clock jump fails closed")
	print("MAP_BONUS_RUNTIME failures=", failures)
	get_tree().quit(failures)
