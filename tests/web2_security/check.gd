extends Node

const VAULT := preload("res://scripts/autoload/SecurityVault.gd")
const BONUSES := preload("res://scripts/economy/map_bonuses.gd")
const LOG := preload("res://scripts/security/security_log.gd")
const LEADERBOARD := preload("res://scripts/systems/local_leaderboard.gd")
const FIXTURE_ARG := "--web2-security-profile"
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
	var launches := 0
	var catalog_queries := 0
	var restore_queries := 0
	func queryProducts(_json: String) -> void:
		catalog_queries += 1
	func queryOwnedPurchases() -> void:
		restore_queries += 1
	func launchPurchase(sku: String, _consumable: bool) -> void:
		last_sku = sku
		launches += 1
	func acknowledgeOrConsume(purchase_token: String, consumable: bool) -> void:
		acknowledged.append({"tok": purchase_token, "consumable": consumable})

class VerifiedPlayBridge:
	extends MockPlayBridge
	var settled: Dictionary = {}
	var owned: Array[String] = []
	func matchesPurchase(sku: String, receipt: String) -> bool:
		return settled.get(receipt) == sku
	func ownsProduct(sku: String) -> bool:
		return owned.has(sku)


class MockAdsBridge:
	extends Node
	signal completed(token: String, earned_reward: bool)
	signal privacy_changed
	var online := true
	var requested := ""
	var reward_ready := false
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
	func cancelUnshown(receipt: String) -> void:
		if requested == receipt:
			requested = ""
	func takeEarnedReward(receipt: String) -> bool:
		if not reward_ready or receipt != requested:
			return false
		reward_ready = false
		return true

class RetryingAdsBridge:
	extends MockAdsBridge
	var preloading := false
	var cancelled := false
	func requestPreload(_unit: String, _test_mode: bool) -> void:
		preloading = true
	func isPreloadPending() -> bool:
		return preloading
	func cancelPreload() -> void:
		cancelled = true
		preloading = false


var _failures: int = 0
var _vectors: Dictionary = {}
var _active_vector := 0


func _begin(number: int) -> void:
	_active_vector = number
	if not _vectors.has(number):
		_vectors[number] = true


var _tamper_events: Array[StringName] = []
var _purchase_failures: Array[Array] = []

func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		_vectors[_active_vector] = false
		printerr("WEB2_SECURITY FAIL: vector=", _active_vector, " ", msg)

func _on_tamper(key: StringName) -> void:
	_tamper_events.append(key)

func _on_purchase_fail(sku: String, reason: String) -> void:
	_purchase_failures.append([sku, reason])

# Never exercise profile recovery on an owner's active save. Both processes
# fail closed if the desktop test HOME override did not actually take effect.
func _isolated_result() -> int:
	var fixture := DirAccess.create_temp("tls-web2-contracts")
	if fixture == null:
		return 1
	var home := fixture.get_current_dir()
	var env_key := "XDG_DATA_HOME"
	if OS.get_name() == "Windows":
		env_key = "APPDATA"
	elif OS.get_name() == "macOS":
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
	var report := "\n".join(output).replace("\r\n", "\n")
	print(report.strip_edges())
	for problem: String in ["SCRIPT ERROR:", "ERROR:", "ObjectDB instances leaked", "resources still in use"]:
		if report.contains(problem):
			return 1
	return 0 if code == 0 and report.split("\n").has("WEB2_SECURITY vectors=15/15 failures=0") else 1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not OS.is_debug_build() or OS.get_name() not in ["Linux", "Windows", "macOS"]:
		get_tree().quit(1)
		return
	if "--billing-catalog-only" in args:
		_begin(9)
		_test_catalog_refresh()
		print("BILLING_CATALOG skus=4 failures=", _failures)
		GameManager.quit_game(0 if _failures == 0 else 1)
		return
	if args.size() != 2 or args[0] != FIXTURE_ARG:
		GameManager.quit_game(_isolated_result())
		return
	if not OS.get_user_data_dir().simplify_path().begins_with(args[1].simplify_path() + "/"):
		printerr("WEB2_SECURITY FAIL temporary profile unavailable")
		get_tree().quit(1)
		return
	await get_tree().process_frame
	if not is_instance_valid(self) or not is_inside_tree():
		return
	SecurityVault.tamper_detected.connect(_on_tamper)
	BillingService.purchase_failed.connect(_on_purchase_fail)
	GameManager.current_state = GameManager.GameState.PLAYING
	var initial_orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_begin(12)
	_test_fresh_profile()
	SecurityVault.reconcile_economy()
	_expect(_tamper_events.is_empty(), "fresh offline save/load has no guard events")
	_begin(9)
	_test_catalog_refresh()
	_begin(6)
	_test_amounts()
	_test_records_and_counters()
	await _test_upgrades_live_and_persist()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_begin(8)
	_test_store_recovery()
	_begin(13)
	_test_pending_and_owned()
	_begin(14)
	_test_ad_recovery()
	_begin(15)
	_test_go_live_contract()
	_begin(7)
	await _test_iap_effects_and_replay()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_test_receipt_retirement()
	_test_ad_lifecycle()
	_begin(1)
	_test_ram_tampering()
	_begin(2)
	_test_speed_window()
	_begin(3)
	_test_clock_rollback()
	_begin(10)
	_test_release_policy()
	_begin(11)
	_test_android_contract()
	_begin(4)
	_test_atomic_backup_and_sanitization()
	_begin(12)
	await _test_secret_teardown()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_expect(initial_orphans == 0 and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == 0, "no fixture orphans")
	BillingService.purchase_failed.disconnect(_on_purchase_fail)
	SecurityVault.tamper_detected.disconnect(_on_tamper)
	var passed := _vectors.values().count(true)
	print("WEB2_SECURITY vectors=%d/15 failures=%d" % [passed, _failures])
	GameManager.quit_game(0 if _failures == 0 and passed == 15 else 1)


