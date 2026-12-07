extends Node
signal coins_changed(new_amount: int)
signal purchase_failed(reason: String)
@export var start_coins: int = 0
var coins: int = 0
# The legacy vault key caps coins at 999. Guard the full live wallet separately
# so ordinary balances above 999 remain spendable without changing the vault format.
const WALLET_BALANCE_KEY: StringName = SecurityVault.WALLET_BALANCE_KEY
func _ready() -> void:
	if SecurityVault.has_checkpoint(SecurityVault.SAVE) and SecurityVault._checkpoint_bytes(SecurityVault.SAVE, 0).is_empty():
		SecurityVault.save_rejected = true
		return
	SecurityVault.load_game()
	# The vault is the guarded mirror of the wallet. A vault written by an
	# earlier session wins; a fresh profile keeps the scene's start_coins.
	coins = clampi(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, start_coins), 0, MAX_COINS) if SecurityVault.last_load_error == OK else clampi(start_coins, 0, MAX_COINS)
	if not SecurityVault.has_checkpoint(SecurityVault.SAVE) and not SecurityVault.save_rejected:
		_persist_balance(coins)
	else:
		coins_changed.emit(coins)

func _reconcile_ram_with_vault() -> void:
	var vault_coins: int = clampi(SecurityVault.get_guarded_int(&"coins", 0), 0, MAX_COINS)
	vault_coins = clampi(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, vault_coins), 0, MAX_COINS)
	if coins != vault_coins:
		coins = vault_coins
		SecurityVault.tamper_detected.emit(&"coin_wallet_ram_desync")


func _persist_balance(balance: int) -> bool:
	# A recovered vault backup can be inspected, but must never replace the
	# authenticated current receipt ledger.
	if SecurityVault.has_checkpoint(SecurityVault.SAVE) and SecurityVault._checkpoint_bytes(SecurityVault.SAVE, 0).is_empty():
		return false
	if SecurityVault.save_game({"coins": balance}) != OK:
		return false
	apply_saved_balance(balance)
	return true


func add(amount: int) -> void:
	if amount <= 0:
		return
	var balance := guarded_balance()
	_persist_balance(balance + mini(amount, MAX_COINS - balance))


func try_spend(amount: int) -> bool:
	if amount <= 0:
		return false
	var balance := guarded_balance()
	if balance < amount:
		purchase_failed.emit("not_enough_coins")
		EventBus.inventory_notice.emit(LocalizationManager.t("NOT_ENOUGH_COINS"))
		return false
	return _persist_balance(balance - amount)


func guarded_balance() -> int:
	_reconcile_ram_with_vault()
	return coins


## The vault already committed this value with its corresponding transaction.
func apply_saved_balance(balance: int) -> void:
	if balance != SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, -1):
		SecurityVault.tamper_detected.emit(&"uncommitted_wallet_balance")
		return
	coins = balance
	coins_changed.emit(coins)


func spend_clamped(amount: int) -> void:
	if amount > 0:
		_persist_balance(maxi(0, guarded_balance() - amount))


func get_coins() -> int:
	return guarded_balance()


## One payment per key for the life of the profile: a replayed achievements file unlocks again, but the coins were paid. The keys are the achievement ids (25 at most); the cap bounds a file.
const MAX_PAID: int = 64
var _paid: Array[String] = []

func add_once(key: String, amount: int) -> bool:
	if amount <= 0 or key.is_empty() or key.length() > 40 or _paid.has(key) or _paid.size() >= MAX_PAID:
		return false
	var balance := guarded_balance()
	_paid.append(key)
	if not _persist_balance(balance + mini(amount, MAX_COINS - balance)):
		_paid.erase(key)
		return false
	return true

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
	_paid.clear()
	var raw: Variant = d.get("paid", [])
	if raw is Array:
		for key: Variant in (raw as Array).slice(0, MAX_PAID):
			if key is String and not key.is_empty() and key.length() <= 40 and not _paid.has(key):
				_paid.append(key)
	# Continuing an older run must preserve profile purchases and spending.
	if not EconomyManager.owns_profile_wallet():
		_persist_balance(balance)
