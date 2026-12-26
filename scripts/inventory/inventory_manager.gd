extends Node

signal restored

## Slot expansions and saved arrays share the same upper bound.
const MAX_SAVED_SLOTS: int = 64

@export var stats: InventoryStats
var slots: Array = []
var _scrap_stacks := {}
const SCRAP_GUARD := &"runtime_scrap"


func _scrap_snapshot() -> Dictionary:
	var stacks := {}
	for i in slots.size():
		var entry: Variant = slots[i]
		if entry is Dictionary and entry.get("item_id") == &"scrap":
			stacks[i] = entry.get("count")
	return stacks


func _seal_scrap() -> void:
	_scrap_stacks = _scrap_snapshot()
	SecurityVault.set_guarded_float(SCRAP_GUARD, float(hash(_scrap_stacks)))


func _verify_scrap() -> void:
	var current := _scrap_snapshot()
	var seal := SecurityVault.get_guarded_float(SCRAP_GUARD, float(hash({})))
	if float(hash(current)) == seal:
		return
	for i: int in current:
		slots[i] = null
	if float(hash(_scrap_stacks)) == seal:
		for i: int in _scrap_stacks:
			if i < slots.size():
				slots[i] = {"item_id": &"scrap", "count": _scrap_stacks[i]}
	_seal_scrap()
	current_weight = _weight_of(slots)
	SecurityVault.report_ram_tamper(SCRAP_GUARD)


var current_weight: float = 0.0
var _using_item: bool = false
var _applying_item: bool = false
const _ACTIVE_ITEM_IDS: Array[StringName] = [&"noise_bomb", &"lockpick", &"firework", &"molotov", &"rag_cloth", &"makeshift_lamp"]

## GDD §V.5 9.5: слоты экипировки. Однослотовые, без мультистайлов.
## Значение — { "item_id": StringName, "count": int } или null.
var equipment: Dictionary = {
	ItemData.EquipSlot.HEAD: null,
	ItemData.EquipSlot.BODY: null,
	ItemData.EquipSlot.LEGS: null,
	ItemData.EquipSlot.HOLSTER: null,
	ItemData.EquipSlot.BACKPACK: null,
}

## Сеть считается активной только при РЕАЛЬНОМ подключении.
## multiplayer_peer != null истинно всегда: по умолчанию там висит
## OfflineMultiplayerPeer, и в одиночной игре _sync_inventory.rpc() улетал
## сам себе ("RPC on yourself is not allowed"). Проверяем настоящий пир.
func _is_networked() -> bool:
	if multiplayer == null:
		return false
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func _ready() -> void:
	if stats == null:
		var loaded_stats := load("res://data/balance/inventory_stats.tres") as InventoryStats
		if loaded_stats != null:
			stats = loaded_stats
		else:
			stats = InventoryStats.new()
	_init_empty_slots()
	_recompute_weight()

func _init_empty_slots() -> void:
	slots.clear()
	ensure_slots(stats.base_slots)

## Навык "inventory_space" расширяет сумку. Существующие слоты не трогаем —
## только дописываем пустые в конец, иначе содержимое сместится.
## The pack has at least this many slots (never fewer, existing ones are not touched).
func ensure_slots(count: int) -> void:
	if count > slots.size():
		slots.resize(mini(count, MAX_SAVED_SLOTS))

func add_slots(amount: int) -> void:
	if _applying_item:
		return
	if amount <= 0 or slots.size() >= MAX_SAVED_SLOTS:
		return
	ensure_slots(slots.size() + mini(amount, MAX_SAVED_SLOTS - slots.size()))
	EventBus.inventory_changed.emit()

func _slot_capacity_for(item_id: StringName, data: ItemData) -> int:
	var capacity := 0
	if data.stackable:
		for s in slots:
			if s != null and s["item_id"] == item_id and s["count"] < data.max_stack:
				capacity += data.max_stack - s["count"]
	var per_free_slot: int = data.max_stack if data.stackable else 1
	for s in slots:
		if s == null:
			capacity += per_free_slot
	return capacity

## Dry-run check for callers (quest rewards, secrets) that need to know
## BEFORE committing anything else (marking a quest done, paying coins,
## consuming a world object) whether the grant would actually succeed -
## see try_add()'s own comment for why a post-hoc bool wasn't enough.
func can_add(item_id: StringName, amount: int = 1) -> bool:
	_verify_scrap()
	var data := ItemDatabase.get_item(item_id)
	if data == null or amount <= 0 or (data.stackable and data.max_stack <= 0):
		return false
	if current_weight + data.weight * amount > stats.capacity_kg + 0.0001:
		return false
	return _slot_capacity_for(item_id, data) >= amount

