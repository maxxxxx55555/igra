extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _phys(n: int) -> void:
	for _i in n:
		await physics_frame

# The campaign runner unloads its world before staging the same curb trials.
func _finish_campaign() -> void:
	root.get_node("SaveSystem").call("mark_onboard_done")
	root.get_node("TutorialSystem").call("_skip_tutorial")
	root.get_node("Routes").call("start_game")
	while get_first_node_in_group("player") == null:
		await process_frame
	for i in 10:
		await process_frame
	var runtime := current_scene.get_node("WorldRuntime")
	var districts: Array = load("res://scripts/world/district_scene_factory.gd").DISTRICTS
	for tier in [0, 2]:
		root.get_node("SettingsManager").call("set_graphics_tier", tier)
		for district in districts:
			runtime.call("load_district", district)
			for i in 6:
				await process_frame
	current_scene.free()
	print("[A04_CAMPAIGN] completed both tiers, districts=", districts.size())
	for i in 3:
		await process_frame


func _run() -> void:
	root.get_node("QaLaunchGuard").set("qa_launch", true)
	if "--campaign" in OS.get_cmdline_user_args():
		await _finish_campaign()
	var gm: Node = root.get_node_or_null("GameManager")
	var sm: Node = root.get_node_or_null("SettingsManager")
	if sm != null: sm.call("set_graphics_tier", 0)
	if gm != null: gm.set("current_state", 1)
	paused = false
	var curb_root := Node3D.new()
	root.add_child(curb_root)
	var road := StaticBody3D.new()
	var rcs := CollisionShape3D.new()
	var rbm := BoxShape3D.new()
	rbm.size = Vector3(40.0, 1.0, 40.0)
	rcs.shape = rbm
	rcs.position = Vector3(0.0, -0.5, 0.0)
	road.add_child(rcs)
	curb_root.add_child(road)
	var sw := StaticBody3D.new()
	var scs := CollisionShape3D.new()
	var sbm := BoxShape3D.new()
	sbm.size = Vector3(40.0, 0.16, 20.0)
	scs.shape = sbm
	scs.position = Vector3(0.0, 0.08, -12.0)
	sw.add_child(scs)
	curb_root.add_child(sw)
	var pl_scn: PackedScene = load("res://scenes/player/player_3d.tscn") as PackedScene
	var pl: CharacterBody3D = pl_scn.instantiate() as CharacterBody3D
	curb_root.add_child(pl)
	pl.set("gameplay_active", true)
	pl.set("can_move", true)
	await _phys(3)
	var isvc: Node = root.get_node_or_null("InputService")
	# Restore test focus even when the campaign window started in the background.
	isvc.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	var total_ok: int = 0
	for pair: Array in [["walk", 20], ["sprint", 20], ["crouch", 20]]:
		var mode: String = String(pair[0])
		var n_trials: int = int(pair[1])
		var m_ok: int = 0
		for t in n_trials:
			pl.global_position = Vector3(-9.0 + float(t) * 0.9, 0.86, 0.0)
			pl.velocity = Vector3.ZERO
			pl.rotation = Vector3.ZERO
			pl.set("_is_crouching", mode == "crouch")
			pl.set("_want_sprint", mode == "sprint")
			if pl.has_method("_apply_crouch_shape"):
				pl.call("_apply_crouch_shape", mode == "crouch")
			await _phys(2)
			isvc.call("set_joy_active", true)
			isvc.call("set_joy_move_dir", Vector2(0.0, -1.0), 1.0 if mode == "sprint" else 0.90)
			if mode == "sprint":
				isvc.call("set_joy_run_held", true)
			elif mode == "crouch":
				Input.action_press("stealth")
			for _k in 140:
				await physics_frame
				if pl.global_position.z < -2.6 and pl.global_position.y >= 0.13:
					break
			isvc.call("set_joy_run_held", false)
			isvc.call("set_joy_move_dir", Vector2.ZERO, 0.0)
			isvc.call("set_joy_active", false)
			Input.action_release("stealth")
			if pl.global_position.z < -2.5 and pl.global_position.y >= 0.12:
				m_ok += 1
				total_ok += 1
			else:
				print("[MISS] mode=%s t=%d pos=%s" % [mode, t, str(pl.global_position)])
		print("[A04_CURB_HELD] mode=%s %d/%d" % [mode, m_ok, n_trials])
	print("[A04_CURB_HELD_TOTAL] %d/60" % total_ok)
	quit(0 if total_ok == 60 else 1)
