extends RefCounted
## Two things at once: relay claims, death over a pause, a pinch while firing, a relay during a reload, and Play losing
## its network after the catalog loaded.

const START := Vector3(620.0, 2.0, 620.0)
const PLAYER := preload("res://scenes/player/player_3d.tscn")


## Play in airplane mode: the service stays bound and the prices stay loaded, but nothing can be bought.
class OfflinePlay extends Node:
	var online := true
	var launches := 0
	var queries := 0

	func queryProducts(_catalog: String) -> void:
		queries += 1

	func isAvailable() -> bool:
		return online

	func launchPurchase(_sku: String, _consumable: bool) -> void:
		launches += 1


static func run(host: Node) -> void:
	var game_state := GameManager.current_state
	var was_paused := host.get_tree().paused
	var progress := ProgressTracker.to_dict()
	GameManager.current_state = GameManager.GameState.PLAYING
	host.get_tree().paused = false
	UIManager.close_all_blocking(true)
	_test_relays(host)
	_test_airplane(host)
	await _test_hands(host)
	if not is_instance_valid(host) or not host.is_inside_tree():
		return
	ProgressTracker.from_dict(progress)
	GameManager.current_state = game_state
	host.get_tree().paused = was_paused


## Every choice of six of the eight relays opens the fuse box; five never do and a seventh is refused.
static func _test_relays(host: Node) -> void:
	var good := 0
	for left: int in 8:
		for out: int in range(left + 1, 8):
			var flow := Wave2DistrictFlow.new()
			host.add_child(flow)
			flow.start_district(0, [], false)
			var opened_early := false
			for index: int in 8:
				if index == left or index == out:
					continue
				opened_early = opened_early or flow.get_state() != Wave2DistrictFlow.STATE_SCAVENGE
				flow._last_interact_msec = -Wave2DistrictFlow.INTERACT_DEBOUNCE_MSEC
				flow.try_collect_relay_part("d0_relay_%02d" % index)
			flow._last_interact_msec = -Wave2DistrictFlow.INTERACT_DEBOUNCE_MSEC
			var seventh := flow.try_collect_relay_part("d0_relay_%02d" % left)
			if flow.get_state() == Wave2DistrictFlow.STATE_FUSEBOX and flow.parts_collected() == 6 and not opened_early and not seventh:
				good += 1
			flow.free()
	host.check(good == 28, "every six of the eight relays open the fuse box (%d of 28)" % good)
	var forged := Wave2DistrictFlow.new()
	host.add_child(forged)
	forged.start_district(0, [], false)
	for id: String in ["", "d0_relay_08", "d0_relay_-1", "d0_relay_1", "d0_relay_01_x", "relay"]:
		forged._last_interact_msec = -Wave2DistrictFlow.INTERACT_DEBOUNCE_MSEC
		host.check(not forged.try_collect_relay_part(id) and forged.parts_collected() == 0, "relay id '%s' refused" % id)
	forged.free()


static func _test_airplane(host: Node) -> void:
	var play := OfflinePlay.new()
	host.add_child(play)
	var bridge: Variant = BillingService._bridge
	var display: Dictionary = BillingService._store_display.duplicate(true)
	var ready: bool = BillingService._catalog_ready
	BillingService._bridge = play
	BillingService._on_products_loaded(JSON.stringify([{"sku": "tls_supply_drop_small", "formatted_price": "0,99 €"}]))
	host.check(BillingService.has_live_price("tls_supply_drop_small"), "a loaded catalog sells online")
	var coins := CoinWallet.get_coins()
	var reasons: Array[String] = []
	var note := func(_sku: String, reason: String) -> void: reasons.append(reason)
	BillingService.purchase_failed.connect(note)
	play.online = false
	host.check(not BillingService.has_live_price("tls_supply_drop_small"), "airplane mode greys the offer out")
	BillingService.buy_sku("tls_supply_drop_small")
	host.check(play.launches == 0 and reasons == ["ITEM_UNAVAILABLE"], "an offline tap fails at once")
	host.check(BillingService._pending_sku.is_empty() and CoinWallet.get_coins() == coins, "an offline tap leaves no wait and no coins")
	play.online = true
	BillingService.buy_sku("tls_supply_drop_small")
	host.check(play.launches == 1 and BillingService._pending_sku == "tls_supply_drop_small", "the same offer opens once the network is back")
	# The network goes between the tap and Play's sheet: the bridge answers with an error, never with a receipt.
	BillingService._on_bridge_purchase_failed("tls_supply_drop_small", "NETWORK_ERROR", "Billing unavailable")
	host.check(BillingService._pending_sku.is_empty() and reasons.back() == "NETWORK_ERROR" and CoinWallet.get_coins() == coins,
		"a network lost during checkout frees the shop and grants nothing")
	BillingService.purchase_failed.disconnect(note)
	BillingService._bridge = bridge
	BillingService._store_display = display
	BillingService._catalog_ready = ready
	play.free()


