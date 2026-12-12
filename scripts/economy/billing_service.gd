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
const MAX_TOKEN_HISTORY := 64
const NON_CONSUMABLE := "inapp_non_consumable"
const CONSUMABLE := "inapp_consumable"
const EXPECTED_SKUS := {
	"tls_supporter_lantern": NON_CONSUMABLE,
	"tls_remove_ad_prompts": NON_CONSUMABLE,
	"tls_supply_drop_small": CONSUMABLE,
	"tls_supply_drop_large": CONSUMABLE,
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


func _ready() -> void:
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
		_bridge.connect("products_loaded", Callable(self, "_on_products_loaded"))
		_bridge.connect("purchase_completed", Callable(self, "_on_purchase_completed"))
		_bridge.connect("purchase_failed", Callable(self, "_on_bridge_purchase_failed"))
		_bridge.connect("purchases_restored", Callable(self, "_on_purchases_restored"))
		call_deferred("_query_store")


func reload_from_vault() -> void:
	_entitlements.clear()
	_claimed_tokens.clear()
	_granted_once.clear()
	var profile := SecurityVault.load_game()
	for t: String in SecurityVault.claimed_iap_tokens():
		if t.length() == 64 and not _claimed_tokens.has(t) and _claimed_tokens.size() < MAX_TOKEN_HISTORY:
			_claimed_tokens.append(t)
	var settings: Variant = profile.get("settings", {})
	if settings is Dictionary:
		var stored_billing: Variant = (settings as Dictionary).get(BILLING_SETTINGS_KEY, {})
		if stored_billing is Dictionary:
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
	entitlements_changed.emit()


func _exit_tree() -> void:
	if is_instance_valid(_bridge):
		for signal_name: String in ["products_loaded", "purchase_completed", "purchase_failed", "purchases_restored"]:
			var handler: Callable = _handler_for(signal_name)
			if _bridge.is_connected(signal_name, handler):
				_bridge.disconnect(signal_name, handler)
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


func _query_store() -> void:
	if not is_instance_valid(_bridge):
		return
	var skus: Array[String] = []
	for sku: String in _products.keys():
		skus.append(sku)
	_bridge.call("queryProducts", JSON.stringify(skus))
	_bridge.call("queryOwnedPurchases")


func _valid_config(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var cfg := raw as Dictionary
	var version_value: Variant = cfg.get("version")
	if not (version_value is int or version_value is float) or int(version_value) != 1:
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
		if product.get("type") != EXPECTED_SKUS[String(sku)]:
			return false
		var price: Variant = product.get("fallback_price", "")
		if not price is String or not (price as String).begins_with("$"):
			return false
		var entitlements: Variant = product.get("entitlements", [])
		if not entitlements is Array or (entitlements as Array).size() > ALLOWED_ENTITLEMENTS.size():
			return false
		for entitlement: Variant in (entitlements as Array):
			if not entitlement is String or not ALLOWED_ENTITLEMENTS.has(String(entitlement)):
				return false
		var coin_fields: Array[String] = []
		if product.get("type") == NON_CONSUMABLE:
			coin_fields.append("grants_coins_once")
		else:
			coin_fields.append("grants_coins")
		for field: String in coin_fields:
			var amount: Variant = product.get(field, -1)
			if not (amount is int or amount is float):
				return false
			var numeric := float(amount)
			if not is_finite(numeric) or numeric < 0.0 or numeric > 5000.0 or numeric != floorf(numeric):
				return false
	return true


func is_billing_ready() -> bool:
	return is_instance_valid(_bridge) and _catalog_ready and not SecurityVault.save_rejected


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
	for entitlement: Variant in product.get("entitlements", []):
		if has_entitlement(String(entitlement)):
			return true
	return false


func buy_sku(sku: String) -> void:
	if not EXPECTED_SKUS.has(sku):
		purchase_failed.emit(sku, "UNKNOWN_SKU")
		return
	if not is_instance_valid(_bridge):
		purchase_failed.emit(sku, "STORE_UNAVAILABLE")
		return
	_bridge.call("launchPurchase", sku, EXPECTED_SKUS[sku] == CONSUMABLE)


func restore_purchases() -> void:
	if not is_instance_valid(_bridge):
		purchase_failed.emit("", "STORE_UNAVAILABLE")
		return
	_bridge.call("queryOwnedPurchases")


func has_entitlement(entitlement_id: String) -> bool:
	return _entitlements.has(entitlement_id)


func is_ad_free() -> bool:
	return has_entitlement("remove_ad_prompts") or has_entitlement("patron_badge")


func is_patron() -> bool:
	return has_entitlement("patron_badge")


func _on_products_loaded(products_json: String) -> void:
	var raw: Variant = JSON.parse_string(products_json)
	if not raw is Array:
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


func _on_bridge_purchase_failed(sku: String, error_code: String, _message: String) -> void:
	purchase_failed.emit(sku, error_code if not error_code.is_empty() else "STORE_ERROR")


func _on_purchase_completed(sku: String, purchase_token: String, _order_id: String) -> void:
	if _settling or not EXPECTED_SKUS.has(sku) or purchase_token.is_empty() or purchase_token.length() > 512:
		purchase_failed.emit(sku, "INVALID_PURCHASE")
		return
	if not is_instance_valid(_bridge) or SecurityVault.save_rejected or not SecurityVault.integrity_ok:
		purchase_failed.emit(sku, "VAULT_UNAVAILABLE")
		return
	var token_hash := _sha256_hex(purchase_token)
	if SecurityVault.has_claimed_iap_token(token_hash) or _claimed_tokens.has(token_hash):
		SecurityVault.tamper_detected.emit(&"iap_replay")
		purchase_failed.emit(sku, "DUPLICATE_TOKEN")
		_bridge.call("acknowledgeOrConsume", purchase_token, EXPECTED_SKUS[sku] == CONSUMABLE)
		return
	var raw_product: Variant = _products.get(sku, {})
	var product: Dictionary = {}
	if raw_product is Dictionary:
		product = raw_product as Dictionary
	if product.is_empty():
		purchase_failed.emit(sku, "UNKNOWN_SKU")
		return
	_settling = true
	var settings := _current_settings()
	var raw_billing: Variant = settings.get(BILLING_SETTINGS_KEY, {})
	var billing: Dictionary = {}
	if raw_billing is Dictionary:
		billing = raw_billing as Dictionary
	var grants: Array[String] = _string_array(billing.get("granted_once_skus", []))
	var entitlements: Array[String] = _string_array(billing.get("entitlements", []))
	var tokens: Array[String] = _claimed_tokens.duplicate()
	if not tokens.has(token_hash):
		tokens.append(token_hash)
	if tokens.size() > MAX_TOKEN_HISTORY:
		tokens = tokens.slice(tokens.size() - MAX_TOKEN_HISTORY)
	var grant_coins := 0
	if product.get("type") == CONSUMABLE:
		grant_coins = clampi(int(product.get("grants_coins", 0)), 0, CoinWallet.MAX_COINS)
	else:
		if not grants.has(sku):
			grants.append(sku)
			grant_coins = clampi(int(product.get("grants_coins_once", 0)), 0, CoinWallet.MAX_COINS)
		for entitlement: Variant in product.get("entitlements", []):
			var id := String(entitlement)
			if ALLOWED_ENTITLEMENTS.has(id) and not entitlements.has(id):
				entitlements.append(id)
	billing["entitlements"] = entitlements
	billing["claimed_iap_tokens"] = tokens
	billing["granted_once_skus"] = grants
	settings[BILLING_SETTINGS_KEY] = billing
	var start_balance := CoinWallet.guarded_balance()
	var added := mini(grant_coins, CoinWallet.MAX_COINS - start_balance)
	var expected := clampi(start_balance + added, 0, CoinWallet.MAX_COINS)
	var err := SecurityVault.claim_iap_token(token_hash, {"coins": expected, "settings": settings})
	if err != OK:
		_settling = false
		purchase_failed.emit(sku, "DUPLICATE_TOKEN" if err == ERR_ALREADY_EXISTS else "VAULT_SAVE_FAILED")
		return
	CoinWallet.apply_saved_balance(expected)
	if CoinWallet.get_coins() != expected:
		_settling = false
		purchase_failed.emit(sku, "WALLET_SAVE_FAILED")
		return
	_entitlements = entitlements
	_claimed_tokens = SecurityVault.claimed_iap_tokens()
	_granted_once = grants
	_settling = false
	entitlements_changed.emit()
	purchase_succeeded.emit(sku)
	# Never acknowledge before both the entitlement ledger and wallet are durable.
	_bridge.call("acknowledgeOrConsume", purchase_token, product.get("type") == CONSUMABLE)


func _on_purchases_restored(owned_skus_json: String) -> void:
	var raw: Variant = JSON.parse_string(owned_skus_json)
	if not raw is Array:
		return
	var settings := _current_settings()
	var raw_billing: Variant = settings.get(BILLING_SETTINGS_KEY, {})
	var billing: Dictionary = {}
	if raw_billing is Dictionary:
		billing = raw_billing as Dictionary
	var entitlements: Array[String] = _string_array(billing.get("entitlements", []))
	var changed := false
	for entry: Variant in (raw as Array):
		var sku := ""
		if entry is Dictionary:
			sku = String((entry as Dictionary).get("sku", ""))
		else:
			sku = String(entry)
		if not EXPECTED_SKUS.has(sku) or EXPECTED_SKUS[sku] != NON_CONSUMABLE:
			continue
		var raw_product: Variant = _products.get(sku, {})
		if not raw_product is Dictionary:
			continue
		for entitlement: Variant in (raw_product as Dictionary).get("entitlements", []):
			var id := String(entitlement)
			if ALLOWED_ENTITLEMENTS.has(id) and not entitlements.has(id):
				entitlements.append(id)
				changed = true
	if not changed:
		return
	billing["entitlements"] = entitlements
	settings[BILLING_SETTINGS_KEY] = billing
	if SecurityVault.save_game({"settings": settings}) != OK:
		purchase_failed.emit("", "VAULT_SAVE_FAILED")
		return
	_entitlements = entitlements
	entitlements_changed.emit()


func _current_settings() -> Dictionary:
	var profile := SecurityVault.load_game()
	var settings: Variant = profile.get("settings", {})
	if settings is Dictionary:
		return (settings as Dictionary).duplicate(true)
	return {}


func _sha256_hex(text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(text.to_utf8_buffer())
	return context.finish().hex_encode()


func _string_array(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if raw is Array:
		for item: Variant in (raw as Array):
			if item is String and not out.has(String(item)):
				out.append(String(item))
	return out
