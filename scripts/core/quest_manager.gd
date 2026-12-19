extends Node
## A6: полноценная квестовая система: 18 квестов, 6 типов, награды, сейв.

var quests: Dictionary = {}
var _completed_count: int = 0
var _started: bool = false

signal quest_updated
signal quest_started(quest_id: String)
signal quest_completed(quest_id: String)
signal quest_progress(quest_id: String, current: int, target: int)

const STATUS_NOT_STARTED: int = 0
const STATUS_ACTIVE: int = 1
const STATUS_COMPLETED: int = 2

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not _started:
		_init_quests()
		_started = true
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.item_picked_up.connect(_on_item_picked)
	EventBus.district_restored.connect(_on_district_restored)
	EventBus.interaction_done.connect(_on_interaction_done)
	EventBus.zone_reached.connect(_on_zone_reached)
	EventBus.secret_found.connect(_on_secret_found)
	EventBus.inventory_changed.connect(_on_inventory_changed, CONNECT_DEFERRED)

func _exit_tree() -> void:
	request_ready()
	if not is_instance_valid(EventBus):
		return
	if EventBus.enemy_killed.is_connected(_on_enemy_killed):
		EventBus.enemy_killed.disconnect(_on_enemy_killed)
	if EventBus.item_picked_up.is_connected(_on_item_picked):
		EventBus.item_picked_up.disconnect(_on_item_picked)
	if EventBus.district_restored.is_connected(_on_district_restored):
		EventBus.district_restored.disconnect(_on_district_restored)
	if EventBus.interaction_done.is_connected(_on_interaction_done):
		EventBus.interaction_done.disconnect(_on_interaction_done)
	if EventBus.zone_reached.is_connected(_on_zone_reached):
		EventBus.zone_reached.disconnect(_on_zone_reached)
	if EventBus.secret_found.is_connected(_on_secret_found):
		EventBus.secret_found.disconnect(_on_secret_found)
	if EventBus.inventory_changed.is_connected(_on_inventory_changed):
		EventBus.inventory_changed.disconnect(_on_inventory_changed)


func _init_quests() -> void:
	var quest_data := [
		# v10 N043: the objective list shows the first three, and the third was the cable box of the tenth district. The first seven are what the first district works on (its power switch, its fuses, scrap, cells, a supply, the Shadows of the suburbs, a secret: a street holds two or three of an item, so most are finished over the next districts); the rest wait for a later district.
		["q_repair_district1", "Q_REPAIR_DISTRICT1_TITLE", "Q_REPAIR_DISTRICT1_DESC", "REPAIR", "suburbs", 1, RewardsManager.FIRST_REPAIR_COINS, []],
		["q_find_fuses", "Q_FIND_FUSES_TITLE", "Q_FIND_FUSES_DESC", "COLLECT", "fuse", 3, 50, []],
		["q_collect_scrap", "Q_COLLECT_SCRAP_TITLE", "Q_COLLECT_SCRAP_DESC", "COLLECT", "scrap", 10, 40, []],
		["q_collect_battery", "Q_COLLECT_BATTERY_TITLE", "Q_COLLECT_BATTERY_DESC", "COLLECT", "battery", 4, 45, []],
		["q_collect_medkit", "Q_COLLECT_MEDKIT_TITLE", "Q_COLLECT_MEDKIT_DESC", "COLLECT", "medkit", 3, 55, []],
		["q_kill_shadow", "Q_KILL_SHADOW_TITLE", "Q_KILL_SHADOW_DESC", "KILL", "shadow", 7, 70, []],
		["q_secrets_1", "Q_SECRETS_1_TITLE", "Q_SECRETS_1_DESC", "SECRET", "secret", 1, RewardsManager.FIRST_SECRET_COINS, []],
		# --- the others, in the order of the districts they are met in ---
		["q_connect_cables", "Q_CONNECT_CABLES_TITLE", "Q_CONNECT_CABLES_DESC", "INTERACT", "cable_node", 1, 75, [["scrap", 4]]],
		["q_find_engineers", "Q_FIND_ENGINEERS_TITLE", "Q_FIND_ENGINEERS_DESC", "EXPLORE", "engineer_camp", 1, 120, [["medkit", 1]]],
		["q_explore_school", "Q_EXPLORE_SCHOOL_TITLE", "Q_EXPLORE_SCHOOL_DESC", "EXPLORE", "school_zone", 1, 150, [["gear", 2]]],
		["q_kill_runner", "Q_KILL_RUNNER_TITLE", "Q_KILL_RUNNER_DESC", "KILL", "hunter", 5, 60, []],
		["q_kill_tank", "Q_KILL_TANK_TITLE", "Q_KILL_TANK_DESC", "KILL", "destroyer", 3, 90, [["battery", 1]]],
		["q_kill_sniper", "Q_KILL_SNIPER_TITLE", "Q_KILL_SNIPER_DESC", "KILL", "sharpshooter", 4, 80, []],
		["q_kill_squad", "Q_KILL_SQUAD_TITLE", "Q_KILL_SQUAD_DESC", "KILL", "hound", 6, 100, [["transistor", 2]]],
		["q_collect_cable", "Q_COLLECT_CABLE_TITLE", "Q_COLLECT_CABLE_DESC", "COLLECT", "cable", 8, 60, []],
		["q_collect_components", "Q_COLLECT_COMPONENTS_TITLE", "Q_COLLECT_COMPONENTS_DESC", "COLLECT", "transistor", 10, 70, []],
		["q_secrets_2", "Q_SECRETS_2_TITLE", "Q_SECRETS_2_DESC", "SECRET", "secret", 2, 30, []],
		["q_secrets_3", "Q_SECRETS_3_TITLE", "Q_SECRETS_3_DESC", "SECRET", "secret", 3, 40, [["blueprint_flashlight_brightness", 1]]],
		["q_craft_items", "Q_CRAFT_ITEMS_TITLE", "Q_CRAFT_ITEMS_DESC", "CRAFT", "craft", 5, 65, [["scrap", 3]]],
		["q_restore_district2", "Q_RESTORE_DISTRICT2_TITLE", "Q_RESTORE_DISTRICT2_DESC", "REPAIR", "residential", 1, 150, [["blueprint_flashlight_battery", 1]]],
	]
	for qa in quest_data:
		var q := {
			id=qa[0], title=qa[1], desc=qa[2], type=qa[3], target=qa[4],
			target_count=qa[5], reward_coins=qa[6], reward_items=qa[7],
			progress=0, done=false,
		}
		quests[qa[0]] = q

