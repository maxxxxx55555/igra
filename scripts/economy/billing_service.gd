extends Node
## Ethical, optional Google Play Billing bridge.
## Entitlements and claimed purchase tokens live only inside the HMAC-authenticated
## SecurityVault profile. No grant is acknowledged until that save has succeeded.

signal catalog_updated()
signal purchase_succeeded(sku: String)
signal purchase_failed(sku: String, reason: String)
signal entitlements_changed()

const CONFIG_PATH := "res://data/config/monetization_config.json"
const BRIDGE_NAME := "PlayStoreBilling"
const BILLING_SETTINGS_KEY := "billing"
const MAX_TOKEN_HISTORY := SecurityVault.MAX_IAP_TOKEN_HISTORY
const PURCHASE_TIMEOUT_MS := 180000
const ENTITLEMENT_KEYS := {
	"patron_badge": &"runtime_patron_owned",
	"remove_ad_prompts": &"runtime_ad_free_owned",
}
const NON_CONSUMABLE := "inapp_non_consumable"
const CONSUMABLE := "inapp_consumable"
const EXPECTED_SKUS := {
	"tls_supporter_lantern": NON_CONSUMABLE,
	"tls_remove_ad_prompts": NON_CONSUMABLE,
	"tls_supply_drop_small": CONSUMABLE,
	"tls_supply_drop_large": CONSUMABLE,
}
const EXPECTED_REWARDS := {
	"tls_supporter_lantern": [500, ["patron_badge", "remove_ad_prompts"]],
	"tls_remove_ad_prompts": [0, ["remove_ad_prompts"]],
	"tls_supply_drop_small": [400, []],
	"tls_supply_drop_large": [1200, []],
}
const ALLOWED_ENTITLEMENTS := ["patron_badge", "remove_ad_prompts"]

var _config: Dictionary = {}
var _products: Dictionary = {}
# Only display data comes from Play; purchases and restores always use local _products.
var _store_display: Dictionary = {}
var _entitlements: Array[String] = []
var _claimed_tokens: Array[String] = []
var _granted_once: Array[String] = []
var _bridge: Object
var _catalog_ready := false
var _settling := false
# A checkout in progress is a UI lock. A Play pending order is *not*.
# Persist only SKU hints; grants always require a fresh PURCHASED SDK receipt.
var _pending_orders: Array[String] = []
var _pending_sku := ""
var _deadline_ms := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if _valid_config(raw):
		_config = raw as Dictionary
		# Offline/desktop catalog: honest fallback metadata, never a fake grant.
		for entry: Variant in (_config.get("products", []) as Array):
			if entry is Dictionary:
				var product := entry as Dictionary
				_products[String(product.get("sku", ""))] = product
	else:
		SecurityVault.tamper_detected.emit(&"billing_config_invalid")
	reload_from_vault()
	if OS.get_name() == "Android" and Engine.has_singleton(BRIDGE_NAME):
		_bridge = Engine.get_singleton(BRIDGE_NAME)
		if not is_instance_valid(_bridge):
			return
		for signal_name: String in ["products_loaded", "purchase_completed", "purchase_failed", "purchases_restored"]:
			if _bridge.has_signal(signal_name):
				_bridge.connect(signal_name, _handler_for(signal_name))
		call_deferred("_query_store")


