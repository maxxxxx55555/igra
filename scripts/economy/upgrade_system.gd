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
var _base: Dictionary = {}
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
	var mask: int = 0
	for k: Variant in applied_dict.keys():
		if bool(applied_dict[k]):
			mask |= int(UPGRADE_BITS.get(StringName(k), 0))
	return mask

func _sync_to_vault(persist: bool = true) -> void:
	if SecurityVault == null:
		return
	SecurityVault.set_guarded_int(SecurityVault.UPGRADE_MASK_KEY, _mask_for(_applied))
	if persist and not SecurityVault.save_rejected:
		SecurityVault.save_game()

func sync_from_vault() -> void:
	_applied.clear()
	if SecurityVault != null:
		var vault_mask: int = SecurityVault.get_guarded_int(SecurityVault.UPGRADE_MASK_KEY, 0)
		for id: StringName in UPGRADE_BITS.keys():
			if (vault_mask & int(UPGRADE_BITS[id])) != 0:
				_applied[id] = true
	apply_all()

func reconcile_with_vault() -> bool:
	if SecurityVault == null:
		return true
	var vault_mask: int = SecurityVault.get_guarded_int(SecurityVault.UPGRADE_MASK_KEY, 0)
	var tampered := false
	for k: Variant in _applied.keys():
		var id := StringName(k)
		var bit: int = int(UPGRADE_BITS.get(id, 0))
		if bit == 0 or (vault_mask & bit) == 0:
			_applied.erase(k)
			tampered = true
	for id: StringName in UPGRADE_BITS.keys():
		var bit: int = int(UPGRADE_BITS[id])
		if (vault_mask & bit) != 0 and not _applied.get(id, false):
			_applied[id] = true
	if tampered:
		SecurityVault.tamper_detected.emit(&"upgrade_ram_tamper")
		apply_all()
	return not tampered

func _snapshot_base() -> void:
	for row in UPGRADE_TABLE.values():
		var target: String = str(row["target"])
		var field: String = str(row["field"])
		var key: String = "%s:%s" % [target, field]
		var res: Resource
		if target == "flashlight":
			res = _flash_stats
		else:
			res = _inv_stats
		_base[key] = res.get(field)
func apply_all() -> void:
	reconcile_with_vault()
	var acc: Dictionary = {}
	for id in _applied.keys():
		var row: Dictionary = UPGRADE_TABLE.get(id, {})
		if row.is_empty():
			continue
		var target: String = str(row["target"])
		var field: String = str(row["field"])
		var key: String = "%s:%s" % [target, field]
		acc[key] = float(acc.get(key, 0.0)) + float(row["delta"])
	for key in _base.keys():
		var skey: String = str(key)
		var parts: PackedStringArray = skey.split(":")
		var res: Resource
		if parts[0] == "flashlight":
			res = _flash_stats
		else:
			res = _inv_stats
		res.set(parts[1], float(_base[skey]) + float(acc.get(skey, 0.0)))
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
	reconcile_with_vault()
	if _applied.get(upgrade_id, false) or not UPGRADE_TABLE.has(upgrade_id):
		return false
	_applied[upgrade_id] = true
	_sync_to_vault(true)
	apply_all()
	return true
func reset() -> void:
	_applied.clear()
	_sync_to_vault(false)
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
	_sync_to_vault(false)
	apply_all()