func _test_catalog_refresh() -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BillingService.CONFIG_PATH))
	_expect(BillingService._valid_config(config), "canonical catalog accepted")
	for product: Dictionary in config.products:
		var field := "grants_coins" if product.has("grants_coins") else "grants_coins_once"
		product[field] += 1
		_expect(not BillingService._valid_config(config), "reject altered coin grant")
		product[field] -= 1
		product.entitlements.append("patron_badge")
		_expect(not BillingService._valid_config(config), "reject injected or duplicate rights")
		product.entitlements.pop_back()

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
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(player) or not is_instance_valid(fl_light):
		_expect(false, "upgrade fixture survived startup")
		return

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

	var initial_coins := CoinWallet.get_coins()
	var price := ShopService.get_item(&"upgrade_flashlight_brightness").final_price_coins()
	var repeat := func(_balance: int) -> void: ShopService.buy(&"upgrade_flashlight_brightness")
	CoinWallet.coins_changed.connect(repeat, CONNECT_ONE_SHOT)
	ShopService.buy(&"upgrade_flashlight_brightness")
	ShopService.buy(&"upgrade_flashlight_brightness")
	_expect(CoinWallet.get_coins() == initial_coins - price, "nested and second taps debit once")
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
	SaveSystem.reset_all()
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
	if not is_instance_valid(self) or not is_inside_tree():
		return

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
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(mock_bill) or not is_instance_valid(player) or not is_instance_valid(fl_light):
		_expect(false, "purchase fixture survived startup")
		return

	var c0 := CoinWallet.get_coins()
	var checkpoint_wallet := CoinWallet.to_dict()
	BillingService._on_purchase_completed("tls_supply_drop_small", "rec_small_001", "ord_1")
	_expect(CoinWallet.get_coins() == c0 + 400, "small supply drop grants exact +400 coins")
	CoinWallet.from_dict(checkpoint_wallet)
	_expect(CoinWallet.get_coins() == c0 + 400, "pre-settlement Continue cannot erase credited coins")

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
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(mock_bill) or not is_instance_valid(player) or not is_instance_valid(fl_light):
		_expect(false, "purchase fixture survived settlement")
		return
	_expect(CoinWallet.get_coins() == c0 + 2100, "supporter lantern grants +500 once")
	_expect(BillingService.is_patron() and BillingService.is_ad_free(), "supporter lantern sets Patron and ad-free")
	_expect(player.flashlight.light_color.is_equal_approx(Color("#f0c46c")), "3D flashlight receives Patron #f0c46c tint")
	_expect(fl_light.color.is_equal_approx(Color("#f0c46c")), "2D flashlight receives Patron #f0c46c tint")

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
	if not is_instance_valid(self) or not is_inside_tree():
		return