func reload_from_vault() -> void:
	_entitlements.clear()
	_claimed_tokens.clear()
	_granted_once.clear()
	_pending_orders.clear()
	var profile := SecurityVault.load_game()
	for t: String in SecurityVault.claimed_iap_tokens():
		if t.length() == 64 and not _claimed_tokens.has(t) and _claimed_tokens.size() < MAX_TOKEN_HISTORY:
			_claimed_tokens.append(t)
	var settings: Variant = profile.get("settings", {})
	if settings is Dictionary:
		var stored_billing: Variant = (settings as Dictionary).get(BILLING_SETTINGS_KEY, {})
		if stored_billing is Dictionary:
			for sku: String in _string_array(stored_billing.get("pending_skus", [])):
				if EXPECTED_SKUS.has(sku):
					_pending_orders.append(sku)
			var stored_entitlements: Variant = (stored_billing as Dictionary).get("entitlements", [])
			if stored_entitlements is Array:
				for item: Variant in (stored_entitlements as Array):
					if item is String and ALLOWED_ENTITLEMENTS.has(String(item)) and not _entitlements.has(String(item)):
						_entitlements.append(String(item))
			var stored_tokens: Variant = (stored_billing as Dictionary).get("claimed_iap_tokens", [])
			if stored_tokens is Array:
				for item: Variant in (stored_tokens as Array):
					if item is String and (item as String).length() == 64 and not _claimed_tokens.has(String(item)):
						if _claimed_tokens.size() < MAX_TOKEN_HISTORY:
							_claimed_tokens.append(String(item))
			var stored_grants: Variant = (stored_billing as Dictionary).get("granted_once_skus", [])
			if stored_grants is Array:
				for item: Variant in (stored_grants as Array):
					if item is String and EXPECTED_SKUS.has(String(item)) and not _granted_once.has(String(item)):
						_granted_once.append(String(item))
	_guard_entitlements()
	entitlements_changed.emit()


func _guard_entitlements() -> void:
	for right: String in ENTITLEMENT_KEYS:
		SecurityVault.set_guarded_int(ENTITLEMENT_KEYS.get(right), int(_entitlements.has(right)))


func reconcile_entitlements() -> void:
	var owned: Array[String] = []
	for right: String in ENTITLEMENT_KEYS:
		if SecurityVault.get_guarded_int(ENTITLEMENT_KEYS.get(right), 0) == 1:
			owned.append(right)
	if _entitlements.size() != owned.size() or not owned.all(_entitlements.has):
		_entitlements = owned
		SecurityVault.report_ram_tamper(&"entitlement_desync")
		entitlements_changed.emit()


func _release_flow() -> void:
	_pending_sku = ""
	_deadline_ms = 0
	set_process(false)


func _process(_delta: float) -> void:
	if _pending_sku.is_empty():
		return
	if not is_instance_valid(_bridge) or SecurityVault.elapsed_msec() >= _deadline_ms:
		var expired := _pending_sku
		_release_flow()
		purchase_failed.emit(expired, "PURCHASE_TIMEOUT")


func _exit_tree() -> void:
	if is_instance_valid(_bridge):
		for signal_name: String in ["products_loaded", "purchase_completed", "purchase_failed", "purchases_restored"]:
			var handler: Callable = _handler_for(signal_name)
			if _bridge.has_signal(signal_name) and _bridge.is_connected(signal_name, handler):
				_bridge.disconnect(signal_name, handler)
	_release_flow()
	_bridge = null
	_catalog_ready = false
	_settling = false


func _handler_for(signal_name: String) -> Callable:
	match signal_name:
		"products_loaded":
			return Callable(self, "_on_products_loaded")
		"purchase_completed":
			return Callable(self, "_on_purchase_completed")
		"purchase_failed":
			return Callable(self, "_on_bridge_purchase_failed")
		"purchases_restored":
			return Callable(self, "_on_purchases_restored")
	return Callable()


func _bridge_has(method: StringName) -> bool:
	return SecurityVault.bridge_allowed(_bridge, BRIDGE_NAME) and _bridge.has_method(method)


func _query_store() -> void:
	if not _bridge_has(&"queryProducts"):
		return
	var skus: Array[String] = []
	for sku: String in _products.keys():
		skus.append(sku)
	_bridge.call("queryProducts", JSON.stringify(skus))
	if _bridge_has(&"queryOwnedPurchases"):
		_bridge.call("queryOwnedPurchases")


