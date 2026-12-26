extends RefCounted

const START := Vector3(600.0, 2.0, 600.0)
const PLAYER := preload("res://scenes/player/player_3d.tscn")
const PICKUP := preload("res://scenes/pickups/item_pickup_3d.tscn")

class Target extends StaticBody3D:
	var hp := 20.0
	var hits := 0

	func take_damage(amount: float, _origin: Vector3, _kind: int) -> void:
		hp -= amount
		hits += 1


static func run(host: Node) -> void:
	var game_state := GameManager.current_state
	var progress := ProgressTracker.to_dict()
	var pack := InventoryManager.to_dict().duplicate(true)
	var previous_auto := bool(SettingsManager.get_setting("auto_sprint", true))
	var was_paused := host.get_tree().paused
	GameManager.current_state = GameManager.GameState.PLAYING
	host.get_tree().paused = false
	UIManager.close_all_blocking(true)
	EventBus.hud_visibility_changed.emit(true)
	ProgressTracker.from_dict({"weapons": ["pistol", "shotgun"], "ammo": 9})
	InventoryManager.from_dict({"slots": []})
	var world := Node3D.new()
	host.add_child(world)
	var player := PLAYER.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	player.global_position = START
	player.mark_spawn_as_grounded(START)
	IntegrityGuard._process(0.016)
	IntegrityGuard._process(12.0)
	host.check(IntegrityGuard.tampered, "synthetic foreground delta taints the run")
	IntegrityGuard.tampered = false
	IntegrityGuard._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	IntegrityGuard._process(20.0)
	IntegrityGuard._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	IntegrityGuard._process(20.0)
	host.check(not IntegrityGuard.tampered, "live player resume skips the first delta")
	IntegrityGuard._check_player_position()
	player.global_position += Vector3.RIGHT * 60.0
	IntegrityGuard._check_player_position()
	host.check(IntegrityGuard.tampered and player.global_position == START, "unannounced jump rolled back")
	IntegrityGuard.tampered = false
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.global_position = START
	camera.make_current()
	_test_vitals(host, player)
	await _test_weapons(host, player)
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(world) or not world.is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
		return
	await _test_cover(host, world, player)
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(world) or not world.is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
		return
	_test_claims(host, world, player)
	world.free()
	InputService.release_touch_input()
	SettingsManager.set_setting("auto_sprint", previous_auto)
	InventoryManager.from_dict(pack)
	ProgressTracker.from_dict(progress)
	GameManager.current_state = game_state
	if is_instance_valid(host) and host.is_inside_tree():
		host.get_tree().paused = was_paused


static func _test_vitals(host: Node, player: Node) -> void:
	player.hp = 50.0
	player.stamina = 44.0
	player.battery = 33.0
	player.take_damage(-10.0)
	player.take_damage(INF)
	player.apply_dot(-15.0)
	player.heal(INF)
	player.consume_battery(-10.0)
	player.add_battery(INF)
	host.check(player.hp == 50.0 and player._damage_grace_timer == 0.0 and player.battery == 33.0, "invalid damage, healing and battery costs leave vitals and grace unchanged")
	var cap: float = player.stats.max_hp
	var capacity: float = player.battery_max
	var endurance: float = player.stats.stamina_max
	for field: String in ["max_hp", "hp", "battery", "stamina", "battery_max", "stamina_max"]:
		var key := StringName("runtime_player_%s_%d" % [field, player.get_instance_id()])
		SecurityVault._primary[key] = PackedByteArray([99])
	host.check(player.stats.max_hp == cap and player.hp == 50.0 and player.battery == 33.0 and player.stamina == 44.0, "vital mirrors recover authentic values")
	host.check(player.battery_max == capacity and player.stats.stamina_max == endurance, "capacity mirrors recover battery and stamina limits")
	for wanted: float in [120.0, 140.0, 100.0]:
		player.battery_max = wanted
		player.stats.stamina_max = wanted
		player.stats.max_hp = wanted
		host.check(player.battery_max == wanted and player.stats.stamina_max == wanted and player.stats.max_hp == wanted, "every capacity upgrade is kept (%.0f)" % wanted)
	player.battery_max = capacity
	player.stats.stamina_max = endurance
	player.stats.max_hp = cap
	player._attack_phase = "windup"
	player.velocity = Vector3.BACK * 5.0
	player.apply_status(EnemyRosterData.Status.BURN, 3.0, 5.0)
	var burning: bool = player.status_fx.active.has(EnemyRosterData.Status.BURN)
	player._reset_combat_state()
	host.check(burning and player._attack_phase == "none" and player.status_fx.active.is_empty() and player.velocity == Vector3.ZERO, "district reset drops burn, knockback and melee windup")
	player._on_district_arrived(&"suburbs")
	player.apply_status(EnemyRosterData.Status.BURN, 3.0, 5.0)
	player._on_district_arrived(&"suburbs")
	host.check(player.status_fx.active.has(EnemyRosterData.Status.BURN), "touching the street trigger again does not put out a fire")
	player._on_district_arrived(&"residential")
	host.check(player.status_fx.active.is_empty(), "another street does")
	player.global_position = Vector3(START.x, -30.0, START.z)
	player.velocity = Vector3.DOWN * 42.0
	player._check_fall_recovery()
	host.check(player.global_position == START and player.velocity == Vector3.ZERO, "fall restores a stationary grounded pose")
	SettingsManager.set_setting("auto_sprint", true)
	InputService.set_joy_active(true)
	InputService.set_joy_move_dir(Vector2.UP, 1.0)
	var sprint := InputService.is_run_held()
	host.check(sprint and not InputService.is_run_held(true), "aiming yields rim sprint")
	InputService.attack_held = true
	host.check(sprint and not InputService.is_run_held(), "firing yields rim sprint")
	InputService.attack_held = false
	host.check(InputService.is_run_held(), "maintained stick throw resumes sprint")
	InputService.release_touch_input()


