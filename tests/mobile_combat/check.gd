extends Node

const STICK := preload("res://scripts/ui/virtual_joystick.gd")
const TVAR := preload("res://scenes/enemies/tvar_3d.tscn")
const PLAYER := preload("res://scenes/player/player_3d.tscn")
const INDICATOR := preload("res://scenes/effects/damage_indicator.tscn")
const TELEGRAPH := preload("res://scripts/enemies/monster_telegraph.gd")
const BULLET := EnemyRosterData.DamageType.BULLET
const ELECTRIC := EnemyRosterData.DamageType.ELECTRIC

class Target extends Node3D:
	var perceptible := true
	func is_perceptible() -> bool:
		return perceptible

class Motor extends "res://scripts/player/player_3d.gd":
	var taps: Array[int] = []
	var busy := false
	func _can_pulse() -> bool:
		return SettingsManager.haptics_enabled()

	func _try_pulse(ms: int, _gap: int = 0) -> bool:
		if busy:
			return false
		taps.append(ms)
		return true

var checks := 0
var failures := 0

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("Mobile combat failed: ", label)

func _ready() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_aim()
	_stick()
	_feedback()
	_interruptions()
	await _crosshair()
	_torch_edge()
	_first_looks()
	await _stun_lock()
	if not is_inside_tree():
		return
	_crowd()
	await _ambush()
	if not is_inside_tree():
		return
	print("MOBILE_COMBAT checks=", checks, " failures=", failures)
	GameManager.quit_game(0 if failures == 0 else 1)

func _exit_tree() -> void:
	Engine.time_scale = 1.0

