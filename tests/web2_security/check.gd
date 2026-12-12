extends Node

const PLAYER_SCENE := preload("res://scenes/player/player_3d.tscn")
const FLASHLIGHT_SCRIPT := preload("res://scripts/player/flashlight.gd")
const FLASHLIGHT_STATS := preload("res://data/balance/flashlight_stats.tres")
const INVENTORY_STATS := preload("res://data/balance/inventory_stats.tres")

class MockPlayBridge:
	extends Node
	signal products_loaded(products_json: String)
	signal purchase_completed(sku: String, purchase_token: String, order_id: String)
	signal purchase_failed(sku: String, error_code: String, message: String)
	signal purchases_restored(owned_skus_json: String)
	var acknowledged: Array = []
	var last_sku := ""
	func queryProducts(_json: String) -> void:
		pass
	func queryOwnedPurchases() -> void:
		pass
	func launchPurchase(sku: String, _consumable: bool) -> void:
		last_sku = sku
	func acknowledgeOrConsume(purchase_token: String, consumable: bool) -> void:
		acknowledged.append({"tok": purchase_token, "consumable": consumable})

class MockAdsBridge:
	extends Node
	signal completed(token: String, earned_reward: bool)
	signal privacy_changed
	var online := true
	var requested := ""
	func isOnline() -> bool:
		return online
	func elapsedMillis() -> int:
		return Time.get_ticks_msec()
	func bootCount() -> int:
		return -1
	func privacyOptionsRequired() -> bool:
		return false
	func requestReward(receipt: String, _unit: String, _test_mode: bool) -> void:
		requested = receipt
	func cancelUnshown(_receipt: String) -> void:
		pass

var _failures: int = 0
var _tamper_events: Array[StringName] = []
var _purchase_failures: Array[Array] = []

func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("WEB2_SECURITY FAIL: ", msg)

func _on_tamper(key: StringName) -> void:
	_tamper_events.append(key)

func _on_purchase_fail(sku: String, reason: String) -> void:
	_purchase_failures.append([sku, reason])

func _ready() -> void:
	await get_tree().process_frame
	_test_catalog_refresh()
	if "--billing-catalog-only" in OS.get_cmdline_user_args():
		print("BILLING_CATALOG skus=4 failures=", _failures)
		get_tree().quit(0 if _failures == 0 else 1)
		return
	SecurityVault.tamper_detected.connect(_on_tamper)
	BillingService.purchase_failed.connect(_on_purchase_fail)
	GameManager.current_state = GameManager.GameState.PLAYING

	await _test_fresh_profile()
	await _test_upgrades_live_and_persist()
	await _test_iap_effects_and_replay()
	_test_ram_tampering()
	_test_clock_rollback()
	_test_atomic_backup_and_sanitization()
	await _test_secret_teardown()

	if BillingService.purchase_failed.is_connected(_on_purchase_fail):
		BillingService.purchase_failed.disconnect(_on_purchase_fail)
	if SecurityVault.tamper_detected.is_connected(_on_tamper):
		SecurityVault.tamper_detected.disconnect(_on_tamper)

	print("WEB2_SECURITY failures=", _failures)
	get_tree().quit(0 if _failures == 0 else 1)

