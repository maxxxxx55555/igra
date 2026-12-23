extends RefCounted
## Session 21 (the shipping pass): the P1 rows that were a few lines of code, docs/CORRECTION_LOG.md rows 169, 172 and 174, and the
## verifier's finding B5 (CRF1, row 204). Wired into _closeout_check_runner.gd as `await Rc21Ship.run(self)`; CLOSEOUT_ONLY=s21 runs
## only these. Each id fails on the v8.0.0-final runtime and passes at HEAD, except CRF1: it guards the fix of row 169 and fails on the
## runtime of d073218 (tools/qa_sim/af2_both_ways.py reads the pair). A "guard" line holds a rule in both runs.
## Every state a check touches is put back; the restart check goes last because it reloads the district.

const WORKBENCH := preload("res://scripts/crafting/workbench_logic.gd")
const FILLER: String = "ancient_key"
const PENDING_QUEST: String = "q_restore_district2"

static func run(r: Node) -> void:
	r._playing()
	UIManager.close_all_blocking()
	_remove_takes_all_or_nothing(r)
	await _quest_pays_when_there_is_room(r)
	await _craft_keeps_its_materials(r)
	await _salvage_keeps_the_item(r)
	await _restart_goes_back_to_the_save(r)
	r._playing()

static func _full_pack(keep: Dictionary = {}) -> Dictionary:
	var slots: Array = []
	for i: int in InventoryManager.slots.size():
		slots.append({"item_id": FILLER, "count": 1})
	for i: int in keep:
		slots[i] = {"item_id": String(keep[i]), "count": 1}
	return {"slots": slots}

## RMV1 (row 174): remove() of more than the pack holds took what there was and answered false, so the caller that trusted the false
## (the LAN request has no count check of its own) lost the metal. It takes nothing now.
static func _remove_takes_all_or_nothing(r: Node) -> void:
	var pack: Dictionary = InventoryManager.to_dict()
	InventoryManager.from_dict({})
	InventoryManager.try_add(&"metal", 3, false)
	var weight: float = InventoryManager.current_weight
	var short: bool = InventoryManager.remove(&"metal", 5)
	var left: int = InventoryManager.count_of(&"metal")
	var left_kg: float = InventoryManager.current_weight
	var exact: bool = InventoryManager.remove(&"metal", 3)
	r._ok(not short and left == 3 and is_equal_approx(left_kg, weight) and exact and InventoryManager.count_of(&"metal") == 0,
		"RMV1 remove(5) of 3 metal takes nothing and answers false (answered %s, %d metal left at %.1f of %.1f kg); remove(3) takes them (%s)" % [short, left, left_kg, weight, exact])
	InventoryManager.from_dict(pack)

## QST1 (row 169): a quest whose item reward did not fit stayed open at its target until its event came again, and a REPAIR quest's
## event comes once per district: the Residential repair with a full pack kept q_restore_district2 (150 coins, a blueprint) open for
## good. It pays when the pack has room. QST2: not while the game is not playing (a load fills the pack before the world exists).
static func _quest_pays_when_there_is_room(r: Node) -> void:
	r._playing()
	var pack: Dictionary = InventoryManager.to_dict()
	var quests: Dictionary = QuestManager.serialize()
	var wallet: Dictionary = CoinWallet.to_dict()
	var completed: int = QuestManager._completed_count
	InventoryManager.from_dict(_full_pack())
	var quest: Dictionary = QuestManager.quests[PENDING_QUEST]
	var coins: int = CoinWallet.get_coins()
	quest.progress = quest.target_count
	QuestManager._complete(quest)
	var waits: bool = not quest.done
	GameManager._change_state(GameManager.GameState.PAUSED)
	InventoryManager.remove(StringName(FILLER), 1)
	await r.get_tree().process_frame
	var waits_out_a_load: bool = not quest.done
	r._ok(waits_out_a_load, "guard QST2 a pending quest does not pay while the game is not playing (done %s)" % quest.done)
	r._playing()
	InventoryManager.remove(StringName(FILLER), 1)
	await r.get_tree().process_frame
	var paid: bool =quest.done and CoinWallet.get_coins() == coins + int(quest.reward_coins) and InventoryManager.has(&"blueprint_flashlight_battery", 1)
	r._ok(waits and paid, "QST1 a quest that did not fit pays when the pack has room (waited %s; then done %s, coins %d of %d, blueprint %d)" % [
		waits, quest.done, CoinWallet.get_coins(), coins + int(quest.reward_coins), InventoryManager.count_of(&"blueprint_flashlight_battery")])
	QuestManager.from_dict(quests)
	QuestManager._completed_count = completed
	CoinWallet.from_dict(wallet)
	InventoryManager.from_dict(pack)

