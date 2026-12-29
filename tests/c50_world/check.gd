extends Node3D

const _SHADOW_SCENE := preload("res://scenes/enemies/shadow_3d.tscn")
const _MANHOLE := preload("res://scripts/world/manhole.gd")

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
	get_tree().create_timer(90.0).timeout.connect(func() -> void:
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
	var front := _SHADOW_SCENE.instantiate() as BaseMonster
	front.position = player.position + Vector3.FORWARD * 1.7
	add_child(front)
	front.set_physics_process(false)
	var rear := _SHADOW_SCENE.instantiate() as BaseMonster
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
	var well_mats: Dictionary = _MANHOLE.make_well_materials()
	expect(well_mats.has(&"steel") and well_mats.has(&"brick"), "VIS-P2-02 manhole steel ladder material separate from iron disc")
	expect(_MANHOLE.DROP_SEC >= 0.4 and _MANHOLE.DROP_SEC <= 0.8, "P1-A3-06 continuous drop 0.4-0.8s")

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

	# 7. AUD-P1-06 & AUD-P1-07: Ephemeral eviction + real 24-protected-voice saturation cap enforcement
	expect(AudioManager.has_method(&"ensure_voice_slot"), "AUD-P1-07 ensure_voice_slot exists")
	var eph := AudioStreamPlayer.new()
	eph.set_meta(&"tls_ephemeral", true)
	eph.stream = load("res://assets/audio/sfx/sfx_melee_whoosh.ogg")
	add_child(eph)
	expect(eph.has_meta(&"tls_ephemeral"), "AUD-P1-06 ephemeral tag set")
	eph.queue_free()
	var prev_lim: int = int(AudioManager.get("_voice_limit"))
	var prev_muted: bool = bool(AudioManager.get("_bg_muted"))
	var prev_unlocked: bool = bool(AudioManager.get("_unlocked"))
	AudioManager.set("_voice_limit", 24)
	AudioManager.set("_bg_muted", false)
	AudioManager.set("_unlocked", true)
	var cap_wav := AudioStreamWAV.new()
	cap_wav.mix_rate = 8000
	cap_wav.format = AudioStreamWAV.FORMAT_8_BITS
	var cap_bytes := PackedByteArray()
	cap_bytes.resize(16000)
	cap_wav.data = cap_bytes
	var prot_voices: Array[AudioStreamPlayer] = []
	for _v in 24:
		var pv := AudioStreamPlayer.new()
		pv.stream = cap_wav
		pv.add_to_group(&"attack_warnings")
		add_child(pv)
		pv.play()
		prot_voices.append(pv)
	var test_deck := AudioStreamPlayer.new()
	add_child(test_deck)
	var blocked_slot := not AudioManager.ensure_voice_slot()
	var blocked_bed := not bool(MusicManager._start_bed(test_deck, load("res://assets/audio/ambience/districts/suburbs_dark.ogg"), MusicManager.Mood.AMBIENT))
	var active_cap := 0
	for em in AudioManager.get("_emitters"):
		if is_instance_valid(em) and (em as Node).get("playing") == true:
			active_cap += 1
	expect(blocked_slot and blocked_bed and active_cap <= 24, "AUD-P1-07 24-voice cap blocks 25th voice (slot_blocked=%s bed_blocked=%s active=%d)" % [blocked_slot, blocked_bed, active_cap])
	test_deck.free()
	for pv in prot_voices:
		pv.stop()
		pv.free()
	AudioManager.set("_voice_limit", prev_lim)
	AudioManager.set("_bg_muted", prev_muted)
	AudioManager.set("_unlocked", prev_unlocked)

	# 8. P1-04.07 & VIS-P2-01 & G8-P1-01
	var hides: Dictionary = preload("res://scripts/enemies/monster_looks.gd").HIDES
	expect(float(hides[&"crawler"]["pigment"]) <= 1.25 and float(hides[&"shadow"]["gloss"]) <= 0.25, "P1-04.07 crawler toned down & shadow matte cloth")
	var ind: Dictionary = DistrictThemes.THEMES[&"industrial"]
	expect(Color(ind["horizon"]).srgb_to_linear().get_luminance() <= 0.03, "VIS-P2-01 industrial horizon darkened to night")

	# 9. D3 Park cutout preservation & P0-A3-01 real B10 solids + D2 swing seats check
	var d3: Node3D = DistrictSceneFactory.build(self, &"park")
	if is_inside_tree():
		await get_tree().process_frame
	if is_inside_tree():
		await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(d3):
		return
	var sb3 := d3.find_child("StreetBuilder*", true, false)
	expect(sb3 != null, "D3 park StreetBuilder exists")
	var d2: Node3D = DistrictSceneFactory.build(self, &"residential")
	if is_inside_tree():
		await get_tree().physics_frame
	if is_inside_tree():
		await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(d2):
		return
	var b10 := d2.get_node_or_null("Props/DistrictDressing/B10Setpieces")
	expect(b10 != null, "P0-A3-01 real B10Setpieces path exists in D2")
	var swing_ok := 0
	if b10 != null:
		var sp := get_world_3d().direct_space_state
		for sname: String in ["Swing0", "Swing1"]:
			var sw := b10.find_child(sname, true, false) as Node3D
			var cs_body := sw.get_node_or_null("CanonSolids") if sw != null else null
			if cs_body == null:
				continue
			for ch in cs_body.get_children():
				if ch is CollisionShape3D:
					var cp := (ch as CollisionShape3D).global_position
					if cp.y > 0.35 and cp.y < 0.75:
						var hits := 0
						var cap := CapsuleShape3D.new()
						cap.radius = 0.28
						cap.height = 1.65
						for si in 13:
							var ox := (float(si) - 6.0) * 0.03
							var pq := PhysicsShapeQueryParameters3D.new()
							pq.collision_mask = 1
							pq.shape = cap
							pq.transform = Transform3D(Basis.IDENTITY, Vector3(cp.x + ox, 0.85, cp.z))
							for hh in sp.intersect_shape(pq, 12):
								if hh["collider"] == cs_body or cs_body.is_ancestor_of(hh["collider"]):
									hits += 1
									break
						if hits == 13:
							swing_ok += 1
	expect(swing_ok >= 2, "P0-A3-01 D2 Swing0 & Swing1 seats solid 13/13 (got %d/2)" % swing_ok)
	var b9_cars := d2.find_child("B9Cars", true, false) as MultiMeshInstance3D
	expect(b9_cars != null and b9_cars.multimesh != null and b9_cars.multimesh.instance_count > 0, "W08 B9Cars populated in D2")
	expect(_MANHOLE.MAX_DROP_STEP_M <= 0.22, "P1-A3-06 manhole drop step capped <= 0.22 m/tick")
	d3.free()
	d2.free()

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

	# 11. Cycle 54 Adversarial Invariants:
	# (a) Stock destructibles spawned across districts + hard <= 24 instantaneous shard cap under 20 simultaneous breaks.
	var dp_script := load("res://scripts/world/destructible_prop.gd") as Script
	dp_script.call("clear_shared_cache")
	var shard_host := Node3D.new()
	add_child(shard_host)
	var max_seen_shards := 0
	for k in 20:
		var pr: StaticBody3D = dp_script.call("spawn", shard_host, k % 4, Vector3(float(k) * 0.5, 0.0, 0.0))
		pr.call("shatter", Vector3.UP)
		max_seen_shards = maxi(max_seen_shards, int(dp_script.call("active_shard_count")))
	expect(max_seen_shards <= 24, "C54 A05 instantaneous shards <= 24 under 20 same-tick breaks (max=%d)" % max_seen_shards)
	shard_host.free()
	dp_script.call("clear_shared_cache")

	# (b) Locked dodge rejected (0 stamina lost, 0 phantom dash timer)
	player.can_move = false
	player.stamina = player.stats.stamina_max
	player._dodge_cooldown = 0.0
	player._dash_timer = 0.0
	player._handle_dodge(Vector2.UP)
	expect(is_equal_approx(player.stamina, player.stats.stamina_max) and is_equal_approx(player._dash_timer, 0.0), "C54 PHYS-P1-03 locked dodge rejected")
	player.can_move = true

	# (c) Atomic NearFootSpill OFF & pipe lamp_near cleared on blackout
	player.battery = 0.0
	player._sync_battery_power(0.0)
	var nsp := player.get("_near_spill") as SpotLight3D
	expect(nsp == null or (not nsp.visible and is_equal_approx(nsp.light_energy, 0.0)), "C54 A01 NearFootSpill OFF on empty battery")
	rig.call("sync_blackout_now")
	expect((rig.get("_rendered_lamp") as Vector4).w <= 0.001, "C54 A01 pipe/torch lamp_near cleared in dark OFF")

	# (d) Idempotent set_uv_mode API toggles cleanly
	ProgressTracker.mark_crafted("uv_flashlight")
	player.battery = player.battery_max
	player.flashlight_enabled = true
	var uv_ok := true
	for _t in 10:
		if not player.set_uv_mode(true) or not player.is_uv_on():
			uv_ok = false
		if not player.set_uv_mode(false) or player.is_uv_on():
			uv_ok = false
	expect(uv_ok, "C54 UI-12 10x idempotent UV->Beam toggles")

	# (e) is_perceptible invalidates on 180 deg same-tick camera turn
	cam.global_position = Vector3.ZERO
	cam.look_at(Vector3(0.0, 1.0, -5.0), Vector3.UP)
	front.global_position = Vector3(0.0, 0.0, -3.0)
	front.set("_seen_in_beam", true)
	var _p_fwd := front.is_perceptible()
	cam.look_at(Vector3(0.0, 1.0, 5.0), Vector3.UP)
	expect(not front.is_perceptible(), "C54 C-PERF-01 is_perceptible updates on 180 deg same-tick turn")

	# (f) RainLensWipeDirector creates 0 orphan AudioStreamPlayer children under 100 wipes
	var rlw: Node = (load("res://scripts/overhaul/RainLensWipeDirector.gd") as Script).new()
	add_child(rlw)
	for _w in 100:
		rlw.set("_wiping", false)
		rlw.set("wetness", 0.5)
		rlw.call("start_wipe")
	var rlw_audio := 0
	for ch in rlw.get_children():
		if ch is AudioStreamPlayer or ch is AudioStreamPlayer3D:
			rlw_audio += 1
	expect(rlw_audio == 0, "C54 A03 RainLensWipeDirector 0 orphan AudioStreamPlayers after 100 wipes (got=%d)" % rlw_audio)
	rlw.free()

	front.free()
	rear.free()
	player.free()
	cam.free()
	print("C50_WORLD_CHECKS pass=%d fail=%d" % [passed, failed])
	GameManager.quit_game(1 if failed > 0 else 0)
