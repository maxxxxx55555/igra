extends Node

signal availability_changed
signal products_changed(products: Array)
signal purchase_failed(product_id: String, reason: StringName)
signal purchase_granted(product_id: String, coins: int)

const PLUGIN := "GodotGooglePlayBilling"
const PURCHASED := 1
const INAPP := "inapp"

var _client: Object
var _legacy_api := false
var _connecting := false
var _connected := false
var _purchase_id := ""
var _restoring := false
var _handling_purchases := false
var _consuming: Dictionary = {}


func _ready() -> void:
	if OS.get_name() != "Android" or not Engine.has_singleton(PLUGIN):
		return
	var plugin := Engine.get_singleton(PLUGIN)
	if plugin.has_method("queryProductDetails") and plugin.has_method("initPlugin"):
		plugin.call("initPlugin")
		_attach(plugin, false)
	elif plugin.has_method("querySkuDetails"):
		_attach(plugin, true)


func _attach(client: Object, legacy_api: bool) -> void:
	_client = client
	_legacy_api = legacy_api
	if _client is Node:
		add_child(_client)
	if legacy_api:
		_client.connect("connected", _on_connected)
		_client.connect("disconnected", _on_disconnected)
		_client.connect("connect_error", _on_native_error)
		_client.connect("purchases_updated", _on_native_purchases)
		_client.connect("query_purchases_response", _on_native_restore)
		_client.connect("purchase_error", _on_native_error)
		_client.connect("purchase_consumed", _on_consumed)
		_client.connect("purchase_consumption_error", _on_native_consume_error)
		_client.connect("sku_details_query_completed", _on_native_products)
	else:
		_client.connect("connected", _on_connected)
		_client.connect("disconnected", _on_disconnected)
		_client.connect("connect_error", _on_native_error)
		_client.connect("on_purchase_updated", _on_update)
		_client.connect("query_purchases_response", _on_restore)
		_client.connect("consume_purchase_response", _on_consume_response)
		_client.connect("query_product_details_response", _on_products)
	_connect()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and _client != null:
		if _connected:
			restore_pending_purchases()
		else:
			_connect()


func is_available() -> bool:
	return _connected and SecurityVault.integrity_ok and not SecurityVault.save_rejected


func purchase(product_id: String) -> bool:
	if not is_available() or not EconomyManager.COIN_PACKS.has(product_id):
		return false
	if not _purchase_id.is_empty() or _handling_purchases or _restoring:
		return false
	_purchase_id = product_id
	var response: Variant
	if _legacy_api:
		response = _client.call("purchase", product_id)
	else:
		response = _client.call("purchase", product_id, "", "", false)
	if response is Dictionary and int(response.get("response_code", response.get("status", -1))) == 0:
		return true
	_finish_failed(&"purchase_unavailable")
	return false


func restore_pending_purchases() -> bool:
	if not is_available() or _restoring or _handling_purchases or not _purchase_id.is_empty():
		return false
	_restoring = true
	if _legacy_api:
		_client.call("queryPurchases", INAPP)
	else:
		_client.call("queryPurchases", INAPP, false)
	return true


func _connect() -> void:
	if _connecting or _connected or _client == null:
		return
	_connecting = true
	_client.call("startConnection")


func _on_connected() -> void:
	_connecting = false
	_connected = true
	var products := PackedStringArray(EconomyManager.COIN_PACKS.keys())
	if _legacy_api:
		_client.call("querySkuDetails", products, INAPP)
	else:
		_client.call("queryProductDetails", products, INAPP)
	restore_pending_purchases()
	availability_changed.emit()


func _on_disconnected() -> void:
	_connecting = false
	_connected = false
	_restoring = false
	_consuming.clear()
	_finish_failed(&"billing_disconnected")
	availability_changed.emit()


func _on_native_error(_code: int, _message: String) -> void:
	if _connecting:
		_on_disconnected()
	else:
		_finish_failed(&"purchase_failed")


func _on_native_purchases(purchases: Array) -> void:
	_handle_purchases(purchases)
	_purchase_id = ""


func _on_native_restore(response: Dictionary) -> void:
	_on_restore(response)


func _on_update(response: Dictionary) -> void:
	if int(response.get("response_code", -1)) == 0:
		_handle_purchases(response.get("purchases", []))
		_purchase_id = ""
	else:
		_finish_failed(&"purchase_failed")


func _on_restore(response: Dictionary) -> void:
	if int(response.get("response_code", response.get("status", -1))) == 0:
		_handle_purchases(response.get("purchases", []))
	_restoring = false


func _handle_purchases(purchases: Variant) -> void:
	if not is_available() or _handling_purchases or not purchases is Array:
		return
	_handling_purchases = true
	for record: Variant in purchases:
		if record is Dictionary:
			_process_purchase(record)
	_handling_purchases = false


func _process_purchase(record: Dictionary) -> void:
	if not is_same(record.get("purchase_state"), PURCHASED) or not is_same(record.get("quantity", 1), 1):
		return
	var products: Variant = record.get("product_ids", record.get("products"))
	var token: Variant = record.get("purchase_token")
	if not (products is Array or products is PackedStringArray) or products.size() != 1:
		return
	if not token is String or token.is_empty() or token.length() > 4096:
		return
	var product_id: Variant = products[0]
	if not product_id is String or not EconomyManager.COIN_PACKS.has(product_id):
		return
	var digest: String = token.sha256_text()
	if _consuming.has(digest):
		return
	var result := EconomyManager.commit_purchase(product_id, digest)
	if result == EconomyManager.ReceiptResult.REJECTED:
		purchase_failed.emit(product_id, &"purchase_commit_failed")
		return
	_consuming[digest] = true
	_client.call("consumePurchase", token)
	if result == EconomyManager.ReceiptResult.COMMITTED:
		purchase_granted.emit(product_id, EconomyManager.COIN_PACKS[product_id])


func _on_consumed(token: String) -> void:
	_consuming.erase(token.sha256_text())


func _on_native_consume_error(_code: int, _message: String, token: String) -> void:
	_on_consumed(token)


func _on_consume_response(response: Dictionary) -> void:
	_on_consumed(String(response.get("token", "")))


func _on_products(response: Dictionary) -> void:
	if int(response.get("response_code", -1)) == 0:
		_on_native_products(response.get("product_details", []))


func _on_native_products(products: Array) -> void:
	products_changed.emit(products)


func _finish_failed(reason: StringName) -> void:
	if _purchase_id.is_empty():
		return
	var failed_id := _purchase_id
	_purchase_id = ""
	purchase_failed.emit(failed_id, reason)


func _exit_tree() -> void:
	if is_instance_valid(_client):
		_client.call("endConnection")
