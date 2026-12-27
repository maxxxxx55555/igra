extends Node3D
## Run in an isolated user directory. Purchases and throws write real signed state.
const Workbench := preload("res://scripts/crafting/workbench_logic.gd")
const Player := preload("res://scripts/player/player_3d.gd")
const Switch := preload("res://scripts/world/power_switch.gd")

class Runtime extends Node:
	var _district_root: Node3D

	func _init() -> void:
		_district_root = Node3D.new()
		add_child(_district_root)

var actor: Player
var district: Node3D
var checks := 0
var failed := 0

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("[systems] FAIL ", what)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func _run() -> void:
	GameManager._change_state(GameManager.GameState.PLAYING)
	UIManager.close_all_blocking()
	var runtime := Runtime.new()
	runtime.name = "WorldRuntime"
	add_child(runtime)
	district = runtime._district_root
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	collider.shape = box
	ground.add_child(collider)
	ground.position.y = -0.5
	district.add_child(ground)
	var eye := Camera3D.new()
	add_child(eye)
	eye.make_current()
	actor = preload("res://scenes/player/player_3d.tscn").instantiate() as Player
	add_child(actor)
	actor.set_physics_process(false)
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(actor):
		return
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(actor):
		return
	_skills()
	_upgrades()
	_items()
	actor.queue_free()
	district.queue_free()
	MusicManager._clear_cues()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	print("[systems] ", checks - failed, "/", checks)
	# The last sounds need the mixer's time before the engine goes.
	GameManager.quit_game(1 if failed else 0)

func _skills() -> void:
	SkillTreeManager.add_skill_points(100)
	var ranks := {}
	var speed: float = actor.stats.walk_speed
	var slots := InventoryManager.slots.size()
	for branch: Dictionary in SkillTreeManager.SKILL_TREES.values():
		for id: String in branch.skills:
			var skill: Dictionary = branch.skills[id]
			for level in range(1, int(skill.max_level) + 1):
				var before := SkillTreeManager.get_skill_points()
				_check(SkillTreeManager.unlock_skill(id) and SkillTreeManager.get_skill_points() == before - int(skill.cost) and SkillTreeManager.get_skill_level(id) == level, "%s rank %d" % [id, level])
			ranks[id] = skill.max_level
	_check(ranks.size() == 18 and SecurityVault.run_economy().get("ranks") == ranks, "all skill ranks committed")
	_check(actor.stats.max_hp >= 160 and actor.stats.stamina_max >= 160 and actor.battery_max >= 150, "survival caps")
	_check(actor.flashlight.spot_range > Player.FLASHLIGHT_RANGE and actor.stats.walk_speed > speed and InventoryManager.slots.size() == slots + 15, "radius, speed, slots")
	_check(actor._speed_for(Player.State.STEALTH) > actor.stats.stealth_speed, "quiet pace")
	var gun := WeaponBase.new()
	gun.set_shooter(actor)
	seed(47)
	var crit := false
	var normal := false
	for shot in 128:
		var damage := gun._effective_damage()
		crit = crit or is_equal_approx(damage, gun.damage * 3.2)
		normal = normal or is_equal_approx(damage, gun.damage * 1.6)
	_check(crit and normal and is_equal_approx(gun._fire_rate_multiplier(), 0.7) and is_equal_approx(gun._reload_time_multiplier(), 0.5), "five combat effects")
	gun.free()
	var gains := []
	XpManager.xp_gained.connect(func(amount: int) -> void: gains.append(amount), CONNECT_ONE_SHOT)
	XpManager.add_xp(10)
	_check(gains == [13], "xp boost")

func _beam_stat(id: String) -> float:
	match id:
		"brightness": return actor.flashlight.light_energy
		"range": return actor.flashlight.spot_range
		"angle": return actor.flashlight.spot_angle
		"battery": return actor.battery_max
		"stability":
			actor.battery = 80
			actor._update_battery(1.0)
			return actor.battery
	return -1.0