func _test_ram_tampering() -> void:
	SaveSystem.reset_all()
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
	ProgressTracker.ammo = 30
	_tamper_events.clear()
	SecurityVault._primary[&"runtime_ammo"] = PackedByteArray([99])
	_expect(ProgressTracker.ammo == 30 and _tamper_events.has(&"runtime_ammo"), "RAM-edited ammo reserve is caught and restored")
	ProgressTracker.ammo = 99999
	_expect(ProgressTracker.ammo == ProgressTracker.MAX_AMMO_RESERVE, "ammo reserve stays within its limit")
	ProgressTracker.ammo = 0
	var prior_drain: float = FLASHLIGHT_STATS.drain_per_sec
	var prior_slots: int = INVENTORY_STATS.base_slots
	var prior_guard: PackedByteArray = SecurityVault._shadow.get(SecurityVault.WALLET_BALANCE_KEY)
	var flash: FlashlightStats = FLASHLIGHT_STATS
	var inventory: InventoryStats = INVENTORY_STATS
	flash.drain_per_sec = prior_drain + 0.5
	inventory.base_slots = prior_slots - 1
	BillingService._entitlements.clear()
	_tamper_events.clear()
	SecurityVault.reconcile_economy()
	_expect(FLASHLIGHT_STATS.drain_per_sec == prior_drain and INVENTORY_STATS.base_slots == prior_slots,
		"periodic reconciliation restores the actual resource values")
	_expect(BillingService.is_patron() and BillingService.is_ad_free(), "entitlement snapshot reconciles")
	_expect(_tamper_events.has(&"ram_tamper") and not LOG.read().is_empty(), "guard reports encrypted diagnostic")
	_expect(prior_guard != SecurityVault._shadow.get(SecurityVault.WALLET_BALANCE_KEY), "sweep rotates the XOR pad")

func _test_clock_rollback() -> void:
	_tamper_events.clear()
	var wm := SecurityVault.clock_watermark_utc()
	_expect(wm > 0, "clock watermark committed after supply claim")
	_expect(not SecurityVault.check_clock(wm - 300), "rollback behind watermark rejected")
	_expect(_tamper_events.has(&"clock_tamper"), "clock rollback emits tamper_detected(&clock_tamper)")
	var ledger := {"max_seen_utc": wm, "boot_count": 3, "boot_elapsed_ms": 10000}
	_expect(BONUSES._effective_time(ledger, wm - 1, 11000, 3, wm, 10000, wm) == 0, "backward clock refused")
	_expect(BONUSES._effective_time(ledger, wm + 43200, 11000, 3, wm, 10000, wm) == 0, "unverified forward jump refused")
	_expect(BONUSES._effective_time(ledger, wm + 43200, 43210000, 3, wm, 10000, wm) == wm + 43200, "real same-boot sleep credited")
	_expect(BONUSES._effective_time(ledger, wm + 43200, 1000, 4, wm + 43200, 0, wm) == wm + 1, "restart credits measured time only")
	var orig_wall := MapBonuses._wall_at_start
	MapBonuses._wall_at_start -= 3600
	_tamper_events.clear()
	_expect(MapBonuses.supply_wait() == -1 and not MapBonuses.claim_supply() and _tamper_events.has(&"clock_tamper"), "MapBonuses blocks claim and emits clock_tamper on clock jump")
	MapBonuses._wall_at_start = orig_wall

