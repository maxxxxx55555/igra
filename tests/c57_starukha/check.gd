extends Node3D
## The old woman without legs: she lies still until she is found, warns, comes on her hands without letting go of the ground, and everything the
## player swings or fires reaches a body that low. godot --headless --path . res://tests/c57_starukha/check.tscn

const SCENE := preload("res://scenes/enemies/starukha_3d.tscn")
const STEP := 1.0 / 60.0

var checks := 0
var failures := 0


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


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
	SettingsManager.set_setting("difficulty", 1)
	var ground := StaticBody3D.new()
	var slab := CollisionShape3D.new()
	slab.shape = BoxShape3D.new()
	(slab.shape as BoxShape3D).size = Vector3(120.0, 1.0, 120.0)
	slab.position.y = -0.5
	ground.add_child(slab)
	add_child(ground)
	_body()
	await _blows()
	if not is_inside_tree():
		return
	await _ambush()
	if not is_inside_tree():
		return
	print("C57 starukha checks=", checks, " failures=", failures)
	GameManager.quit_game(int(failures != 0))


func _spawn(at: Vector3) -> StarukhaMonster:
	var she := SCENE.instantiate() as StarukhaMonster
	she.position = at + Vector3.UP * 0.46
	add_child(she)
	return she


## The sculpt as the GPU would place it: the height of its lowest point over the floor, and of the wrists.
func _lowest(rig: Node) -> float:
	var bones := rig.get("_far_rig") as Skeleton3D
	var mesh := rig.get("_near_skin") as Mesh
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var owners: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var shares: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var pulls: Array[Transform3D] = []
	for i in bones.get_bone_count():
		pulls.append(bones.get_bone_pose(i) * bones.get_bone_rest(i).affine_inverse())
	var low := INF
	for v in points.size():
		var y := 0.0
		for k in 4:
			if shares[v * 4 + k] > 0.0:
				y += shares[v * 4 + k] * (pulls[owners[v * 4 + k]] * points[v]).y
		low = minf(low, y)
	return low


func _note(low: Dictionary, pose: String, rig: Node) -> void:
	var y := _lowest(rig)
	var span: Vector2 = low.get(pose, Vector2(y, y))
	low[pose] = Vector2(minf(span.x, y), maxf(span.y, y))