func _test_catalog_refresh() -> void:
	var expected := {
		"tls_supporter_lantern": [false, 500, ["patron_badge", "remove_ad_prompts"]],
		"tls_remove_ad_prompts": [false, 0, ["remove_ad_prompts"]],
		"tls_supply_drop_small": [true, 400, []],
		"tls_supply_drop_large": [true, 1200, []],
	}
	var initial: Dictionary = {}
	var live: Array[Dictionary] = []
	for sku: String in expected:
		initial[sku] = BillingService.get_sku_meta(sku)
		live.append({"sku": sku, "formatted_price": "€2.01", "currency": "EUR",
			"title": "Store " + sku, "description": "Store description",
			"entitlements": [], "grants_coins": 0, "grants_coins_once": 0})
	live.append({"sku": "unknown", "formatted_price": "€0.01"})
	BillingService._on_products_loaded(JSON.stringify(live))
	_expect(BillingService.catalog().size() == expected.size() and BillingService.get_sku_meta("unknown").is_empty(),
		"catalog ignores unknown products")
	for sku: String in expected:
		var meta := BillingService.get_sku_meta(sku)
		var reward: Array = expected[sku]
		var amount_field := "grants_coins" if reward[0] else "grants_coins_once"
		_expect(meta.get("consumable") == reward[0] and meta.get(amount_field, -1) == reward[1]
			and meta.get("entitlements") == reward[2], sku + " keeps its configured rewards")
		var original: Dictionary = initial[sku]
		for field: String in original:
			if field not in ["price", "title", "description"]:
				_expect(meta.get(field) == original[field], sku + " keeps " + field)
		_expect(meta.get("price") == "€2.01" and meta.get("currency") == "EUR"
			and meta.get("title") == "Store " + sku and meta.get("description") == "Store description",
			sku + " merges localized store display fields")
	BillingService._on_products_loaded('[{"sku":"tls_supply_drop_small","price":"€2.02"}]')
	var partial := BillingService.get_sku_meta("tls_supply_drop_small")
	var original_small: Dictionary = initial["tls_supply_drop_small"]
	_expect(partial.get("price") == "€2.02" and partial.get("title") == original_small.get("title")
		and partial.get("description") == original_small.get("description"), "partial display falls back per field")
	_expect(BillingService.get_sku_meta("tls_supporter_lantern") == initial["tls_supporter_lantern"],
		"unfetched product retains its complete local definition")
	# Exercise existing purchase/restore tests against the refreshed, not just offline, catalog.
	BillingService._on_products_loaded(JSON.stringify(live))

func _test_fresh_profile() -> void:
	_expect(SecurityVault.integrity_ok and not SecurityVault.save_rejected, "fresh profile boots with valid manifest")
	_expect(FileAccess.file_exists(SecurityVault.KEY_FILE), "atomic master key file created")
	_expect(not FileAccess.file_exists(SecurityVault.KEY_FILE + ".tmp"), "key staging temp file removed after atomic rename")
	SaveSystem.save_all()
	_expect(SaveSystem.has_save() and SaveSystem.load_all(), "fresh profile saves and reloads cleanly")