func _test_atomic_backup_and_sanitization() -> void:
	_expect(VAULT._pepper_bytes().get_string_from_ascii().sha256_text() == "d30a0f0b198bd63c2aded05124a3dd86c9753cc8b09b318b58d746822b9c54b3", "runtime pepper bytes preserve exact LSV1 digest")
	for bad: float in [NAN, INF, -INF, -1.0, 1000.0]:
		_expect(SecurityVault.save_game({}, {"health": bad}) == ERR_INVALID_DATA, "vault rejects invalid health %s" % str(bad))
		_expect(not SaveSystem._valid_checkpoint({"version": SaveSystem.SAVE_VERSION, "vitals": {"hp": bad, "stamina": 10, "battery": 50}}), "SaveSystem rejects out-of-bounds/nonfinite hp %s" % str(bad))
	_expect(SecurityVault.save_game({"coins": -5}) == ERR_INVALID_DATA, "vault rejects negative coins")
	_expect(not SaveSystem._valid_checkpoint({"version": SaveSystem.SAVE_VERSION, "wallet": {"coins": NAN}}), "SaveSystem rejects NaN coins")
	for wrong: Dictionary in [{"power": {"stages": 1}}, {"power": {"stages": {"suburbs": null}}}, {"encyclopedia": {"unlocked": null}}, {"encyclopedia": {"unlocked": [1.5]}},
			{"settings": {"settings": []}}, {"settings": {"settings": {"hardcore": "x"}}}, {"speedrun": {"run_id": 1}}, {"wallet": {"purchase_marker": []}}, {"vitals": 1},
			{"vitals": {"unit": true}}, {"onboard_done": null}]:
		wrong["version"] = SaveSystem.SAVE_VERSION
		_expect(not SaveSystem._valid_checkpoint(wrong), "SaveSystem rejects a wrong type before loading %s" % [wrong])
	_expect(SaveSystem._valid_checkpoint(SaveSystem._live_payload()), "SaveSystem accepts its own checkpoint")

	# Atomic rotating .bak crash recovery vs HMAC rejection on edited primary
	_expect(SecurityVault.save_game({"coins": 321}) == OK, "vault saves gen 1 (321)")
	var gen1 := FileAccess.get_file_as_bytes(SecurityVault.SAVE)
	_expect(SecurityVault.save_game({"coins": 654}) == OK, "vault saves gen 2 (654)")
	_expect(FileAccess.file_exists(SecurityVault.SAVE + ".bak"), "rotating .bak created")
	var current := FileAccess.get_file_as_bytes(SecurityVault.SAVE)
	var key := SecurityVault._master(false)
	var counter := current.decode_s64(4)
	_expect(current.slice(0, 4) == "TLS3".to_ascii_buffer() and gen1.decode_s64(4) + 1 == counter, "CBC profile counter advances")
	_expect(not SecurityVault._verify_checkpoint_blob(SecurityVault.SAVE, key, gen1, counter), "older generation rejected")
	_expect(not SecurityVault._verify_checkpoint_blob(SecurityVault.SAVE, key, gen1, counter - 1, SecurityVault._sha(current)), "prior digest not latest")
	_expect(not SecurityVault._verify_checkpoint_blob(SecurityVault.SAVE, "other installation".sha256_buffer(), current, counter), "unrelated installation not accepted")
	_begin(5)
	_expect(FileAccess.get_file_as_bytes(SecurityVault.SAVE + ".bak") == current, ".bak holds latest committed ledger")

	# Truncated primary (mid-write crash) with mirror removed -> auto-recovers from .bak
	var mirror_path := ProjectSettings.globalize_path(SecurityVault.SAVE + ".mirror")
	var gen2 := FileAccess.get_file_as_bytes(SecurityVault.SAVE)
	if FileAccess.file_exists(SecurityVault.SAVE + ".mirror"):
		DirAccess.remove_absolute(mirror_path)
	var tf := FileAccess.open(SecurityVault.SAVE, FileAccess.WRITE)
	tf.store_buffer(gen2.slice(0, 4))
	tf.close()
	var rec := SecurityVault.load_game()
	_expect(SecurityVault.last_load_error == OK and not SecurityVault.save_rejected and int(rec.get("coins", 0)) == 654, "truncated primary recovers current .bak without losing a credit")
	_expect(FileAccess.get_file_as_bytes(SecurityVault.SAVE) == current, "primary repaired byte-for-byte")
	var primary := ProjectSettings.globalize_path(SecurityVault.SAVE)
	_expect(DirAccess.rename_absolute(primary, primary + ".tmp") == OK, "fixture stopped before primary promotion")
	_expect(int(SecurityVault.load_game().get("coins", 0)) == 654 and FileAccess.get_file_as_bytes(SecurityVault.SAVE) == current, "staged commit completes on restart")
	_begin(4)

	# Edited full-sized primary must NEVER bypass HMAC using .bak or .mirror
	var wf := FileAccess.open(SecurityVault.SAVE, FileAccess.WRITE)
	var edited := gen2.duplicate()
	edited[edited.size() - 1] ^= 0xFF
	wf.store_buffer(edited)
	wf.close()
	SecurityVault.load_game()
	_expect(SecurityVault.save_rejected and SecurityVault.last_load_error == ERR_FILE_CORRUPT, "edited full-size primary rejects HMAC even when .bak exists")

func _test_secret_teardown() -> void:
	for i in 2:
		var s := preload("res://scenes/props/secret.tscn").instantiate()
		add_child(s)
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(s):
			_expect(false, "secret fixture survived startup")
			return
		s.queue_free()
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
	if is_inside_tree():
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return


func _test_amounts() -> void:
	CoinWallet.add(100)
	var baseline := CoinWallet.get_coins()
	for value: Variant in [-1, 0, NAN, INF, -INF, 1.5, null, "2", true, 9223372036854775807]:
		CoinWallet.add(value)
		CoinWallet.spend_clamped(value)
		_expect(not CoinWallet.try_spend(value) and not CoinWallet.add_once("invalid_delta", value), "invalid amount rejected")
		_expect(CoinWallet.get_coins() == baseline, "invalid amount cannot move balance")
	var staging := ProjectSettings.globalize_path(SecurityVault.SAVE + ".tmp")
	_expect(DirAccess.make_dir_absolute(staging) == OK, "unavailable staging fixture")
	_expect(not CoinWallet.try_spend(10) and CoinWallet.get_coins() == baseline, "write failure keeps balance")
	_expect(DirAccess.remove_absolute(staging) == OK, "staging restored")
	_expect(CoinWallet.try_spend(10) and CoinWallet.get_coins() == baseline - 10, "retry succeeds once")
	_expect(CoinWallet.add_once("once_only", 5) and CoinWallet.get_coins() == baseline - 5, "a one-time payment is paid")
	CoinWallet._paid.clear()
	_expect(not CoinWallet.add_once("once_only", 5) and CoinWallet.get_coins() == baseline - 5, "a receipt cleared from memory is not paid again")
	_expect(SecurityVault.save_game({"wallet_paid": []}) == ERR_INVALID_DATA and SecurityVault.committed_receipts().has("once_only"), "a commit cannot drop a receipt")
	_expect(CoinWallet.try_spend(5) and SecurityVault.committed_receipts().has("once_only"), "ordinary spending keeps the receipts")


