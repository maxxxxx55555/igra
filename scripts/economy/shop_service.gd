extends Node
## The two survivor skins and the starter bundle left the catalog on 2026-11-05: they tinted only the 2D player_visual.gd, which the first-person game never shows.
const CATALOG: Array = [
	preload("res://data/shop/upgrade_flashlight_brightness.tres"),
	preload("res://data/shop/upgrade_flashlight_battery.tres"),
	preload("res://data/shop/upgrade_backpack_capacity.tres"),
	preload("res://data/shop/upgrade_backpack_slots.tres"),
	# Optional, diegetic support terminal entries. They never change survival balance.
	preload("res://data/shop/tls_supporter_lantern.tres"),
	preload("res://data/shop/tls_remove_ad_prompts.tres"),
	preload("res://data/shop/tls_supply_drop_small.tres"),
	preload("res://data/shop/tls_supply_drop_large.tres"),
]
var _by_id: Dictionary = {}
var _owned: Dictionary = {}
var _upgrade_prices: Dictionary[StringName, int] = {}
var _purchase_in_progress := false
func _ready() -> void:
	for item: ShopItem in CATALOG:
		if item == null or item.id == &"" or _by_id.has(item.id):
			continue
		_by_id[item.id] = item
		if item.kind == ShopItem.Kind.UPGRADE and not item.is_iap():
			_upgrade_prices[item.id] = item.final_price_coins()


func upgrade_price(id: StringName) -> int:
	var item := get_item(id)
	if item == null or item.id != id or item.is_iap() or item.kind != ShopItem.Kind.UPGRADE:
		return 0
	var quote: int = _upgrade_prices.get(id, 0)
	return quote if quote == item.final_price_coins() and CoinWallet.valid_delta(quote) else 0


func get_item(id: StringName) -> ShopItem:
	return _by_id.get(id, null)
func catalog_by_kind(kind: int) -> Array:
	var out: Array = []
	for it in _by_id.values():
		if (it as ShopItem).kind == kind:
			out.append(it)
	return out
func is_owned(id: StringName) -> bool:
	var item := get_item(id)
	if item != null and item.is_iap():
		return bool(BillingService.get_sku_meta(item.sku).get("owned", false))
	if item != null and item.kind == ShopItem.Kind.UPGRADE:
		return UpgradeSystem.is_applied(id)
	return _owned.get(id, false)
func donation_items() -> Array:
	var out: Array = []
	for item: ShopItem in CATALOG:
		if item != null and item.is_iap():
			out.append(item)
	return out
func restore_purchases() -> bool:
	return BillingService.restore_purchases()
func buy(id: StringName) -> void:
	var item := get_item(id)
	if item == null or item.id != id or _purchase_in_progress:
		return
	_purchase_in_progress = true
	_buy_catalog_item(id, item)
	_purchase_in_progress = false


func _buy_catalog_item(id: StringName, item: ShopItem) -> void:
	if item.is_iap():
		BillingService.buy_sku(item.sku)
		return
	if item.kind == ShopItem.Kind.UPGRADE and not UpgradeSystem.UPGRADE_TABLE.has(item.id):
		return
	if item.kind != ShopItem.Kind.COIN_PACK and (is_owned(id) or (item.kind == ShopItem.Kind.BUNDLE and item.bundle_contents.all(is_owned))):
		EventBus.inventory_notice.emit(LocalizationManager.t("SHOP_ALREADY_OWNED"))
		return
	match item.kind:
		ShopItem.Kind.COIN_PACK:
			EventBus.inventory_notice.emit(LocalizationManager.t("SHOP_NO_IAP"))
		_:
			_spend_and_grant(item)
func _spend_and_grant(item: ShopItem) -> void:
	if item == null or get_item(item.id) != item or not _purchase_in_progress:
		return
	var price := upgrade_price(item.id) if item.kind == ShopItem.Kind.UPGRADE else item.final_price_coins()
	if not CoinWallet.valid_delta(price):
		return
	if item.kind == ShopItem.Kind.UPGRADE:
		if UpgradeSystem.purchase(item.id, price):
			_owned[item.id] = true
			_notify_upgrade(item)
			EventBus.purchase_success.emit(item.id)
	elif CoinWallet.try_spend(price):
		_grant(item)
		EventBus.purchase_success.emit(item.id)

func _notify_upgrade(item: ShopItem) -> void:
	var title := LocalizationManager.name_for("SHOP_ITEM_", item.id, item.display_name)
	EventBus.inventory_notice.emit(LocalizationManager.tf("SHOP_UPGRADE_APPLIED", [title]))

func _grant(item: ShopItem) -> void:
	_owned[item.id] = true
	match item.kind:
		ShopItem.Kind.UPGRADE:
			if UpgradeSystem.apply(item.id):
				_notify_upgrade(item)
		ShopItem.Kind.SKIN:
			EventBus.skin_unlocked.emit(item.id)
			EventBus.inventory_notice.emit(LocalizationManager.tf("SHOP_SKIN_GRANTED", [LocalizationManager.name_for("SHOP_ITEM_", item.id, item.display_name)]))
		ShopItem.Kind.BUNDLE:
			for content_id in item.bundle_contents:
				var c := get_item(content_id)
				if c != null and not is_owned(content_id):
					_grant(c)
			EventBus.inventory_notice.emit(LocalizationManager.tf("SHOP_BUNDLE_GRANTED", [LocalizationManager.name_for("SHOP_ITEM_", item.id, item.display_name)]))
func to_dict() -> Dictionary:
	return {"owned": _owned.keys().map(func(k): return String(k))}
func from_dict(d: Dictionary) -> void:
	if _purchase_in_progress:
		return
	_owned.clear()
	var owned: Variant = d.get("owned", [])
	if not owned is Array:
		return
	for id: Variant in owned:
		if id is String or id is StringName:
			var item := get_item(StringName(id))
			# Paid and upgrade ownership come from their durable owners, not a historical slot.
			if item != null and not item.is_iap() and (item.kind != ShopItem.Kind.UPGRADE or UpgradeSystem.is_applied(item.id)):
				_owned[StringName(id)] = true
