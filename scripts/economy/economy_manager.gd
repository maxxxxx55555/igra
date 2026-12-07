extends Node

signal upgrade_purchased(track: StringName)

enum ReceiptResult { REJECTED, COMMITTED, ALREADY_COMMITTED }

const COIN_PACKS := {
	"tls_coins_100": 100,
	"tls_coins_350": 350,
	"tls_coins_900": 900,
	"tls_coins_2200": 2200,
}
const TRACKS := {
	&"flashlight_brightness": preload("res://data/shop/upgrade_flashlight_brightness.tres"),
	&"flashlight_battery": preload("res://data/shop/upgrade_flashlight_battery.tres"),
	&"backpack_capacity": preload("res://data/shop/upgrade_backpack_capacity.tres"),
}
const LANTERN_RECHARGE_RATE := &"lantern_recharge_rate"
const LANTERN_PRICE := 1500
const VERSION := 1
const SETTINGS_KEY := "coin_economy"
const MAX_RECEIPTS := 20000

var _state: Dictionary = {}
var _busy := false


func _ready() -> void:
	var saved: Variant = _verified_settings()
	if saved != null and saved.has(SETTINGS_KEY):
		_state = saved[SETTINGS_KEY]
	UpgradeSystem.apply_all()


func owns_profile_wallet() -> bool:
	return not _state.is_empty()


func get_upgrade_level(track: StringName) -> int:
	var upgrades: Dictionary = _state.get("upgrades", {})
	return 1 if upgrades.has(String(track)) else 0


func get_upgrade_cost(track: StringName) -> int:
	if track == LANTERN_RECHARGE_RATE:
		return LANTERN_PRICE
	var item: ShopItem = TRACKS.get(track)
	return item.final_price_coins() if item != null else 0


func get_lantern_recharge_multiplier() -> float:
	return 1.0 + 0.25 * get_upgrade_level(LANTERN_RECHARGE_RATE)


func buy_upgrade(track: StringName) -> bool:
	var price := get_upgrade_cost(track)
	if _busy or price <= 0 or get_upgrade_level(track) != 0:
		return false
	if TRACKS.has(track) and UpgradeSystem.is_applied(TRACKS[track].id):
		return false
	_busy = true
	var result := _buy_upgrade(track, price)
	_busy = false
	return result


func _buy_upgrade(track: StringName, price: int) -> bool:
	var settings: Variant = _verified_settings()
	var balance := CoinWallet.guarded_balance()
	if settings == null or balance < price:
		return false
	var next_state := _next_state()
	next_state.upgrades[String(track)] = true
	if not _commit(settings, next_state, balance - price):
		return false
	UpgradeSystem.apply_all()
	upgrade_purchased.emit(track)
	return true


## Called by the billing bridge with only the allowlisted product and token digest.
func commit_purchase(product_id: String, receipt_hash: String) -> ReceiptResult:
	if _busy or not COIN_PACKS.has(product_id) or not _valid_digest(receipt_hash):
		return ReceiptResult.REJECTED
	_busy = true
	var result := _commit_purchase(product_id, receipt_hash)
	_busy = false
	return result


func _commit_purchase(product_id: String, receipt_hash: String) -> ReceiptResult:
	var settings: Variant = _verified_settings()
	if settings == null:
		return ReceiptResult.REJECTED
	var next_state := _next_state()
	var receipts: Dictionary = next_state.receipts
	if receipts.has(receipt_hash):
		return ReceiptResult.ALREADY_COMMITTED if receipts[receipt_hash] == product_id else ReceiptResult.REJECTED
	var amount: int = COIN_PACKS[product_id]
	var balance := CoinWallet.guarded_balance()
	if receipts.size() >= MAX_RECEIPTS or balance > CoinWallet.MAX_COINS - amount:
		return ReceiptResult.REJECTED
	receipts[receipt_hash] = product_id
	if not _commit(settings, next_state, balance + amount):
		return ReceiptResult.REJECTED
	return ReceiptResult.COMMITTED


func _next_state() -> Dictionary:
	if _state.is_empty():
		return {"version": VERSION, "receipts": {}, "upgrades": {}}
	return _state.duplicate(true)


func _commit(settings: Dictionary, state: Dictionary, balance: int) -> bool:
	settings[SETTINGS_KEY] = state
	# The versioned SecurityVault checkpoint commits both values with one authenticated
	# write. A failed write leaves the live wallet and receipt ledger untouched.
	if SecurityVault.save_game({"settings": settings, "coins": balance}) != OK:
		return false
	_state = state
	CoinWallet.apply_saved_balance(balance)
	return true


func _verified_settings() -> Variant:
	if not SecurityVault.integrity_ok or SecurityVault.save_rejected:
		return null
	# A backup can recover ordinary gameplay, but cannot authorize a Play consume.
	var raw := SecurityVault._checkpoint_bytes(SecurityVault.SAVE, 0)
	if raw.is_empty():
		return null
	var saved: Variant = bytes_to_var(raw)
	if not saved is Dictionary or not saved.get("settings") is Dictionary:
		return null
	var settings: Dictionary = saved.settings
	if settings.has(SETTINGS_KEY):
		var state: Variant = settings[SETTINGS_KEY]
		if not _valid_state(state) or (not _state.is_empty() and state != _state):
			return null
	elif not _state.is_empty():
		return null
	# Include the entire settings map so an existing profile retains its settings.
	return settings.duplicate(true)


func _valid_state(state: Variant) -> bool:
	if not state is Dictionary or state.get("version") != VERSION:
		return false
	var receipts: Variant = state.get("receipts")
	var upgrades: Variant = state.get("upgrades")
	if not receipts is Dictionary or receipts.size() > MAX_RECEIPTS or not upgrades is Dictionary:
		return false
	for token: Variant in receipts:
		if not token is String or not _valid_digest(token) or not COIN_PACKS.has(receipts[token]):
			return false
	for track: Variant in upgrades:
		if not track is String or get_upgrade_cost(StringName(track)) <= 0 or not is_same(upgrades[track], true):
			return false
	return true


static func _valid_digest(digest: String) -> bool:
	if digest.length() != 64:
		return false
	for index in digest.length():
		var code := digest.unicode_at(index)
		if not ((code >= 48 and code <= 57) or (code >= 97 and code <= 102)):
			return false
	return true