## Settings, Controls, Crosshair: the choice reaches the HUD at once, and a gun in the hands keeps it on the screen.
func _crosshair() -> void:
	expect(int(SettingsManager.get_setting("crosshair_style")) == 1, "a new profile starts with the dot")
	var hud: CanvasLayer = load("res://scenes/ui/hud_3d.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	var mark: TextureRect = hud._crosshair
	for style in [0, 2, 1]:
		SettingsManager.set_setting("crosshair_style", style)
		expect(mark.visible == (style > 0), "crosshair style %d shows %s" % [style, style > 0])
		expect(style == 0 or int((mark.material as ShaderMaterial).get_shader_parameter(&"style")) == style, "crosshair style %d is the one drawn" % style)
	hud._hold_reticle(true)
	expect(mark.self_modulate.a == 1.0 and mark not in hud._combat_items(), "a drawn gun keeps its crosshair")
	hud._hold_reticle(false)
	expect(mark.self_modulate.a == 0.0 and mark in hud._combat_items(), "a holstered gun lets it rest")
	hud.free()


## The menu builds these ahead of the first street: a shader that was moved or a switch that was renamed would only make Play slower again.
func _first_looks() -> void:
	# A script that is missing here compiles on the loader thread, and Godot 4.7 leaves an object behind for it.
	var loader: RefCounted = load("res://scripts/world/district_preloader.gd").new()
	for time: String in ["first", "second"]:
		var scripts: Array[String] = []
		loader._collect_script_deps(Routes.GAME, scripts, {})
		expect("res://scripts/ui/hud_3d.gd" in scripts, "the %s look at the game scene finds the scripts of the scenes inside it" % time)
	var files: Array = (load("res://data/first_files.json") as JSON).data
	var gone := files.filter(func(path: String) -> bool: return not ResourceLoader.exists(path))
	expect(files.size() > 40 and gone.is_empty(), "the files read ahead for the first street exist, gone: %s" % [gone])
	var looks: Array = (load("res://data/first_looks.json") as JSON).data
	expect(looks.size() > 40, "the first street has its list of materials")
	var plain := StandardMaterial3D.new()
	for look: Array in looks:
		if look[1] is String:
			expect(ResourceLoader.exists(look[1]), "shader %s of the first street exists" % look[1])
		else:
			expect((look[1] as Dictionary).keys().all(func(switch: String) -> bool: return switch in plain), "switches %s of a material exist" % look[1])


## The dark round the beam ends where the beam does: narrower beam or longer lens, nearer or further from the middle.
func _torch_edge() -> void:
	var edge := func(beam: float, fov: float) -> float: return load("res://scripts/post_process_overlay.gd").torch_rim(beam, fov)
	expect(is_equal_approx(edge.call(35.0, 70.0), 0.5), "a beam as wide as the lens is high ends at the edge of the picture")
	expect(edge.call(26.0, 70.0) < edge.call(32.0, 70.0) and edge.call(32.0, 70.0) < edge.call(32.0, 50.0), "the edge follows the beam and the zoom")


func _interruptions() -> void:
	InputService.set_joy_run_held(true)
	InputService.release_touch_input()
	InputService.release_touch_input()
	expect(not InputService.is_joy_run_held() and not InputService.is_run_held(), "repeated touch cancellation clears sprint")

	var previous := GameManager.current_state
	GameManager._change_state(GameManager.GameState.DEAD)
	GameManager.pause_game()
	GameManager.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(GameManager.is_dead() and not get_tree().paused and not GameManager._quitting, "same-frame pause and Back cannot strand death")
	GameManager._change_state(previous)

	# A long loading screen is not a lost player; a world without one still is.
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		expect(false, "the check runs as a scene")
		return
	var path := scene.scene_file_path
	GameManager._change_state(GameManager.GameState.PLAYING)
	scene.scene_file_path = Routes.LOADING
	for second in 8:
		IntegrityGuard._watchdog()
	expect(GameManager.is_playing(), "eight seconds on the loading screen keep the run")
	QualityManager._low_timer = 4.9
	QualityManager._process(0.2)
	expect(QualityManager._low_timer == 0.0 and QualityManager._sample_elapsed == 0.0, "the loading screen does not cost a graphics tier")
	scene.scene_file_path = path
	for second in 3:
		IntegrityGuard._watchdog()
	expect(not GameManager.is_playing(), "a running world without a player still ends")
	GameManager._change_state(previous)

func _aim() -> void:
	var actor := Node3D.new()
	add_child(actor)
	actor.add_to_group(&"player")
	var gun := WeaponBase.new()
	actor.add_child(gun)
	gun.set_shooter(actor)
	var enemy := Target.new()
	add_child(enemy)
	enemy.add_to_group(&"enemies")
	var eye := Vector3.UP
	var right := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(6.0))
	enemy.position = right * 10.0
	var pulls: Array[float] = []
	for level in 3:
		SettingsManager.set_setting("auto_aim", level > 0)
		SettingsManager.set_setting("aim_assist", level)
		var aim := gun._apply_auto_aim(eye, Vector3.FORWARD)
		pulls.append(rad_to_deg(aim.angle_to(Vector3.FORWARD)))
		expect(is_equal_approx(aim.length(), 1.0) and aim.dot(right) >= Vector3.FORWARD.dot(right), "unit direction toward target")
	expect(is_zero_approx(pulls[0]) and pulls[1] > 0.0 and pulls[1] < pulls[2] and pulls[2] < 3.0, "Off, Light and Standard do not snap")
	var scale := gun.touch_look_scale(eye, right)
	expect(scale >= 0.65 and scale < 1.0, "bounded touch friction")
	enemy.perceptible = false
	expect(gun._apply_auto_aim(eye, Vector3.FORWARD) == Vector3.FORWARD and gun.touch_look_scale(eye, right) == 1.0, "hidden target gives no tell")
	enemy.perceptible = true
	enemy.position = right * (gun.shot_range + 1.0)
	expect(gun._apply_auto_aim(eye, Vector3.FORWARD) == Vector3.FORWARD, "range gate")
	enemy.position = Vector3.RIGHT * 4.0
	expect(gun._apply_auto_aim(eye, Vector3.FORWARD) == Vector3.FORWARD, "cone gate")
	SettingsManager.set_setting("auto_aim", false)
	enemy.free()
	actor.free()