## CRF1 (verifier finding B5): a craft takes its components out one by one and then puts its result in. The payout of a waiting quest,
## between the two, took the slot the result needed, and the refund of the components found none: the craft lost its materials. The
## payout waits for the idle frame, so the craft keeps its slot and the quest keeps waiting. `staged` holds the set-up: the quest
## waits and the pack has no room for the result, so the check cannot pass for want of a conflict.
static func _craft_keeps_its_materials(r: Node) -> void:
	r._playing()
	var pack: Dictionary = InventoryManager.to_dict()
	var quests: Dictionary = QuestManager.serialize()
	var wallet: Dictionary = CoinWallet.to_dict()
	var completed: int = QuestManager._completed_count
	var crafted: int = ProgressTracker.crafted
	var full: Dictionary = _full_pack()
	full["slots"][0] = {"item_id": "metal", "count": 2}
	InventoryManager.from_dict(full)
	var quest: Dictionary = QuestManager.quests[PENDING_QUEST]
	quest.progress = quest.target_count
	QuestManager._complete(quest)
	var staged: bool = not quest.done and not InventoryManager.can_add(&"lockpick", 1)
	var made: bool = WORKBENCH.craft(WORKBENCH.find("lockpick"), 1)
	await r.get_tree().process_frame
	var lockpicks: int = InventoryManager.count_of(&"lockpick")
	var metal: int = InventoryManager.count_of(&"metal")
	r._ok(staged and made and lockpicks == 1 and metal == 0 and not quest.done,
		"CRF1 a craft in a full pack with a quest waiting keeps its slot (staged %s; crafted %s, lockpick %d of 1, metal %d of 0, quest still waiting %s)" % [
			staged, made, lockpicks, metal, not quest.done])
	QuestManager.from_dict(quests)
	QuestManager._completed_count = completed
	CoinWallet.from_dict(wallet)
	InventoryManager.from_dict(pack)
	ProgressTracker.crafted = crafted

## SLV1 (row 169): the Salvage tab put the parts in, ignored the refusals and took the item out, so a full pack lost the parts. It keeps
## the item and takes nothing; a pack with room still gets the parts (I9.4).
static func _salvage_keeps_the_item(r: Node) -> void:
	r._playing()
	var pack: Dictionary = InventoryManager.to_dict()
	InventoryManager.from_dict(_full_pack({0: &"enhanced_battery"}))
	UIManager.open(&"workbench")
	await r.get_tree().process_frame
	var bench: Control = UIManager._get_screen(&"workbench")
	bench.call("_refresh_salvage")
	bench.call("_select_salvage", r._slot_of(&"enhanced_battery"))
	bench.call("_do_salvage")
	var kept: int = InventoryManager.count_of(&"enhanced_battery")
	var parts: int = InventoryManager.count_of(&"battery") + InventoryManager.count_of(&"cable")
	r._ok(kept == 1 and parts == 0, "SLV1 salvaging in a full pack keeps the item and gives nothing (enhanced battery %d of 1, parts %d of 0)" % [kept, parts])
	UIManager.close(&"workbench")
	InventoryManager.from_dict(pack)

## RST1 (row 172): Pause > Restart was a bare scene reload: no load, so the pack, the coins and the quests stayed as they were and the
## new player started at full health and charge, and the state stayed PAUSED. It goes back to the last save the way Continue does
## (GameManager.restart_from_save; the scene reload that follows is the pause menu's, which a check cannot run: it ends the run).
static func _restart_goes_back_to_the_save(r: Node) -> void:
	r._playing()
	var wallet: Dictionary = CoinWallet.to_dict()
	var pack: Dictionary = InventoryManager.to_dict()
	InventoryManager.from_dict({})
	InventoryManager.try_add(&"battery", 2)
	var autosave: Variant = SettingsManager.get_setting("autosave", true)
	SettingsManager.set_setting("autosave", false)  # a quest that pays saves the run
	SaveSystem.save_all()
	SaveSystem.load_all()  # as Continue does: the economy is bound to the run
	InventoryManager.try_add(&"battery", 3)
	CoinWallet.add(500)
	var purse: int = CoinWallet.get_coins()
	GameManager.pause_game()
	var back: bool = GameManager.has_method("restart_from_save") and bool(GameManager.call("restart_from_save"))
	await r.get_tree().process_frame
	if not is_instance_valid(r):
		return
	await r.get_tree().process_frame
	if not is_instance_valid(r):
		return
	r._ok(back and GameManager.is_playing() and not r.get_tree().paused and InventoryManager.count_of(&"battery") == 2 and CoinWallet.get_coins() == purse,
		"RST1 Restart goes back to the last save and leaves the game playing (answered %s, state %d, tree paused %s, batteries %d of 2, 5 before; the settled coins stay %d of %d)" % [
			back, GameManager.current_state, r.get_tree().paused, InventoryManager.count_of(&"battery"), CoinWallet.get_coins(), purse])
	InventoryManager.from_dict(pack)
	SettingsManager.set_setting("autosave", autosave)
	var source: String = FileAccess.get_file_as_string("res://scripts/ui/pause_menu.gd")
	r._ok(source.contains("GameManager.restart_from_save()") and not source.contains("fade_to(func() -> void: Routes.restart_game())"),
		"RST1b the pause menu's Restart button goes through GameManager.restart_from_save (source of scripts/ui/pause_menu.gd)")
	SaveSystem.consume_pending_player_pos()
	CoinWallet.from_dict(wallet)
	r.get_tree().paused = false
	r._playing()