## Ordinary pickups use an allocation-free capacity pass. Refunds and moves
## never count as newly found items for quests or statistics.
func try_add(item_id: StringName, amount: int = 1, announce: bool = true, committed: Callable = Callable()) -> bool:
	_verify_scrap()
	if _applying_item:
		return false
	var data := ItemDatabase.get_item(item_id)
	if data == null or amount <= 0 or (data.stackable and data.max_stack <= 0):
		return false
	if current_weight + data.weight * amount > stats.capacity_kg + 0.0001:
		EventBus.inventory_notice.emit(LocalizationManager.t("INV_OVERWEIGHT"))
		return false
	if _slot_capacity_for(item_id, data) < amount:
		EventBus.inventory_notice.emit(LocalizationManager.t("INV_NO_SLOTS"))
		return false
	_fill(slots, data, amount)
	if committed.is_valid():
		_seal_scrap()
		committed.call()
	_publish()
	if announce:
		EventBus.item_picked_up.emit(item_id, amount)
	if _is_networked() and not is_multiplayer_authority():
		_request_add.rpc_id(1, item_id, amount)
	return true

## Fill partial stacks first. Every pass is bounded by the slot count even
## for a weightless item, an invalid stack size or an enormous request.
func _fill(pack: Array, data: ItemData, amount: int) -> bool:
	if amount <= 0:
		return false
	var limit := data.max_stack if data.stackable else 1
	if limit <= 0:
		return false
	if data.stackable:
		for slot in pack:
			if slot == null or slot.item_id != data.id or slot.count >= limit:
				continue
			var n := mini(limit - slot.count, amount)
			slot.count += n
			amount -= n
			if amount == 0:
				return true
	for i in pack.size():
		if pack[i] == null:
			var n := mini(amount, limit)
			pack[i] = {"item_id": data.id, "count": n}
			amount -= n
			if amount == 0:
				return true
	return false

func _take(pack: Array, item_id: StringName, amount: int, index: int) -> bool:
	if amount <= 0 or index < -1 or index >= pack.size():
		return false
	for i in pack.size():
		if index >= 0 and i != index:
			continue
		var slot: Variant = pack[i]
		if slot == null or slot.item_id != item_id:
			continue
		var n := mini(slot.count, amount)
		slot.count -= n
		amount -= n
		if slot.count == 0:
			pack[i] = null
		if amount == 0:
			return true
	return false

func remove(item_id: StringName, amount: int = 1, index: int = -1) -> bool:
	_verify_scrap()
	if _applying_item:
		return false
	if not has(item_id, amount) or index < -1 or index >= slots.size():
		return false
	if index >= 0 and (slots[index] == null or slots[index].item_id != item_id or slots[index].count < amount):
		return false
	_take(slots, item_id, amount, index)
	_publish()
	if _is_networked() and not is_multiplayer_authority():
		_request_remove.rpc_id(1, item_id, amount)
	return true

## Stage multi-item exchanges in a private pack. Costs can free slots for the
## result; a failed plan publishes neither intermediate slots nor quest events.
func _plan(cost: Dictionary, gain: Dictionary, index: int, notify: bool) -> Array:
	_verify_scrap()
	if cost.is_empty() and gain.is_empty():
		return []
	var pack := slots.duplicate(true)
	for id in cost:
		if not (id is StringName or id is String) or not cost[id] is int:
			return []
		if not _take(pack, id, cost[id], index):
			return []
	for id in gain:
		var data := _known_item(id)
		if data == null or not gain[id] is int or gain[id] <= 0:
			return []
		if not _fill(pack, data, gain[id]):
			if notify:
				EventBus.inventory_notice.emit(LocalizationManager.t("INV_NO_SLOTS"))
			return []
	if _weight_of(pack) > stats.capacity_kg + 0.0001:
		if notify:
			EventBus.inventory_notice.emit(LocalizationManager.t("INV_OVERWEIGHT"))
		return []
	return pack

func can_exchange(cost: Dictionary, gain: Dictionary, index: int = -1) -> bool:
	return not _plan(cost, gain, index, false).is_empty()

func exchange(cost: Dictionary, gain: Dictionary, index: int = -1, announce: bool = true, committed: Callable = Callable()) -> bool:
	if _applying_item:
		return false
	var pack := _plan(cost, gain, index, true)
	if pack.is_empty():
		return false
	slots = pack
	if committed.is_valid():
		_seal_scrap()
		committed.call()
	_publish()
	if announce:
		for id in gain:
			EventBus.item_picked_up.emit(id, gain[id])
	return true

func _publish() -> void:
	_recompute_weight()
	EventBus.inventory_changed.emit()
	if _is_networked() and is_multiplayer_authority():
		_sync_inventory.rpc(to_dict())

func supports_use(data: ItemData) -> bool:
	if data == null or not data.consumable:
		return false
	return data.id in _ACTIVE_ITEM_IDS or data.effect != ItemData.Effect.NONE