func _body() -> void:
	var she := _spawn(Vector3(40.0, 0.0, 40.0))
	she.set_physics_process(false)
	var rig: Node = she._rig
	var mesh := rig.get("_near_skin") as ArrayMesh
	var faces := (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	expect(faces > 1500 and faces <= 3200, "the body costs 3200 triangles at most (%d)" % faces)
	expect(absf(mesh.get_aabb().position.y) < 0.002 and absf(rig.get("_feet_y") + 0.45) < 0.001, "the sculpt stands on the foot of its capsule")
	var skin := rig.get("_hide") as ShaderMaterial
	rig.call("sync_blackout_now", true)
	expect(float(skin.get_shader_parameter(&"moon")) == 0.0 and (skin.get_shader_parameter(&"lamp_light") as Vector3) == Vector3.ZERO, "no light can shine through her in a blackout")
	expect(float(skin.get_shader_parameter(&"ember")) == 0.0, "she gives off none of her own")
	var low := {}
	rig.set("lurking", true)
	for i in 90:
		rig.call("update", STEP, false, 0.0, Vector3.FORWARD * 6.0, -1)
	_note(low, "waiting", rig)
	rig.set("lurking", false)
	for i in 20:
		rig.set("tell", float(i) / 20.0)
		rig.call("update", STEP * 2.0, false, 0.0, Vector3.FORWARD * 6.0, -1)
	_note(low, "looking", rig)
	rig.set("tell", 0.0)
	# A planted hand keeps its place while the body moves over it.
	var bones := rig.get("_far_rig") as Skeleton3D
	for i in 60:
		rig.call("update", STEP, false, 4.5, Vector3.FORWARD * 6.0, -1)
	var slip := 0.0
	var held := {}
	var reach := 0.0
	for i in 64:
		rig.call("update", STEP, false, 4.5, Vector3.FORWARD * 6.0, -1)
		reach -= 4.5 * STEP
		for side: String in ["hand_r", "hand_l"]:
			var wrist := bones.get_bone_pose(bones.find_bone(side)).origin + Vector3(0.0, 0.0, reach)
			if wrist.y < 0.0825:
				slip = maxf(slip, (held.get(side, wrist) as Vector3).distance_to(wrist))
				held[side] = held.get(side, wrist)
			else:
				held.erase(side)
		if i % 8 == 0:
			_note(low, "crawling", rig)
	expect(slip < 0.03, "a hand that bears her does not skate (%.3f m)" % slip)
	rig.call("update", STEP, false, 0.0, Vector3.FORWARD, 1, 0.5)
	for i in 50:
		rig.call("update", STEP, false, 0.0, Vector3.FORWARD, 1, 0.5)
		if i % 10 == 0:
			_note(low, "striking", rig)
	for i in 60:
		rig.call("update", STEP, true, 0.0, Vector3.FORWARD, -1)
	_note(low, "dead", rig)
	for pose: String in low:
		expect(low[pose].x > -0.03 and low[pose].y < 0.012, "%s, she neither floats nor sinks (lowest point %.3f..%.3f m)" % [pose, low[pose].x, low[pose].y])
	she.free()


func _blows() -> void:
	ProgressTracker.from_dict({"weapons": ["pistol", "rifle", "shotgun"], "ammo": 200})
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var player := preload("res://scenes/player/player_3d.tscn").instantiate()
	player.position.y = 0.95
	add_child(player)
	player.set_physics_process(false)
	player._on_district_arrived(&"suburbs")
	player.gameplay_active = true
	player.can_move = true
	var tried := 0
	var landed := 0
	for crouched: bool in [false, true]:
		player._crouching = crouched
		player._update_crouch_body(1.0)
		for far: float in [0.85, 1.3, 1.8, 2.2]:
			for aside: float in [-0.35, 0.0, 0.35]:
				var she := _spawn(Vector3(aside, 0.0, -far))
				she.set_physics_process(false)
				await get_tree().physics_frame
				if not is_inside_tree() or not is_instance_valid(she):
					return
				var before := she.hp
				player.stamina = 100.0  # the reach is tested here, not the breath
				player.trigger_melee()
				for i in 10:
					player._tick_attack(0.05)
				tried += 1
				landed += int(she.hp < before)
				player._reset_combat_state()
				she.free()
	expect(landed == tried and tried == 24, "the iron pipe finds her standing and crouched (%d of %d)" % [landed, tried])
	if not is_inside_tree() or not is_instance_valid(player):
		return
	var guns := player.get_node("WeaponManager") as WeaponManager
	tried = 0
	landed = 0
	for id: StringName in [&"pistol", &"rifle", &"shotgun"]:
		expect(guns.equip(id), "equip %s" % id)
		var gun := guns.get_current_weapon()
		for eye: float in [1.62, 0.95]:
			for far: float in [2.5, 7.0]:
				var she := _spawn(Vector3(0.0, 0.0, -far))
				she.set_physics_process(false)
				await get_tree().physics_frame
				if not is_inside_tree() or not is_instance_valid(she) or not is_instance_valid(gun):
					return
				var before := she.hp
				gun.current_ammo = gun.max_ammo
				gun.set("_fire_timer", 0.0)
				gun.set("_next_shot_tick", 0)
				gun.set("_draw_left", 0.0)
				gun.set("_draw_tick", 0)
				guns.remove_meta(&"next_shot_tick")
				var from := Vector3(0.0, eye, 0.0)
				gun.fire(from, (she.global_position - from).normalized())
				tried += 1
				landed += int(she.hp < before)
				she.free()
	expect(landed == tried and tried == 12, "all three guns find her standing and crouched (%d of %d)" % [landed, tried])
	player.free()
	camera.free()


class Prey extends CharacterBody3D:
	var hp := 100.0
	func take_damage(amount: float, _from := Vector3.ZERO) -> void:
		hp -= amount
	func get_noise_level() -> float:
		return 0.0


func _ambush() -> void:
	var prey := Prey.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	(shape.shape as CapsuleShape3D).height = 1.8
	prey.add_child(shape)
	prey.add_to_group("player")
	prey.position = Vector3(0.0, 0.92, -10.0)
	add_child(prey)
	var she := _spawn(Vector3.ZERO)
	she.player_ref = prey
	var spot := she.global_position
	for i in 90:
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(she):
			return
	if not is_inside_tree() or not is_instance_valid(she):
		return
	var drift := Vector2(she.global_position.x - spot.x, she.global_position.z - spot.z).length()
	expect(she.waiting and drift < 0.001, "she does not stir for somebody ten metres off (%.4f m)" % drift)
	prey.position.z = -7.4
	var told := -1
	var left := -1
	for i in 90:
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(she):
			return
		if told < 0 and she._look_left > 0.0:
			told = i
			expect(she._telegraph.last_cue_windup >= 0.4, "the whisper warns for 400 ms or more (%.2f s)" % she._telegraph.last_cue_windup)
		if left < 0 and she.ai_state == BaseMonster.State.CHASE:
			left = i
			break
		if told >= 0:
			expect(Vector2(she.velocity.x, she.velocity.z).is_zero_approx(), "she holds still while she looks")
	expect(told >= 0 and left - told >= 40 and left - told <= 46, "seven tenths of a second between the look and the chase (%d ticks)" % (left - told))
	if not is_inside_tree() or not is_instance_valid(she):
		return
	var fast := 0
	var slow := 0
	var from := she.global_position
	for i in 93:
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(she):
			return
		prey.position.z -= 0.09
		var pace := Vector2(she.velocity.x, she.velocity.z).length()
		fast += int(pace > 2.5)
		slow += int(pace < 0.6)
	if not is_inside_tree() or not is_instance_valid(she):
		return
	var gained := Vector2(she.global_position.x - from.x, she.global_position.z - from.z).length()
	expect(fast >= 58 and slow >= 22, "1.1 s of hauling, 0.45 s of rest (%d and %d ticks)" % [fast, slow])
	expect(gained > 3.5 and gained < 7.5, "one haul and one rest carry her about five metres (%.1f)" % gained)
	she.free()
	# A beam finds her from farther off than her own patience reaches.
	prey.position = Vector3(0.0, 0.92, -14.0)
	she = _spawn(Vector3.ZERO)
	she._seen_in_beam = true
	she._beam_holder = prey
	expect(she._roused(), "a beam wakes her at any distance")
	# Nobody comes: she moves house instead of holding up the street for good.
	she._seen_in_beam = false
	she.player_ref = null
	she._patience = 0.01
	she._state_idle(0.02)
	expect(not she.waiting and she.ai_state == BaseMonster.State.PATROL, "a spent patience sends her to another place")
	she.free()
	prey.free()