static func _touch(index: int, at: Vector2, down: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	return event


static func _test_hands(host: Node) -> void:
	var tree := host.get_tree()
	ProgressTracker.from_dict({"weapons": ["pistol"], "ammo": 9})
	var world := Node3D.new()
	host.add_child(world)
	var player := PLAYER.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	player.global_position = START
	player.mark_spawn_as_grounded(START)
	var manager := player.get_node("WeaponManager") as WeaponManager
	manager.equip(&"pistol")
	var gun := manager.get_current_weapon()
	await tree.create_timer(0.6).timeout
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(world) or not is_instance_valid(tree) or not is_instance_valid(player) or not is_instance_valid(gun):
		return
	# Two fingers pinch while a third holds the trigger: the shot leaves, the lens moves, the view does not turn.
	var size: Vector2 = player.get_viewport().get_visible_rect().size
	var one := Vector2(size.x * 0.62, size.y * 0.40)
	var two := one + Vector2(size.x * 0.08, 0.0)
	player._track_look_ownership(_touch(4, one, true))
	player._track_swipe(_touch(4, one, true))
	player._track_pinch(_touch(4, one, true))
	player._track_swipe(_touch(5, two, true))
	player._track_pinch(_touch(5, two, true))
	host.check(player._pinch_dist > 0.0, "two fingers start a pinch")
	var yaw: float = player.rotation.y
	var rounds: int = gun.current_ammo
	InputService.attack_held = true
	var drag := InputEventScreenDrag.new()
	drag.index = 5
	drag.position = two + Vector2(size.x * 0.06, 0.0)
	drag.relative = Vector2(size.x * 0.06, 0.0)
	player._input(drag)
	host.check(gun.fire(START, Vector3.UP) and gun.current_ammo == rounds - 1, "a pinch does not block the trigger")
	host.check(is_equal_approx(player.rotation.y, yaw), "a pinch while firing does not turn the view")
	InputService.attack_held = false
	player._clear_touch_state()
	# A relay taken in the middle of a reload: both finish, once each.
	var flow := Wave2DistrictFlow.new()
	world.add_child(flow)
	flow.start_district(0, [], false)
	host.check(gun.try_reload() and flow.try_collect_relay_part("d0_relay_04"), "a relay can be taken during a reload")
	host.check(gun.is_reloading() and flow.parts_collected() == 1, "the reload goes on and the relay counts once")
	# Death over an open pause: the run is over, the tree runs, and no late resume brings it back.
	GameManager.pause_game()
	host.check(GameManager.is_paused() and tree.paused, "pause holds the run")
	GameManager.trigger_death()
	host.check(GameManager.is_dead() and not tree.paused, "death wins over a pause")
	GameManager.resume_game()
	GameManager.pause_game()
	GameManager.trigger_win()
	host.check(GameManager.is_dead() and not tree.paused, "a dead run cannot pause, resume or win")
	host.check(not gun.fire(START, Vector3.UP), "a dead hand does not fire")
	UIManager.close_all_blocking(true)
	world.free()
	InputService.release_touch_input()