static func _test_weapons(host: Node, player: Node) -> void:
	var tree := host.get_tree()
	var manager := player.get_node("WeaponManager") as WeaponManager
	manager.equip(&"pistol")
	var gun := manager.get_current_weapon()
	host.check(not gun.fire(START, Vector3.UP) and gun.current_ammo == 12, "draw locks the trigger")
	gun._draw_left = 0.0
	host.check(not gun.can_fire(), "clearing the draw animation does not unlock the trigger")
	await tree.create_timer(0.35).timeout
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(tree) or not is_instance_valid(gun) or not is_instance_valid(manager):
		return
	var interval := gun.fire_rate
	var reload_seconds := gun.reload_time
	gun.fire_rate = 0.001
	gun.reload_time = 0.001
	IntegrityGuard.tampered = false
	host.check(not gun.can_fire() and IntegrityGuard.tampered and gun.fire_rate == interval and gun.reload_time == reload_seconds, "altered weapon timings are rejected and restored")
	gun.current_ammo = 3
	tree.paused = true
	host.check(not gun.try_reload() and not gun.fire(START, Vector3.UP), "pause blocks reload and firing")
	tree.paused = false
	SecurityVault._primary[&"runtime_rounds_pistol"] = PackedByteArray([99])
	host.check(gun.current_ammo == 3, "magazine mirror recovers spent rounds")
	host.check(gun.try_reload() and not gun.fire(START, Vector3.UP) and not gun.try_reload(), "reload blocks fire and re-entry")
	gun._reload_timer = 0.0
	gun._physics_process(0.05)
	host.check(gun.is_reloading() and gun.current_ammo == 3 and manager.reserve() == 9, "clearing the reload animation cannot transfer ammunition early")
	manager.equip(&"shotgun")
	host.check(not gun.is_reloading() and not gun.can_fire() and manager.reserve() == 9 and gun.current_ammo == 3, "swap cancels reload without a transfer")
	manager.equip(&"pistol")
	await tree.create_timer(0.35).timeout
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(tree) or not is_instance_valid(gun) or not is_instance_valid(manager):
		return
	host.check(gun.fire(START, Vector3.UP), "draw completes after a swap")
	gun._fire_timer = 0.0
	gun._physics_process(INF)
	host.check(not gun.fire(START, Vector3.UP) and gun.current_ammo == 2, "resetting the timer cannot fire twice in one tick")
	manager.equip(&"shotgun")
	var other := manager.get_current_weapon()
	host.check(other._next_shot_tick >= gun._next_shot_tick, "a quick swap preserves the previous shot cooldown")
	manager.equip(&"pistol")
	await tree.create_timer(0.35).timeout
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(tree) or not is_instance_valid(gun) or not is_instance_valid(manager):
		return
	host.check(manager.take_ammo(-2) == 0 and manager.reserve() == 9, "negative reserve requests are inert")
	var saved := ProgressTracker.to_dict()
	host.check(saved.get("magazines", {}).get("pistol", -1) == 2, "checkpoint retains spent rounds")
	GameManager.current_state = GameManager.GameState.DEAD
	host.check(not gun.try_reload() and not gun.can_fire(), "death blocks reload and fire")
	GameManager.current_state = GameManager.GameState.PLAYING
	gun.current_ammo = 0
	manager.fire()
	host.check(gun.is_reloading(), "dry trigger starts a reload")
	await tree.create_timer(gun.reload_time + 0.25).timeout
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(gun) or not is_instance_valid(manager):
		return
	host.check(not gun.is_reloading() and gun.current_ammo == 9 and manager.reserve() == 0, "reload spends exactly the partial reserve")
	ProgressTracker.from_dict(saved)
	host.check(gun.current_ammo == 2 and manager.reserve() == 9, "restore retains both magazine and reserve")
	manager.holster()
	host.check(not gun.fire(START, Vector3.UP) and not gun.try_reload(), "holstered gun cannot spend ammunition")


static func _box(parent: Node, body: PhysicsBody3D, point: Vector3, size: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)
	body.global_position = point


