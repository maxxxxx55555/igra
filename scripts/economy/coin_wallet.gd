extends Node
signal coins_changed(new_amount: int)
signal purchase_failed(reason: String)
@export var start_coins: int = 0
var coins: int = 0
var _writing := false
# The durable profile is authoritative; neither the presentation balance nor
# a caller-provided transaction price can grant credit.
const WALLET_BALANCE_KEY: StringName = SecurityVault.WALLET_BALANCE_KEY
func _ready() -> void:
	var profile := SecurityVault.load_game()
	_paid.assign(profile.get("wallet_paid", []))
	# The vault is the guarded mirror of the wallet. A vault written by an
	# earlier session wins; a fresh profile keeps the scene's start_coins.
	if SecurityVault.last_load_error == OK:
		coins = clampi(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, start_coins), 0, MAX_COINS)
	else:
		coins = 0
	if SecurityVault.last_load_error == ERR_FILE_NOT_FOUND:
		_store_balance(clampi(start_coins, 0, MAX_COINS), _paid)
	else:
		coins_changed.emit(coins)

func _reconcile_ram_with_vault() -> void:
	var locked := _writing
	_writing = true
	var vault_coins: int = clampi(SecurityVault.get_guarded_int(&"coins", 0), 0, MAX_COINS)
	vault_coins = clampi(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, vault_coins), 0, MAX_COINS)
	# A receipt dropped from memory would let its coins be paid twice: the committed ones always count.
	for key: String in SecurityVault.committed_receipts():
		if not _paid.has(key):
			_paid.append(key)
	if coins != vault_coins:
		coins = vault_coins
		SecurityVault.report_ram_tamper(&"coin_wallet_ram_desync")
	_writing = locked

func _store_balance(balance: int, receipts: Array[String]) -> bool:
	if _writing or balance < 0 or balance > MAX_COINS:
		return false
	_writing = true
	var committed := _persist_locked(balance, receipts)
	_writing = false
	return committed


func _persist_locked(balance: int, receipts: Array[String]) -> bool:
	if SecurityVault.save_game({"coins": balance, "wallet_paid": receipts}) != OK:
		return false
	_paid = receipts
	apply_saved_balance(balance)
	return true


func _not_enough() -> void:
	purchase_failed.emit("not_enough_coins")
	EventBus.inventory_notice.emit(LocalizationManager.t("NOT_ENOUGH_COINS"))


func valid_delta(amount: Variant) -> bool:
	if amount is int:
		return amount > 0 and amount <= MAX_COINS
	if amount is float:
		return is_finite(amount) and amount > 0.0 and amount <= MAX_COINS and amount == floorf(amount)
	return false


func add(amount: Variant) -> void:
	if _writing or not valid_delta(amount) or not SecurityVault.grants_allowed():
		return
	_writing = true
	var balance := guarded_balance()
	if int(amount) <= MAX_COINS - balance:
		_persist_locked(balance + int(amount), _paid)
	_writing = false


func try_spend(amount: Variant) -> bool:
	if _writing or not valid_delta(amount):
		return false
	_writing = true
	var balance := guarded_balance()
	var committed := false
	if balance >= int(amount):
		committed = _persist_locked(balance - int(amount), _paid)
	else:
		_not_enough()
	_writing = false
	return committed


func _settle_upgrade(id: StringName, charge: int, from_blueprint: bool) -> bool:
	var shop := get_node_or_null("/root/ShopService")
	var upgrades := get_node_or_null("/root/UpgradeSystem")
	if _writing or shop == null or upgrades == null:
		return false
	var quote := int(shop.call(&"upgrade_price", id))
	if not valid_delta(quote) or (from_blueprint and charge != 0) or (not from_blueprint and charge != quote):
		return false
	_writing = true
	var balance := guarded_balance()
	var committed := false
	if charge > balance:
		_not_enough()
	elif SecurityVault._save_catalog_upgrade(id, charge, from_blueprint) == OK:
		# Publish both views before inventory/coin observers can read either one.
		coins = balance - charge
		upgrades.call(&"sync_from_vault")
		if charge > 0:
			coins_changed.emit(coins)
		committed = true
	_writing = false
	return committed


