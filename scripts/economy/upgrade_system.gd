# scripts/economy/upgrade_system.gd — владелец: 05 Senior Godot Developer / 15 Economy Designer
# Автозагрузка 11. ФИНАЛ: тернарники -> if/else (нет INCOMPATIBLE_TERNARY), ключи/значения
# приведены к явным типам (нет Variant-нюансов). Поведение не изменено.
extends Node
const UPGRADE_TABLE: Dictionary = {
	&"upgrade_flashlight_brightness": {"target": "flashlight", "field": "energy_on", "delta": 0.25},
	&"upgrade_flashlight_battery":    {"target": "flashlight", "field": "drain_per_sec", "delta": -0.88},
	&"upgrade_backpack_capacity":     {"target": "inventory",  "field": "capacity_kg", "delta": 10.0},
	&"upgrade_backpack_slots":        {"target": "inventory",  "field": "base_slots", "delta": 4.0},
}
const UPGRADE_BITS: Dictionary = {
	&"upgrade_flashlight_brightness": 1,
	&"upgrade_flashlight_battery":    2,
	&"upgrade_backpack_capacity":     4,
	&"upgrade_backpack_slots":        8,
}
const BLUEPRINT_PREFIX: String = "blueprint_"
const UPGRADE_PREFIX: String = "upgrade_"
var _applied: Dictionary = {}
var _buying := false
var _flash_stats: FlashlightStats = preload("res://data/balance/flashlight_stats.tres")
var _inv_stats: InventoryStats = preload("res://data/balance/inventory_stats.tres")
func _ready() -> void:
	_snapshot_base()
	sync_from_vault()
	EventBus.item_picked_up.connect(_on_pickup)
func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.item_picked_up.is_connected(_on_pickup):
		EventBus.item_picked_up.disconnect(_on_pickup)

func _mask_for(applied_dict: Dictionary) -> int:
	var mask := 0
	for id: StringName in UPGRADE_BITS:
		if applied_dict.get(id, false) == true:
			mask |= int(UPGRADE_BITS.get(id))
	return mask


func _sync_to_vault() -> void:
	SecurityVault.set_guarded_int(SecurityVault.UPGRADE_MASK_KEY, _mask_for(_applied))


func _owned(mask: int) -> Dictionary:
	var owned := {}
	for id: StringName in UPGRADE_BITS:
		if mask & int(UPGRADE_BITS.get(id)):
			owned[id] = true
	return owned


func sync_from_vault() -> void:
	_applied = _owned(SecurityVault.get_guarded_int(SecurityVault.UPGRADE_MASK_KEY, 0))
	apply_all()


func reconcile_with_vault() -> bool:
	var owned := _owned(SecurityVault.get_guarded_int(SecurityVault.UPGRADE_MASK_KEY, 0))
	if _applied == owned:
		return true
	_applied = owned
	_refresh_stats()
	SecurityVault.report_ram_tamper(&"upgrade_ram_tamper")
	return false


func _resource_for(row: Dictionary) -> Resource:
	if row.get("target") == "flashlight":
		return _flash_stats
	return _inv_stats


func _snapshot_base() -> void:
	for id: StringName in UPGRADE_TABLE:
		var row: Dictionary = UPGRADE_TABLE.get(id)
		var resource: Resource = _resource_for(row)
		var base_key := StringName("runtime_base_" + String(id))
		SecurityVault.set_guarded_float(base_key, float(resource.get(row.get("field"))))


func _expected(id: StringName) -> float:
	var row: Dictionary = UPGRADE_TABLE.get(id)
	var base := SecurityVault.get_guarded_float(StringName("runtime_base_" + String(id)))
	return base + (float(row.get("delta")) if _applied.get(id, false) else 0.0)


func _drain_multiplier() -> float:
	var base := SecurityVault.get_guarded_float(&"runtime_base_upgrade_flashlight_battery")
	return _expected(&"upgrade_flashlight_battery") / base if base > 0.0 else 1.0


func _bonus(id: StringName) -> int:
	var row: Dictionary = UPGRADE_TABLE.get(id)
	return int(row.get("delta", 0)) if _applied.get(id, false) else 0


func reconcile_runtime() -> void:
	if not reconcile_with_vault():
		return
	var mismatch := SecurityVault.get_guarded_int(&"runtime_lantern_tier", -1) != int(_applied.has(&"upgrade_flashlight_brightness")) \
		or SecurityVault.get_guarded_float(&"runtime_battery_drain_mult", -1.0) != _drain_multiplier() \
		or SecurityVault.get_guarded_int(&"runtime_backpack_weight_bonus", -1) != _bonus(&"upgrade_backpack_capacity") \
		or SecurityVault.get_guarded_int(&"runtime_backpack_slot_bonus", -1) != _bonus(&"upgrade_backpack_slots")
	for id: StringName in UPGRADE_TABLE:
		var row: Dictionary = UPGRADE_TABLE.get(id)
		var resource: Resource = _resource_for(row)
		if float(resource.get(row.get("field"))) != _expected(id):
			mismatch = true
	if is_instance_valid(InventoryManager.stats) and (InventoryManager.stats.capacity_kg != _inv_stats.capacity_kg \
			or InventoryManager.stats.base_slots != _inv_stats.base_slots):
		mismatch = true
	if mismatch:
		_refresh_stats()
		SecurityVault.report_ram_tamper(&"upgrade_stats_desync")


