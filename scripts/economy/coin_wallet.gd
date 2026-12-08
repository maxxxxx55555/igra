extends Node
signal coins_changed(new_amount: int)
signal purchase_failed(reason: String)
@export var start_coins: int = 0
var coins: int = 0
# The legacy vault key caps coins at 999. Guard the full live wallet separately
# so ordinary balances above 999 remain spendable without changing the vault format.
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
	var vault_coins: int = clampi(SecurityVault.get_guarded_int(&"coins", 0), 0, MAX_COINS)
	vault_coins = clampi(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, vault_coins), 0, MAX_COINS)
	if coins != vault_coins:
		coins = vault_coins
		SecurityVault.tamper_detected.emit(&"coin_wallet_ram_desync")

func _store_balance(balance: int, receipts: Array[String]) -> bool:
	if SecurityVault.save_game({"coins": balance, "wallet_paid": receipts}) != OK:
		return false
	_paid = receipts
	apply_saved_balance(balance)
	return true


func add(amount: int) -> void:
	if amount > 0:
		var balance := guarded_balance()
		_store_balance(balance + mini(amount, MAX_COINS - balance), _paid)


func try_spend(amount: int) -> bool:
	if amount <= 0:
		return false
	var balance := guarded_balance()
	if balance < amount:
		purchase_failed.emit("not_enough_coins")
		EventBus.inventory_notice.emit(LocalizationManager.t("NOT_ENOUGH_COINS"))
		return false
	return _store_balance(balance - amount, _paid)


func guarded_balance() -> int:
	_reconcile_ram_with_vault()
	return coins


## The vault already committed this value with the matching bonus receipt.
func apply_saved_balance(balance: int) -> void:
	if balance < 0 or balance > MAX_COINS or balance != SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, -1):
		SecurityVault.tamper_detected.emit(&"uncommitted_wallet_balance")
		return
	coins = balance
	coins_changed.emit(coins)


func spend_clamped(amount: int) -> void:
	if amount > 0:
		_store_balance(maxi(0, guarded_balance() - amount), _paid)


func get_coins() -> int:
	return guarded_balance()


## One payment per key for the life of the profile: a replayed achievements file unlocks again, but the coins were paid. The keys are the achievement ids (25 at most); the cap bounds a file.
const MAX_PAID: int = SecurityVault.MAX_WALLET_RECEIPTS
var _paid: Array[String] = []

func add_once(key: String, amount: int) -> bool:
	if amount <= 0 or key.is_empty() or key.length() > 40 or _paid.has(key) or _paid.size() >= MAX_PAID:
		return false
	var balance := guarded_balance()
	var receipts := _paid.duplicate()
	receipts.append(key)
	return _store_balance(balance + mini(amount, MAX_COINS - balance), receipts)

func to_dict() -> Dictionary:
	_reconcile_ram_with_vault()
	return {"coins": coins, "paid": _paid.duplicate()}
## Anti-tamper sanity clamp (RELEASE CONVERGENCE, STEP 5): a hand-edited save
## used to set `coins` to any int with no bound — not a security hole per se
## (single-player, no leaderboard payout), but an easy path to display/economy
## nonsense (negative balance, overflow-scale numbers). 999999 is well above
## anything reachable by legitimate play (shop prices are 1500-4000), not a
## design cap.
const MAX_COINS: int = 999999

func from_dict(d: Dictionary) -> void:
	var raw_coins: Variant = d.get("coins", start_coins)
	var balance := clampi(start_coins, 0, MAX_COINS)
	if raw_coins is int:
		balance = clampi(raw_coins, 0, MAX_COINS)
	elif raw_coins is float and is_finite(raw_coins):
		balance = int(clampf(raw_coins, 0.0, float(MAX_COINS)))
	var receipts := _paid.duplicate()
	var raw: Variant = d.get("paid", [])
	if raw is Array:
		for key: Variant in (raw as Array).slice(0, MAX_PAID):
			if receipts.size() == MAX_PAID:
				break
			if key is String and not key.is_empty() and key.length() <= 40 and not receipts.has(key):
				receipts.append(key)
	_store_balance(balance, receipts)