func _test_upgrades_live_and_persist() -> void:
	var flash_stats: FlashlightStats = FLASHLIGHT_STATS
	var inv_stats: InventoryStats = INVENTORY_STATS

	var player := PLAYER_SCENE.instantiate()
	add_child(player)
	var fl_light := PointLight2D.new()
	fl_light.set_script(FLASHLIGHT_SCRIPT)
	fl_light.stats = flash_stats
	add_child(fl_light)
	await get_tree().process_frame

	SaveSystem.reset_all()
	CoinWallet.add(20000)
	var base_energy_3d: float = player.flashlight.light_energy
	var base_energy_2d: float = flash_stats.energy_on
	var base_drain_2d: float = flash_stats.drain_per_sec
	var base_cap: float = inv_stats.capacity_kg
	var base_slots: int = inv_stats.base_slots
	var base_inv_slots: int = InventoryManager.slots.size()

	# Measure 3D drain before upgrade
	player.gameplay_active = true
	player.flashlight_enabled = true
	player.set("battery", 80.0)
	var saved_pos: Vector3 = player.global_position
	player.global_position = Vector3(9000.0, 0.0, 9000.0)
	player.call("_update_battery", 1.0)
	var drop_before: float = 80.0 - float(player.get("battery"))
	player.global_position = saved_pos

	ShopService.buy(&"upgrade_flashlight_brightness")
	_expect(UpgradeSystem.is_applied(&"upgrade_flashlight_brightness"), "brightness upgrade applied")
	_expect(is_equal_approx(flash_stats.energy_on, base_energy_2d + 0.25), "2D energy_on increased immediately")
	_expect(is_equal_approx(player.flashlight.light_energy, base_energy_3d * 1.25), "3D flashlight energy boosted 1.25x live")

	ShopService.buy(&"upgrade_flashlight_battery")
	_expect(UpgradeSystem.is_applied(&"upgrade_flashlight_battery"), "battery upgrade applied")
	_expect(is_equal_approx(flash_stats.drain_per_sec, base_drain_2d - 0.88), "2D drain_per_sec reduced immediately")
	player.set("battery", 80.0)
	player.global_position = Vector3(9000.0, 0.0, 9000.0)
	player.call("_update_battery", 1.0)
	var drop_after: float = 80.0 - float(player.get("battery"))
	player.global_position = saved_pos
	_expect(drop_after < drop_before * 0.80, "3D battery drain reduced immediately (%s -> %s)" % [drop_before, drop_after])

	ShopService.buy(&"upgrade_backpack_capacity")
	_expect(UpgradeSystem.is_applied(&"upgrade_backpack_capacity"), "capacity upgrade applied")
	_expect(is_equal_approx(inv_stats.capacity_kg, base_cap + 10.0), "inventory capacity_kg +10 live")

	ShopService.buy(&"upgrade_backpack_slots")
	_expect(UpgradeSystem.is_applied(&"upgrade_backpack_slots"), "slots upgrade applied")
	_expect(inv_stats.base_slots == base_slots + 4 and InventoryManager.slots.size() == base_inv_slots + 4, "inventory slots expanded live (+4)")

	# Save -> wipe runtime -> reload -> verify all 4 persist and reapply
	SaveSystem.save_all()
	UpgradeSystem.reset()
	InventoryManager.from_dict({})
	_expect(is_equal_approx(inv_stats.capacity_kg, base_cap) and InventoryManager.slots.size() == base_slots, "runtime reset clears stats before load")
	_expect(SaveSystem.load_all(), "SaveSystem loads saved upgrades")
	_expect(UpgradeSystem.is_applied(&"upgrade_flashlight_brightness") and UpgradeSystem.is_applied(&"upgrade_flashlight_battery") \
		and UpgradeSystem.is_applied(&"upgrade_backpack_capacity") and UpgradeSystem.is_applied(&"upgrade_backpack_slots"), "all 4 upgrades persisted across reload")
	_expect(is_equal_approx(flash_stats.energy_on, base_energy_2d + 0.25), "energy_on persisted across reload")
	_expect(is_equal_approx(flash_stats.drain_per_sec, base_drain_2d - 0.88), "drain_per_sec persisted across reload")
	_expect(is_equal_approx(inv_stats.capacity_kg, base_cap + 10.0), "capacity_kg persisted across reload")
	_expect(inv_stats.base_slots == base_slots + 4 and InventoryManager.slots.size() == base_slots + 4, "backpack slots persisted across reload")
	_expect(is_equal_approx(player.flashlight.light_energy, base_energy_3d * 1.25), "3D flashlight energy persisted")

	fl_light.queue_free()
	player.queue_free()
	await get_tree().process_frame