func _stick() -> void:
	var stick := STICK.new()
	stick.size = Vector2(150, 150)
	add_child(stick)
	stick._touch_index = 1
	SettingsManager.set_setting("auto_sprint", true)
	SettingsManager.set_setting("touch_sensitivity", 1.5)
	stick._update_knob(Vector2(75, 30))
	expect(not InputService.is_run_held(), "sensitivity cannot cause an early sprint")
	stick._update_knob(Vector2(75, 27))
	expect(InputService.is_run_held() and not InputService.is_joy_run_held(), "rim locks independently of sprint button")
	stick._update_knob(Vector2(75, 33))
	expect(InputService.is_run_held(), "rim hysteresis")
	stick._update_knob(Vector2(75, 39))
	expect(not InputService.is_run_held(), "returning inward walks")
	stick._update_knob(Vector2(75, 21))
	SettingsManager.set_setting("auto_sprint", false)
	expect(not InputService.is_run_held(), "auto-sprint off immediately")
	InputService.set_joy_run_held(true)
	stick._lift()
	expect(InputService.is_run_held(), "release leaves manual sprint intact")
	InputService.set_joy_run_held(false)
	SettingsManager.set_setting("auto_sprint", true)
	expect(not InputService.is_run_held(), "lift resets rim")
	InputService.release_touch_input()
	stick.free()

func _feedback() -> void:
	var motor := Motor.new()
	SettingsManager.set_setting("haptics", true)
	motor.weapon_fired(13)
	motor.confirm_weapon_hit(17)
	expect(motor.taps == [13] and motor._pending_pulse_ms == 17, "gunshot first, hit waits")
	motor._advance_pulses()
	motor.busy = true
	motor.confirm_weapon_hit(17)
	motor._priority_pulse(55)
	motor.busy = false
	motor._advance_pulses()
	expect(motor.taps == [13, 17, 55], "one separate confirmation, damage replaces a queued hit")
	motor._since_hurt = 1.0
	motor._heartbeat(0.2, 1000)
	motor._heartbeat(0.2, 1150)
	motor._heartbeat(1.0, 3000)
	expect(motor.taps == [13, 17, 55, 8], "heartbeat rate and health gates")
	motor.weapon_reloaded()
	expect(motor.taps.size() == 5 and motor.taps[-1] != motor.taps[-2], "distinct reload click")
	motor._switch_pulse(&"switch", &"district")
	motor.busy = true
	motor._lamp_pulse("lamp")
	motor._fusebox_pulse(1)
	motor.busy = false
	motor._advance_pulses()
	motor._advance_pulses()
	expect(motor.taps.slice(5) == [28, 18, 28], "relay switch and FULL double beat supersede a pending lamp")
	motor.weapon_fired(13)
	motor.confirm_weapon_hit(17)
	motor._on_haptics_setting("haptics", false)
	SettingsManager.set_setting("haptics", false)
	motor._advance_pulses()
	motor.weapon_fired(13)
	motor._heartbeat(0.1, 6000)
	motor.weapon_reloaded()
	motor._fusebox_pulse(1)
	motor._priority_pulse(55)
	expect(motor.taps.size() == 9 and motor._pending_pulse_ms == 0, "haptics off cancels queued and future beats")
	motor.free()

## Steady fire may slow a Tvar down; it may never hold one still.
func _stun_lock() -> void:
	var previous := GameManager.current_state
	GameManager.current_state = GameManager.GameState.PLAYING
	var mob := TVAR.instantiate() as BaseMonster
	add_child(mob)
	mob.global_position = Vector3(0.0, 1.0, 400.0)
	mob.max_hp = 100000.0
	mob.hp = 100000.0
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(mob):
		return
	for pellet in 6:
		mob.take_damage(4.0, Vector3.ZERO, BULLET)
	expect(mob.ai_state != BaseMonster.State.STUN and mob._combo_step == 1, "six pellets of one blast are one hit")
	for tick in 12:
		await get_tree().physics_frame
		if not is_inside_tree() or not is_instance_valid(mob):
			return
		mob.take_damage(0.5, Vector3.ZERO, ELECTRIC)
	expect(mob.ai_state != BaseMonster.State.STUN, "a beam never counts toward the stun")
	if not is_inside_tree():
		return
	# Forty seconds of fire, one round in every step.
	Engine.time_scale = 8.0
	var stunned := 0.0
	var clock := 0.0
	var stuns := 0
	var free_run := 0.0
	var shortest := INF
	var was := false
	while clock < 40.0:
		await get_tree().physics_frame
		if not is_inside_tree():
			return
		if not is_instance_valid(mob):
			break
		var step := get_physics_process_delta_time()
		clock += step
		mob.take_damage(1.0, Vector3.ZERO, BULLET)
		var now := mob.ai_state == BaseMonster.State.STUN
		if now and not was:
			stuns += 1
			if stuns > 1:
				shortest = minf(shortest, free_run)
			free_run = 0.0
		stunned += step if now else 0.0
		free_run += 0.0 if now else step
		was = now
	Engine.time_scale = 1.0
	expect(stuns >= 3, "three hits still stun a Tvar")
	expect(stunned / clock < 0.45, "a Tvar under steady fire keeps most of its time (%.2f stunned)" % (stunned / clock))
	expect(shortest >= 3.0, "a Tvar has three clear seconds between stuns (%.2f)" % shortest)
	mob.free()
	GameManager.current_state = previous