func _on_enemy_killed(monster_id: StringName) -> void:
	var sid := String(monster_id)
	for qid in quests:
		var q = quests[qid]
		if q.type == "KILL" and not q.done and sid.contains(q.target):
			_tick(q, 1)

func _on_item_picked(item_id: StringName, amount: int) -> void:
	var sid := String(item_id)
	for qid in quests:
		var q = quests[qid]
		if q.type == "COLLECT" and not q.done:
			if sid == q.target or sid.begins_with(q.target):
				_tick(q, amount)

func _on_district_restored(district_id: StringName, _stage: int) -> void:
	# Was "or stage >= 2", which fired for ANY district since this handler
	# only ever runs on FULL restoration anyway (EventBus.district_restored
	# is only emitted at Stage.FULL, see power_grid.gd) - both REPAIR quests
	# completed simultaneously on the very first district, regardless of
	# which one. Real district ids replaced the fictional "district_1"/
	# "district_2" targets above (suburbs/residential = the actual 1st/2nd
	# districts per power_grid.gd's _DISTRICTS order).
	for qid in quests:
		var q = quests[qid]
		if q.type == "REPAIR" and not q.done and String(district_id) == q.target:
			_tick(q, 1)

func _on_interaction_done(target_id: StringName) -> void:
	for qid in quests:
		var q = quests[qid]
		if q.type == "INTERACT" and not q.done and String(target_id) == q.target:
			_tick(q, 1)

func _on_zone_reached(zone_id: StringName) -> void:
	for qid in quests:
		var q = quests[qid]
		if q.type == "EXPLORE" and not q.done and String(zone_id) == q.target:
			_tick(q, 1)

func _on_secret_found(secret_id: StringName) -> void:
	for qid in quests:
		var q = quests[qid]
		if q.type == "SECRET" and not q.done:
			_tick(q, 1)

func _tick(q: Dictionary, n: Variant) -> void:
	if q.done:
		return
	var target := int(q.target_count)
	var amount := ProgressTracker.bounded_count(n, target)
	if amount == 0:
		return
	var current := ProgressTracker.bounded_count(q.progress, target)
	if current == target:
		if _reward_fits(q):
			_complete(q)
		return
	q.progress = mini(current + amount, target)
	quest_updated.emit()
	quest_progress.emit(String(q.id), int(q.progress), int(q.target_count))
	if q.progress >= q.target_count:
		_complete(q)