func _test_iap_effects_and_replay() -> void:
	var mock_bill := MockPlayBridge.new()
	add_child(mock_bill)
	var old_bridge = BillingService._bridge
	BillingService._bridge = mock_bill

	var player := PLAYER_SCENE.instantiate()
	add_child(player)
	var fl_light := PointLight2D.new()
	fl_light.set_script(FLASHLIGHT_SCRIPT)
	fl_light.stats = FLASHLIGHT_STATS
	add_child(fl_light)
	await get_tree().process_frame

	var c0 := CoinWallet.get_coins()
	BillingService._on_purchase_completed("tls_supply_drop_small", "rec_small_001", "ord_1")
	_expect(CoinWallet.get_coins() == c0 + 400, "small supply drop grants exact +400 coins")

	BillingService._on_purchase_completed("tls_supply_drop_large", "rec_large_001", "ord_2")
	_expect(CoinWallet.get_coins() == c0 + 1600, "large supply drop grants exact +1200 coins")

	# Duplicate IAP replay blocked even if RAM cache wiped
	_tamper_events.clear()
	_purchase_failures.clear()
	BillingService._claimed_tokens.clear()
	BillingService._on_purchase_completed("tls_supply_drop_small", "rec_small_001", "ord_1")
	_expect(CoinWallet.get_coins() == c0 + 1600, "duplicate IAP replay grants 0 extra coins")
	_expect(_tamper_events.has(&"iap_replay"), "IAP replay emits tamper_detected")
	_expect(not _purchase_failures.is_empty(), "IAP replay fails purchase")

	# Patron lantern tint + persisted Patron + ad-free flags
	BillingService._on_purchase_completed("tls_supporter_lantern", "rec_patron_001", "ord_3")
	await get_tree().process_frame
	_expect(CoinWallet.get_coins() == c0 + 2100, "supporter lantern grants +500 once")
	_expect(BillingService.is_patron() and BillingService.is_ad_free(), "supporter lantern sets Patron and ad-free")
	_expect(player.flashlight.light_color.is_equal_approx(Color("#f0c46c")), "3D flashlight receives Patron #f0c46c tint")
	_expect(fl_light.color.is_equal_approx(Color("#ffd98e")), "2D flashlight receives Patron #ffd98e tint")

	# Persist & reload Patron status
	BillingService._entitlements.clear()
	BillingService.reload_from_vault()
	_expect(BillingService.is_patron() and BillingService.is_ad_free(), "Patron and ad-free flags persist in SecurityVault")

	# Remove ad prompts enables instant ad-free map supply claim even when online
	var mock_ads := MockAdsBridge.new()
	add_child(mock_ads)
	var old_ads = MapBonuses._bridge
	MapBonuses._bridge = mock_ads
	_expect(not MapBonuses.supply_requires_ad(), "ad-free disables ad prompt on online map supply")
	BillingService._entitlements.clear()
	BillingService._on_purchase_completed("tls_remove_ad_prompts", "rec_noads_001", "ord_4")
	_expect(BillingService.is_ad_free() and not MapBonuses.supply_requires_ad(), "tls_remove_ad_prompts enables ad-free supply")
	var pre_sup := CoinWallet.get_coins()
	_expect(MapBonuses.claim_supply() and CoinWallet.get_coins() == pre_sup + MapBonuses.supply_coins(), "ad-free claim_supply grants coins directly")

	MapBonuses._bridge = old_ads
	mock_ads.queue_free()
	BillingService._bridge = old_bridge
	mock_bill.queue_free()
	fl_light.queue_free()
	player.queue_free()
	await get_tree().process_frame

func _test_ram_tampering() -> void:
	UpgradeSystem.reset()
	_tamper_events.clear()
	var base_cap := float(INVENTORY_STATS.capacity_kg)
	UpgradeSystem._applied[&"upgrade_backpack_capacity"] = true
	var applied_flag := UpgradeSystem.is_applied(&"upgrade_backpack_capacity")
	_expect(not applied_flag, "RAM-edited free upgrade is rejected")
	_expect(_tamper_events.has(&"upgrade_ram_tamper"), "RAM upgrade edit emits tamper_detected(&upgrade_ram_tamper)")
	_expect(is_equal_approx(INVENTORY_STATS.capacity_kg, base_cap), "RAM tamper reverts inventory capacity")

	_tamper_events.clear()
	var c := CoinWallet.get_coins()
	CoinWallet.coins = c + 5000
	_expect(CoinWallet.get_coins() == c and _tamper_events.has(&"coin_wallet_ram_desync"), "CoinWallet RAM edit caught and reverted")