func _test_records_and_counters() -> void:
	var runs: Array = LocalLeaderboard._runs.duplicate(true)
	LocalLeaderboard._runs.clear()
	LocalLeaderboard.record_run(60.0, 1, 11, "forged")
	_expect(not LocalLeaderboard.has_runs(), "a record names an ending the game has")
	_expect(LEADERBOARD.valid_runs([{"time": 1.0, "kills": 0, "districts": 11, "unix": 1.0, "ending": "x".repeat(4096)}]).is_empty(), "a stored record with an unknown ending is dropped")
	SecurityVault.save_rejected = true
	LocalLeaderboard.record_run(60.0, 1, 11, "hope")
	SecurityVault.save_rejected = false
	_expect(not LocalLeaderboard.has_runs(), "a rejected profile records no run")
	LocalLeaderboard._runs = runs
	var saved := ProgressTracker.to_dict()
	ProgressTracker.from_dict({"kills": NAN, "secrets": INF, "shots": -4, "deaths": "9", "ammo": NAN, "battery_bonus": NAN, "kills_by": {"hound": INF, "tvar": 3}})
	_expect(ProgressTracker.kills == 0 and ProgressTracker.secrets == 0 and ProgressTracker.shots == 0 and ProgressTracker.deaths == 0 and ProgressTracker.ammo == 0, "counters refuse NaN, infinity, negatives and text")
	_expect(ProgressTracker.battery_bonus == 0.0 and ProgressTracker.kills_by == {"tvar": 3}, "battery bonus and kill table stay finite")
	ProgressTracker.raise_battery_bonus(NAN)
	_expect(ProgressTracker.battery_bonus == 0.0, "a NaN bonus is ignored")
	ProgressTracker.from_dict(saved)


func _test_store_recovery() -> void:
	var prior := BillingService._bridge
	var bridge := MockPlayBridge.new()
	add_child(bridge)
	var sku := "tls_supply_drop_small"
	var initial := CoinWallet.get_coins()
	BillingService._bridge = null
	BillingService.buy_sku(sku)
	BillingService.restore_purchases()
	BillingService._on_products_loaded(null)
	BillingService._on_purchases_restored(null)
	BillingService._bridge = bridge
	BillingService.buy_sku(sku)
	BillingService.buy_sku(sku)
	_expect(bridge.launches == 1, "only one purchase UI is active")
	BillingService._on_bridge_purchase_failed(null, null, null)
	BillingService.buy_sku(sku)
	BillingService._on_bridge_purchase_failed(sku, "PENDING", "")
	BillingService.buy_sku(sku)
	BillingService._on_bridge_purchase_failed(sku, "USER_CANCELED", "")
	BillingService.buy_sku(sku)
	BillingService._deadline_ms = 0
	BillingService._process(0.0)
	BillingService.buy_sku(sku)
	BillingService._on_purchase_completed(sku, null, null)
	_expect(bridge.launches == 5 and BillingService._pending_sku.is_empty(), "store failures unlock retry")
	_expect(CoinWallet.get_coins() == initial and bridge.acknowledged.is_empty(), "no payment on missing store data")
	BillingService._bridge = prior
	bridge.queue_free()


func _test_receipt_retirement() -> void:
	var initial := CoinWallet.get_coins()
	for index in SecurityVault.MAX_IAP_TOKEN_HISTORY:
		var digest := ("contract_receipt_%d" % index).sha256_text()
		_expect(SecurityVault.claim_iap_token(digest) == OK, "append receipt")
	_expect(SecurityVault.claimed_iap_tokens().size() == SecurityVault.MAX_IAP_TOKEN_HISTORY, "hot ring stays bounded")
	BillingService.reload_from_vault()
	var first := "rec_small_001".sha256_text()
	_expect(not SecurityVault.claimed_iap_tokens().has(first) and SecurityVault.has_claimed_iap_token(first), "retired receipt survives restart")
	_expect(SecurityVault.claim_iap_token(first) == ERR_ALREADY_EXISTS and CoinWallet.get_coins() == initial, "retired receipt remains spent")


