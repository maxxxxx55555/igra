extends Node
signal coins_changed(new_amount: int)
signal purchase_failed(reason: String)
@export var start_coins: int = 0
var coins: int = 0
# The legacy vault key caps coins at 999. Guard the full live wallet separately
# so ordinary balances above 999 remain spendable without changing the vault format.
const WALLET_BALANCE_KEY: StringName = SecurityVault.WALLET_BALANCE_KEY
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SecurityVault.load_game()
	# The vault is the guarded mirror of the wallet. A vault written by an
	# earlier session wins; a fresh profile keeps the scene's start_coins.
	coins = clampi(SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, start_coins), 0, MAX_COINS) if SecurityVault.last_load_error == OK else start_coins
	_guard()
	coins_changed.emit(coins)

func _process(_delta: float) -> void:
	_reconcile_ram_with_vault()

func _reconcile_ram_with_vault() -> void:
	var vault_coins := SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, -1)
	if vault_coins < 0:
		vault_coins = SecurityVault.get_guarded_int(&"coins", 0)
	vault_coins = clampi(vault_coins, 0, MAX_COINS)
	if coins != vault_coins:
		coins = vault_coins
		SecurityVault.report_tamper(&"coin_wallet_ram_desync")
		coins_changed.emit(coins)

func _sync_vault_balance() -> void:
	SecurityVault.set_guarded_int(&"coins", coins)
	SecurityVault.set_guarded_int(WALLET_BALANCE_KEY, coins)

func _guard() -> void:
	coins = clampi(coins, 0, MAX_COINS)
	_sync_vault_balance()
	SecurityVault.save_game()

func add(amount: int) -> void:
	if amount <= 0:
		return
	_reconcile_ram_with_vault()
	coins += mini(amount, MAX_COINS - coins)
	_guard()
	coins_changed.emit(coins)
func try_spend(amount: int) -> bool:
	if amount <= 0:
		return false
	_reconcile_ram_with_vault()
	if coins < amount:
		purchase_failed.emit("not_enough_coins")
		EventBus.inventory_notice.emit(LocalizationManager.t("NOT_ENOUGH_COINS"))
		return false
	coins -= amount
	_guard()
	coins_changed.emit(coins)
	return true
func guarded_balance() -> int:
	_reconcile_ram_with_vault()
	return coins

## The vault already committed this value with the matching bonus receipt.
func apply_saved_balance(balance: int) -> void:
	if balance < 0 or balance > MAX_COINS \
		or balance != SecurityVault.get_guarded_int(WALLET_BALANCE_KEY, -1):
		SecurityVault.report_tamper(&"uncommitted_wallet_balance")
		return
	coins = balance
	coins_changed.emit(coins)

func spend_clamped(amount: int) -> void:
	if amount <= 0:
		return
	_reconcile_ram_with_vault()
	coins -= mini(amount, coins)
	_guard()
	coins_changed.emit(coins)

func get_coins() -> int:
	return guarded_balance()
## One payment per key for the life of the profile: a replayed achievements file unlocks again, but the coins were paid. The keys are the achievement ids (25 at most); the cap bounds a file.
const MAX_PAID: int = 64
var _paid: Array[String] = []

func add_once(key: String, amount: int) -> bool:
	if amount <= 0 or key.is_empty() or key.length() > 40 or _paid.has(key) or _paid.size() >= MAX_PAID:
		return false
	_paid.append(key)
	add(amount)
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
	coins = clampi(start_coins, 0, MAX_COINS)
	if raw_coins is int:
		coins = clampi(raw_coins, 0, MAX_COINS)
	elif raw_coins is float and is_finite(raw_coins):
		coins = int(clampf(raw_coins, 0.0, float(MAX_COINS)))
	_paid.clear()
	var raw: Variant = d.get("paid", [])
	if raw is Array:
		for key: Variant in (raw as Array).slice(0, MAX_PAID):
			if key is String and not key.is_empty() and key.length() <= 40 and not _paid.has(key):
				_paid.append(key)
	_guard()
	coins_changed.emit(coins)
