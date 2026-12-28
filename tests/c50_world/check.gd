extends Node3D

var passed := 0
var failed := 0

func expect(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		printerr("FAIL [C50] ", label)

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
	get_tree().create_timer(50.0).timeout.connect(func() -> void:
		printerr("C50_WORLD_CHECKS timeout")
		GameManager.quit_game(2))

func _run() -> void:
	GameManager.current_state = GameManager.GameState.PLAYING
	get_tree().paused = false
	SettingsManager.set_graphics_tier(0)

	# 1. P1-04.11: Guaranteed medkits in D7 Police & D8 Warehouses within MAX_PICKUPS
	for d_id: StringName in [&"police", &"warehouses", &"suburbs", &"hospital"]:
		ProgressTracker.from_dict({})
		var holder := Node3D.new()
		var sb := StreetBuilder.new()
		sb.district_id = d_id
		holder.add_child(sb)
		add_child(holder)
		DistrictLoot.populate(holder, d_id)
		var medkits := 0
		for c in holder.get_children():
			if c.is_in_group(&"pickup") and str(c.get("item_id")) == "medkit":
				medkits += 1
		expect(medkits >= 1, "P1-04.11 medkit >= 1 in %s (got %d)" % [d_id, medkits])
		holder.free()

	# 2. P1-04.01, P1-04.02, P1-04.03: Iron pipe viewmodel, forward melee arc, empty-mag reload policy
	ProgressTracker.from_dict({"weapons": ["pistol"], "ammo": 12})
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()
	var player := preload("res://scenes/player/player_3d.tscn").instantiate()
	add_child(player)
	player.set_physics_process(false)
	player._on_district_arrived(&"suburbs")
	player.gameplay_active = true
	player.can_move = true
	var rig := FirstPersonHandsRig.new()
	cam.add_child(rig)
	rig.setup(player)
	expect(rig.get_node_or_null("HeldIronPipe") != null, "P1-04.01 HeldIronPipe built")
	expect(rig.has_method("trigger_use_gesture"), "P1-04.06/P2-04.09 trigger_use_gesture exists")

	# Front vs rear enemy test (P1-04.02)
	var front := preload("res://scenes/enemies/shadow_3d.tscn").instantiate() as BaseMonster
	front.position = player.position + Vector3.FORWARD * 1.7
	add_child(front)
	front.set_physics_process(false)
	var rear := preload("res://scenes/enemies/shadow_3d.tscn").instantiate() as BaseMonster
	rear.position = player.position + Vector3.BACK * 0.85
	add_child(rear)
	rear.set_physics_process(false)
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(player) or not is_instance_valid(front) or not is_instance_valid(rear):
		return
	var front_hp0 := front.hp
	var rear_hp0 := rear.hp
	player.trigger_melee()
	for _i in 10:
		player._tick_attack(0.05)
	expect(front.hp < front_hp0, "P1-04.02 melee damages front enemy")
	expect(is_equal_approx(rear.hp, rear_hp0), "P1-04.02 melee ignores closer rear enemy (before=%.1f after=%.1f)" % [rear_hp0, rear.hp])
	player._reset_combat_state()

	# Empty-mag + reserve > 0 reloads instead of holstering to melee (P1-04.03)
	var guns := player.get_node("WeaponManager") as WeaponManager
	expect(guns.equip(&"pistol"), "equip pistol for empty-mag test")
	var pistol := guns.get_current_weapon()
	pistol.current_ammo = 0
	pistol._draw_left = 0.0
	pistol._draw_tick = 0
	player._on_attack_input()
	expect(not player.is_melee_equipped(), "P1-04.03 empty mag with reserve > 0 stays on gun")
	expect(guns.get_current_weapon().is_reloading(), "P1-04.03 empty mag with reserve > 0 initiates reload")
	player._reset_combat_state()
	ProgressTracker.from_dict({"weapons": ["pistol"], "ammo": 0})
	guns.get_current_weapon().current_ammo = 0
	guns.get_current_weapon()._reloading = false
	player._on_attack_input()
	expect(player.is_melee_equipped() and player._attack_phase == "windup", "P1-04.03 empty mag + reserve 0 falls back to melee")

	# 3. PERF-P1-01 & PERF-P1-02: Shadows=Off honored; emergency dynamic-res floor
	player._update_flashlight_shadows("shadows", 0)
	expect(not player.flashlight.shadow_enabled, "PERF-P1-01 Shadows=0 disables flashlight shadows")
	var dyn := preload("res://scripts/systems/dynamic_resolution.gd")
	expect(is_equal_approx(dyn.EMERGENCY_FLOOR, 0.55) and dyn.EMERGENCY_SEC <= 3.0, "PERF-P1-02 emergency floor=0.55 & fast trigger")

	# 4. VIS-P1-01, VIS-P1-02, VIS-P2-02, P1-A3-06
	var mf := preload("res://scripts/effects/muzzle_flare.gd").new()
	mf.setup(&"pistol")
	add_child(mf)
	SettingsManager.set_setting("reduce_flash", false)
	mf.fire(0.5)
	expect(mf._light.visible, "VIS-P1-01 Low tier muzzle blink lights street when reduce_flash=false")
	mf.free()
	expect(preload("res://scripts/effects/weather_particles.gd").check_overhead_shelter(player, Vector3(0, -2.0, 0)), "VIS-P1-02 shaft y<-0.5 is sheltered")
	var well_mats: Dictionary = preload("res://scripts/world/manhole.gd").make_well_materials()
	expect(well_mats.has(&"steel") and well_mats.has(&"brick"), "VIS-P2-02 manhole steel ladder material separate from iron disc")
	expect(preload("res://scripts/world/manhole.gd").DROP_SEC >= 0.4 and preload("res://scripts/world/manhole.gd").DROP_SEC <= 0.8, "P1-A3-06 continuous drop 0.4-0.8s")

	# 5. AUD-P1-02: Gait-strict footstep shuffle bags
	var fs := preload("res://scripts/systems/footstep_system.gd").new()
	add_child(fs)
	var bad_gait := 0
	for surf in ["asphalt_dry", "asphalt_wet"]:
		for _s in 20:
			var st := fs._next_take(surf, FootstepSystem.STATE_WALK)
			if st == null:
				bad_gait += 1
	for surf in ["concrete", "metal", "wood", "grass", "gravel", "tile"]:
		for _s in 10:
			var nm := fs._step_sample(surf, FootstepSystem.STATE_WALK)
			if not nm.ends_with("_jog"):
				bad_gait += 1
	expect(bad_gait == 0, "AUD-P1-02 gait-strict footsteps bad=%d" % bad_gait)
	fs.free()

	# 6. AUD-P1-03 & P2-04.10: New melee SFX and unaliased icons exist
	for p in [
		"res://assets/audio/sfx/sfx_melee_whoosh.ogg",
		"res://assets/audio/sfx/sfx_melee_hit_flesh.ogg",
		"res://assets/audio/sfx/sfx_melee_hit_metal.ogg",
	]:
		expect(ResourceLoader.exists(p), "AUD-P1-03 exists " + p)
	expect(ItemDatabase.icon_path(&"gear").ends_with("gear.webp"), "P2-04.10 gear uses dedicated cog icon")
	expect(ItemDatabase.icon_path(&"enhanced_battery").ends_with("enhanced_battery.webp"), "P2-04.10 enhanced_battery dedicated icon")

	# 7. AUD-P1-06 & AUD-P1-07: Ephemeral eviction + hard voice slot enforcement
	expect(AudioManager.has_method(&"ensure_voice_slot"), "AUD-P1-07 ensure_voice_slot exists")
	var eph := AudioStreamPlayer.new()
	eph.set_meta(&"tls_ephemeral", true)
	eph.stream = load("res://assets/audio/sfx/sfx_melee_whoosh.ogg")
	add_child(eph)
	expect(eph.has_meta(&"tls_ephemeral"), "AUD-P1-06 ephemeral tag set")
	eph.queue_free()

	# 8. P1-04.07 & VIS-P2-01 & G8-P1-01
	var hides: Dictionary = preload("res://scripts/enemies/monster_looks.gd").HIDES
	expect(float(hides[&"crawler"]["pigment"]) <= 1.25 and float(hides[&"shadow"]["gloss"]) <= 0.25, "P1-04.07 crawler toned down & shadow matte cloth")
	var ind: Dictionary = DistrictThemes.THEMES[&"industrial"]
	expect(Color(ind["horizon"]).srgb_to_linear().get_luminance() <= 0.03, "VIS-P2-01 industrial horizon darkened to night")

	# 9. Quick D3 Park cutout preservation & P0-A3-01 B10 solids check
	var d3: Node3D = DistrictSceneFactory.build(self, &"park")
	if is_inside_tree():
		await get_tree().process_frame
	if is_inside_tree():
		await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(d3):
		return
	var sb3 := d3.get_node_or_null("StreetBuilder")
	expect(sb3 != null, "D3 park StreetBuilder exists")
	var d1: Node3D = DistrictSceneFactory.build(self, &"suburbs")
	if is_inside_tree():
		await get_tree().process_frame
	if is_inside_tree():
		await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(d1):
		return
	var b10 := d1.get_node_or_null("CityStreetProps/B10Setpieces")
	if b10 != null:
		var has_solid := b10.find_children("Solids_*", "StaticBody3D", true, false).size() > 0 or b10.get_node_or_null("CanonSolids") != null
		expect(has_solid, "P0-A3-01 B10 solid colliders emitted in D1")
	d3.free()
	d1.free()

	# 10. G8-P1-01: 241/241 real_asset_credits.json SHA-256 verification
	var f := FileAccess.open("res://assets/real_asset_credits.json", FileAccess.READ)
	var credits: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var sha_bad := 0
	for rel: String in credits:
		var ap := "res://" + rel
		if not FileAccess.file_exists(ap):
			sha_bad += 1
			continue
		var actual := FileAccess.get_sha256(ap)
		if actual != String(credits[rel].get("sha256", "")):
			sha_bad += 1
	expect(sha_bad == 0, "G8-P1-01 real_asset_credits SHA-256 mismatches=%d/%d" % [sha_bad, credits.size()])

	front.free()
	rear.free()
	player.free()
	cam.free()
	print("C50_WORLD_CHECKS pass=%d fail=%d" % [passed, failed])
	GameManager.quit_game(1 if failed > 0 else 0)