func use_item(slot_index: int) -> bool:
	_verify_scrap()
	if _using_item or slot_index < 0 or slot_index >= slots.size():
		return false
	var slot: Variant = slots[slot_index]
	if slot == null or int(slot.count) < 1:
		return false
	var data := ItemDatabase.get_item(slot.item_id)
	var actor := GameManager.player
	if not supports_use(data) or not is_instance_valid(actor) or not actor.has_method(&"try_use_inventory_item"):
		EventBus.inventory_notice.emit(LocalizationManager.t("INV_NOT_USABLE"))
		return false
	# Reserve this exact stack during world-action dispatch. The action may
	# synchronously notify listeners; none can spend or relocate the reserved
	# copy before the result, and no nested Use may run until publication ends.
	_using_item = true
	_applying_item = true
	var accepted: bool = actor.call(&"try_use_inventory_item", data)
	_applying_item = false
	if not accepted:
		EventBus.inventory_notice.emit(LocalizationManager.t("INV_NOT_USABLE"))
		_using_item = false
		return false
	_take(slots, data.id, 1, slot_index)
	_publish()
	EventBus.item_consumed.emit(data.id, _effect_name(data.effect), data.effect_value)
	if is_instance_valid(actor) and actor.is_inside_tree():
		actor.call(&"publish_inventory_item_use", data)
	if _is_networked() and not is_multiplayer_authority():
		_request_use.rpc_id(1, slot_index)
	_using_item = false
	return true

func has(item_id: StringName, amount: int = 1) -> bool:
	return amount > 0 and count_of(item_id) >= amount

func count_of(item_id: StringName) -> int:
	if item_id == &"scrap":
		_verify_scrap()
	var total := 0
	for s in slots:
		if s != null and s["item_id"] == item_id:
			total += s["count"]
	return total

func weight_ratio() -> float:
	return clampf(current_weight / maxf(0.001, stats.capacity_kg), 0.0, 1.0)

## GDD §V.5 9.8 — сортировка предметов.
## mode: "type" | "weight" | "rarity" | "recent"
func sort_slots(mode: String = "type") -> void:
	_verify_scrap()
	if _applying_item:
		return
	var keyed: Array = []
	for i in slots.size():
		var s = slots[i]
		if s == null:
			continue
		var d := ItemDatabase.get_item(s["item_id"])
		var key: float = 0.0
		match mode:
			"weight":
				key = (0.0 - (d.weight if d else 0.0)) * 1000.0
			"rarity":
				key = (float(int(d.rarity if d else 0)) * 1000.0) + (0.0 - (d.weight if d else 0.0))
			"recent":
				key = float(i)  # Legacy slots carry no acquisition timestamp.
			_: # "type"
				key = float(_type_priority(d))
		keyed.append({"key": key, "slot_idx": i, "item": s})
	keyed.sort_custom(func(a, b): return a["key"] < b["key"])
	var new_slots: Array = []
	for i in slots.size(): new_slots.append(null)
	var tgt := 0
	for e in keyed:
		new_slots[tgt] = e["item"]
		tgt += 1
	slots = new_slots
	_recompute_weight()
	EventBus.inventory_changed.emit()

func _type_priority(d: ItemData) -> int:
	if d == null:
		return 999
	if d.consumable:
		return 0
	match d.equip_slot:
		ItemData.EquipSlot.HEAD: return 10
		ItemData.EquipSlot.BODY: return 11
		ItemData.EquipSlot.LEGS: return 12
		ItemData.EquipSlot.HOLSTER: return 13
		ItemData.EquipSlot.BACKPACK: return 14
	return 50
func to_dict() -> Dictionary:
	_verify_scrap()
	var data: Array = []
	for s in slots:
		if s == null:
			data.append(null)
		else:
			data.append({"item_id": String(s["item_id"]), "count": s["count"]})
	# Сериализация экипировки: int(slot) → item_id
	var equip_ids: Dictionary = {}
	for slot in equipment:
		if equipment[slot] != null:
			equip_ids[str(int(slot))] = String(equipment[slot]["item_id"])
	return {"slots": data, "equipment": equip_ids}

func _known_item(raw: Variant) -> ItemData:
	if not (raw is String or raw is StringName) or String(raw).length() > 128:
		return null
	return ItemDatabase.get_item(StringName(raw))

