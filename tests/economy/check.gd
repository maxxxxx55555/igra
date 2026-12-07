extends Node

class FakeBilling:
	extends RefCounted

	signal connected
	signal disconnected
	signal connect_error(code: int, message: String)
	signal on_purchase_updated(response: Dictionary)
	signal query_purchases_response(response: Dictionary)
	signal consume_purchase_response(response: Dictionary)
	signal query_product_details_response(response: Dictionary)

	var consumed: Array[String] = []
	var queries := 0
	var purchases := 0
	var restored: Array = []
	var committed_at_consume := false

	func startConnection() -> void:
		connected.emit()

	func endConnection() -> void:
		pass

	func queryProductDetails(_ids: PackedStringArray, _kind: String) -> void:
		pass

	func queryPurchases(_kind: String, _subscriptions: bool) -> void:
		queries += 1
		query_purchases_response.emit({"response_code": 0, "purchases": restored})

	func purchase(_id: String, _option: String, _offer: String, _personalized: bool) -> Dictionary:
		purchases += 1
		return {"response_code": 0}

	func consumePurchase(token: String) -> void:
		consumed.append(token)
		var raw := SecurityVault._checkpoint_bytes(SecurityVault.SAVE, 0)
		var payload: Dictionary = bytes_to_var(raw)
		var receipts: Dictionary = payload.settings.coin_economy.receipts
		committed_at_consume = receipts.has(token.sha256_text()) and not receipts.has(token)
		consume_purchase_response.emit({"token": token, "response_code": 0})


var failures := 0


func _check(condition: bool, description: String) -> void:
	if not condition:
		printerr("FAIL ", description)
		failures += 1


func _ready() -> void:
	await get_tree().process_frame
	_check(not BillingManager.is_available(), "desktop starts without billing")
	_check(not BillingManager.purchase("tls_coins_100"), "desktop purchase declines")
	_check(not BillingManager.restore_pending_purchases(), "desktop restore declines")

	_test_billing()
	_test_clock()
	print("ECONOMY_RUNTIME failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _receipt(state: int, product: String, token: String) -> Dictionary:
	return {
		"purchase_state": state,
		"product_ids": PackedStringArray([product]),
		"purchase_token": token,
		"quantity": 1,
	}


func _send(client: FakeBilling, records: Array) -> void:
	client.on_purchase_updated.emit({"response_code": 0, "purchases": records})


func _test_billing() -> void:
	var client := FakeBilling.new()
	BillingManager._attach(client, false)
	var initial := CoinWallet.get_coins()
	_check(client.queries == 1 and BillingManager.is_available(), "connection restores")
	_check(not BillingManager.purchase("flashlight_battery"), "money cannot buy upgrades")
	_check(BillingManager.purchase("tls_coins_100"), "coin purchase starts")
	_check(not BillingManager.purchase("tls_coins_350") and client.purchases == 1, "purchase re-entry blocked")
	_send(client, [_receipt(2, "tls_coins_100", "pending"), _receipt(1, "flashlight_battery", "unknown")])
	_check(CoinWallet.get_coins() == initial and client.consumed.is_empty(), "pending and unknown products rejected")

	var stage := ProjectSettings.globalize_path(SecurityVault.SAVE + ".tmp")
	_check(DirAccess.make_dir_absolute(stage) == OK, "disk failure fixture created")
	_send(client, [_receipt(1, "tls_coins_100", "purchase-a")])
	_check(CoinWallet.get_coins() == initial and client.consumed.is_empty(), "save failure rolls back and leaves Play purchase unconsumed")
	_check(DirAccess.remove_absolute(stage) == OK, "disk failure fixture removed")

	client.restored = [_receipt(1, "tls_coins_100", "purchase-a")]
	BillingManager._notification(NOTIFICATION_APPLICATION_RESUMED)
	_check(client.queries == 2 and CoinWallet.get_coins() == initial + 100, "resume grants recovered purchase")
	_check(client.committed_at_consume and client.consumed.size() == 1, "receipt digest persisted before consume")
	EconomyManager._ready()
	_send(client, [_receipt(1, "tls_coins_100", "purchase-a"), _receipt(1, "tls_coins_350", "purchase-a")])
	_check(CoinWallet.get_coins() == initial + 100 and client.consumed.size() == 2, "replay retries consume without regrant or product substitution")

	CoinWallet.coins = initial + 90000
	_check(CoinWallet.get_coins() == initial + 100, "wallet shadow corrects RAM changes")
	CoinWallet.coins = -1
	_check(CoinWallet.get_coins() == initial + 100, "wallet shadow corrects downward changes")
	CoinWallet.from_dict({"coins": initial})
	_check(CoinWallet.get_coins() == initial + 100, "run checkpoint cannot roll back purchased coins")

	CoinWallet.add(10000)
	for track: StringName in [&"flashlight_brightness", &"flashlight_battery", &"backpack_capacity", &"lantern_recharge_rate"]:
		var before := CoinWallet.get_coins()
		var price := EconomyManager.get_upgrade_cost(track)
		_check(price > 0 and EconomyManager.buy_upgrade(track), "upgrade uses coins: %s" % track)
		_check(CoinWallet.get_coins() == before - price and EconomyManager.get_upgrade_level(track) == 1, "upgrade commits with debit: %s" % track)
		_check(not EconomyManager.buy_upgrade(track), "upgrade cannot be bought twice: %s" % track)

	var wallet_before := CoinWallet.get_coins()
	var checkpoint := FileAccess.get_file_as_bytes(SecurityVault.SAVE)
	var altered := checkpoint.duplicate()
	altered[altered.size() - 1] ^= 1
	_check(_write_vault_fixture(altered), "corrupted signature fixture written")
	_send(client, [_receipt(1, "tls_coins_350", "purchase-b"), _receipt(1, "tls_coins_100", "purchase-a")])
	_check(CoinWallet.get_coins() == wallet_before and client.consumed.size() == 2, "corrupted current checkpoint cannot grant or authorize consume")
	_check(_write_vault_fixture(checkpoint), "authenticated checkpoint restored")


func _write_vault_fixture(bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(SecurityVault.SAVE, FileAccess.WRITE)
	if file == null:
		return false
	return file.store_buffer(bytes)


func _test_clock() -> void:
	var start := 200000
	var ledger := {"max_seen_utc": start, "boot_count": 4, "boot_elapsed_ms": 1000}
	_check(MapBonuses._effective_time(ledger, start + 43200, 2000, 4, start, 1000, start) == 0, "live forward wall jump rejected")
	_check(MapBonuses._effective_time(ledger, start - 1, 2000, 4, start, 1000, start) == 0, "wall rollback rejected")
	_check(MapBonuses._effective_time(ledger, start, 999, 4, start, 1000, start) == 0, "monotonic rollback rejected")
	_check(MapBonuses._effective_time(ledger, start + 43200, 2000, 5, start + 43200, 1000, start) == start + 1, "reboot cannot credit unproven wall time")
	_check(MapBonuses._effective_time(ledger, start + 43200, 43201000, 4, start, 1000, start) == start + 43200, "12h monotonic boundary clears")
	var prior_scale := Engine.time_scale
	Engine.time_scale = 30.0
	_check(MapBonuses._effective_time(ledger, start + 1, 2000, 4, start, 1000, start) == start + 1, "engine scale cannot advance cooldown")
	Engine.time_scale = prior_scale