func _upgrades() -> void:
	CoinWallet.add(20000)
	for branch: String in FlashlightUpgradeManager.BRANCH_NAMES:
		var previous := _beam_stat(branch)
		for level in range(1, 6):
			var balance := CoinWallet.get_coins()
			var paid := FlashlightUpgradeManager.try_purchase(branch)
			var value := _beam_stat(branch)
			_check(paid and balance - CoinWallet.get_coins() == FlashlightUpgradeManager.get_cost(branch, level) and value > previous, "%s tier %d" % [branch, level])
			previous = value
	var upgrades := FlashlightUpgradeManager.to_dict()
	FlashlightUpgradeManager._load()
	_check(FlashlightUpgradeManager.to_dict() == upgrades and actor._flashlight_stability_maxed, "signed upgrades")

func _use(id: StringName) -> bool:
	for i in InventoryManager.slots.size():
		var slot: Variant = InventoryManager.slots[i]
		if slot != null and slot.item_id == id:
			return InventoryManager.use_item(i)
	return false

func _items() -> void:
	for recipe: Dictionary in Workbench.RECIPES:
		InventoryManager.from_dict({})
		if recipe.has("blueprint"):
			InventoryManager.try_add(StringName("blueprint_" + recipe.blueprint))
		for part: Array in recipe.components:
			InventoryManager.try_add(StringName(part[0]), part[1], false)
		_check(Workbench.craft(recipe) and (Workbench.is_done(recipe) if recipe.has("flag") else InventoryManager.has(recipe.result)), "craft " + recipe.id)
		match recipe.id:
			"repair_kit":
				var breaker := Switch.new()
				breaker.district_id = &"suburbs"
				district.add_child(breaker)
				breaker.interact(actor)
				_check(PowerGrid.get_stage(&"suburbs") == 1 and not InventoryManager.has(&"repair_kit"), "kit repairs a missing part")
				breaker.queue_free()
			"makeshift_lamp":
				var before := LightGrid.cell_brightness(actor.global_position)
				_check(_use(recipe.id) and LightGrid.cell_brightness(actor.global_position) > before, "lamp creates light")
			"medkit":
				actor.hp = 10
				_check(_use(recipe.id) and actor.hp == 50, "medkit")
			"battery":
				actor.battery = 10
				_check(_use(recipe.id) and actor.battery > 10, "cell")
			"enhanced_battery", "battery_l2":
				var cap := actor.battery_max
				_check(_use(recipe.id) and actor.battery_max > cap, recipe.id)
			"noise_bomb", "firework", "molotov":
				_check(_use(recipe.id), "launch " + recipe.id)
			"lockpick":
				var cache := Player.LockedSupply.new()
				cache.district_key = "suburbs:lockpick_cache"
				cache.position = Vector3.FORWARD
				district.add_child(cache)
				_check(_use(recipe.id) and cache.opened, "lockpick opens supply cache")
			"uv_flashlight":
				actor.toggle_uv()
				_check(actor._uv_on, "uv mode")
				actor.toggle_uv()
			"strobe_flashlight":
				var charge := actor.battery
				_check(actor.trigger_strobe() and actor.battery < charge, "strobe pulse")
	InventoryManager.from_dict({})
	InventoryManager.try_add(&"serum", 2, false)
	actor.hp = 1
	_check(_use(&"serum") and actor.hp == actor.stats.max_hp and not _use(&"serum") and InventoryManager.count_of(&"serum") == 1, "serum restores upgraded HP only if hurt")
	var wiper := RainLensWipeDirector.new()
	add_child(wiper)
	wiper.add_rag()
	_check(not _use(&"rag_cloth") and InventoryManager.has(&"rag_cloth"), "dry rag retained")
	wiper.wetness = 0.7
	_check(_use(&"rag_cloth") and wiper._wiping, "start wipe")
	wiper._physics_process(1.0)
	_check(wiper.wetness == 0 and not InventoryManager.has(&"rag_cloth"), "finish wipe and spend once")
	var door := preload("res://scenes/gameplay/door.tscn").instantiate()
	district.add_child(door)
	InventoryManager.try_add(&"key")
	door.interact(actor)
	_check(door.is_open, "key opens door")
	for part: String in ["gear", "scrap", "motor", "circuit", "wiring"]:
		InventoryManager.from_dict({})
		InventoryManager.try_add(part)
		_check(Workbench.salvage(Workbench.find(part), 0) and not InventoryManager.has(part) and InventoryManager.slots[0] != null, "salvage " + part)