func from_dict(d: Dictionary) -> void:
	if _applying_item:
		return
	_init_empty_slots()
	var saved: Variant = d.get("slots")
	if saved is Array:
		ensure_slots(saved.size())
		for i in mini(saved.size(), slots.size()):
			var entry: Variant = saved[i]
			if not entry is Dictionary:
				continue
			var data := _known_item(entry.get("item_id"))
			var raw: Variant = entry.get("count")
			if data == null or not (raw is int or raw is float):
				continue
			if not is_finite(raw) or raw < 1 or floorf(raw) != raw:
				continue
			var cap := data.max_stack if data.stackable else 1
			if cap > 0:
				slots[i] = {"item_id": data.id, "count": int(minf(raw, cap))}
	var gear: Variant = d.get("equipment")
	for slot in equipment:
		equipment[slot] = null
		if gear is Dictionary:
			var data := _known_item(gear.get(str(slot), gear.get(slot)))
			if data != null and data.equip_slot == slot:
				equipment[slot] = {"item_id": data.id, "count": 1}
	_recompute_weight()
	restored.emit()
	EventBus.inventory_changed.emit()

func equip_item(slot_index: int) -> bool:
	_verify_scrap()
	if _applying_item:
		return false
	if slot_index < 0 or slot_index >= slots.size():
		return false
	var s = slots[slot_index]
	if s == null:
		return false
	var data := ItemDatabase.get_item(s["item_id"])
	if data == null or data.equip_slot == ItemData.EquipSlot.NONE:
		EventBus.inventory_notice.emit(LocalizationManager.t("ITEM_NOT_EQUIPPABLE"))
		return false
	# A swap can reuse the selected slot, even in a full pack.
	var pack := slots.duplicate(true)
	if not _take(pack, data.id, 1, slot_index):
		return false
	var old: Variant = equipment.get(data.equip_slot)
	if old != null:
		var previous := ItemDatabase.get_item(old.item_id)
		if previous == null or not _fill(pack, previous, 1) or _weight_of(pack) > stats.capacity_kg + 0.0001:
			EventBus.inventory_notice.emit(LocalizationManager.t("INV_NO_ROOM_UNEQUIP"))
			return false
	slots = pack
	equipment[data.equip_slot] = {"item_id": data.id, "count": 1}
	_publish()
	if _is_networked() and not is_multiplayer_authority():
		_request_equip.rpc_id(1, slot_index)
	return true

func unequip_item(slot: ItemData.EquipSlot) -> bool:
	_verify_scrap()
	if _applying_item:
		return false
	var cur = equipment.get(slot)
	if cur == null:
		return false
	var cur_id: StringName = cur.get("item_id", &"")
	if not can_add(cur_id, 1):
		EventBus.inventory_notice.emit(LocalizationManager.t("INV_NO_ROOM"))
		return false
	equipment[slot] = null
	_fill(slots, ItemDatabase.get_item(cur_id), 1)
	_publish()
	if _is_networked() and not is_multiplayer_authority():
		_request_unequip.rpc_id(1, int(slot))
	return true

func get_equipped(slot: ItemData.EquipSlot) -> Dictionary:
	var cur = equipment.get(slot)
	return (cur as Dictionary) if cur is Dictionary else {}

func _weight_of(pack: Array) -> float:
	var weight := 0.0
	for slot in pack:
		if slot == null:
			continue
		var data := ItemDatabase.get_item(slot.item_id)
		if data != null:
			weight += data.weight * slot.count
	return weight

func _recompute_weight() -> void:
	_seal_scrap()
	current_weight = _weight_of(slots)
	EventBus.inventory_weight_changed.emit(weight_ratio())

func _effect_name(e: int) -> StringName:
	match e:
		ItemData.Effect.HEAL: return &"HEAL"
		ItemData.Effect.RECHARGE: return &"RECHARGE"
		ItemData.Effect.CAPACITY: return &"CAPACITY"
		_: return &"NONE"

@rpc("any_peer", "reliable")
func _request_add(item_id: StringName, amount: int) -> void:
	if not is_multiplayer_authority():
		return
	if not try_add(item_id, amount):
		_sync_inventory.rpc(to_dict())

@rpc("any_peer", "reliable")
func _request_remove(item_id: StringName, amount: int) -> void:
	if not is_multiplayer_authority():
		return
	remove(item_id, amount)
	_sync_inventory.rpc(to_dict())

@rpc("any_peer", "reliable")
func _request_use(slot_index: int) -> void:
	if not is_multiplayer_authority():
		return
	use_item(slot_index)
	_sync_inventory.rpc(to_dict())

@rpc("any_peer", "reliable")
func _request_equip(slot_index: int) -> void:
	if not is_multiplayer_authority():
		return
	equip_item(slot_index)
	_sync_inventory.rpc(to_dict())

@rpc("any_peer", "reliable")
func _request_unequip(slot: int) -> void:
	if not is_multiplayer_authority():
		return
	unequip_item(slot as ItemData.EquipSlot)
	_sync_inventory.rpc(to_dict())

@rpc("any_peer", "reliable")
func _sync_inventory(payload: Dictionary) -> void:
	if is_multiplayer_authority():
		return
	from_dict(payload)
