extends Node3D

var failures := 0

func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", description)

func _ready() -> void:
	if not OS.is_debug_build():
		get_tree().quit(2)
		return
	if OS.get_environment("TLS_UDG_GUARDED") != "1" and QaLaunchGuard._owned_snapshot.is_empty():
		var base := OS.get_user_data_dir()
		var snapshot := base + QaLaunchGuard.SNAPSHOT_SUFFIX
		if DirAccess.dir_exists_absolute(snapshot) or not preload("res://scripts/core/qa_launch_guard.gd").snapshot(base, snapshot, OS.get_process_id()):
			get_tree().quit(2)
			return
		QaLaunchGuard._owned_snapshot = snapshot
	_run.call_deferred()

func _run() -> void:
	GameManager.current_state = GameManager.GameState.PLAYING
	get_tree().paused = false
	ProgressTracker.from_dict({"weapons": ["pistol"], "ammo": 0})
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var actor := preload("res://scenes/player/player_3d.tscn").instantiate()
	add_child(actor)
	actor.set_physics_process(false)
	actor._on_district_arrived(&"suburbs")
	var guns := actor.get_node("WeaponManager") as WeaponManager
	for method in [&"trigger_melee", &"equip_melee_slot", &"is_melee_equipped", &"trigger_primary_interact"]:
		check(actor.has_method(method), String(method))
	if failures == 0:
		check(actor.is_melee_equipped(), "D1 starts with torch bash")
		var enemy := preload("res://scenes/enemies/shadow_3d.tscn").instantiate() as BaseMonster
		enemy.position = actor.position + Vector3.FORWARD * 1.5
		add_child(enemy)
		enemy.set_physics_process(false)
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(actor) or not is_instance_valid(enemy):
			return
		var hp_before := enemy.hp
		actor.trigger_melee()
		check(actor._attack_phase == "windup", "first press starts the swing")
		for tick in 10:
			actor._tick_attack(0.05)
		check(enemy.hp < hp_before and enemy._knockback_timer > 0.0, "first swing damages and pushes")
		actor._reset_combat_state()
		check(guns.equip(&"pistol"), "equip pistol")
		guns.get_current_weapon().current_ammo = 0
		actor._on_attack_input()
		check(actor.is_melee_equipped() and actor._attack_phase == "windup", "empty attack switches to torch and swings")
		actor._reset_combat_state()
		actor.hp = 10.0
		actor._since_hurt = 0.0
		for tick in 499:
			actor._tick_regeneration(0.05, actor.hp, actor.stats.max_hp)
		check(actor.hp == 10.0, "no healing during first 24.95 seconds")
		for tick in 21:
			actor._tick_regeneration(0.05, actor.hp, actor.stats.max_hp)
		check(actor.hp >= 10.16 and actor.hp <= 10.22, "one second of emergency recovery")
		actor.hp = actor.stats.max_hp * 0.25
		var cap: float = actor.hp
		actor._tick_regeneration(0.05, actor.hp, actor.stats.max_hp)
		check(actor.hp == cap, "passive recovery stops at or below twenty-five percent")
		actor.apply_dot(1.0)
		check(actor._since_hurt == 0.0, "damage over time resets recovery")
		enemy.free()
	actor.free()
	camera.free()
	print("C49 combat failures=", failures)
	GameManager.quit_game(int(failures != 0))
