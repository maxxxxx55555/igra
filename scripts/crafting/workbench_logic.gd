extends RefCounted
## The workbench's one recipe table (GDD §9, §20) and its rules, shared by the screen (ui/workbench.gd), the
## world station and the tests. A recipe with a "blueprint" needs that blueprint learned (ProgressTracker; the
## pickup is spent on learning). One with a "flag" gives an ability, once; the others give `count` of `result`.

const RECIPES: Array[Dictionary] = [
	{"id":"medkit","name_key":"ITEM_MEDKIT","result":"medkit","count":1,"components":[["fabric",2],["alcohol",1]]},
	{"id":"battery","name_key":"ITEM_BATTERY","result":"battery","count":1,"components":[["cable",1],["fuse",1]]},
	{"id":"noise_bomb","name_key":"ITEM_NOISE_BOMB","result":"noise_bomb","count":1,"components":[["gunpowder",2],["case",1]]},
	{"id":"lockpick","name_key":"ITEM_LOCKPICK","result":"lockpick","count":1,"components":[["metal",2]]},
	{"id":"repair_kit","name_key":"ITEM_REPAIR_KIT","result":"repair_kit","count":1,"components":[["fabric",3],["tool",1]]},
	{"id":"firework","name_key":"ITEM_FIREWORK","result":"firework","count":1,"components":[["gunpowder",1],["paper",1]]},
	{"id":"molotov","name_key":"ITEM_MOLOTOV","result":"molotov","count":1,"components":[["bottle",1],["fabric",1],["alcohol",1]]},
	{"id":"makeshift_lamp","name_key":"ITEM_MAKESHIFT_LAMP","result":"makeshift_lamp","count":1,"components":[["metal",2],["battery",1]]},
	# GDD §9: the five blueprints, found in D2, D4, D7, D8 and D9 (DistrictLoot.WORKBENCH_BLUEPRINTS).
	{"id":"enhanced_battery","name_key":"ITEM_ENHANCED_BATTERY","result":"enhanced_battery","count":1,"components":[["battery",2],["cable",1]],"blueprint":"enhanced_battery"},
	{"id":"uv_flashlight","name_key":"ITEM_UV_FLASHLIGHT","result":"","flag":"uv_flashlight","components":[["cable",3],["fuse",1],["battery",2]],"blueprint":"uv_flashlight"},
	{"id":"strobe_flashlight","name_key":"ITEM_STROBE_FLASHLIGHT","result":"","flag":"strobe_flashlight","components":[["fuse",2],["transformer",1]],"blueprint":"strobe_flashlight"},
	{"id":"portable_workbench","name_key":"ITEM_PORTABLE_WORKBENCH","result":"","flag":"portable_workbench","components":[["plank",5],["metal",2],["tool",1]],"blueprint":"portable_workbench"},
	{"id":"battery_l2","name_key":"ITEM_BATTERY_L2","result":"battery_l2","count":1,"components":[["enhanced_battery",1],["cable",2],["transformer",1]],"blueprint":"battery_l2"},
]

## The most the workbench screen lets a player craft at once (workbench.gd _change_qty): a larger ask is refused, so qty x count cannot wrap around to a negative (v10 G-RED2).
const MAX_QTY: int = 99

static func is_available(recipe: Dictionary) -> bool:
	return not recipe.has("blueprint") or ProgressTracker.knows_blueprint(String(recipe["blueprint"]))

## An ability recipe is crafted once.
static func is_done(recipe: Dictionary) -> bool:
	return recipe.has("flag") and ProgressTracker.has_crafted(String(recipe["flag"]))

static var _busy: bool = false

static func _parts(recipe: Dictionary, qty: int, reclaim: bool = false) -> Dictionary:
	var materials := {}
	for part in recipe["components"]:
		var count := int(part[1])
		materials[StringName(part[0])] = maxi(1, count >> 1) if reclaim else count * qty
	return materials

static func _output(recipe: Dictionary, qty: int) -> Dictionary:
	if recipe.has("flag"):
		return {}
	return {StringName(recipe["result"]): int(recipe["count"]) * qty}

static func _allowed(recipe: Dictionary, qty: int) -> bool:
	if qty < 1 or qty > MAX_QTY or recipe not in RECIPES:
		return false
	if not is_available(recipe) or is_done(recipe) or (recipe.has("flag") and qty > 1):
		return false
	for part in recipe["components"]:
		if not InventoryManager.has(StringName(part[0]), int(part[1]) * qty):
			return false
	return true

static func can_craft(recipe: Dictionary, qty: int = 1) -> bool:
	return _allowed(recipe, qty) and InventoryManager.can_exchange(_parts(recipe, qty), _output(recipe, qty))

## A larger batch can free a whole ingredient slot that a smaller one cannot.
## Check the exact post-exchange pack, starting at the material ceiling.
static func max_craftable(recipe: Dictionary) -> int:
	if not _allowed(recipe, 1):
		return 0
	var limit := 1 if recipe.has("flag") else MAX_QTY
	for part in recipe["components"]:
		var have := InventoryManager.count_of(StringName(part[0]))
		limit = mini(limit, floori(float(have) / float(part[1])))
	for qty in range(limit, 0, -1):
		if InventoryManager.can_exchange(_parts(recipe, qty), _output(recipe, qty)):
			return qty
	return 0

static func _record(flag: String, made: int) -> void:
	if not flag.is_empty():
		ProgressTracker.mark_crafted(flag)
	ProgressTracker.crafted += made

## InventoryManager stages both sides on a private copy of the live pack.
## Keep the guard through synchronous quest, pickup and inventory callbacks.
static func _exchange(cost: Dictionary, gain: Dictionary, index: int, announce: bool, committed := Callable()) -> bool:
	if _busy:
		return false
	_busy = true
	var success := InventoryManager.exchange(cost, gain, index, announce, committed)
	_busy = false
	return success

static func craft(recipe: Dictionary, qty: int = 1) -> bool:
	if not _allowed(recipe, qty):
		return false
	var made := 1 if recipe.has("flag") else int(recipe["count"]) * qty
	var record := _record.bind(String(recipe.get("flag", "")), made)
	return _exchange(_parts(recipe, qty), _output(recipe, qty), -1, true, record)

# Loose components can be broken down, never assembled back for profit.
const SALVAGE_ONLY := {
	"scrap": "metal", "gear": "tool", "wiring": "cable",
	"motor": "gear", "circuit": "transistor",
}

static func _salvageable(recipe: Dictionary) -> bool:
	if recipe in RECIPES:
		return not recipe.has("flag")
	var id := String(recipe.get("id", ""))
	return SALVAGE_ONLY.has(id) and recipe == find(id)

## Spend the selected copy only. Returned parts are not a new pickup.
static func can_salvage(recipe: Dictionary, index: int = -1) -> bool:
	if not _salvageable(recipe):
		return false
	return InventoryManager.can_exchange(_output(recipe, 1), _parts(recipe, 1, true), index)

static func salvage(recipe: Dictionary, index: int = -1) -> bool:
	if not _salvageable(recipe):
		return false
	return _exchange(_output(recipe, 1), _parts(recipe, 1, true), index, false)

static func find(id: String) -> Dictionary:
	if SALVAGE_ONLY.has(id):
		return {"id": id, "result": id, "count": 1, "components": [[SALVAGE_ONLY[id], 1]]}
	for recipe in RECIPES:
		if recipe["id"] == id:
			return recipe
	return {}