## Five attackers landing in one instant cost one blow, and nothing takes the controls away.
func _crowd() -> void:
	var previous := GameManager.current_state
	GameManager.current_state = GameManager.GameState.PLAYING
	var player := PLAYER.instantiate()
	add_child(player)
	player.set_physics_process(false)
	var full: float = player.hp
	for attacker in 5:
		player.take_damage(10.0, Vector3(attacker, 0.0, 1.0))
	var after: float = player.hp
	expect(after < full and full - after <= player.HIT_CAP * 1.5, "a pack lands one blow at a time")
	player._damage_grace_timer = player._DAMAGE_GRACE_SEC * 0.5
	player.take_damage(10.0, Vector3.FORWARD)
	expect(is_equal_approx(player.hp, after), "no second blow inside the mercy window")
	expect(player.gameplay_active or not GameManager.is_playing(), "a blow never takes the controls")
	player._damage_grace_timer = 0.0
	player.take_damage(10.0, Vector3.FORWARD)
	expect(player.hp < after, "the window ends")
	player.free()
	GameManager.current_state = previous

## An attacker nobody can see is heard, felt and marked at the edge of the screen, and gives longer to react.
func _ambush() -> void:
	var stage := Node3D.new()
	add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.make_current()
	var edge := INDICATOR.instantiate()
	add_child(edge)
	var seen: Array[float] = []
	var note := func(_at: Vector3, windup: float) -> void: seen.append(windup)
	EventBus.ambush_warned.connect(note)
	for row: Array in [["behind", Vector3(0, 0, 6), true, true], ["dark ahead", Vector3(0, 0, -6), false, true], ["lit ahead", Vector3(0, 0, -6), true, false]]:
		var host := Target.new()
		host.perceptible = row[2]
		stage.add_child(host)
		host.global_position = row[1]
		var tell: Node = TELEGRAPH.new()
		host.add_child(tell)
		await get_tree().process_frame
		if not is_inside_tree() or not is_instance_valid(host) or not host.is_inside_tree():
			return
		seen.clear()
		tell.warn(func() -> void: pass)
		expect(seen.size() == (1 if row[3] else 0), "warning at the edge only for an unseen attacker: " + row[0])
		expect(tell.last_cue_windup >= (0.65 if row[3] else 0.4), "time to react: " + row[0])
		if row[3]:
			var arc := edge.get_node("AmbushPointer") as TextureRect
			expect(arc.visible, "the edge mark shows: " + row[0])
			var middle := arc.position + arc.pivot_offset
			var centre := get_viewport().get_visible_rect().size * 0.5
			expect((middle.y > centre.y) == (row[1].z > 0.0), "the mark is on the attacker's side: " + row[0])
		seen.clear()
		tell.cue(1.0, false)
		expect(seen.is_empty(), "being noticed is not an attack: " + row[0])
		tell.cue(1.0)
		expect(seen.size() == (1 if row[3] else 0), "a leap or charge is marked too: " + row[0])
		host.free()
	EventBus.ambush_warned.disconnect(note)
	edge.free()
	stage.free()