func _test_clock_rollback() -> void:
	_tamper_events.clear()
	var wm := SecurityVault.clock_watermark_utc()
	_expect(wm > 0, "clock watermark committed after supply claim")
	_expect(not SecurityVault.check_clock(wm - 300), "rollback behind watermark rejected")
	_expect(_tamper_events.has(&"clock_tamper"), "clock rollback emits tamper_detected(&clock_tamper)")
	var orig_wall := MapBonuses._wall_at_start
	MapBonuses._wall_at_start -= 3600
	_tamper_events.clear()
	_expect(MapBonuses.supply_wait() == -1 and not MapBonuses.claim_supply() and _tamper_events.has(&"clock_tamper"), "MapBonuses blocks claim and emits clock_tamper on clock jump")
	MapBonuses._wall_at_start = orig_wall

func _test_atomic_backup_and_sanitization() -> void:
	var vault_script := preload("res://scripts/autoload/SecurityVault.gd")
	_expect(vault_script._pepper_bytes().get_string_from_ascii().sha256_text() == "d30a0f0b198bd63c2aded05124a3dd86c9753cc8b09b318b58d746822b9c54b3", "runtime pepper bytes preserve exact LSV1 digest")
	for bad: float in [NAN, INF, -INF, -1.0, 1000.0]:
		_expect(SecurityVault.save_game({}, {"health": bad}) == ERR_INVALID_DATA, "vault rejects invalid health %s" % str(bad))
		_expect(not SaveSystem._valid_checkpoint({"version": SaveSystem.SAVE_VERSION, "vitals": {"hp": bad, "stamina": 10, "battery": 50}}), "SaveSystem rejects out-of-bounds/nonfinite hp %s" % str(bad))
	_expect(SecurityVault.save_game({"coins": -5}) == ERR_INVALID_DATA, "vault rejects negative coins")
	_expect(not SaveSystem._valid_checkpoint({"version": SaveSystem.SAVE_VERSION, "wallet": {"coins": NAN}}), "SaveSystem rejects NaN coins")

	# Atomic rotating .bak crash recovery vs HMAC rejection on edited primary
	_expect(SecurityVault.save_game({"coins": 321}) == OK, "vault saves gen 1 (321)")
	var gen1 := FileAccess.get_file_as_bytes(SecurityVault.SAVE)
	_expect(SecurityVault.save_game({"coins": 654}) == OK, "vault saves gen 2 (654)")
	_expect(FileAccess.file_exists(SecurityVault.SAVE + ".bak"), "rotating .bak created")
	_expect(FileAccess.get_file_as_bytes(SecurityVault.SAVE + ".bak") == gen1, ".bak holds previous valid vault")

	# Truncated primary (mid-write crash) with mirror removed -> auto-recovers from .bak
	var mirror_path := ProjectSettings.globalize_path(SecurityVault.SAVE + ".mirror")
	var gen2 := FileAccess.get_file_as_bytes(SecurityVault.SAVE)
	if FileAccess.file_exists(SecurityVault.SAVE + ".mirror"):
		DirAccess.remove_absolute(mirror_path)
	var tf := FileAccess.open(SecurityVault.SAVE, FileAccess.WRITE)
	tf.store_buffer(gen2.slice(0, 4))
	tf.close()
	var rec := SecurityVault.load_game()
	_expect(SecurityVault.last_load_error == OK and not SecurityVault.save_rejected and int(rec.get("coins", 0)) == 321, "truncated primary recovers cleanly from .bak")

	# Edited full-sized primary must NEVER bypass HMAC using .bak or .mirror
	var wf := FileAccess.open(SecurityVault.SAVE, FileAccess.WRITE)
	var edited := gen2.duplicate()
	edited[edited.size() - 1] ^= 0xFF
	wf.store_buffer(edited)
	wf.close()
	SecurityVault.save_rejected = false
	SecurityVault.load_game()
	_expect(SecurityVault.save_rejected and SecurityVault.last_load_error == ERR_FILE_CORRUPT, "edited full-size primary rejects HMAC even when .bak exists")

func _test_secret_teardown() -> void:
	for i in 2:
		var s := preload("res://scenes/props/secret.tscn").instantiate()
		add_child(s)
		await get_tree().process_frame
		s.queue_free()
		await get_tree().process_frame
	await get_tree().process_frame