func _test_ad_lifecycle() -> void:
	var old := MapBonuses._bridge
	var bridge := MockAdsBridge.new()
	add_child(bridge)
	MapBonuses._bridge = bridge
	var initial := CoinWallet.get_coins()
	_begin(8)
	bridge.online = false
	_expect(not MapBonuses.watch_ad(), "offline rewarded slot unavailable")
	bridge.online = true
	_expect(MapBonuses.watch_ad(), "ad request starts after reconnect")
	MapBonuses._on_ad_completed(bridge.requested, null)
	_expect(not MapBonuses.ad_in_progress(), "empty completion releases slot")
	_expect(MapBonuses.watch_ad(), "ad request retries")
	MapBonuses._requested_ms = MapBonuses._ticks() - MapBonuses.MAX_SESSION_MS - 1
	MapBonuses._process(0.0)
	_expect(not MapBonuses.ad_in_progress(), "stale session releases slot")
	_begin(7)
	_expect(not BONUSES._watch_window(999, false) and BONUSES._watch_window(1000, false), "production minimum watch time")
	_expect(MapBonuses.watch_ad(), "new eligible session")
	MapBonuses._on_ad_completed(bridge.requested, true)
	_expect(CoinWallet.get_coins() == initial, "no reward without native earned state")
	_expect(MapBonuses.watch_ad() and not MapBonuses.watch_ad(), "one outstanding receipt")
	var issued := bridge.requested
	bridge.reward_ready = true
	MapBonuses._on_ad_completed(issued, true)
	MapBonuses._on_ad_completed(issued, true)
	_expect(CoinWallet.get_coins() == initial + MapBonuses.ad_coins() and not MapBonuses.ad_in_progress(), "earned receipt consumed once")
	MapBonuses._bridge = old
	bridge.queue_free()


func _test_speed_window() -> void:
	var samples := VAULT.SpeedWindow.new()
	for tick in 49:
		samples.observe(tick * 250000, 10000.0 + tick * 0.25, 0.4)
		if tick < 48:
			_expect(not samples.blocked, "not blocked on an isolated outlier")
	_expect(samples.blocked, "three accelerated physics windows suspend grants")
	var fast_clock := VAULT.SpeedWindow.new()
	for tick in 49:
		fast_clock.observe(tick * 250000, 10000.0 + tick * 0.15, 0.15)
	_expect(fast_clock.blocked, "sustained monotonic drift is independently checked")
	for tick in range(49, 65):
		samples.observe(tick * 250000, 10000.0 + tick * 0.25, 0.25)
	_expect(not samples.blocked, "healthy window restores grant eligibility")
	samples.reset()
	for tick in 65:
		var sleep_sec := 3600 if tick >= 25 else 0
		samples.observe(tick * 250000 + sleep_sec * 1000000, 30000.0 + tick * 0.25 + sleep_sec, 0.25)
	_expect(not samples.blocked and samples.strikes == 0, "background gap is not accelerated time")


func _test_release_policy() -> void:
	_expect(not VAULT.permitted_bridge(false, false, false) and not VAULT.permitted_bridge(false, true, false), "release requires real Android singleton")
	_expect(VAULT.permitted_bridge(true, false, false) and VAULT.permitted_bridge(false, true, true), "QA and native release paths")
	_expect(VAULT.identity_mismatch({"package_name": "other"}) and VAULT.identity_mismatch({"debuggable": true}), "verified identity mismatch refuses grants")
	_expect(not VAULT.identity_mismatch({}) and not VAULT.identity_mismatch({"package_name": VAULT.PACKAGE_NAME, "test_keys": true, "play_installer": false}), "unavailable diagnostics and non-Play installers are not proof")


func _test_android_contract() -> void:
	var deps := FileAccess.get_file_as_string("res://android/billing/dependencies.gradle")
	var ads := FileAccess.get_file_as_string("res://android/rewarded/dependencies.gradle")
	var pin := "com.android.billingclient:billing:8.3.0"
	_expect(deps.contains(pin) and deps.contains("strictly '8.3.0'") and ads.contains(pin), "Billing pinned to 8.3.0")
	_expect(not (deps + ads).replace(pin, "").contains("com.android.billingclient:"), "no other Billing generation")
	var export_text := FileAccess.get_file_as_string("res://export_presets.cfg")
	var permissions: Dictionary = {}
	for line: String in export_text.split("\n"):
		if line.begins_with("permissions/") and line.ends_with("=true"):
			permissions[line.trim_prefix("permissions/").trim_suffix("=true")] = true
	_expect(permissions == {"access_network_state": true, "internet": true, "vibrate": true}, "three Android preset permissions")
	var entries := FileAccess.get_file_as_string("res://android/rewarded/manifest-entries.xml")
	var additional: Array[String] = []
	for line: String in entries.split("\n"):
		if line.contains("<uses-permission") and not line.contains('tools:node="remove"'):
			additional.append(line.strip_edges())
	_expect(additional == ['<uses-permission android:name="com.android.vending.BILLING" />'], "only Play billing added")
	var log_source := FileAccess.get_file_as_string("res://scripts/security/security_log.gd")
	_expect(not log_source.contains("const KEY") and log_source.contains("SecurityVault.write_checkpoint"), "no shared log password")