func guarded_balance() -> int:
	_reconcile_ram_with_vault()
	return coins


## The vault already committed this value with the matching bonus receipt.
func apply_saved_balance(balance: int, announce: bool = true) -> void:
	if balance < 0 or balance > MAX_COINS or balance != SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, -1):
		SecurityVault.tamper_detected.emit(&"uncommitted_wallet_balance")
		return
	coins = balance
	if not announce:
		return
	var was_writing := _writing
	_writing = true
	coins_changed.emit(coins)
	_writing = was_writing


func spend_clamped(amount: Variant) -> void:
	if _writing or not valid_delta(amount):
		return
	_writing = true
	_persist_locked(maxi(0, guarded_balance() - int(amount)), _paid)
	_writing = false


func get_coins() -> int:
	return guarded_balance()


## One payment per key for the life of the profile: a replayed achievements file unlocks again, but the coins were paid. The keys are the achievement ids (25 at most); the cap bounds a file.
const MAX_PAID: int = SecurityVault.MAX_WALLET_RECEIPTS
var _paid: Array[String] = []

func add_once(key: String, amount: Variant) -> bool:
	if _writing or not valid_delta(amount) or not SecurityVault.grants_allowed():
		return false
	_reconcile_ram_with_vault()
	if key.is_empty() or key.length() > 40 or _paid.has(key) or _paid.size() >= MAX_PAID:
		return false
	_writing = true
	var balance := guarded_balance()
	var committed := false
	if int(amount) <= MAX_COINS - balance:
		var receipts := _paid.duplicate()
		receipts.append(key)
		committed = _persist_locked(balance + int(amount), receipts)
	_writing = false
	return committed

func to_dict() -> Dictionary:
	_reconcile_ram_with_vault()
	return {"coins": coins, "paid": _paid.duplicate(), "purchase_marker": SecurityVault.purchase_marker()}
## Anti-tamper sanity clamp (RELEASE CONVERGENCE, STEP 5): a hand-edited save
## used to set `coins` to any int with no bound — not a security hole per se
## (single-player, no leaderboard payout), but an easy path to display/economy
## nonsense (negative balance, overflow-scale numbers). 999999 is well above
## anything reachable by legitimate play (shop prices are 1500-4000), not a
## design cap.
const MAX_COINS: int = 999999

func settle_daily(day: int, id: String, streak: int, reward: int) -> bool:
	if _writing or not valid_delta(reward):
		return false
	_writing = true
	var balance := guarded_balance()
	var done := SecurityVault.settle_daily(day, id, streak, balance, reward)
	if done:
		apply_saved_balance(balance + reward)
	_writing = false
	return done


func sync_committed(announce: bool = true) -> void:
	apply_saved_balance(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY), announce)


func from_dict(d: Dictionary) -> void:
	if _writing:
		return
	if not SecurityVault.run_economy().is_empty():
		sync_committed()
		return
	# Empty data is the explicit New Game path. Ordinary signed checkpoints
	# from before the last Play settlement must not erase paid currency.
	if not d.is_empty() and d.get("purchase_marker", "") != SecurityVault.purchase_marker():
		_reconcile_ram_with_vault()
		return
	var raw_coins: Variant = d.get("coins", start_coins)
	var balance := clampi(start_coins, 0, MAX_COINS)
	if raw_coins is int:
		balance = clampi(raw_coins, 0, MAX_COINS)
	elif raw_coins is float and is_finite(raw_coins):
		balance = int(clampf(raw_coins, 0.0, float(MAX_COINS)))
	_reconcile_ram_with_vault()
	var receipts := _paid.duplicate()
	var raw: Variant = d.get("paid", [])
	if raw is Array:
		for key: Variant in (raw as Array).slice(0, MAX_PAID):
			if receipts.size() == MAX_PAID:
				break
			if key is String and not key.is_empty() and key.length() <= 40 and not receipts.has(key):
				receipts.append(key)
	_store_balance(balance, receipts)