## BREAK_REPORT B14: q.done was set (and coins/completion events fired)
## before checking whether the item rewards would even fit - try_add()'s
## bool was ignored entirely. A full backpack quietly lost the item reward
## forever, with the quest marked done as if it had paid out completely.
## Pre-flight every reward item with the new can_add() dry run (same
## atomicity fix as B9) before touching any state; if any won't fit, leave
## the quest open and tell the player why, instead of completing it short.
func _complete(q: Dictionary) -> void:
	# Progress listeners may have completed the same objective synchronously.
	if q.done or (q.has("target_count") and ProgressTracker.bounded_count(q.get("progress"), q.target_count) < q.target_count):
		return
	if not _reward_fits(q):
		EventBus.inventory_notice.emit(LocalizationManager.t("INV_NO_SLOTS"))
		return
	var inv := get_tree().root.get_node_or_null("/root/InventoryManager")
	q.done = true
	_completed_count += 1
	# Раньше награда уходила в /root/CoinManager — такого автолоада нет,
	# и монеты за квест молча не начислялись.
	if int(q.reward_coins) > 0:
		CoinWallet.add(int(q.reward_coins))
	if q.id == "q_repair_district1" and SecurityVault.grants_allowed():
		XpManager.add_xp(RewardsManager.FIRST_REPAIR_XP)
	if inv and inv.has_method("try_add"):
		for ri in q.reward_items:
			inv.try_add(StringName(ri[0]), int(ri[1]))
	EventBus.quest_completed.emit(StringName(q.id))
	quest_completed.emit(String(q.id))
	EventBus.inventory_notice.emit(LocalizationManager.tf("QUEST_DONE_NOTICE", [get_title(q), q.reward_coins]))
	SaveSystem.autosave()

func _reward_fits(q: Dictionary) -> bool:
	var inv := get_tree().root.get_node_or_null("/root/InventoryManager")
	if inv == null or not inv.has_method("can_add"):
		return true
	for ri in q.reward_items:
		if not inv.can_add(StringName(ri[0]), int(ri[1])):
			return false
	return true

## A quest whose reward did not fit waits open at its target. Its event may never come again (a REPAIR quest's fires once per
## district), so it pays when the pack has room, not when the event repeats. Only in play: a load fills the pack first. Connected
## deferred, so a craft's remove and add finish before a payout can take the slot (CORRECTION_LOG 204, B5).
func _on_inventory_changed() -> void:
	if not is_inside_tree() or not GameManager.is_playing():
		return
	for qid in quests:
		var q = quests[qid]
		if not q.done and q.progress >= q.target_count and _reward_fits(q):
			_complete(q)

func serialize() -> Dictionary:
	var out := {}
	for qid in quests:
		var q = quests[qid]
		out[qid] = {"progress": q.progress, "done": q.done}
	return out

func from_dict(d: Dictionary) -> void:
	# Replace all rows on slot change. A full backpack can leave a quest at
	# its target but legitimately unpaid; never infer payment from progress.
	_completed_count = 0
	for qid in quests:
		var q: Dictionary = quests[qid]
		var row: Variant = d.get(qid)
		var data: Dictionary = row if row is Dictionary else {}
		q.progress = ProgressTracker.bounded_count(data.get("progress"), q.target_count)
		var paid: Variant = data.get("done")
		q.done = paid is bool and paid and q.progress >= q.target_count
		if q.done:
			_completed_count += 1
	quest_updated.emit()

func reset() -> void:
	from_dict({})

## Совместимость с внешними вызовами: NPC-выдача квестов и крафт обращались
## к API прежнего (пустого) менеджера — get_quest_status/start_quest/
## complete_objective. Раньше это молча ничего не делало.
func get_quest_status(quest_id: StringName) -> int:
	var q: Dictionary = quests.get(String(quest_id), {})
	if q.is_empty():
		return STATUS_NOT_STARTED
	return get_status(q)

func start_quest(quest_id: StringName) -> void:
	var q: Dictionary = quests.get(String(quest_id), {})
	if q.is_empty() or bool(q.get("done", false)):
		return
	quest_started.emit(String(quest_id))
	quest_updated.emit()

func complete_objective(quest_id: StringName, _objective_id: StringName, amount: Variant = 1) -> void:
	var q: Dictionary = quests.get(String(quest_id), {})
	if q.is_empty() or bool(q.get("done", false)):
		return
	_tick(q, amount)

## Заголовок/описание хранятся как ключи локализации — UI обязан звать эти
## геттеры, а не читать поля напрямую.
func get_title(q: Dictionary) -> String:
	return LocalizationManager.t(String(q.get("title", "")))

func get_desc(q: Dictionary) -> String:
	return LocalizationManager.t(String(q.get("desc", "")))

func get_status(q: Dictionary) -> int:
	if bool(q.get("done", false)):
		return STATUS_COMPLETED
	if int(q.get("progress", 0)) > 0:
		return STATUS_ACTIVE
	return STATUS_NOT_STARTED

func get_all_quests() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for q in quests.values():
		out.append(q)
	return out

func get_quest(id: String) -> Dictionary:
	return quests.get(id, {})

func get_active_quests() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for q in quests.values():
		if not q.done:
			out.append(q)
	return out