func _test_pending_and_owned() -> void:
	var prior := BillingService._bridge
	var bridge := VerifiedPlayBridge.new()
	add_child(bridge)
	BillingService._bridge = bridge
	bridge.purchase_failed.connect(BillingService._on_bridge_purchase_failed)
	bridge.purchases_restored.connect(BillingService._on_purchases_restored)
	bridge.purchase_completed.connect(BillingService._on_purchase_completed)
	var pass_sku := "tls_remove_ad_prompts"
	var supply := "tls_supply_drop_small"
	var initial := CoinWallet.get_coins()
	_purchase_failures.clear()
	BillingService.buy_sku(pass_sku)
	bridge.purchase_failed.emit(pass_sku, "ITEM_ALREADY_OWNED", "")
	_expect(bridge.restore_queries == 1 and BillingService._pending_sku.is_empty(),
			"already-owned releases checkout and requests Play reconciliation")
	bridge.owned.append(pass_sku)
	bridge.purchases_restored.emit(JSON.stringify(bridge.owned))
	bridge.purchases_restored.emit(JSON.stringify(bridge.owned))
	_expect(BillingService.is_ad_free() and not BillingService.is_patron()
			and not BillingService.get_sku_meta("tls_supporter_lantern").owned,
			"restoring Quiet City twice grants only Quiet City")
	BillingService.buy_sku(supply)
	bridge.purchase_failed.emit(supply, "USER_CANCELED", "")
	_expect(_purchase_failures.is_empty() and BillingService._pending_sku.is_empty(),
			"cancel releases checkout without an error toast")
	BillingService.buy_sku(supply)
	bridge.purchase_failed.emit(supply, "PENDING", "")
	BillingService._pending_orders.clear()
	BillingService.reload_from_vault()
	_expect(BillingService._pending_orders == [supply] and BillingService._pending_sku.is_empty(),
			"pending order survives profile reload without a UI lock")
	bridge.purchases_restored.emit(JSON.stringify([pass_sku, {"sku": supply, "pending": true}]))
	_expect(CoinWallet.get_coins() == initial and bridge.acknowledged.is_empty(),
			"pending snapshot and duplicate permanent restore never mint or acknowledge")
	var order := "settled_supply"
	bridge.settled[order] = supply
	bridge.purchase_completed.emit(supply, order, "")
	_expect(CoinWallet.get_coins() == initial + 400 and bridge.acknowledged.size() == 1,
			"settled order is committed before consumption")
	# Simulate a process restart after the grant but before the SDK confirmed consumption.
	BillingService.reload_from_vault()
	bridge.purchase_completed.emit(supply, order, "")
	_expect(CoinWallet.get_coins() == initial + 400 and bridge.acknowledged.size() == 2
			and bridge.acknowledged.back() == {"tok": order, "consumable": true}
			and BillingService._pending_orders.is_empty() and _purchase_failures.is_empty(),
			"lost consume response retries only settlement, not the wallet grant")
	BillingService.buy_sku(supply)
	bridge.purchase_failed.emit(supply, "PENDING", "")
	bridge.purchases_restored.emit(JSON.stringify(bridge.owned))
	BillingService.reload_from_vault()
	_expect(BillingService._pending_orders.is_empty() and CoinWallet.get_coins() == initial + 400,
			"successful ownership refresh retires a cancelled pending order")
	BillingService._bridge = prior
	bridge.free()


func _test_ad_recovery() -> void:
	var bonus := BONUSES.new()
	add_child(bonus)
	# A removable bridge fixture is not a second boot. Both consumers share
	# one vault: independently flooring the startup wall time on either side
	# of a second boundary can put its watermark ahead of the live autoload.
	bonus._wall_at_start = MapBonuses._wall_at_start
	bonus._ticks_at_start = MapBonuses._ticks_at_start
	bonus._trusted_at_start = MapBonuses._trusted_at_start
	bonus._boot_count = MapBonuses._boot_count
	var bridge := RetryingAdsBridge.new()
	add_child(bridge)
	bonus._bridge = bridge
	bridge.completed.connect(bonus._on_ad_completed)
	var notices: Array[String] = []
	var notice := func(message: String, kind: String) -> void:
		if kind == "info":
			notices.append(message)
	EventBus.toast_requested.connect(notice)
	var initial := CoinWallet.get_coins()
	bridge.online = false
	_expect(not bonus.watch_ad() and not bonus.ad_in_progress() and bridge.preloading
			and not notices.is_empty(), "offline tap informs immediately and creates no receipt")
	bridge.online = true
	bridge.preloading = false
	_expect(bonus.watch_ad(), "reconnected user tap starts a fresh request")
	var first := bridge.requested
	bridge.preloading = true
	bridge.completed.emit(first, false)
	_expect(not bonus.ad_in_progress() and not bonus.watch_ad() and bridge.requested == first,
			"no-fill releases UI and a queued preload never displays an ad")
	bridge.preloading = false
	_expect(bonus.watch_ad() and first != bridge.requested, "next explicit tap uses a fresh nonce")
	bridge.reward_ready = true
	bridge.completed.emit(first, true)
	_expect(bonus.ad_in_progress() and CoinWallet.get_coins() == initial, "stale completion cannot grant")
	var last := bridge.requested
	remove_child(bonus)
	bridge.completed.emit(last, true)
	_expect(bridge.cancelled and bridge.requested.is_empty() and not bonus.ad_in_progress()
			and bridge.completed.get_connections().is_empty() and CoinWallet.get_coins() == initial,
			"teardown cancels native work, disconnects delayed callbacks and mints nothing")
	EventBus.toast_requested.disconnect(notice)
	bonus.free()
	bridge.free()
	_expect(MapBonuses.supply_wait() == 0 and not _tamper_events.has(&"clock_tamper"),
			"ad recovery leaves the live session clock and first supply valid")


