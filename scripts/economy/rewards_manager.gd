extends Node
# D1 and its first secret pay 250. Their one-time quests cover the
# remaining 750 for backpack slots without changing the district curve.
const FIRST_REPAIR_COINS: int = 600
const FIRST_SECRET_COINS: int = 150
const FIRST_REPAIR_XP: int = 25
const REWARD_SECRET: int = 50
const REWARD_DISTRICT_RESTORED: int = 200
## GDD.md:229 coin curve "0-200 at D1 -> 8000+ by D11": the n-th district in
## DistrictManager.DISTRICTS order pays 200 + 100*(n-1) (D1 200 ... D11 1200,
## 7700 in all). The old flat 200 measured 3439 coins at the end of a winning
## bot run (C8 rc12, seed 2): under half the curve.
const REWARD_DISTRICT_STEP: int = 100
const REWARD_ACHIEVEMENT: int = 100
func _ready() -> void:
	EventBus.secret_found.connect(_on_secret)
	EventBus.district_restored.connect(_on_district)
	EventBus.achievement_unlocked.connect(_on_achievement)
func _reward(base: int) -> int:
	var amount := float(base) * NewGamePlus.get_modifier_multiplier("rewards")
	if not is_finite(amount) or amount <= 0.0 or amount > CoinWallet.MAX_COINS:
		return 0
	return int(amount)
func _credit(amount: int) -> bool:
	if amount <= 0 or not SecurityVault.grants_allowed():
		return false
	var before := CoinWallet.guarded_balance()
	CoinWallet.add(amount)
	return CoinWallet.get_coins() == before + amount


func _on_secret(_secret_id: StringName) -> void:
	var amount := _reward(REWARD_SECRET)
	if not _credit(amount):
		return
	EventBus.inventory_notice.emit(LocalizationManager.tf("REWARD_SECRET", [amount]))
func _on_district(district_id: StringName, _stage: int) -> void:
	var index := maxi(DistrictManager.DISTRICTS.find(String(district_id)), 0)
	var amount := _reward(REWARD_DISTRICT_RESTORED + REWARD_DISTRICT_STEP * index)
	if not _credit(amount):
		return
	EventBus.inventory_notice.emit(LocalizationManager.tf("REWARD_DISTRICT", [amount]))
func _on_achievement(achievement_id: StringName) -> void:
	var amount := _reward(REWARD_ACHIEVEMENT)
	if not CoinWallet.add_once("ach_" + String(achievement_id), amount):
		return
	EventBus.inventory_notice.emit(LocalizationManager.tf("REWARD_ACHIEVEMENT", [amount]))