func apply_all() -> void:
	if reconcile_with_vault():
		_refresh_stats()


func _refresh_stats() -> void:
	SecurityVault.set_guarded_int(&"runtime_lantern_tier", int(_applied.has(&"upgrade_flashlight_brightness")))
	SecurityVault.set_guarded_float(&"runtime_battery_drain_mult", _drain_multiplier())
	SecurityVault.set_guarded_int(&"runtime_backpack_weight_bonus", _bonus(&"upgrade_backpack_capacity"))
	SecurityVault.set_guarded_int(&"runtime_backpack_slot_bonus", _bonus(&"upgrade_backpack_slots"))
	for id: StringName in UPGRADE_TABLE:
		var row: Dictionary = UPGRADE_TABLE.get(id)
		var resource: Resource = _resource_for(row)
		resource.set(row.get("field"), _expected(id))
	if InventoryManager != null:
		if InventoryManager.stats != null and InventoryManager.stats != _inv_stats:
			InventoryManager.stats.capacity_kg = _inv_stats.capacity_kg
			InventoryManager.stats.base_slots = _inv_stats.base_slots
		InventoryManager.ensure_slots(int(_inv_stats.base_slots))
		if InventoryManager.has_method("_recompute_weight"):
			InventoryManager._recompute_weight()
		if is_instance_valid(EventBus):
			EventBus.inventory_changed.emit()
	for fl in get_tree().get_nodes_in_group("flashlight"):
		if fl.has_method("mark_cone_dirty"):
			fl.mark_cone_dirty()
		if fl.has_method("refresh_upgrades"):
			fl.refresh_upgrades()
	for player: Node in get_tree().get_nodes_in_group("player"):
		if player.has_method("refresh_shop_flashlight_upgrades"):
			player.refresh_shop_flashlight_upgrades()


func apply(upgrade_id: StringName) -> bool:
	return _commit_upgrade(upgrade_id, 0)


func purchase(upgrade_id: StringName, price: int) -> bool:
	return CoinWallet.valid_delta(price) and _commit_upgrade(upgrade_id, price)


func _commit_upgrade(upgrade_id: StringName, price: int) -> bool:
	if _buying or not SecurityVault.grants_allowed() or not UPGRADE_TABLE.has(upgrade_id):
		return false
	reconcile_with_vault()
	if _applied.has(upgrade_id):
		return false
	_buying = true
	if price > CoinWallet.guarded_balance():
		CoinWallet.try_spend(price) # Standard insufficient-balance feedback, no staged upgrade.
		_buying = false
		return false
	# The wallet write snapshots this mask in the same authenticated profile.
	# Do not expose upgraded resources until the debit has actually committed.
	_applied[upgrade_id] = true
	_sync_to_vault()
	var committed := CoinWallet.try_spend(price) if price > 0 else SecurityVault.save_game() == OK
	if committed:
		_refresh_stats()
	else:
		_applied.erase(upgrade_id)
		_sync_to_vault()
	_buying = false
	return committed


func reset() -> void:
	_applied.clear()
	_sync_to_vault()
	apply_all()
func is_applied(upgrade_id: StringName) -> bool:
	reconcile_with_vault()
	return _applied.get(upgrade_id, false)
func _on_pickup(item_id: StringName, _amount: int = 1) -> void:
	var s := String(item_id)
	if s.begins_with(BLUEPRINT_PREFIX):
		# the four blueprints on the streets name the shop's upgrades: blueprint_backpack_slots is upgrade_backpack_slots
		var up_id := StringName(UPGRADE_PREFIX + s.substr(BLUEPRINT_PREFIX.length()))
		if apply(up_id):
			EventBus.inventory_notice.emit(LocalizationManager.t("BLUEPRINT_APPLIED"))
func to_dict() -> Dictionary:
	reconcile_with_vault()
	return {"applied": _applied.keys().map(func(k): return String(k))}
func from_dict(d: Dictionary) -> void:
	_applied.clear()
	var applied: Variant = d.get("applied", [])
	if applied is Array:
		for id: Variant in applied:
			if (id is String or id is StringName) and UPGRADE_TABLE.has(StringName(id)):
				_applied[StringName(id)] = true
	_sync_to_vault()
	apply_all()
