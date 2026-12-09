class_name ShopItem
extends Resource
enum Kind { COIN_PACK, UPGRADE, SKIN, BUNDLE }
@export var id: StringName
@export var kind: Kind
@export var display_name: String
@export var description: String = ""
@export var icon: Texture2D
@export var price_coins: int = 0
@export var discount_percent: int = 0
@export var coins_granted: int = 0
@export var bundle_contents: Array[StringName] = []
## Optional ethical Google Play SKU. Empty means the item is bought with earned coins.
@export var sku: String = ""
func is_iap() -> bool:
	return not sku.is_empty() and sku.begins_with("tls_")
func final_price_coins() -> int:
	var price := clampi(price_coins, 0, CoinWallet.MAX_COINS)
	var discount := clampi(discount_percent, 0, 100)
	return roundi(price * (1.0 - discount / 100.0))