func _test_go_live_contract() -> void:
	var cfg := ConfigFile.new()
	_expect(cfg.load("res://export_presets.cfg") == OK, "Android presets parse")
	var android := 0
	var entries := FileAccess.get_file_as_string("res://android/rewarded/manifest-entries.xml")
	var permission := RegEx.create_from_string('<uses-permission[^>]*android:name="([^"]+)"[^>]*/>')
	for section: String in cfg.get_sections():
		if cfg.get_value(section, "platform", "") != "Android":
			continue
		android += 1
		var opts := section + ".options"
		var declared: Array[String] = []
		for option: String in cfg.get_section_keys(opts):
			if option.begins_with("permissions/") and cfg.get_value(opts, option) == true:
				declared.append("android.permission." + option.trim_prefix("permissions/").to_upper())
		for tag: RegExMatch in permission.search_all(entries):
			if not tag.get_string().contains('tools:node="remove"'):
				declared.append(tag.get_string(1))
		declared.sort()
		_expect(declared == ["android.permission.ACCESS_NETWORK_STATE", "android.permission.INTERNET",
				"android.permission.VIBRATE", "com.android.vending.BILLING"], section + " exactly four permissions")
		_expect(cfg.get_value(opts, "gradle_build/min_sdk") == "29"
				and cfg.get_value(opts, "gradle_build/target_sdk") == "36", section + " SDK contract")
	_expect(android == 2, "both APK and AAB presets checked")
	var console := FileAccess.get_file_as_string("res://tools/release/OwnerReleaseConsole.py")
	var guard := FileAccess.get_file_as_string("res://tools/release/play_guard.py")
	var prepare := FileAccess.get_file_as_string("res://tools/release/prepare_rewarded_android.py")
	var bonus := FileAccess.get_file_as_string("res://scripts/economy/map_bonuses.gd")
	var plugin := FileAccess.get_file_as_string("res://android/rewarded/MapRewardAds.java")
	var billing := FileAccess.get_file_as_string("res://android/billing/PlayStoreBilling.java")
	var app_id := "@ANDROID_APP_ID@"
	_expect(console.contains('ads["android_app_id"] = app') and console.contains('ads["android_rewarded_unit_id"] = unit')
			and console.contains('ads["test_mode"] = not live') and entries.count(app_id) == 1 and prepare.contains(app_id)
			and bonus.contains('_config.get("android_rewarded_unit_id"') and bonus.contains('_bridge.call("requestReward"'),
			"owner console supplies app ID via manifest and rewarded unit via config")
	var hardcoded := RegEx.create_from_string("ca-app-pub-[0-9]{16}[~/][0-9]{10}")
	var runtime := bonus + plugin + billing + entries + FileAccess.get_file_as_string("res://scripts/economy/billing_service.gd")
	for result: RegExMatch in hardcoded.search_all(runtime):
		_expect(result.get_string() == "ca-app-pub-3940256099942544/5224354917", "no live AdMob ID in bridge code")
	var credential := RegEx.create_from_string("(?i)(password|api_key|private_key|secret) *[:=] *[\"'][^\"']{8,}[\"']")
	_expect(credential.search(runtime) == null, "no credential literals in billing or ad bridges")
	_expect(console.contains("verify_manifest = play_guard.verify_manifest")
			and guard.contains('!= "8.3.0"')
			and billing.contains(".enableAutoServiceReconnection()")
			and billing.contains("PendingPurchasesParams.newBuilder().enableOneTimeProducts()"),
			"owner verifies Billing 8.3.0 with reconnect and pending purchases enabled")