func _valid_config(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var cfg := raw as Dictionary
	var version_value: Variant = cfg.get("version")
	if not (version_value is int or version_value is float) or float(version_value) != 1.0:
		return false
	var entries: Variant = cfg.get("products", [])
	if not entries is Array or (entries as Array).size() != EXPECTED_SKUS.size():
		return false
	var seen: Dictionary = {}
	for entry: Variant in (entries as Array):
		if not entry is Dictionary:
			return false
		var product := entry as Dictionary
		var sku: Variant = product.get("sku", "")
		if not sku is String or not EXPECTED_SKUS.has(String(sku)) or seen.has(String(sku)):
			return false
		seen[String(sku)] = true
		if product.get("type") != EXPECTED_SKUS.get(String(sku)):
			return false
		var price: Variant = product.get("fallback_price", "")
		if not price is String or not (price as String).begins_with("$"):
			return false
		var expected: Array = EXPECTED_REWARDS[sku]
		var rights: Variant = product.get("entitlements")
		if not rights is Array or rights != expected[1]:
			return false
		var once: bool = product.get("type") == NON_CONSUMABLE
		if product.has("grants_coins" if once else "grants_coins_once"):
			return false
		var amount: Variant = product.get("grants_coins_once" if once else "grants_coins")
		if not (amount is int or amount is float) or amount != expected[0]:
			return false
	return true


# Re-read only on a transaction, never trust mutable catalog display data to
# choose the amount, product kind or entitlements after an asynchronous flow.
func _configured_product(sku: String) -> Dictionary:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if not _valid_config(raw):
		return {}
	for entry: Dictionary in raw.get("products", []):
		if entry.get("sku") == sku:
			return entry
	return {}


func is_billing_ready() -> bool:
	return _bridge_has(&"launchPurchase") and _catalog_ready and SecurityVault.grants_allowed()


func is_live_store_ready() -> bool:
	return is_billing_ready() and _bridge.has_method(&"isAvailable") and _bridge.call(&"isAvailable") == true


func has_live_price(sku: String) -> bool:
	var display: Dictionary = _store_display.get(sku, {})
	return display.has("price") and is_live_store_ready()


func get_localized_price(sku: String, fallback: String) -> String:
	var display: Dictionary = _store_display.get(sku, {})
	var price: Variant = display.get("price", "")
	if price is String and not (price as String).is_empty():
		return String(price)
	var product: Dictionary = _products.get(sku, {})
	return String(product.get("fallback_price", fallback))


func get_sku_meta(sku: String) -> Dictionary:
	var stored: Variant = _products.get(sku, {})
	var product: Dictionary = {}
	if stored is Dictionary:
		product = (stored as Dictionary).duplicate(true)
	if product.is_empty():
		return {}
	product["sku"] = sku
	product["price"] = get_localized_price(sku, String(product.get("fallback_price", "")))
	product["title"] = String(product.get("ru_title" if String(LocalizationManager.current_lang) == "ru" else "en_title", sku))
	product["consumable"] = product.get("type") == CONSUMABLE
	product["owned"] = _sku_owned(sku)
	product.merge(_store_display.get(sku, {}), true)
	return product


func catalog() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sku: String in EXPECTED_SKUS:
		var meta := get_sku_meta(sku)
		if not meta.is_empty():
			out.append(meta)
	return out


func _sku_owned(sku: String) -> bool:
	var raw_product: Variant = _products.get(sku, {})
	if not raw_product is Dictionary:
		return false
	var product := raw_product as Dictionary
	if product.get("type") == CONSUMABLE:
		return false
	# Quiet City Pass shares one right with Patron; it is not the entire bundle.
	var rights: Array = product.get("entitlements", [])
	for entitlement: Variant in rights:
		if not has_entitlement(String(entitlement)):
			return false
	return not rights.is_empty()


func buy_sku(sku: String) -> void:
	if not EXPECTED_SKUS.has(sku):
		purchase_failed.emit(sku, "UNKNOWN_SKU")
		return
	if not _pending_sku.is_empty() or _settling:
		purchase_failed.emit(sku, "PURCHASE_BUSY")
		return
	if not _bridge_has(&"launchPurchase") or not SecurityVault.grants_allowed():
		purchase_failed.emit(sku, "STORE_UNAVAILABLE")
		return
	if _sku_owned(sku):
		restore_purchases()
		return
	var product := _configured_product(sku)
	if product.is_empty() or not SecurityVault.can_record_purchase():
		purchase_failed.emit(sku, "VAULT_UNAVAILABLE")
		return
	var nominal := int(product.get("grants_coins", product.get("grants_coins_once", 0)))
	if nominal > CoinWallet.MAX_COINS - CoinWallet.guarded_balance():
		purchase_failed.emit(sku, "WALLET_FULL")
		return
	if (not OS.is_debug_build() or _bridge.has_method(&"isAvailable")) and not has_live_price(sku):
		_query_store()
		purchase_failed.emit(sku, "ITEM_UNAVAILABLE")
		return
	_pending_sku = sku
	_deadline_ms = SecurityVault.elapsed_msec() + PURCHASE_TIMEOUT_MS
	set_process(true)
	_bridge.call("launchPurchase", sku, EXPECTED_SKUS.get(sku) == CONSUMABLE)


func restore_purchases() -> bool:
	# Earned upgrades belong to the local profile, even when Play is offline.
	UpgradeSystem.sync_from_vault()
	if not _bridge_has(&"queryOwnedPurchases") or not SecurityVault.grants_allowed():
		purchase_failed.emit("", "STORE_UNAVAILABLE")
		return false
	_bridge.call("queryOwnedPurchases")
	return true


func has_entitlement(entitlement_id: String) -> bool:
	reconcile_entitlements()
	return _entitlements.has(entitlement_id)


func is_ad_free() -> bool:
	return has_entitlement("remove_ad_prompts") or has_entitlement("patron_badge")


func is_patron() -> bool:
	return has_entitlement("patron_badge")


func _on_products_loaded(products_json: Variant) -> void:
	if not products_json is String or products_json.is_empty() or products_json.length() > 65536:
		return
	var raw: Variant = JSON.parse_string(products_json)
	if not raw is Array or raw.size() > 32:
		return
	var refreshed: Dictionary = {}
	for entry: Variant in (raw as Array):
		if not entry is Dictionary:
			continue
		var item := entry as Dictionary
		var sku: Variant = item.get("sku")
		if not sku is String or not _products.has(sku):
			continue
		var display: Dictionary = {}
		for field: String in ["title", "description", "currency"]:
			var value: Variant = item.get(field)
			if value is String and not (value as String).strip_edges().is_empty():
				display[field] = value
		var price: Variant = item.get("formatted_price", item.get("price"))
		if price is String and not (price as String).strip_edges().is_empty():
			display["price"] = price
			display["formatted_price"] = price
		if not display.is_empty():
			refreshed[sku] = display
	_store_display = refreshed
	_catalog_ready = not refreshed.is_empty()
	catalog_updated.emit()


func _on_bridge_purchase_failed(sku: Variant, error_code: Variant, _message: Variant) -> void:
	var failed_sku: String = sku if sku is String else ""
	var reason: String = error_code if error_code is String and not error_code.is_empty() else "STORE_ERROR"
	if (sku == null or failed_sku == _pending_sku) and reason != "PURCHASE_BUSY":
		_release_flow()
	match reason:
		"USER_CANCELED":
			# purchase_failed is wired to the shop's *error sound* and failure toast.
			return
		"PENDING":
			if EXPECTED_SKUS.has(failed_sku) and not _pending_orders.has(failed_sku):
				var pending := _pending_orders.duplicate()
				pending.append(failed_sku)
				_save_pending(pending)
			return
		"ITEM_ALREADY_OWNED":
			restore_purchases()
			return
	purchase_failed.emit(failed_sku, reason)


func _save_pending(pending: Array[String]) -> void:
	pending.sort()
	if pending == _pending_orders:
		return
	var settings := _current_settings()
	var previous: Variant = settings.get(BILLING_SETTINGS_KEY, {})
	var billing: Dictionary = previous if previous is Dictionary else {}
	billing["pending_skus"] = pending
	settings[BILLING_SETTINGS_KEY] = billing
	if SecurityVault.save_game({"settings": settings}) == OK:
		_pending_orders = pending
	else:
		purchase_failed.emit("", "VAULT_SAVE_FAILED")


func _sdk_match(sku: String, token: String) -> bool:
	if not _bridge_has(&"acknowledgeOrConsume"):
		return false
	if OS.is_debug_build() and not _bridge.has_method("matchesPurchase"):
		return true
	return _bridge_has(&"matchesPurchase") and _bridge.call("matchesPurchase", sku, token) == true


func _on_purchase_completed(sku: Variant, purchase_token: Variant, order_id: Variant) -> void:
	if not sku is String or not EXPECTED_SKUS.has(sku) or not purchase_token is String \
			or purchase_token.strip_edges().is_empty() or purchase_token.length() > 512 \
			or not order_id is String or order_id.length() > 512:
		if sku == null or sku == _pending_sku:
			_release_flow()
		purchase_failed.emit("", "INVALID_PURCHASE")
		return
	if _settling:
		_on_purchase_completed.call_deferred(sku, purchase_token, order_id)
		return
	if not _sdk_match(sku, purchase_token) or not SecurityVault.grants_allowed() or not SecurityVault.bonus_integrity_ok():
		if sku == _pending_sku:
			_release_flow()
		purchase_failed.emit(sku, "VAULT_UNAVAILABLE")
		return
	_settling = true
	if sku == _pending_sku:
		_release_flow()
	_settle_purchase(sku, purchase_token, order_id.strip_edges())
	_settling = false


func _merge_rights(product: Dictionary, entitlements: Array[String]) -> void:
	for right: String in product.get("entitlements", []):
		if ALLOWED_ENTITLEMENTS.has(right) and not entitlements.has(right):
			entitlements.append(right)


func _settle_purchase(sku: String, purchase_token: String, order_id: String) -> void:
	var token_hash := purchase_token.sha256_text()
	var product := _configured_product(sku)
	if product.is_empty():
		purchase_failed.emit(sku, "UNKNOWN_SKU")
		return
	var settings := _current_settings()
	var raw_billing: Variant = settings.get(BILLING_SETTINGS_KEY, {})
	if not raw_billing is Dictionary:
		purchase_failed.emit(sku, "VAULT_UNAVAILABLE")
		return
	var billing := raw_billing as Dictionary
	# Play can omit the order ID. Never share a deduplication key for empty IDs.
	var orders: Variant = billing.get("order_skus", {})
	if not orders is Dictionary:
		purchase_failed.emit(sku, "VAULT_UNAVAILABLE")
		return
	var order_hash := order_id.sha256_text() if not order_id.is_empty() else ""
	var known_order: bool = not order_hash.is_empty() and orders.has(order_hash)
	if known_order and orders[order_hash] != sku:
		purchase_failed.emit(sku, "INVALID_PURCHASE")
		return
	if not order_hash.is_empty():
		orders[order_hash] = sku
		billing["order_skus"] = orders
		settings[BILLING_SETTINGS_KEY] = billing
	if SecurityVault.has_claimed_iap_token(token_hash):
		# Backfill a late order ID before retrying a lost acknowledgement.
		if not order_hash.is_empty() and not known_order and SecurityVault.save_game({"settings": settings}) != OK:
			purchase_failed.emit(sku, "VAULT_SAVE_FAILED")
			return
		if OS.is_debug_build() and not _bridge_has(&"matchesPurchase"):
			SecurityVault.tamper_detected.emit(&"iap_replay")
			purchase_failed.emit(sku, "DUPLICATE_TOKEN")
			return
		if _sdk_match(sku, purchase_token):
			_bridge.call("acknowledgeOrConsume", purchase_token, EXPECTED_SKUS.get(sku) == CONSUMABLE)
		return
	var grants: Array[String] = _string_array(billing.get("granted_once_skus", []))
	var entitlements: Array[String] = _string_array(billing.get("entitlements", []))
	var tokens := SecurityVault.claimed_iap_tokens()
	tokens.append(token_hash)
	# Claim replacement tokens too, even if the order has already paid out.
	var grant_coins := 0
	if product.get("type") == CONSUMABLE:
		if not known_order:
			grant_coins = int(product.grants_coins)
	else:
		_merge_rights(product, entitlements)
		if not grants.has(sku):
			grants.append(sku)
			if not known_order:
				grant_coins = int(product.grants_coins_once)
	billing["entitlements"] = entitlements
	billing["claimed_iap_tokens"] = tokens.slice(-MAX_TOKEN_HISTORY)
	billing["granted_once_skus"] = grants
	var pending := _pending_orders.duplicate()
	pending.erase(sku)
	billing["pending_skus"] = pending
	settings[BILLING_SETTINGS_KEY] = billing
	var start_balance := CoinWallet.guarded_balance()
	if grant_coins > CoinWallet.MAX_COINS - start_balance:
		purchase_failed.emit(sku, "WALLET_FULL")
		return
	var expected := start_balance + grant_coins
	var err := SecurityVault.claim_iap_token(token_hash, {"coins": expected, "settings": settings}, sku, purchase_token)
	if err != OK:
		purchase_failed.emit(sku, "DUPLICATE_TOKEN" if err == ERR_ALREADY_EXISTS else "VAULT_SAVE_FAILED")
		return
	_pending_orders = pending
	var rights_changed := _entitlements != entitlements
	_entitlements = entitlements
	_guard_entitlements()
	_claimed_tokens = SecurityVault.claimed_iap_tokens()
	_granted_once = grants
	if grant_coins > 0:
		CoinWallet.apply_saved_balance(expected)
	if CoinWallet.get_coins() != expected:
		purchase_failed.emit(sku, "WALLET_SAVE_FAILED")
		return
	if rights_changed:
		entitlements_changed.emit()
	if not known_order:
		purchase_succeeded.emit(sku)
	# Never acknowledge before both the entitlement ledger and wallet are durable.
	if _sdk_match(sku, purchase_token):
		_bridge.call("acknowledgeOrConsume", purchase_token, product.get("type") == CONSUMABLE)


func _on_purchases_restored(owned_skus_json: Variant) -> void:
	if _settling:
		_on_purchases_restored.call_deferred(owned_skus_json)
		return
	if not SecurityVault.bridge_allowed(_bridge, BRIDGE_NAME) or not SecurityVault.grants_allowed() \
			or not SecurityVault.bonus_integrity_ok():
		return
	if not owned_skus_json is String or owned_skus_json.is_empty() or owned_skus_json.length() > 4096:
		return
	var raw: Variant = JSON.parse_string(owned_skus_json)
	if not raw is Array or raw.size() > 32:
		return
	var settings := _current_settings()
	var raw_billing: Variant = settings.get(BILLING_SETTINGS_KEY, {})
	if not raw_billing is Dictionary:
		purchase_failed.emit("", "VAULT_UNAVAILABLE")
		return
	var billing := raw_billing as Dictionary
	var entitlements: Array[String] = _string_array(billing.get("entitlements", []))
	var previous := entitlements.duplicate()
	var pending: Array[String] = []
	for entry: Variant in (raw as Array):
		var sku: Variant = entry.get("sku") if entry is Dictionary else entry
		if not sku is String or not EXPECTED_SKUS.has(sku):
			continue
		if entry is Dictionary and entry.get("pending") == true:
			if not pending.has(sku):
				pending.append(sku)
			continue
		if EXPECTED_SKUS.get(sku) != NON_CONSUMABLE:
			continue
		if _bridge_has(&"ownsProduct"):
			if _bridge.call("ownsProduct", sku) != true:
				continue
		elif not OS.is_debug_build():
			continue
		if sku == _pending_sku:
			_release_flow()
		# A snapshot contains both acknowledged and unsettled permanents.
		# Only a verified receipt may credit coins or mark the bonus delivered.
		_merge_rights(_configured_product(sku), entitlements)
	# Only a successful full ownership snapshot may retire a cancelled order.
	pending.sort()
	if entitlements != previous or pending != _pending_orders:
		billing["pending_skus"] = pending
		billing["entitlements"] = entitlements
		settings[BILLING_SETTINGS_KEY] = billing
		if SecurityVault.save_game({"settings": settings}) != OK:
			purchase_failed.emit("", "VAULT_SAVE_FAILED")
			return
		_pending_orders = pending
	if _entitlements != entitlements:
		_entitlements = entitlements
		_guard_entitlements()
		entitlements_changed.emit()


func _current_settings() -> Dictionary:
	return SecurityVault.settings_snapshot()


func _string_array(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if raw is Array:
		for item: Variant in (raw as Array):
			if item is String and not out.has(String(item)):
				out.append(String(item))
	return out