static func _test_cover(host: Node, world: Node3D, player: Node) -> void:
	var shooter := SharpshooterMonster.new()
	world.add_child(shooter)
	shooter.set_physics_process(false)
	shooter.global_position = START + Vector3.FORWARD * 6.0
	shooter.player_ref = player
	var wall := StaticBody3D.new()
	_box(world, wall, START + Vector3.FORWARD, Vector3(3.0, 4.0, 0.2))
	var target := Target.new()
	_box(world, target, START + Vector3.FORWARD * 4.0, Vector3.ONE)
	var gun := WeaponBase.new()
	world.add_child(gun)
	gun.set_shooter(player)
	await host.get_tree().physics_frame
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(shooter) or not is_instance_valid(wall) or not is_instance_valid(target) or not is_instance_valid(gun):
		return
	await host.get_tree().physics_frame
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(shooter) or not is_instance_valid(wall) or not is_instance_valid(target) or not is_instance_valid(gun):
		return
	host.check(not shooter._can_strike(), "solid cover blocks ranged attacks")
	shooter.set_global_position(START + Vector3.FORWARD * 1.7)
	host.check(not shooter._can_strike(), "solid cover blocks melee at contact")
	shooter.apply_knockback(Vector3(NAN, 0.0, 0.0))
	host.check(shooter._knockback_vel == Vector3.ZERO, "invalid knockback cannot poison enemy movement")
	var wall_pos := wall.get_global_position()
	gun._hitscan(wall_pos, Vector3.FORWARD, 25.0, wall_pos)
	host.check(target.hits == 0, "a ray starting in a closed door cannot escape it")
	wall.free()
	await host.get_tree().physics_frame
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(shooter) or not is_instance_valid(target) or not is_instance_valid(gun):
		return
	host.check(shooter._can_strike(), "opening the door restores attack contact")
	gun._hitscan(START, Vector3.FORWARD, 25.0, START)
	gun._hitscan(START, Vector3.FORWARD, 25.0, START)
	host.check(target.hits == 1, "subsequent pellets ignore a dying target")


static func _test_claims(host: Node, world: Node3D, player: Node) -> void:
	var flow := Wave2DistrictFlow.new()
	world.add_child(flow)
	flow.start_district(0, [], false)
	GameManager.current_state = GameManager.GameState.PAUSED
	host.get_tree().paused = true
	host.check(not flow.try_collect_relay_part("d0_relay_00"), "a paused repair cannot claim a relay")
	host.get_tree().paused = false
	GameManager.current_state = GameManager.GameState.PLAYING
	host.check(not flow.try_collect_relay_part("d1_relay_00"), "wrong-district relay refused")
	host.check(flow.try_collect_relay_part("d0_relay_00") and not flow.try_collect_relay_part("d0_relay_01"), "rapid relay taps commit one part")
	var checkpoint := flow.to_dict()
	flow.restore(checkpoint)
	host.check(flow.parts_collected() == 1 and not flow.try_collect_relay_part("d0_relay_00"), "restoring relay progress cannot replay a claim")
	var pickup := PICKUP.instantiate() as ItemPickup3D
	pickup.item_id = &"fuse"
	pickup.loot_key = "suburbs:0"
	world.add_child(pickup)
	var before := InventoryManager.count_of(&"fuse")
	var observed: Array[bool] = []
	var observe := func() -> void:
		observed.append(ProgressTracker.is_loot_taken(pickup.loot_key))
	GameManager.current_state = GameManager.GameState.PAUSED
	host.get_tree().paused = true
	pickup._on_body_entered(player)
	host.check(not pickup._picked_up and InventoryManager.count_of(&"fuse") == before, "paused pickup leaves inventory unchanged")
	host.get_tree().paused = false
	GameManager.current_state = GameManager.GameState.DEAD
	pickup._on_body_entered(player)
	host.check(not pickup._picked_up, "a dead player leaves a fuse in the world")
	GameManager.current_state = GameManager.GameState.PLAYING
	EventBus.inventory_changed.connect(observe, CONNECT_ONE_SHOT)
	pickup._on_body_entered(player)
	var replay := PICKUP.instantiate() as ItemPickup3D
	replay.item_id = pickup.item_id
	replay.loot_key = pickup.loot_key
	world.add_child(replay)
	replay._on_body_entered(player)
	host.check(observed == [true] and InventoryManager.count_of(&"fuse") == before + 1, "save observers see the fuse and its single-use key together")
	var saved := SaveSystem._read_validated(SaveSystem.SAVE_PATH)
	host.check(saved.get("progress", {}).get("loot_taken", []).has(pickup.loot_key), "checkpoint commits fuse pickup before death")
	GameManager.current_state = GameManager.GameState.DEAD
	host.check(not flow.try_collect_relay_part("d0_relay_01"), "death stops relay interaction")
	GameManager.current_state = GameManager.GameState.PLAYING
	InventoryManager.from_dict(saved.get("inventory", {}))
	ProgressTracker.from_dict(saved.get("progress", {}))
	replay._on_body_entered(player)
	host.check(InventoryManager.count_of(&"fuse") == before + 1, "retry restores exactly one fuse")
	if EventBus.inventory_changed.is_connected(observe):
		EventBus.inventory_changed.disconnect(observe)
